#!/bin/bash
# Quelo Disk Utility — password di root per SSH, persistente su QUELO-DATA.
#
# Flusso: la TUI (Setting) cambia la password, verifica che l'hash scritto da
# chpasswd corrisponda davvero alla password inserita, poi salva l'hash in
# ${QUELO_DU_DATA_MNT}/config/root-shadow. A ogni avvio
# /usr/local/sbin/quelo-du-mount-data chiama quelo_root_pw_apply_saved() DOPO
# quelo-ssh-root-setup (che rimette la default "quelo") e DOPO il mount della
# QUELO-DATA: se il file c'e' ed e' valido applica l'hash, altrimenti resta la
# default.
#
# Log: mai la password ne' l'hash nel log; sempre rc, esito
# e output d'errore dei comandi che cambiano stato.
# Tag journal: quelo-root.

# Percorso del file dell'hash (sulla QUELO-DATA montata).
quelo_root_pw_file() {
  printf '%s\n' "${QUELO_DU_DATA_MNT}/config/root-shadow"
}

# Hash corrente di root da /etc/shadow (campo 2). Vuoto se non leggibile.
quelo_root_pw_hash_now() {
  getent shadow root 2>/dev/null | cut -d: -f2
}

# 0 se $1 (password) corrisponde a $2 (hash) secondo crypt()/libxcrypt.
# Dati via stdin: la password non compare in ps.
quelo_root_pw_hash_matches() {
  local pw="$1" hash="$2"
  [[ -n "${pw}" && -n "${hash}" ]] || return 1
  printf '%s\n%s\n' "${pw}" "${hash}" | \
    perl -e 'chomp(my $p = <STDIN>); chomp(my $h = <STDIN>); exit((crypt($p, $h) eq $h) ? 0 : 1)' \
    2>/dev/null
}

# Salva l'hash sulla QUELO-DATA (tmp + mv). 0 = ok, 1 = fallito (loggato).
quelo_root_pw_save_hash() {
  local hash="$1" file dir tmp errtmp rc out
  file="$(quelo_root_pw_file)"
  dir="${file%/*}"
  out="$(mkdir -p "${dir}" 2>&1)"
  rc=$?
  if (( rc != 0 )); then
    logger -t quelo-root "salvataggio hash: mkdir ${dir} rc=${rc} output=${out%%$'\n'*}"
    return 1
  fi
  tmp="${file}.tmp"
  errtmp="${tmp}.err"
  { printf '%s\n' "${hash}" >"${tmp}"; } 2>"${errtmp}"
  rc=$?
  if (( rc != 0 )); then
    logger -t quelo-root "salvataggio hash: scrittura ${tmp} rc=${rc} output=$(head -1 "${errtmp}" 2>/dev/null)"
    rm -f "${tmp}" "${errtmp}" 2>/dev/null || true
    return 1
  fi
  out="$(mv -f "${tmp}" "${file}" 2>&1)"
  rc=$?
  rm -f "${errtmp}" 2>/dev/null || true
  if (( rc != 0 )); then
    logger -t quelo-root "salvataggio hash: mv ${tmp} -> ${file} rc=${rc} output=${out%%$'\n'*}"
    rm -f "${tmp}" 2>/dev/null || true
    return 1
  fi
  logger -t quelo-root "salvataggio hash: OK su ${file} (bytes=$(wc -c <"${file}" 2>/dev/null || echo '?'))"
  return 0
}

# Cambia la password di root e la persiste. $1 = nuova password (il chiamante
# ha gia' scartato la vuota). Ritorna:
#   0 = cambiata, verificata e salvata
#   1 = chpasswd fallito (non ho cambiato niente)
#   2 = cambiata e verificata ma NON salvata (al riavvio torna la default)
#   3 = verifica fallita: ripristinata la password precedente
#   4 = verifica fallita e ripristino FALLITO (password in stato ignoto)
quelo_root_pw_change() {
  local pw="$1" old h rc out
  old="$(quelo_root_pw_hash_now)"
  logger -t quelo-root "cambio: richiesto (hash precedente presente=$([[ -n "${old}" ]] && echo si || echo no))"
  out="$( { printf 'root:%s\n' "${pw}" | chpasswd; } 2>&1 )"
  rc=$?
  if (( rc != 0 )); then
    logger -t quelo-root "cambio: chpasswd rc=${rc} output=${out%%$'\n'*}"
    return 1
  fi
  h="$(quelo_root_pw_hash_now)"
  logger -t quelo-root "cambio: chpasswd rc=0 (hash nuovo prefixo=${h:0:3} len=${#h})"
  if ! quelo_root_pw_hash_matches "${pw}" "${h}"; then
    logger -t quelo-root "cambio: verifica nuova password FALLITA — ripristino hash precedente"
    if [[ -n "${old}" ]]; then
      out="$(usermod -p "${old}" root 2>&1)"
      rc=$?
      logger -t quelo-root "cambio: ripristino hash precedente usermod rc=${rc}${out:+ output=${out%%$'\n'*}}"
      (( rc == 0 )) && return 3
    else
      logger -t quelo-root "cambio: hash precedente non disponibile, ripristino impossibile"
    fi
    return 4
  fi
  logger -t quelo-root "cambio: verifica nuova password ok"
  if quelo_root_pw_save_hash "${h}"; then
    logger -t quelo-root "cambio: esito COMPLETATO"
    return 0
  fi
  logger -t quelo-root "cambio: esito COMPLETATO con avviso: hash non salvato (al riavvio torna la default)"
  return 2
}

# Ripristina la default "quelo" e toglie il file dalla QUELO-DATA. Ritorna:
#   0 = default attiva e file rimosso (o assente)
#   1 = chpasswd fallito (password attuale invariata)
#   2 = default attiva ma file NON rimosso (al riavvio tornerebbe la vecchia)
quelo_root_pw_reset() {
  local file rc out
  file="$(quelo_root_pw_file)"
  logger -t quelo-root "ripristino default: richiesto"
  out="$( { printf 'root:quelo\n' | chpasswd; } 2>&1 )"
  rc=$?
  if (( rc != 0 )); then
    logger -t quelo-root "ripristino default: chpasswd rc=${rc} output=${out%%$'\n'*}"
    return 1
  fi
  logger -t quelo-root "ripristino default: chpasswd rc=0"
  if [[ -f "${file}" ]]; then
    out="$(rm -f "${file}" 2>&1)"
    rc=$?
    if (( rc != 0 )); then
      logger -t quelo-root "ripristino default: rm ${file} rc=${rc} output=${out%%$'\n'*} — al riavvio tornerebbe la vecchia"
      return 2
    fi
    logger -t quelo-root "ripristino default: file ${file} rimosso"
  else
    logger -t quelo-root "ripristino default: nessun file ${file} da rimuovere"
  fi
  logger -t quelo-root "ripristino default: esito COMPLETATO"
  return 0
}

# Applica l'hash salvato, se presente e valido. Chiamata da quelo-du-mount-data.
# 0 = applicato oppure niente da applicare (resta la default)
# 1 = file presente ma non valido o applicazione fallita (resta la default)
quelo_root_pw_apply_saved() {
  local file h rc out
  file="$(quelo_root_pw_file)"
  if [[ ! -f "${file}" ]]; then
    logger -t quelo-root "applicazione al boot: nessun file ${file} — resta la default"
    return 0
  fi
  h="$(head -1 "${file}" 2>/dev/null | tr -d '[:space:]')"
  logger -t quelo-root "applicazione al boot: file presente prefixo=${h:0:3} len=${#h}"
  if [[ "${h}" != \$* || ${#h} -lt 20 ]]; then
    logger -t quelo-root "applicazione al boot: hash non valido — resta la default"
    return 1
  fi
  out="$(usermod -p "${h}" root 2>&1)"
  rc=$?
  logger -t quelo-root "applicazione al boot: usermod -p rc=${rc}${out:+ output=${out%%$'\n'*}}"
  if (( rc != 0 )); then
    logger -t quelo-root "applicazione al boot: FALLITA — resta la default"
    return 1
  fi
  if [[ "$(quelo_root_pw_hash_now)" == "${h}" ]]; then
    logger -t quelo-root "applicazione al boot: verifica shadow==file ok"
  else
    logger -t quelo-root "applicazione al boot: verifica shadow==file FALLITA"
  fi
  logger -t quelo-root "applicazione al boot: esito: password di root applicata da QUELO-DATA"
  return 0
}

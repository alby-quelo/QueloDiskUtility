#!/bin/bash
# Quelo Disk Utility — email SMTP (msmtp) + report HTML di stato
# Config in chiaro su QUELO-DATA/config/profiles/<nome>/email.conf

# shellcheck disable=SC1091
. /usr/local/lib/quelo-du/quelo-du-data-lib.sh
# shellcheck disable=SC1091
. /usr/local/lib/quelo-du/quelo-config-profile-lib.sh

QUELO_EMAIL_MSMTPRC="/etc/msmtprc"
QUELO_EMAIL_DEFAULT_FROM="root@quelodiskutility.org"
QUELO_EMAIL_DEFAULT_PORT="587"

quelo_email_conf_path() {
  local name="${1:-}"
  [[ -n "${name}" ]] || name="$(quelo_profile_session_get)"
  [[ -n "${name}" ]] || return 1
  quelo_profile_email_path "${name}"
}

# Carica variabili QUELO_EMAIL_* dallo store (vuote se assenti).
# Arg opzionale: nome profilo (default = sessione).
quelo_email_load() {
  QUELO_EMAIL_HOST=""
  QUELO_EMAIL_PORT="${QUELO_EMAIL_DEFAULT_PORT}"
  QUELO_EMAIL_USER=""
  QUELO_EMAIL_PASS=""
  QUELO_EMAIL_AUTH="on"
  QUELO_EMAIL_USE_PASS="1"
  QUELO_EMAIL_FROM="${QUELO_EMAIL_DEFAULT_FROM}"
  # on = verifica cert; off = accetta comunque (tls_certcheck off)
  QUELO_EMAIL_TLS_CERTCHECK="on"
  # Password e righe ssh root@ dentro la mail di stato: di norma no. Una mail
  # con dentro delle credenziali ha la forma di un messaggio di phishing, e
  # chi filtra la posta la tratta come tale.
  QUELO_EMAIL_SSH_CREDS="0"
  QUELO_EMAIL_PROFILE=""
  local path line key val name="${1:-}"
  [[ -n "${name}" ]] || name="$(quelo_profile_session_get)"
  QUELO_EMAIL_PROFILE="${name}"
  path="$(quelo_email_conf_path "${name}" 2>/dev/null)" || return 1
  [[ -f "${path}" ]] || return 1
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    case "${key}" in
      SMTP_HOST) QUELO_EMAIL_HOST="${val}" ;;
      SMTP_PORT) QUELO_EMAIL_PORT="${val}" ;;
      SMTP_USER) QUELO_EMAIL_USER="${val}" ;;
      SMTP_PASS) QUELO_EMAIL_PASS="${val}" ;;
      SMTP_AUTH) QUELO_EMAIL_AUTH="${val}" ;;
      SMTP_USE_PASSWORD) QUELO_EMAIL_USE_PASS="${val}" ;;
      SMTP_FROM) QUELO_EMAIL_FROM="${val}" ;;
      SMTP_TLS_CERTCHECK) QUELO_EMAIL_TLS_CERTCHECK="${val}" ;;
      SMTP_SSH_CREDS) QUELO_EMAIL_SSH_CREDS="${val}" ;;
    esac
  done <"${path}"
  [[ -n "${QUELO_EMAIL_PORT}" ]] || QUELO_EMAIL_PORT="${QUELO_EMAIL_DEFAULT_PORT}"
  [[ -n "${QUELO_EMAIL_FROM}" ]] || QUELO_EMAIL_FROM="${QUELO_EMAIL_DEFAULT_FROM}"
  [[ -n "${QUELO_EMAIL_AUTH}" ]] || QUELO_EMAIL_AUTH="on"
  [[ -n "${QUELO_EMAIL_USE_PASS}" ]] || QUELO_EMAIL_USE_PASS="1"
  [[ -n "${QUELO_EMAIL_TLS_CERTCHECK}" ]] || QUELO_EMAIL_TLS_CERTCHECK="on"
  [[ "${QUELO_EMAIL_SSH_CREDS}" == "1" ]] || QUELO_EMAIL_SSH_CREDS="0"
  return 0
}

quelo_email_is_configured() {
  quelo_email_load "${1:-}" || return 1
  [[ -n "${QUELO_EMAIL_HOST}" ]] || return 1
  [[ -n "${QUELO_EMAIL_FROM}" ]] || return 1
  if [[ "${QUELO_EMAIL_USE_PASS}" == "1" && "${QUELO_EMAIL_AUTH}" != "off" ]]; then
    [[ -n "${QUELO_EMAIL_USER}" ]] || return 1
    [[ -n "${QUELO_EMAIL_PASS}" ]] || return 1
  fi
  return 0
}

# Stato compatto per pagina RETE (4 righe sotto --- EMAIL ---).
# Righe di stato EMAIL per la pagina RETE e MAIL (prefissi +/- per i colori).
# Testi dal catalogo (T_MAIL_*), valori dinamici con segnaposto e quelo_fmt.
# Fallback italiano se una chiave manca: mai un errore a video.
quelo_email_status_lines_rete() {
  local path pname saved
  pname="$(quelo_profile_session_get)"
  if [[ -z "${pname}" ]]; then
    # Nessun profilo attivo: se ce ne sono di SALVATI la riga lo dice, cosi'
    # l'utente sa che deve solo caricarne uno; altrimenti l'email non e'
    # configurata. Il mount della QUELO-DATA non e' piu' un messaggio a se'
    # serve solo a leggere i profili, e il suo esito
    # negativo va nel log UNA volta per sessione (niente spam a ogni ridisegno).
    saved="$(quelo_profile_list 2>/dev/null | head -1 || true)"
    if [[ -n "${saved}" ]]; then
      echo "!${T_MAIL_ST_NOPROF:-Stato Email: nessun profilo attivo}"
    else
      echo "!${T_MAIL_ST_NO:-Stato Email: NON CONFIGURATA}"
      if [[ ! -e /run/quelo-du/email-nodata-logged ]] \
        && ! quelo_ensure_data_mounted 2>/dev/null; then
        logger -t quelo-email "stato email: QUELO-DATA non montata" 2>/dev/null || true
        mkdir -p /run/quelo-du 2>/dev/null || true
        { : >/run/quelo-du/email-nodata-logged; } 2>/dev/null || true
      fi
    fi
    echo "${T_MAIL_SERVER_NA:-server: —}"
    echo "${T_MAIL_USER_NA:-username: —}"
    echo "${T_MAIL_FROM_NA:-mittente: —}"
    return 0
  fi
  path="$(quelo_email_conf_path "${pname}")" || true
  if [[ ! -f "${path}" ]] || ! quelo_email_load "${pname}"; then
    echo "!${T_MAIL_ST_NO:-Stato Email: NON CONFIGURATA}"
    echo "${T_MAIL_SERVER_NA:-server: —}"
    echo "${T_MAIL_USER_NA:-username: —}"
    echo "${T_MAIL_FROM_NA:-mittente: —}"
    return 0
  fi
  if quelo_email_is_configured "${pname}"; then
    echo "+${T_MAIL_ST_OK:-Stato Email: CONFIGURATA}"
  else
    echo "!${T_MAIL_ST_PART:-Stato Email: INCOMPLETA}"
  fi
  echo "$(quelo_fmt "${T_MAIL_SERVER:-server: @HOST@:@PORT@}" \
    "HOST=${QUELO_EMAIL_HOST:-—}" "PORT=${QUELO_EMAIL_PORT:-—}")"
  echo "$(quelo_fmt "${T_MAIL_USER:-username: @USER@}" "USER=${QUELO_EMAIL_USER:-—}")"
  echo "$(quelo_fmt "${T_MAIL_FROM:-mittente: @FROM@}" "FROM=${QUELO_EMAIL_FROM:-—}")"
}

# Stato leggibile per la TUI (una riga per elemento; + ok / ! allarme).
quelo_email_status_lines() {
  local path pass_disp auth_disp tls_disp cert_disp pname
  if ! quelo_ensure_data_mounted 2>/dev/null; then
    echo "!QUELO-DATA non montata — impossibile leggere/salvare config/"
    echo "!Configura EMAIL dopo aver creato/montato l'area dati."
    return 0
  fi
  pname="$(quelo_profile_session_get)"
  if [[ -z "${pname}" ]]; then
    echo "!Stato EMAIL: nessun profilo attivo in questa sessione"
    echo "Usa CONFIGURA EMAIL oppure CARICA CONFIGURAZIONI SALVATE."
    return 0
  fi
  echo "Profilo attivo: ${pname}"
  path="$(quelo_email_conf_path "${pname}")" || true
  if [[ ! -f "${path}" ]] || ! quelo_email_load "${pname}"; then
    echo "!Stato EMAIL: NON CONFIGURATA in questo profilo"
    echo "File: config/profiles/${pname}/email.conf"
    return 0
  fi
  if quelo_email_is_configured "${pname}"; then
    echo "+Stato EMAIL: CONFIGURATA (in chiaro su config/profiles/)"
  else
    echo "!Stato EMAIL: INCOMPLETA"
  fi
  echo "Server: ${QUELO_EMAIL_HOST:-—}:${QUELO_EMAIL_PORT:-—}"
  echo "Username: ${QUELO_EMAIL_USER:-—}"
  if [[ "${QUELO_EMAIL_USE_PASS}" == "1" ]]; then
    if [[ -n "${QUELO_EMAIL_PASS}" ]]; then
      pass_disp="impostata (${#QUELO_EMAIL_PASS} caratteri)"
    else
      pass_disp="mancante"
    fi
  else
    pass_disp="non usata"
  fi
  echo "Password: ${pass_disp}"
  case "${QUELO_EMAIL_AUTH}" in
    on) auth_disp="automatico" ;;
    off) auth_disp="nessuno" ;;
    *) auth_disp="${QUELO_EMAIL_AUTH}" ;;
  esac
  echo "Auth: ${auth_disp}"
  if [[ "${QUELO_EMAIL_PORT}" == "465" ]]; then
    tls_disp="SMTPS (TLS implicito)"
  else
    tls_disp="STARTTLS"
  fi
  echo "TLS: ${tls_disp} (da porta)"
  if [[ "${QUELO_EMAIL_TLS_CERTCHECK}" == "off" ]]; then
    cert_disp="accetta comunque (tls_certcheck off)"
  else
    cert_disp="verifica certificato (tls_certcheck on)"
  fi
  echo "Certificato: ${cert_disp}"
  echo "Mittente: ${QUELO_EMAIL_FROM:-—}"
}

# Args: host port user pass auth use_pass from tls_certcheck profile_name [ssh_creds]
quelo_email_save() {
  local host="$1" port="$2" user="$3" pass="$4" auth="$5" use_pass="$6" from="$7" tls_certcheck="${8:-on}" profile="$9"
  local ssh_creds="${10:-0}"
  local path tmp
  [[ "${ssh_creds}" == "1" ]] || ssh_creds="0"
  [[ -n "${profile}" ]] || return 1
  quelo_profile_session_set "${profile}" || return 1
  path="$(quelo_profile_email_path "${profile}")" || return 1
  tmp="${path}.tmp.$$"
  cat >"${tmp}" <<EOF
# Quelo Disk Utility email.conf — IN CHIARO (protezione futura)
# Profilo: ${profile}
SMTP_HOST=${host}
SMTP_PORT=${port}
SMTP_USER=${user}
SMTP_PASS=${pass}
SMTP_AUTH=${auth}
SMTP_USE_PASSWORD=${use_pass}
SMTP_FROM=${from}
SMTP_TLS_CERTCHECK=${tls_certcheck}
SMTP_SSH_CREDS=${ssh_creds}
EOF
  mv -f "${tmp}" "${path}" || return 1
  quelo_email_write_msmtprc "${profile}" || return 1
  return 0
}

quelo_email_write_msmtprc_globals() {
  local out="${1:-${QUELO_EMAIL_MSMTPRC}}"
  local tls_starttls="on" auth_line user_line pass_line certcheck_line
  [[ -n "${QUELO_EMAIL_HOST}" ]] || return 1
  if [[ "${QUELO_EMAIL_PORT}" == "465" ]]; then
    tls_starttls="off"
  fi
  auth_line="${QUELO_EMAIL_AUTH}"
  if [[ "${QUELO_EMAIL_USE_PASS}" != "1" ]]; then
    auth_line="off"
  fi
  user_line=""
  pass_line=""
  if [[ "${auth_line}" != "off" ]]; then
    user_line="user ${QUELO_EMAIL_USER}"
    pass_line="password ${QUELO_EMAIL_PASS}"
  fi
  if [[ "${QUELO_EMAIL_TLS_CERTCHECK}" == "off" ]]; then
    certcheck_line="off"
  else
    certcheck_line="on"
  fi
  umask 077
  # Senza questa, msmtp saluta il server con "EHLO localhost" e nella catena
  # dei Received resta scritto "from localhost (unknown)". Il manuale dice di
  # metterci il dominio del proprio indirizzo.
  cat >"${out}" <<EOF
# Generato da Quelo Disk Utility — profilo ${QUELO_EMAIL_PROFILE:-?}
defaults
domain $(quelo_email_addr_domain)
tls on
tls_starttls ${tls_starttls}
tls_certcheck ${certcheck_line}
tls_trust_file /etc/ssl/certs/ca-certificates.crt
logfile /tmp/msmtp-quelo.log

account quelo
host ${QUELO_EMAIL_HOST}
port ${QUELO_EMAIL_PORT}
from ${QUELO_EMAIL_FROM}
auth ${auth_line}
${user_line}
${pass_line}

account default : quelo
EOF
  chmod 600 "${out}" 2>/dev/null || true
  return 0
}

quelo_email_write_msmtprc() {
  local name="${1:-}"
  quelo_email_load "${name}" || return 1
  [[ -n "${QUELO_EMAIL_HOST}" ]] || return 1
  quelo_email_write_msmtprc_globals
}

# Valida bozza per mail prova (profilo non richiesto — serve solo al SALVA).
quelo_email_draft_ok_for_test() {
  [[ -n "${QUELO_EMAIL_HOST}" ]] || return 1
  [[ -n "${QUELO_EMAIL_FROM}" ]] || return 1
  if [[ "${QUELO_EMAIL_USE_PASS}" == "1" && "${QUELO_EMAIL_AUTH}" != "off" ]]; then
    [[ -n "${QUELO_EMAIL_USER}" ]] || return 1
    [[ -n "${QUELO_EMAIL_PASS}" ]] || return 1
  fi
  return 0
}

# Valida bozza in QUELO_EMAIL_* (form TUI senza salvataggio su disco).
quelo_email_draft_ok() {
  [[ -n "${QUELO_EMAIL_HOST}" ]] || return 1
  [[ -n "${QUELO_EMAIL_FROM}" ]] || return 1
  [[ -n "${QUELO_EMAIL_PROFILE}" ]] || return 1
  if [[ "${QUELO_EMAIL_USE_PASS}" == "1" && "${QUELO_EMAIL_AUTH}" != "off" ]]; then
    [[ -n "${QUELO_EMAIL_USER}" ]] || return 1
    [[ -n "${QUELO_EMAIL_PASS}" ]] || return 1
  fi
  return 0
}

# --- compositore unico ------------------------------------------------------
# Prima ogni punto di invio si costruiva la sua mail a mano: quattro copie di
# MIME in quattro file, e l'oggetto con il puntino UTF-8 crudo dentro
# l'intestazione stava in due di quelle. Da qui in avanti si passa di qui.

# fastfetch chiude sempre con i quadratini della tavolozza, cioe' ESC[40m e
# compagnia, e li stampa anche con --pipe: sono caratteri di controllo dentro
# il corpo del messaggio. Nessun programma di posta ne produce, e per un filtro
# sono testo offuscato. Si puliscono qui, che e' l'unica strada per la posta,
# cosi' nessun raccoglitore futuro puo' rimetterceli dentro.
quelo_email_sanitize_text() {
  LC_ALL=C sed -e 's/\x1b\[[0-9;?]*[a-zA-Z]//g' \
    -e 's/\x1b\][^\x07]*\x07//g' \
    -e 's/\x1b[()][A-Za-z0-9]//g' \
    -e 's/\x1b[=>]//g' \
    -e 's/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]//g'
}

# Le intestazioni devono essere ASCII (RFC 5322). Un nome di cartella con
# l'accento finisce nell'oggetto, quindi non basta togliere il puntino:
# quello che non e' ASCII si codifica (RFC 2047).
quelo_email_header_encode() {
  local s="$1"
  printf '%s' "${s}" | LC_ALL=C grep -q '[^ -~]' || { printf '%s' "${s}"; return 0; }
  python3 -c 'import sys
from email.header import Header
sys.stdout.write(Header(sys.argv[1], "utf-8").encode())
' "${s}" 2>/dev/null && return 0
  # Senza python3: meglio un oggetto sbiadito che un byte illegale.
  printf '%s' "${s}" | LC_ALL=C tr -c ' -~' '?'
}

# "Quelo Disk Utility <indirizzo>", ma se il mittente ha gia' un nome suo
# non glielo tocco.
quelo_email_from_header() {
  local from="${QUELO_EMAIL_FROM:-${QUELO_EMAIL_DEFAULT_FROM}}"
  if [[ "${from}" == *"<"*">"* ]]; then
    printf '%s' "${from}"
    return 0
  fi
  printf 'Quelo Disk Utility <%s>' "${from}"
}

quelo_email_addr_domain() {
  local from="${QUELO_EMAIL_FROM:-${QUELO_EMAIL_DEFAULT_FROM}}"
  from="${from##*<}"
  from="${from%%>*}"
  if [[ "${from}" == *@* ]]; then
    printf '%s' "${from##*@}"
  else
    printf 'quelodiskutility.org'
  fi
}

quelo_email_att_ctype() {
  case "${1,,}" in
    *.gz | *.tgz) printf 'application/gzip' ;;
    *.txt | *.log | *.conf) printf 'text/plain; charset=UTF-8' ;;
    *.html | *.htm) printf 'text/html; charset=UTF-8' ;;
    *) printf 'application/octet-stream' ;;
  esac
}

# Corpo HTML di un report di job: le stesse cose del testo, impaginate. Gli
# stili stanno in linea e non in un blocco <style>, che diversi programmi di
# posta buttano via lasciando la pagina nuda.
# $1=titolo (RESTORE|BACKUP)  $2=sottotitolo  $3=esito  $4=testo del report
quelo_email_report_html() {
  local title="$1" sub="$2" esito="$3" text="$4"
  local col bg ver box pre lang esito_lbl
  # Il colore segue l'esito: si accettano SIA i token grezzi (OK / ERRORE /
  # AVVISI / ANNULLATO / SOCCORSO, usati da BACKUP, RESTORE, CLONE e soccorso)
  # SIA le parole a dizionario (RIUSCITO / DONE / CANCELLED / REFUSED / ...),
  # che sono quelle passate da PARTIZIONA (T_PT_ES_*). Senza le seconde il
  # badge di APPLICA cadeva sul grigio neutro, sempre in inglese e in parte in
  # italiano. Stessi colori della TUI: verde = riuscito, rosso = errore,
  # giallo = avvisi / annullato / rifiutato.
  case "${esito}" in
    OK|RIUSCITO|DONE) col="#116329" ; bg="#dafbe1" ;;
    ERRORE|ERROR) col="#a40e26" ; bg="#ffebe9" ;;
    AVVISI|ANNULLATO|SOCCORSO|"RIUSCITO CON ATTENZIONI"|"DONE WITH WARNINGS"|CANCELLED|RIFIUTATO|REFUSED) col="#7d4e00" ; bg="#fff8c5" ;;
    *) col="#57606a" ; bg="#f6f8fa" ;;
  esac
  ver="$(quelo_email_version)"
  # Lingua e etichetta dell'esito (badge e <title>): se il traduttore della CLONA
  # e' caricato si usa la voce della lingua attiva, altrimenti resta il valore
  # grezzo (OK / AVVISI / ERRORE / ANNULLATO / SOCCORSO). Il colore invece e'
  # gia' stato deciso sopra, accettando sia i token grezzi sia le parole a
  # dizionario: cosi' in IT e in EN il badge ha sempre lo stesso colore.
  lang="${QUELO_LANG:-it}"
  esito_lbl="${esito}"
  if declare -F quelo_cl_tr >/dev/null 2>&1; then
    esito_lbl="$(quelo_cl_tr "${esito}")"
  fi
  box="background:#fff;border:1px solid #d0d7de;border-radius:8px"
  box="${box};padding:16px 20px;margin-bottom:16px"
  # Senza un limite di larghezza il report si spalma su tutto lo schermo del
  # computer; sul telefono la colonna resta piena lo stesso.
  local wrap="max-width:720px;margin:0 auto"
  pre="background:#0d1117;color:#e6edf3;padding:14px 16px;border-radius:6px"
  pre="${pre};overflow:auto;font-size:12px;line-height:1.45;margin:0"
  pre="${pre};white-space:pre-wrap;font-family:Consolas,Menlo,monospace"
  printf '%s' "<!DOCTYPE html>
<html lang=\"${lang}\"><head><meta charset=\"UTF-8\">
<title>Quelo ${title} $(printf '%s' "${esito_lbl}" | quelo_email_html_escape)</title></head>
<body style=\"font-family:Segoe UI,Helvetica,Arial,sans-serif;background:#f6f8fa;color:#1a1a1a;margin:0;padding:24px\">
<div style=\"${wrap}\">
<div style=\"${box}\">
<h1 style=\"font-size:1.35rem;margin:0 0 10px\">Quelo Disk Utility — ${title}</h1>
<p style=\"margin:0 0 12px;color:#57606a\">$(printf '%s' "${sub}" | quelo_email_html_escape)</p>
<span style=\"display:inline-block;background:${bg};color:${col};border:1px solid ${col};border-radius:999px;padding:4px 14px;font-weight:bold;font-size:0.95rem\">$(printf '%s' "${esito_lbl}" | quelo_email_html_escape)</span>
</div>
<div style=\"${box}\">
<pre style=\"${pre}\">$(printf '%s' "${text}" | quelo_email_html_escape)</pre>
</div>
<p style=\"color:#57606a;font-size:12px;margin:0\">$(quelo_fmt "${T_MAIL_HTML_FOOT:-Report automatico di Quelo Disk Utility @VER@ — @DATE@}" "VER=${ver}" "DATE=$(date '+%d/%m/%Y %H:%M')")</p>
</div>
</body></html>"
}

# quelo_email_compose <out> <to> <oggetto> <testo> <html|""> [allegati...]
# Struttura: solo testo, oppure alternative (testo+html), oppure mixed se ci
# sono allegati. Le intestazioni si scrivono qui e solo qui.
quelo_email_compose() {
  local out="$1" to="$2" subject="$3" plain="$4" html="${5:-}"
  shift 5 2>/dev/null || shift $#
  local -a att=()
  local f b_mix b_alt stamp
  for f in "$@"; do
    [[ -n "${f}" && -f "${f}" ]] && att+=("${f}")
  done
  [[ -n "${out}" && -n "${to}" ]] || return 1
  subject="$(printf '%s' "${subject}" | quelo_email_sanitize_text | tr '\n' ' ')"
  plain="$(printf '%s' "${plain}" | quelo_email_sanitize_text)"
  [[ -n "${html}" ]] && html="$(printf '%s' "${html}" | quelo_email_sanitize_text)"
  stamp="$(date +%Y%m%d%H%M%S)"
  b_mix="=_quelo_mix_${stamp}_$$"
  b_alt="=_quelo_alt_${stamp}_$$"
  to="$(printf '%s' "${to}" | tr -s '[:space:]' ' ')"
  to="${to# }"
  to="${to% }"
  {
    printf 'From: %s\n' "$(quelo_email_from_header)"
    printf 'To: %s\n' "${to}"
    printf 'Subject: %s\n' "$(quelo_email_header_encode "${subject}")"
    printf 'Date: %s\n' "$(date -R)"
    printf 'Message-ID: <quelo-%s-%s-%s@%s>\n' \
      "${stamp}" "$$" "${RANDOM}" "$(quelo_email_addr_domain)"
    printf 'MIME-Version: 1.0\n'
    printf 'Auto-Submitted: auto-generated\n'
    printf 'X-Mailer: Quelo Disk Utility %s\n' "$(quelo_email_version)"
    if ((${#att[@]} > 0)); then
      printf 'Content-Type: multipart/mixed; boundary="%s"\n\n' "${b_mix}"
      printf -- '--%s\n' "${b_mix}"
    fi
    if [[ -n "${html}" ]]; then
      printf 'Content-Type: multipart/alternative; boundary="%s"\n\n' "${b_alt}"
      printf -- '--%s\n' "${b_alt}"
      printf 'Content-Type: text/plain; charset=UTF-8\n'
      printf 'Content-Transfer-Encoding: 8bit\n\n'
      printf '%s\n\n' "${plain}"
      printf -- '--%s\n' "${b_alt}"
      printf 'Content-Type: text/html; charset=UTF-8\n'
      printf 'Content-Transfer-Encoding: 8bit\n\n'
      printf '%s\n\n' "${html}"
      printf -- '--%s--\n' "${b_alt}"
    else
      printf 'Content-Type: text/plain; charset=UTF-8\n'
      printf 'Content-Transfer-Encoding: 8bit\n\n'
      printf '%s\n' "${plain}"
    fi
    for f in "${att[@]}"; do
      printf -- '\n--%s\n' "${b_mix}"
      printf 'Content-Type: %s; name="%s"\n' \
        "$(quelo_email_att_ctype "${f}")" "${f##*/}"
      printf 'Content-Transfer-Encoding: base64\n'
      printf 'Content-Disposition: attachment; filename="%s"\n\n' "${f##*/}"
      base64 "${f}" 2>/dev/null || true
    done
    ((${#att[@]} > 0)) && printf -- '\n--%s--\n' "${b_mix}"
  } >"${out}"
  return 0
}

quelo_email_send_mime_to() {
  local to="$1"
  local cfg="${2:-}"
  local msgfile rc
  [[ -n "${to}" ]] || return 1
  command -v msmtp >/dev/null 2>&1 || return 2
  quelo_email_build_bodies
  msgfile="$(mktemp /tmp/quelo-mail.XXXXXX)" || return 5
  quelo_email_compose "${msgfile}" "${to}" "${QUELO_EMAIL_SUBJECT}" \
    "${QUELO_EMAIL_BODY_PLAIN}" "${QUELO_EMAIL_BODY_HTML}" || {
    rm -f "${msgfile}"
    return 5
  }
  if [[ -n "${cfg}" ]]; then
    msmtp -C "${cfg}" --read-envelope-from -t <"${msgfile}"
  else
    msmtp --read-envelope-from -t <"${msgfile}"
  fi
  rc=$?
  rm -f "${msgfile}"
  return "${rc}"
}

# Mail prova da bozza form: NON salva email.conf né /etc/msmtprc (solo temp).
quelo_email_send_test_draft() {
  local to="$1" cfg rc
  quelo_email_draft_ok_for_test || return 3
  cfg="$(mktemp /tmp/quelo-msmtprc.XXXXXX)" || return 4
  chmod 600 "${cfg}" 2>/dev/null || true
  if ! quelo_email_write_msmtprc_globals "${cfg}"; then
    rm -f "${cfg}"
    return 4
  fi
  quelo_email_send_mime_to "${to}" "${cfg}"
  rc=$?
  rm -f "${cfg}"
  return "${rc}"
}

quelo_email_version() {
  tr -d '\n\r' </etc/quelo-du/version 2>/dev/null || echo "n/d"
}

# Oggetto della mail di stato: stessa formula usata dalla pagina report.
quelo_email_report_subject() {
  local ver s
  ver="$(quelo_email_version)"
  s="${T_REPORT_SUBJECT:-Status Quelo Disk Utility [@V@]}"
  printf '%s\n' "${s//@V@/${ver}}"
}

quelo_email_html_escape() {
  python3 -c 'import sys,html; sys.stdout.write(html.escape(sys.stdin.read()))' 2>/dev/null \
    || sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

quelo_email_collect_fastfetch() {
  local out
  if ! command -v fastfetch >/dev/null 2>&1; then
    echo "${T_REPORT_FF_MISSING:-(fastfetch non installato)}"
    return 0
  fi
  out="$(fastfetch --pipe --logo none 2>/dev/null \
    || fastfetch -l none 2>/dev/null \
    || fastfetch 2>/dev/null)"
  # La tavolozza dei colori lascia righe di soli spazi una volta tolti gli
  # escape: in una mail non ci fanno niente.
  out="$(printf '%s\n' "${out}" | quelo_email_sanitize_text \
    | sed -e 's/[[:space:]]*$//' -e '/^$/d')"
  if [[ -z "${out}" ]]; then
    echo "${T_REPORT_FF_EMPTY:-(fastfetch: nessun output)}"
    return 0
  fi
  printf '%s\n' "${out}"
}

# Elenco IPv4 non-loopback: iproute2 → hostname -I → nmcli.
quelo_email_collect_ipv4_list() {
  local -a ips=()
  local ip line
  if command -v ip >/dev/null 2>&1; then
    while IFS= read -r ip; do
      [[ -n "${ip}" ]] || continue
      ips+=("${ip}")
    done < <(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
  fi
  if ((${#ips[@]} == 0)) && command -v hostname >/dev/null 2>&1; then
    for ip in $(hostname -I 2>/dev/null); do
      [[ "${ip}" == *:* ]] && continue
      [[ "${ip}" == 127.* ]] && continue
      ips+=("${ip}")
    done
  fi
  if ((${#ips[@]} == 0)) && command -v nmcli >/dev/null 2>&1; then
    while IFS= read -r line; do
      ip="${line#*:}"
      ip="${ip%%/*}"
      [[ -n "${ip}" ]] || continue
      [[ "${ip}" == 127.* ]] && continue
      [[ "${ip}" == *:* ]] && continue
      ips+=("${ip}")
    done < <(nmcli -t -f IP4.ADDRESS device show 2>/dev/null | grep '^IP4.ADDRESS')
  fi
  if ((${#ips[@]} == 0)); then
    return 1
  fi
  printf '%s\n' "${ips[@]}" | awk 'NF && !seen[$0]++'
}

# Con l'interruttore spento restano gli indirizzi, che servono a sapere dove
# sta la macchina, e sparisce tutto cio' che ha la forma di una credenziale.
quelo_email_collect_ssh() {
  local ips port user ip creds="${QUELO_EMAIL_SSH_CREDS:-0}"
  port=22
  user=root
  echo "${T_REPORT_SSH_USER:-Utente:} ${user}"
  if [[ "${creds}" == "1" ]]; then
    echo "${T_REPORT_SSH_PASS:-Password lab:} quelo"
  fi
  echo "${T_REPORT_SSH_PORT:-Porta SSH/SFTP:} ${port}"
  echo "${T_REPORT_SSH_IPS:-Indirizzi IPv4:}"
  ips="$(quelo_email_collect_ipv4_list 2>/dev/null || true)"
  if [[ -z "${ips}" ]]; then
    echo "  ${T_REPORT_SSH_NOIP:-(nessun IPv4 trovato: ip/hostname/nmcli)}"
  else
    while IFS= read -r ip; do
      [[ -n "${ip}" ]] || continue
      echo "  ${ip}"
      if [[ "${creds}" == "1" ]]; then
        echo "  ssh ${user}@${ip} -p ${port}"
        echo "  sftp -P ${port} ${user}@${ip}"
      fi
    done <<<"${ips}"
  fi
  if [[ "${creds}" == "1" ]]; then
    if [[ -f /etc/ssh/sshd_config.d/00-quelo-lab.conf ]]; then
      echo "sshd: PermitRootLogin yes, PasswordAuthentication yes (lab)"
    fi
  else
    echo "${T_REPORT_SSH_NOPASS1:-(password e comandi di accesso non inclusi nella mail:}"
    echo "${T_REPORT_SSH_NOPASS2:- si leggono a video sulla macchina, in RETE)}"
  fi
}

quelo_email_collect_exfat_tree() {
  local mnt="${QUELO_DU_DATA_MNT}"
  if ! mountpoint -q "${mnt}" 2>/dev/null; then
    quelo_ensure_data_mounted 2>/dev/null || true
  fi
  if ! mountpoint -q "${mnt}" 2>/dev/null; then
    echo "${T_REPORT_DATA_NOMOUNT:-(QUELO-DATA non montata)}"
    return 0
  fi
  echo "Mount: ${mnt}"
  echo "Label: ${QUELO_DU_DATA_LABEL}"
  # Albero leggero senza pacchetto tree (max ~400 righe).
  find "${mnt}" \( -path "${mnt}/logs/*/*" -prune \) -o -print 2>/dev/null \
    | head -n 400 \
    | sed "s|^${mnt}|QUELO-DATA|" \
    | awk -F/ '{
        depth=NF-1
        if (depth<0) depth=0
        name=$NF
        if (name=="") next
        indent=""
        for (i=1;i<depth;i++) indent=indent "  "
        if (depth==0) print name
        else print indent "|-- " name
      }'
  local n
  n=$(find "${mnt}" 2>/dev/null | wc -l)
  if [[ "${n}" -gt 400 ]]; then
    local trunc
    trunc="${T_REPORT_DATA_TRUNC:-... (troncato: @N@ voci totali, mostrate 400)}"
    echo "${trunc//@N@/${n}}"
  fi
}

# SMART solo dischi interni (nvme/sata). USB/UAS: ATA pass-through resetta il ponte.
quelo_email_disk_do_smart() {
  local disk="$1" name tran sys
  name="$(basename "${disk}")"
  case "${name}" in
    zram*|ram*|loop*) return 1 ;;
  esac
  tran="$(lsblk -ndno TRAN "${disk}" 2>/dev/null | tr -d '[:space:]')"
  [[ "${tran}" == "usb" ]] && return 1
  sys="$(readlink -f "/sys/block/${name}" 2>/dev/null || true)"
  [[ "${sys}" == *"/usb"* ]] && return 1
  return 0
}

quelo_email_collect_disks() {
  echo "=== lsblk ==="
  lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,TRAN,MODEL,STATE,MOUNTPOINTS 2>/dev/null \
    || lsblk 2>/dev/null \
    || echo "${T_REPORT_LSBLK_NA:-(lsblk non disponibile)}"
  echo
  echo "${T_REPORT_SMART_HEAD:-=== SMART (solo dischi interni) ===}"
  local disk typ out name
  while read -r disk typ; do
    [[ "${typ}" == "disk" ]] || continue
    [[ -b "${disk}" ]] || continue
    name="$(basename "${disk}")"
    case "${name}" in
      zram*|ram*|loop*) continue ;;
    esac
    echo "--- ${disk} ---"
    if ! quelo_email_disk_do_smart "${disk}"; then
      echo "${T_REPORT_SMART_SKIP:-SMART: saltato (USB/esterno)}"
      echo
      continue
    fi
    if command -v smartctl >/dev/null 2>&1; then
      out=$(timeout 8 smartctl -H "${disk}" 2>&1) || true
      if [[ -z "${out}" ]]; then
        echo "${T_REPORT_SMART_TO:-SMART: nessuna risposta (timeout)}"
        lsblk -ndo NAME,SIZE,TYPE,TRAN,MODEL,STATE "${disk}" 2>/dev/null || true
      elif echo "${out}" | grep -qiE 'SMART support is: Unavailable|Permission denied|Unable to detect|No such device|Unknown USB|failed to read'; then
        echo "${T_REPORT_SMART_UNSUP:-SMART: non supportato / non leggibile → fallback lsblk}"
        lsblk -ndo NAME,SIZE,TYPE,TRAN,MODEL,STATE "${disk}" 2>/dev/null || true
      else
        echo "${out}" | grep -E 'SMART|Health|result|PASSED|FAILED|Model|Serial|Device' \
          || echo "${out}" | head -n 20
      fi
    else
      echo "${T_REPORT_SMART_NOBIN:-smartctl assente → fallback lsblk}"
      lsblk -ndo NAME,SIZE,TYPE,TRAN,MODEL,STATE "${disk}" 2>/dev/null || true
    fi
    echo
  done < <(lsblk -pn -o NAME,TYPE 2>/dev/null)
}

quelo_email_build_bodies() {
  local ver ff ssh tree disks plain html subj hsys hdisk h1t meta ht1 ht2 ht3 ht4
  ver="$(quelo_email_version)"
  ff="$(quelo_email_collect_fastfetch)"
  ssh="$(quelo_email_collect_ssh)"
  tree="$(quelo_email_collect_exfat_tree)"
  disks="$(quelo_email_collect_disks)"
  # Testi della mail: seguono la lingua della TUI (fallback italiano).
  subj="$(quelo_email_report_subject)"
  hsys="${T_REPORT_H_SYSTEM:-=== Sistema (fastfetch) ===}"
  hdisk="${T_REPORT_H_DISKS:-=== Dischi ===}"
  h1t="${T_REPORT_H1:-Status Quelo Disk Utility}"
  meta="${T_REPORT_META:-Versione <strong>@V@</strong> — report automatico}"
  meta="${meta//@V@/${ver}}"
  ht1="${T_REPORT_HT1:-1. Sistema (fastfetch)}"
  ht2="${T_REPORT_HT2:-2. Parametri SSH / SFTP}"
  ht3="${T_REPORT_HT3:-3. Contenuto QUELO-DATA (exFAT)}"
  ht4="${T_REPORT_HT4:-4. Dischi (lsblk + SMART)}"

  plain="${subj}

${hsys}
${ff}

=== SSH / SFTP ===
${ssh}

=== QUELO-DATA (exFAT) ===
${tree}

${hdisk}
${disks}
"

  html="<!DOCTYPE html>
<html lang=\"${QUELO_LANG:-it}\"><head><meta charset=\"UTF-8\">
<title>${subj}</title>
<style>
body{font-family:Segoe UI,Helvetica,Arial,sans-serif;background:#f6f8fa;color:#1a1a1a;margin:0;padding:24px}
h1{font-size:1.35rem;margin:0 0 8px}
h2{font-size:1.05rem;margin:28px 0 8px;border-bottom:1px solid #d0d7de;padding-bottom:4px}
.meta{color:#57606a;margin-bottom:20px}
pre{background:#0d1117;color:#e6edf3;padding:14px 16px;border-radius:6px;overflow:auto;font-size:12px;line-height:1.45}
.box{background:#fff;border:1px solid #d0d7de;border-radius:8px;padding:16px 20px;margin-bottom:16px}
</style></head><body>
<div class=\"box\">
<h1>${h1t}</h1>
<p class=\"meta\">${meta}</p>
</div>
<div class=\"box\"><h2>${ht1}</h2><pre>$(printf '%s' "${ff}" | quelo_email_html_escape)</pre></div>
<div class=\"box\"><h2>${ht2}</h2><pre>$(printf '%s' "${ssh}" | quelo_email_html_escape)</pre></div>
<div class=\"box\"><h2>${ht3}</h2><pre>$(printf '%s' "${tree}" | quelo_email_html_escape)</pre></div>
<div class=\"box\"><h2>${ht4}</h2><pre>$(printf '%s' "${disks}" | quelo_email_html_escape)</pre></div>
</body></html>"

  QUELO_EMAIL_BODY_PLAIN="${plain}"
  QUELO_EMAIL_BODY_HTML="${html}"
  QUELO_EMAIL_SUBJECT="${subj}"
}

# Invia mail di prova. Arg: destinazione. Usa From da config.
quelo_email_send_test() {
  local to="$1" rc
  [[ -n "${to}" ]] || return 1
  command -v msmtp >/dev/null 2>&1 || return 2
  quelo_email_is_configured || return 3
  quelo_email_write_msmtprc "$(quelo_profile_session_get)" || return 4
  quelo_email_send_mime_to "${to}"
  rc=$?
  return "${rc}"
}

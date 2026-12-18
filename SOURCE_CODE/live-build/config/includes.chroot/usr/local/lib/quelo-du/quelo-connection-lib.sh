# Quelo Disk Utility — Quelo Connection (bridge nossh): configurazione e stato.
# shellcheck shell=bash
#
# Questo file NON disegna nulla: lo usano la pagina QUELO-CONNECTION (TUI) e il
# wrapper di avvio dell'agente. Tutto passa da QUELO-DATA:
#   config/quelo-connection.conf  -> scelte dell'utente (KEY=valore)
#   config/nossh-agent.yaml       -> file che legge l'agente (identita' inclusa)
#   logs/quelo-connection.log     -> LOG DEDICATO completo (wrapper + agente)
#
# REGOLA: nel log non entrano MAI segreti (codice invito, token di dispositivo).

: "${QUELO_QC_DATA_MNT:=${QUELO_DU_DATA_MNT:-/media/quelo-du-data}}"
QUELO_QC_CONF_DIR="${QUELO_QC_DATA_MNT}/config"
QUELO_QC_CONF="${QUELO_QC_CONF_DIR}/quelo-connection.conf"
QUELO_QC_AGENT_YAML="${QUELO_QC_CONF_DIR}/nossh-agent.yaml"
QUELO_QC_LOG_DIR="${QUELO_QC_DATA_MNT}/logs"
QUELO_QC_LOG="${QUELO_QC_LOG_DIR}/quelo-connection.log"
QUELO_QC_AGENT_BIN="${QUELO_QC_AGENT_BIN:-/usr/local/bin/nossh-agent}"
QUELO_QC_UNIT="quelo-connection-agent.service"
QUELO_QC_DEF_PORT="4444"
QUELO_QC_LOG_MAX=2097152   # 2 MB: oltre, all'avvio si ruota in .1

# Riga nel log dedicato (data/ora) + journal. Il chiamante NON deve passare
# segreti: qui finisce tutto quello che gli viene dato.
quelo_qc_log() {
  local line
  line="$(date '+%Y-%m-%d %H:%M:%S') $*"
  if mkdir -p "${QUELO_QC_LOG_DIR}" 2>/dev/null; then
    printf '%s\n' "${line}" >>"${QUELO_QC_LOG}" 2>/dev/null || true
  fi
  logger -t quelo-connection -- "$*" 2>/dev/null || true
}

# Rotazione all'avvio: un solo vecchio (.1).
quelo_qc_log_rotate() {
  [[ -f "${QUELO_QC_LOG}" ]] || return 0
  local size
  size="$(stat -c %s "${QUELO_QC_LOG}" 2>/dev/null || echo 0)"
  [[ "${size}" =~ ^[0-9]+$ ]] || size=0
  (( size > QUELO_QC_LOG_MAX )) || return 0
  mv -f "${QUELO_QC_LOG}" "${QUELO_QC_LOG}.1" 2>/dev/null || true
}

quelo_qc_conf_exists() { [[ -f "${QUELO_QC_CONF}" ]]; }

# Carica il conf nei globali QUELO_QC_*; i mancanti restano vuoti/neutri.
quelo_qc_load() {
  QUELO_QC_HOST=""
  QUELO_QC_PORT="${QUELO_QC_DEF_PORT}"
  QUELO_QC_INVITE=""
  QUELO_QC_NAME=""
  QUELO_QC_NAME_SLUG=""
  QUELO_QC_ENABLED="0"
  QUELO_QC_CODE=""
  QUELO_QC_UUID=""
  QUELO_QC_DEVICE=""
  [[ -f "${QUELO_QC_CONF}" ]] || return 1
  local key val
  while IFS='=' read -r key val; do
    [[ "${key}" == QC_* ]] || continue
    case "${key}" in
      QC_HOST)      QUELO_QC_HOST="${val}" ;;
      QC_PORT)      QUELO_QC_PORT="${val}" ;;
      QC_INVITE)    QUELO_QC_INVITE="${val}" ;;
      QC_NAME)      QUELO_QC_NAME="${val}" ;;
      QC_NAME_SLUG) QUELO_QC_NAME_SLUG="${val}" ;;
      QC_ENABLED)   QUELO_QC_ENABLED="${val}" ;;
      QC_CODE)      QUELO_QC_CODE="${val}" ;;
      QC_UUID)      QUELO_QC_UUID="${val}" ;;
      QC_DEVICE)    QUELO_QC_DEVICE="${val}" ;;
    esac
  done <"${QUELO_QC_CONF}"
  [[ "${QUELO_QC_PORT}" =~ ^[0-9]+$ ]] || QUELO_QC_PORT="${QUELO_QC_DEF_PORT}"
  [[ "${QUELO_QC_ENABLED}" == "1" ]] || QUELO_QC_ENABLED="0"
  return 0
}

# Scrittura atomica del conf (tmp + mv). Usa i globali QUELO_QC_* gia' caricati.
quelo_qc_save() {
  mkdir -p "${QUELO_QC_CONF_DIR}" 2>/dev/null || return 1
  local tmp="${QUELO_QC_CONF}.tmp.$$"
  {
    printf '# Quelo Disk Utility quelo-connection.conf\n'
    printf '# Scritto dalla pagina QUELO-CONNECTION. Non mettere qui altri segreti.\n'
    printf 'QC_HOST=%s\n' "${QUELO_QC_HOST}"
    printf 'QC_PORT=%s\n' "${QUELO_QC_PORT}"
    printf 'QC_INVITE=%s\n' "${QUELO_QC_INVITE}"
    printf 'QC_NAME=%s\n' "${QUELO_QC_NAME}"
    printf 'QC_NAME_SLUG=%s\n' "${QUELO_QC_NAME_SLUG}"
    printf 'QC_ENABLED=%s\n' "${QUELO_QC_ENABLED}"
    printf 'QC_CODE=%s\n' "${QUELO_QC_CODE}"
    printf 'QC_UUID=%s\n' "${QUELO_QC_UUID}"
    printf 'QC_DEVICE=%s\n' "${QUELO_QC_DEVICE}"
  } >"${tmp}" 2>/dev/null || { rm -f "${tmp}" 2>/dev/null; return 1; }
  mv -f "${tmp}" "${QUELO_QC_CONF}" 2>/dev/null || { rm -f "${tmp}" 2>/dev/null; return 1; }
  chmod 600 "${QUELO_QC_CONF}" 2>/dev/null || true
  return 0
}

# Conf del profilo (connection.conf): SOLO la configurazione (host, porta,
# invito, nome, enabled). L'identita del dispositivo (code/uuid/device_token)
# resta nel conf globale e non entra nei profili.
# Elimina connection.conf dal profilo (azione CANCELLA): toglie la
# configurazione QUELO-CONNECTION salvata nel profilo. Esito nel log.
quelo_qc_clear_profile() {
  local name="${1:-}" path out rc
  [[ -n "${name}" ]] || return 1
  path="$(quelo_profile_qc_path "${name}")" || return 1
  if [[ -e "${path}" ]]; then
    out="$(rm -f "${path}" 2>&1)"; rc=$?
    if (( rc != 0 )); then
      logger -t quelo-connection -- "profilo ${name}: rm ${path} rc=${rc}${out:+ ${out}}" 2>/dev/null || true
      return 1
    fi
  fi
  logger -t quelo-connection -- "configurazione eliminata dal profilo ${name}" 2>/dev/null || true
  return 0
}

quelo_qc_write_profile() {
  local name="${1:-}" path tmp
  [[ -n "${name}" ]] || return 1
  path="$(quelo_profile_qc_path "${name}")" || return 1
  tmp="${path}.tmp.$$"
  {
    printf '# Quelo Disk Utility connection.conf - profilo %s\n' "${name}"
    printf '# Solo configurazione: identita del dispositivo in quelo-connection.conf\n'
    printf 'QC_HOST=%s\n' "${QUELO_QC_HOST}"
    printf 'QC_PORT=%s\n' "${QUELO_QC_PORT}"
    printf 'QC_INVITE=%s\n' "${QUELO_QC_INVITE}"
    printf 'QC_NAME=%s\n' "${QUELO_QC_NAME}"
    printf 'QC_NAME_SLUG=%s\n' "${QUELO_QC_NAME_SLUG}"
    printf 'QC_ENABLED=%s\n' "${QUELO_QC_ENABLED}"
  } >"${tmp}" 2>/dev/null || {
    rm -f "${tmp}" 2>/dev/null
    logger -t quelo-connection -- "profilo ${name}: scrittura ${tmp} fallita" 2>/dev/null || true
    return 1
  }
  mv -f "${tmp}" "${path}" 2>/dev/null || { rm -f "${tmp}" 2>/dev/null; return 1; }
  chmod 600 "${path}" 2>/dev/null || true
  logger -t quelo-connection -- "configurazione salvata nel profilo ${name}" 2>/dev/null || true
  return 0
}

# Applica la Quelo Connection del profilo: copia i campi sul conf globale
# (l'identita CODE/UUID/DEVICE resta quella del dispositivo) e riavvia
# l'agente se QC_ENABLED=1. Esito SEMPRE nel log.
quelo_qc_profile_apply() {
  local name="${1:-}" path key val out rc
  [[ -n "${name}" ]] || return 1
  path="$(quelo_profile_qc_path "${name}")" || return 1
  [[ -f "${path}" ]] || return 1
  quelo_qc_load >/dev/null 2>&1 || true
  while IFS='=' read -r key val; do
    case "${key}" in
      QC_HOST)      QUELO_QC_HOST="${val}" ;;
      QC_PORT)      QUELO_QC_PORT="${val}" ;;
      QC_INVITE)    QUELO_QC_INVITE="${val}" ;;
      QC_NAME)      QUELO_QC_NAME="${val}" ;;
      QC_NAME_SLUG) QUELO_QC_NAME_SLUG="${val}" ;;
      QC_ENABLED)   QUELO_QC_ENABLED="${val}" ;;
    esac
  done <"${path}"
  [[ "${QUELO_QC_PORT}" =~ ^[0-9]+$ ]] || QUELO_QC_PORT="${QUELO_QC_DEF_PORT}"
  [[ "${QUELO_QC_ENABLED}" == "1" ]] || QUELO_QC_ENABLED="0"
  quelo_qc_ensure_identity
  if ! quelo_qc_save; then
    logger -t quelo-connection -- "profilo ${name}: salvataggio conf globale fallito" 2>/dev/null || true
    return 1
  fi
  logger -t quelo-connection -- "configurazione del profilo ${name} applicata (host=${QUELO_QC_HOST} porta=${QUELO_QC_PORT} enabled=${QUELO_QC_ENABLED})" 2>/dev/null || true
  if [[ "${QUELO_QC_ENABLED}" == "1" ]]; then
    if command -v systemctl >/dev/null 2>&1; then
      out="$(systemctl restart "${QUELO_QC_UNIT}" 2>&1)"; rc=$?
      logger -t quelo-connection -- "agente dal profilo ${name}: restart rc=${rc}${out:+ ${out}}" 2>/dev/null || true
    else
      logger -t quelo-connection -- "agente dal profilo ${name}: systemctl assente" 2>/dev/null || true
    fi
  fi
  return 0
}

# "quelo disk utility" -> "quelo-disk-utility" (il pannello accetta SOLO
# minuscole, cifre e trattino: e' la regola di machine_name_valid del bridge).
quelo_qc_slug() {
  local s="${1:-}"
  s="$(printf '%s' "${s}" | tr '[:upper:]' '[:lower:]')"
  s="$(printf '%s' "${s}" | tr -c 'a-z0-9-' '-')"
  s="$(printf '%s' "${s}" | sed -e 's/--*/-/g' -e 's/^-//' -e 's/-$//')"
  printf '%s' "${s:0:40}"
}

quelo_qc_valid_host() {
  local h="${1:-}"
  [[ ${#h} -ge 1 && ${#h} -le 253 ]] || return 1
  [[ "${h}" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]]
}

quelo_qc_valid_port() {
  local p="${1:-}"
  [[ "${p}" =~ ^[0-9]{1,5}$ ]] || return 1
  (( 10#${p} >= 1 && 10#${p} <= 65535 ))
}

# Codice invito: 8 caratteri dell'alfabeto del bridge (niente 0/O/1/I/L),
# con o senza trattino; si restituisce la forma canonica XXXX-XXXX.
# Esempio valido: GKM9-6NYK (il "KITE" del README NON e' valido: contiene I).
quelo_qc_normalize_invite() {
  local c
  c="$(printf '%s' "${1:-}" | tr '[:lower:]' '[:upper:]' | tr -d ' -')"
  [[ ${#c} -eq 8 ]] || return 1
  [[ "${c}" =~ ^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{8}$ ]] || return 1
  printf '%s-%s' "${c:0:4}" "${c:4:4}"
}

# Nome agente: testo libero purche' lo slug non resti vuoto.
quelo_qc_valid_name() {
  local n="${1:-}"
  [[ ${#n} -ge 1 && ${#n} -le 40 ]] || return 1
  [[ -n "$(quelo_qc_slug "${n}")" ]]
}

# Stato per la pagina: noagent | off | on | failed
quelo_qc_state() {
  if [[ ! -x "${QUELO_QC_AGENT_BIN}" ]]; then printf 'noagent'; return 0; fi
  quelo_qc_load >/dev/null 2>&1 || true
  [[ "${QUELO_QC_ENABLED}" == "1" ]] || { printf 'off'; return 0; }
  if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet "${QUELO_QC_UNIT}" 2>/dev/null; then
      printf 'on'; return 0
    fi
    if systemctl is-failed --quiet "${QUELO_QC_UNIT}" 2>/dev/null; then
      printf 'failed'; return 0
    fi
  fi
  printf 'off'
}

# Ultima riga di errore nel log dedicato (per la pagina), gia' troncata.
quelo_qc_last_error() {
  [[ -r "${QUELO_QC_LOG}" ]] || return 1
  local line
  line="$(grep -i -E 'error|invalid|refused|timeout|dial|fatal|failed' \
    "${QUELO_QC_LOG}" 2>/dev/null | tail -n 1)"
  [[ -n "${line}" ]] || return 1
  printf '%s' "${line:0:160}"
}

# Codice agente nello stesso formato del bridge (KITE-7X4M).
quelo_qc_new_code() {
  local a='23456789ABCDEFGHJKMNPQRSTUVWXYZ' out='' r
  for _ in 1 2 3 4 5 6 7 8; do
    r="$(od -An -N1 -tu1 /dev/urandom 2>/dev/null | tr -d ' \n')"
    [[ "${r}" =~ ^[0-9]+$ ]] || r=0
    out+="${a:$(( r % 31 )):1}"
  done
  printf '%s-%s' "${out:0:4}" "${out:4:4}"
}

# Identita' del dispositivo: si genera UNA volta e non si rigenera.
# NON richiama quelo_qc_load: i valori gia' in memoria (pagina o wrapper) restano.
quelo_qc_ensure_identity() {
  [[ -n "${QUELO_QC_CODE:-}" ]] || QUELO_QC_CODE="$(quelo_qc_new_code)"
  if [[ -z "${QUELO_QC_UUID}" ]]; then
    QUELO_QC_UUID="$(cat /proc/sys/kernel/random/uuid 2>/dev/null || true)"
  fi
  [[ -n "${QUELO_QC_UUID}" ]] || QUELO_QC_UUID="$(quelo_qc_new_code)-$(quelo_qc_new_code)"
  return 0
}

quelo_qc_yaml_get() {
  [[ -r "${QUELO_QC_AGENT_YAML}" ]] || return 1
  sed -n "s/^$1:[[:space:]]*//p" "${QUELO_QC_AGENT_YAML}" 2>/dev/null | head -n 1
}

# Scrive il YAML che legge l'agente, SULLA QUELO-DATA (in live /etc e' in RAM:
# li' l'identita' si perderebbe a ogni riavvio). code/uuid/device_token si
# prendono dal YAML esistente se ci sono gia'. Il chiamante deve aver fatto
# quelo_qc_load prima (host/porta/invito vengono da li').
quelo_qc_write_agent_yaml() {
  local code uuid device tmp
  [[ -n "${QUELO_QC_HOST:-}" && -n "${QUELO_QC_PORT:-}" ]] || return 1
  code="$(quelo_qc_yaml_get code || true)"
  uuid="$(quelo_qc_yaml_get uuid || true)"
  device="$(quelo_qc_yaml_get device_token || true)"
  [[ -n "${code}" ]] || code="${QUELO_QC_CODE}"
  [[ -n "${uuid}" ]] || uuid="${QUELO_QC_UUID}"
  [[ -n "${code}" && -n "${uuid}" ]] || return 1
  mkdir -p "${QUELO_QC_CONF_DIR}" 2>/dev/null || return 1
  tmp="${QUELO_QC_AGENT_YAML}.tmp.$$"
  {
    printf '# Generato da quelo-connection-agent leggendo quelo-connection.conf\n'
    printf '# code/uuid/device_token: identita del dispositivo, non cancellare\n'
    printf 'server_url: %s\n' "${QUELO_QC_HOST}:${QUELO_QC_PORT}"
    printf 'install_token: ""\n'
    [[ -n "${QUELO_QC_INVITE}" ]] && printf 'enroll_code: %s\n' "${QUELO_QC_INVITE}"
    [[ -n "${device}" ]] && printf 'device_token: %s\n' "${device}"
    printf 'code: %s\n' "${code}"
    printf 'uuid: %s\n' "${uuid}"
    printf 'ssh_port: 22\n'
  } >"${tmp}" 2>/dev/null || { rm -f "${tmp}" 2>/dev/null; return 1; }
  mv -f "${tmp}" "${QUELO_QC_AGENT_YAML}" 2>/dev/null || { rm -f "${tmp}" 2>/dev/null; return 1; }
  chmod 600 "${QUELO_QC_AGENT_YAML}" 2>/dev/null || true
  QUELO_QC_CODE="${code}"
  QUELO_QC_UUID="${uuid}"
  quelo_qc_save >/dev/null 2>&1 || true
  return 0
}

# Importa un conf preparato altrove (radice della QUELO-DATA, chiavetta USB…).
quelo_qc_import() {
  local f="${1:-}"
  [[ -r "${f}" ]] || return 1
  grep -q '^QC_HOST=' "${f}" 2>/dev/null || return 1
  mkdir -p "${QUELO_QC_CONF_DIR}" 2>/dev/null || return 1
  cp -f "${f}" "${QUELO_QC_CONF}" 2>/dev/null || return 1
  chmod 600 "${QUELO_QC_CONF}" 2>/dev/null || true
  quelo_qc_load >/dev/null 2>&1 || true
  return 0
}


#!/bin/bash
# Quelo Disk Utility — profili config nominati (email + rete) su QUELO-DATA
# Layout: config/profiles/<nome>/{email.conf,network.conf}
# Attivo in sessione: /run/quelo-du/active-profile (niente apply automatico al boot).

# shellcheck disable=SC1091
. /usr/local/lib/quelo-du/quelo-du-data-lib.sh

QUELO_PROFILE_RUN_FILE="/run/quelo-du/active-profile"
QUELO_PROFILE_DIRNAME="profiles"
# Mobile: Google + OpenDNS. Senza ignore-auto-dns NM usa i resolver dell'operatore.
QUELO_WWAN_DNS="8.8.8.8,8.8.4.4,208.67.222.222,208.67.220.220"

quelo_profile_base() {
  quelo_ensure_data_mounted || return 1
  mkdir -p "${QUELO_DU_DATA_MNT}/config/${QUELO_PROFILE_DIRNAME}" || return 1
  printf '%s\n' "${QUELO_DU_DATA_MNT}/config/${QUELO_PROFILE_DIRNAME}"
}

# Solo [A-Za-z0-9._-], max 40. Vuoto → fail.
quelo_profile_sanitize() {
  local raw="$1" out
  out="$(printf '%s' "${raw}" | tr -d '\n\r' | head -c 80)"
  out="$(printf '%s' "${out}" | sed 's/[^A-Za-z0-9._-]/-/g; s/-\+/-/g; s/^\.//; s/\.$//; s/^-\+//; s/-\+$//')"
  out="$(printf '%s' "${out}" | head -c 40)"
  [[ -n "${out}" ]] || return 1
  printf '%s\n' "${out}"
}

quelo_profile_session_get() {
  local n=""
  if [[ -f "${QUELO_PROFILE_RUN_FILE}" ]]; then
    n="$(tr -d '\n\r' <"${QUELO_PROFILE_RUN_FILE}" 2>/dev/null || true)"
  fi
  if [[ -n "${n}" ]]; then
    quelo_profile_sanitize "${n}" 2>/dev/null || true
  fi
}

quelo_profile_session_set() {
  local n
  n="$(quelo_profile_sanitize "$1")" || return 1
  mkdir -p "$(dirname "${QUELO_PROFILE_RUN_FILE}")" 2>/dev/null || true
  printf '%s\n' "${n}" >"${QUELO_PROFILE_RUN_FILE}"
}

quelo_profile_dir() {
  local name="$1" base
  name="$(quelo_profile_sanitize "${name}")" || return 1
  base="$(quelo_profile_base)" || return 1
  mkdir -p "${base}/${name}" || return 1
  printf '%s\n' "${base}/${name}"
}

quelo_profile_email_path() {
  local d
  d="$(quelo_profile_dir "$1")" || return 1
  printf '%s/email.conf\n' "${d}"
}

quelo_profile_network_path() {
  local d
  d="$(quelo_profile_dir "$1")" || return 1
  printf '%s/network.conf\n' "${d}"
}

# Quelo Connection del profilo (accanto a network.conf / email.conf).
quelo_profile_qc_path() {
  local d
  d="$(quelo_profile_dir "$1")" || return 1
  printf '%s/connection.conf\n' "${d}"
}

# Elenca nomi profilo (directory sotto profiles/ con almeno un .conf).
quelo_profile_list() {
  local base d base_name
  base="$(quelo_profile_base)" || return 1
  shopt -s nullglob
  for d in "${base}"/*/; do
    [[ -d "${d}" ]] || continue
    base_name="$(basename "${d}")"
    if [[ -f "${d}email.conf" || -f "${d}network.conf" || -f "${d}connection.conf" ]]; then
      printf '%s\n' "${base_name}"
    fi
  done
  shopt -u nullglob
}

quelo_profile_exists() {
  local name="$1" d
  d="$(quelo_profile_dir "${name}")" || return 1
  [[ -f "${d}/email.conf" || -f "${d}/network.conf" || -f "${d}/connection.conf" ]]
}

# Cancella la cartella del profilo su QUELO-DATA. Se era quello di sessione, lo toglie.
quelo_profile_delete() {
  local name="$1" base d cur
  name="$(quelo_profile_sanitize "${name}")" || return 1
  base="$(quelo_profile_base)" || return 1
  d="${base}/${name}"
  [[ -d "${d}" ]] || return 1
  case "${d}" in
    "${base}"/*) ;;
    *) return 1 ;;
  esac
  rm -rf "${d}"
  cur="$(quelo_profile_session_get)"
  if [[ "${cur}" == "${name}" ]]; then
    rm -f "${QUELO_PROFILE_RUN_FILE}"
  fi
  return 0
}

# Scrive network.conf (KEY=value). Args dopo il nome: linee KEY=value.
quelo_network_save() {
  local profile="$1"
  shift
  local path tmp
  [[ -n "${profile}" ]] || return 1
  quelo_profile_session_set "${profile}" || return 1
  path="$(quelo_profile_network_path "${profile}")" || return 1
  tmp="${path}.tmp.$$"
  {
    echo "# Quelo Disk Utility network.conf — IN CHIARO (protezione futura)"
    echo "# Profilo: ${profile}"
    local line
    for line in "$@"; do
      printf '%s\n' "${line}"
    done
  } >"${tmp}"
  mv -f "${tmp}" "${path}" || return 1
  return 0
}

# Carica KEY=value in variabili QUELO_NET_*
quelo_network_load() {
  QUELO_NET_TYPE=""
  QUELO_NET_DEV=""
  QUELO_NET_SSID=""
  QUELO_NET_KIND=""
  QUELO_NET_PSK=""
  QUELO_NET_HIDDEN="0"
  QUELO_NET_METHOD="auto"
  QUELO_NET_CIDR=""
  QUELO_NET_GW=""
  QUELO_NET_DNS=""
  QUELO_NET_APN=""
  local path line key val name="${1:-}"
  [[ -n "${name}" ]] || name="$(quelo_profile_session_get)"
  [[ -n "${name}" ]] || return 1
  path="$(quelo_profile_network_path "${name}")" || return 1
  [[ -f "${path}" ]] || return 1
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    case "${key}" in
      NET_TYPE) QUELO_NET_TYPE="${val}" ;;
      NET_DEV) QUELO_NET_DEV="${val}" ;;
      NET_SSID) QUELO_NET_SSID="${val}" ;;
      NET_KIND) QUELO_NET_KIND="${val}" ;;
      NET_PSK) QUELO_NET_PSK="${val}" ;;
      NET_HIDDEN) QUELO_NET_HIDDEN="${val}" ;;
      NET_METHOD) QUELO_NET_METHOD="${val}" ;;
      NET_CIDR) QUELO_NET_CIDR="${val}" ;;
      NET_GW) QUELO_NET_GW="${val}" ;;
      NET_DNS) QUELO_NET_DNS="${val}" ;;
      NET_APN) QUELO_NET_APN="${val}" ;;
      NET_BSSID) ;; # legacy: ignorato (non pinniamo più il BSSID)
    esac
  done <"${path}"
  [[ -n "${QUELO_NET_TYPE}" ]] || return 1
  return 0
}

# Esegue un comando nmcli che cambia stato e ne logga SEMPRE rc + output.
# Echo l'output su stdout (per i riepiloghi); il log va nel journal (quelo-net).
quelo_net_cmd_log() {
  local tag="$1" out rc
  shift
  if out="$("$@" 2>&1)"; then rc=0; else rc=$?; fi
  logger -t quelo-net "${tag}: rc=${rc}${out:+ ${out}}" 2>/dev/null || true
  printf '%s' "${out}"
  return 0
}

# Applica network.conf via nmcli. Echo log su stdout. rc 0 = up ok.
quelo_network_apply() {
  local name="${1:-}" log="" cname out1 out2
  quelo_network_load "${name}" || return 1
  quelo_profile_session_set "${name}" || true
  case "${QUELO_NET_TYPE}" in
    ethernet-dhcp)
      cname="quelo-dhcp-${QUELO_NET_DEV}"
      nmcli connection delete "${cname}" >/dev/null 2>&1 || true
      nmcli connection delete "quelo-static-${QUELO_NET_DEV}" >/dev/null 2>&1 || true
      out1="$(quelo_net_cmd_log "add ${cname}" nmcli connection add type ethernet ifname "${QUELO_NET_DEV}" con-name "${cname}" \
        ipv4.method auto ipv4.dhcp-timeout 45 \
        connection.autoconnect yes connection.autoconnect-priority 100)"
      out2="$(quelo_net_cmd_log "up ${cname}" nmcli -w 30 connection up "${cname}")"
      ;;
    ethernet-static)
      cname="quelo-static-${QUELO_NET_DEV}"
      nmcli connection delete "${cname}" >/dev/null 2>&1 || true
      nmcli connection delete "quelo-dhcp-${QUELO_NET_DEV}" >/dev/null 2>&1 || true
      local cmds=(nmcli connection add type ethernet ifname "${QUELO_NET_DEV}" con-name "${cname}" \
        ipv4.method manual ipv4.addresses "${QUELO_NET_CIDR}" \
        connection.autoconnect yes connection.autoconnect-priority 200)
      [[ -n "${QUELO_NET_GW}" ]] && cmds+=(ipv4.gateway "${QUELO_NET_GW}")
      [[ -n "${QUELO_NET_DNS}" ]] && cmds+=(ipv4.dns "${QUELO_NET_DNS}")
      out1="$(quelo_net_cmd_log "add ${cname}" "${cmds[@]}")"
      out2="$(quelo_net_cmd_log "up ${cname}" nmcli -w 30 connection up "${cname}")"
      ;;
    wifi)
      cname="quelo-wifi-${QUELO_NET_DEV}"
      command -v rfkill >/dev/null 2>&1 && rfkill unblock wifi >/dev/null 2>&1 || true
      nmcli radio wifi on >/dev/null 2>&1 || true
      nmcli device set "${QUELO_NET_DEV}" managed yes >/dev/null 2>&1 || true
      nmcli connection delete "${cname}" >/dev/null 2>&1 || true
      local wcmd=(nmcli connection add type wifi ifname "${QUELO_NET_DEV}" con-name "${cname}" \
        ssid "${QUELO_NET_SSID}" connection.autoconnect yes)
      [[ "${QUELO_NET_HIDDEN}" == "1" ]] && wcmd+=(wifi.hidden yes)
      case "${QUELO_NET_KIND}" in
        psk) wcmd+=(wifi-sec.key-mgmt wpa-psk wifi-sec.psk "${QUELO_NET_PSK}") ;;
        sae) wcmd+=(wifi-sec.key-mgmt sae wifi-sec.psk "${QUELO_NET_PSK}") ;;
      esac
      if [[ "${QUELO_NET_METHOD}" == "manual" ]]; then
        wcmd+=(ipv4.method manual ipv4.addresses "${QUELO_NET_CIDR}")
        [[ -n "${QUELO_NET_GW}" ]] && wcmd+=(ipv4.gateway "${QUELO_NET_GW}")
        [[ -n "${QUELO_NET_DNS}" ]] && wcmd+=(ipv4.dns "${QUELO_NET_DNS}")
      else
        wcmd+=(ipv4.method auto)
      fi
      out1="$(quelo_net_cmd_log "add ${cname}" "${wcmd[@]}")"
      out2="$(quelo_net_cmd_log "up ${cname}" nmcli -w 30 connection up "${cname}")"
      ;;
    wwan)
      cname="quelo-wwan"
      systemctl start ModemManager.service >/dev/null 2>&1 || true
      command -v rfkill >/dev/null 2>&1 && rfkill unblock wwan >/dev/null 2>&1 || true
      nmcli radio wwan on >/dev/null 2>&1 || true
      nmcli connection delete "${cname}" >/dev/null 2>&1 || true
      local dns="${QUELO_NET_DNS:-${QUELO_WWAN_DNS}}"
      if [[ -n "${QUELO_NET_DEV}" ]]; then
        out1="$(quelo_net_cmd_log "add ${cname}" nmcli connection add type gsm ifname "${QUELO_NET_DEV}" con-name "${cname}" \
          apn "${QUELO_NET_APN}" connection.autoconnect yes \
          ipv4.dns "${dns}" ipv4.ignore-auto-dns yes)"
      else
        out1="$(quelo_net_cmd_log "add ${cname}" nmcli connection add type gsm con-name "${cname}" \
          apn "${QUELO_NET_APN}" connection.autoconnect yes \
          ipv4.dns "${dns}" ipv4.ignore-auto-dns yes)"
      fi
      out2="$(quelo_net_cmd_log "up ${cname}" nmcli -w 45 connection up "${cname}")"
      ;;
    *)
      echo "NET_TYPE sconosciuto: ${QUELO_NET_TYPE}"
      return 1
      ;;
  esac
  printf '%s\n%s\n' "${out1}" "${out2}"
  return 0
}

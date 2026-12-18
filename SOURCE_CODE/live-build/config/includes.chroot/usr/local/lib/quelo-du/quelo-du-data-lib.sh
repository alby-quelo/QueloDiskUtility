#!/bin/bash
# Quelo Disk Utility — funzioni condivise per area dati USB (QUELO-DATA)
# Label exFAT: max 11 caratteri (mkfs.exfat Trixie).

QUELO_DU_DATA_LABEL="QUELO-DATA"
QUELO_DU_DATA_MNT="/media/quelo-du-data"
QUELO_DU_DATA_LOOP_FILE="/run/quelo-du/data-loop"
QUELO_DU_LOGS_DIRNAME="logs"
QUELO_DU_LOGS_TMP="/tmp/quelo-du-logs"
# Spazio libero minimo (MiB) per creare la partizione dati al boot
QUELO_DU_DATA_MIN_FREE_MIB=64
# Dump journal su disco ogni N secondi (servizio Type=simple, non background oneshot).
QUELO_DU_LOG_INTERVAL_SEC=15
# GPT: Microsoft basic data (exFAT/NTFS su GPT). MBR: tipo 0x07.
QUELO_DU_GPT_TYPE="EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
QUELO_DU_MBR_TYPE="7"

[[ "${BASH_SOURCE[0]}" == "${0}" ]] && set -euo pipefail

# Fuso di default Quelo (distro IT). UTC/Etc/UTC = non configurato → Roma.
QUELO_TZ_DEFAULT="Europe/Rome"

quelo_tz_is_utc() {
  case "${1:-}" in
    ""|UTC|Etc/UTC|Etc/GMT|GMT|UCT|Universal|Zulu|n/a) return 0 ;;
    *) return 1 ;;
  esac
}

# Fuso orario effettivo: mai lasciare UTC se la distro è Italia.
quelo_tz_name() {
  local z=""
  if [[ -r /etc/timezone ]]; then
    z="$(tr -d '[:space:]' </etc/timezone 2>/dev/null || true)"
  fi
  if quelo_tz_is_utc "${z}"; then
    z="$(readlink -f /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||' || true)"
  fi
  if quelo_tz_is_utc "${z}"; then
    z="$(timedatectl show -p Timezone --value 2>/dev/null || true)"
  fi
  if quelo_tz_is_utc "${z}"; then
    z="${QUELO_TZ_DEFAULT}"
  fi
  printf '%s' "${z}"
}

# Allinea env TZ (+ best-effort sistema) al fuso distro.
quelo_tz_apply_env() {
  local z
  z="$(quelo_tz_name)"
  export TZ="${z}"
}

quelo_tz_ensure_system() {
  local z
  z="$(quelo_tz_name)"
  # Se ancora UTC, forza default distro.
  if quelo_tz_is_utc "${z}"; then
    z="${QUELO_TZ_DEFAULT}"
  fi
  printf '%s\n' "${z}" >/etc/timezone 2>/dev/null || true
  if [[ -e "/usr/share/zoneinfo/${z}" ]]; then
    ln -sfn "/usr/share/zoneinfo/${z}" /etc/localtime 2>/dev/null || true
  fi
  if command -v timedatectl >/dev/null 2>&1; then
    timedatectl set-timezone "${z}" 2>/dev/null || true
  fi
  export TZ="${z}"
}

# Come date(1), ma sempre nel fuso distro (mai UTC implicito).
quelo_date() {
  quelo_tz_apply_env
  date "$@"
}

# Allinea data/ora da Internet (NTP) quando la rete è su — utile con BIOS scarico.
# Prima forza Europe/Rome (o fuso già scelto non-UTC), poi NTP — altrimenti il menu resta in UTC.
quelo_time_sync_from_net() {
  local i syn="no" now z syncfile mt age now_epoch rc=0 force="${1:-}"
  # 1) Fuso distro PRIMA della sync (timesyncd da solo non cambia il timezone).
  if [[ -r /etc/timezone ]]; then
    z="$(tr -d '[:space:]' </etc/timezone 2>/dev/null || true)"
  else
    z=""
  fi
  if quelo_tz_is_utc "${z}"; then
    z="${QUELO_TZ_DEFAULT}"
  fi
  printf '%s\n' "${z}" >/etc/timezone 2>/dev/null || true
  quelo_tz_ensure_system 2>/dev/null || true

  if command -v timedatectl >/dev/null 2>&1; then
    timedatectl set-ntp true 2>/dev/null || true
  fi
  systemctl enable systemd-timesyncd.service >/dev/null 2>&1 || true

  # P3: se l'orologio è già sincronizzato da meno di 1 ora, non si riavvia
  # timesyncd e non si rifà la sync immediata: evita una raffica NTP a ogni
  # cambio rete (up / dhcp4-change / connectivity-change). La sincronizzazione
  # periodica di timesyncd resta attiva.
  # Eccezione: con l'argomento "force" (azioni ESPLICITE dell'utente: CONNETTI,
  # VALIDATA, CARICA SETTING) la sync si fa sempre. Il dispatcher NM chiama
  # senza argomento, quindi resta calmierato.
  age=999999
  syncfile="/run/systemd/timesync/synchronized"
  if [[ -f "${syncfile}" ]]; then
    mt="$(stat -c %Y "${syncfile}" 2>/dev/null || echo 0)"
    [[ "${mt}" =~ ^[0-9]+$ ]] || mt=0
    if ((mt > 0)); then
      now_epoch="$(date +%s)"
      age=$((now_epoch - mt))
      # Orologio indietro rispetto al file (CMOS scarica): NON è "recente",
      # si deve sincronizzare.
      ((age < 0)) && age=999999
    fi
  fi
  if [[ "${force}" != "force" ]] && ((age < 3600)); then
    logger -t quelo-ntp "sync recente (${age}s): salto restart/sntp" 2>/dev/null || true
  else
    systemctl restart systemd-timesyncd.service >/dev/null 2>&1; rc=$?
    logger -t quelo-ntp "restart timesyncd (age=${age}s force=${force:-no}): rc=${rc}" 2>/dev/null || true
    # Step immediato se disponibile (offset grandi da CMOS morta).
    if command -v sntp >/dev/null 2>&1; then
      sntp -sS 0.it.pool.ntp.org >/dev/null 2>&1; rc=$?
      if ((rc != 0)); then
        sntp -sS 1.debian.pool.ntp.org >/dev/null 2>&1; rc=$?
      fi
      logger -t quelo-ntp "sntp: rc=${rc}" 2>/dev/null || true
    elif command -v ntpdate >/dev/null 2>&1; then
      ntpdate -u -b 0.it.pool.ntp.org >/dev/null 2>&1; rc=$?
      if ((rc != 0)); then
        ntpdate -u -b 0.debian.pool.ntp.org >/dev/null 2>&1; rc=$?
      fi
      logger -t quelo-ntp "ntpdate: rc=${rc}" 2>/dev/null || true
    fi
  fi
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    syn="$(timedatectl show -p NTPSynchronized --value 2>/dev/null || echo no)"
    [[ "${syn}" == "yes" ]] && break
    sleep 0.5
  done
  # 2) Ri-applica fuso dopo sync (alcuni path rimettono UTC).
  quelo_tz_ensure_system 2>/dev/null || true
  hwclock -w --utc 2>/dev/null || hwclock -w 2>/dev/null || true
  now="$(quelo_date '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null || date '+%Y-%m-%d %H:%M:%S')"
  if [[ "${syn}" == "yes" ]]; then
    logger -t quelo-ntp "OK ${now} tz=$(quelo_tz_name)" 2>/dev/null || true
    printf 'NTP OK · %s\n' "${now}"
    return 0
  fi
  logger -t quelo-ntp "pending ${now} tz=$(quelo_tz_name)" 2>/dev/null || true
  printf 'NTP in corso · %s\n' "${now}"
  return 1
}

quelo_du_log() {
  local tag="${1:-quelo-du-data}"
  shift
  logger -t "${tag}" "$*" 2>/dev/null || true
  echo "${tag}: $*"
}

quelo_find_live_medium_source() {
  local mp src
  for mp in /run/live/medium /lib/live/mount/medium; do
    if mountpoint -q "${mp}" 2>/dev/null; then
      src=$(findmnt -no SOURCE "${mp}" 2>/dev/null || true)
      [[ -n "${src}" ]] && { printf '%s\n' "${src}"; return 0; }
    fi
  done
  return 1
}

quelo_resolve_partition() {
  local src="$1"
  local real
  real=$(readlink -f "${src}" 2>/dev/null || echo "${src}")
  if [[ -b "${real}" ]]; then
    printf '%s\n' "${real}"
    return 0
  fi
  return 1
}

# Disco del medium live: se il mount è già il disco (ISO ibrida su /dev/sda),
# usalo così. PKNAME senza -d elenca le figlie (sda,sda,sda) e rompe il path.
quelo_partition_to_disk() {
  local part="$1"
  local typ pkname
  typ=$(lsblk -ndno TYPE "${part}" 2>/dev/null | head -1)
  if [[ "${typ}" == "disk" ]]; then
    printf '%s\n' "${part}"
    return 0
  fi
  pkname=$(lsblk -ndno PKNAME "${part}" 2>/dev/null | head -1)
  [[ -n "${pkname}" ]] || return 1
  printf '/dev/%s\n' "${pkname}"
}

# Stampa: DISK|PART  del medium live, oppure fallisce
quelo_live_usb_disk_part() {
  local medium part disk
  medium=$(quelo_find_live_medium_source) || return 1
  part=$(quelo_resolve_partition "${medium}") || return 1
  disk=$(quelo_partition_to_disk "${part}") || return 1
  printf '%s|%s\n' "${disk}" "${part}"
}

quelo_part_suffix() {
  local disk="$1"
  if [[ "${disk}" == /dev/nvme* || "${disk}" == /dev/mmcblk* ]]; then
    printf 'p'
  else
    printf ''
  fi
}

quelo_list_disk_parts() {
  local disk="$1"
  lsblk -ln -p -o NAME,TYPE "${disk}" 2>/dev/null | awk '$2=="part"{print $1}'
}

quelo_disk_pttype() {
  local disk="$1"
  lsblk -ndo PTTYPE "${disk}" 2>/dev/null || true
}

# Appende una partizione exFAT nello spazio libero. Non ricrea la tabella.
# Il disco live è in uso (ci si è bootati): senza --no-reread sfdisk rifiuta.
quelo_sfdisk_append_exfat() {
  local disk="$1"
  local pttype spec
  pttype="$(quelo_disk_pttype "${disk}")"
  if [[ "${pttype}" == "gpt" ]]; then
    spec=",,${QUELO_DU_GPT_TYPE}"
    if command -v sgdisk >/dev/null 2>&1; then
      sgdisk --move-second-header "${disk}" >/dev/null 2>&1 || true
    fi
  else
    spec=",,${QUELO_DU_MBR_TYPE}"
  fi
  printf '%s\n' "${spec}" | sfdisk --append --no-reread "${disk}" && return 0
  printf '%s\n' "${spec}" | sfdisk --append --no-reread --force "${disk}"
}

# mkfs.exfat sul range della partizione via loop: il disco live (/dev/sda)
# è montato, quindi mkfs su /dev/sdaN fallisce (O_EXCL / device busy).
quelo_mkfs_exfat_via_loop() {
  local part="$1"
  local disk name start secs loop rc
  disk=$(lsblk -ndno PKNAME "${part}" 2>/dev/null | head -1)
  [[ -n "${disk}" ]] || return 1
  name=$(basename "${part}")
  start=$(cat "/sys/block/${disk}/${name}/start" 2>/dev/null) || return 1
  secs=$(cat "/sys/block/${disk}/${name}/size" 2>/dev/null) || return 1
  [[ -n "${start}" && -n "${secs}" && "${secs}" -gt 0 ]] || return 1
  loop=$(losetup -f --show --offset $((start * 512)) --sizelimit $((secs * 512)) "/dev/${disk}") || return 1
  mkfs.exfat -L "${QUELO_DU_DATA_LABEL}" "${loop}"
  rc=$?
  losetup -d "${loop}" 2>/dev/null || true
  return "${rc}"
}

# Monta QUELO-DATA. Se /dev/sdaN è busy (disco live montato intero), usa loop.
quelo_mount_data() {
  local part="${1:-}"
  local mnt="${QUELO_DU_DATA_MNT}"
  local disk name start secs loop
  mkdir -p "${mnt}" /run/quelo-du
  if mountpoint -q "${mnt}" 2>/dev/null; then
    return 0
  fi
  if [[ -z "${part}" || ! -b "${part}" ]]; then
    part=$(blkid -L "${QUELO_DU_DATA_LABEL}" 2>/dev/null || true)
  fi
  if [[ -n "${part}" && -b "${part}" ]]; then
    mount -o uid=0,gid=0,fmask=0022,dmask=0022 "${part}" "${mnt}" 2>/dev/null && return 0
  fi
  mount -L "${QUELO_DU_DATA_LABEL}" -o uid=0,gid=0,fmask=0022,dmask=0022 "${mnt}" 2>/dev/null && return 0
  [[ -n "${part}" && -b "${part}" ]] || return 1
  disk=$(lsblk -ndno PKNAME "${part}" 2>/dev/null | head -1)
  [[ -n "${disk}" ]] || return 1
  name=$(basename "${part}")
  start=$(cat "/sys/block/${disk}/${name}/start" 2>/dev/null) || return 1
  secs=$(cat "/sys/block/${disk}/${name}/size" 2>/dev/null) || return 1
  [[ -n "${start}" && -n "${secs}" && "${secs}" -gt 0 ]] || return 1
  loop=$(losetup -f --show --offset $((start * 512)) --sizelimit $((secs * 512)) "/dev/${disk}") || return 1
  if mount -o uid=0,gid=0,fmask=0022,dmask=0022 "${loop}" "${mnt}"; then
    echo "${loop}" >"${QUELO_DU_DATA_LOOP_FILE}"
    return 0
  fi
  losetup -d "${loop}" 2>/dev/null || true
  return 1
}

# Monta QUELO-DATA se esiste (mount diretto o loop). Idempotente.
quelo_ensure_data_mounted() {
  if mountpoint -q "${QUELO_DU_DATA_MNT}" 2>/dev/null; then
    return 0
  fi
  local dev
  dev=$(quelo_find_data_device 2>/dev/null) || return 1
  quelo_mount_data "${dev}" || return 1
  quelo_write_data_layout "${QUELO_DU_DATA_MNT}"
  return 0
}

# Ultima partizione già appendata ma senza filesystem (retry dopo mkfs fallito).
# Solo se lo spazio libero sul disco è sotto la soglia (altrimenti è la fetta ISO).
quelo_existing_unformatted_data_part() {
  local disk="$1"
  local live_part="${2:-}"
  local last typ sz free_mib min_bytes
  last=$(quelo_list_disk_parts "${disk}" | tail -1)
  [[ -n "${last}" && -b "${last}" ]] || return 1
  [[ "${last}" != "${live_part}" ]] || return 1
  typ=$(lsblk -ndno FSTYPE "${last}" 2>/dev/null || true)
  [[ -z "${typ}" ]] || return 1
  free_mib=$(quelo_disk_free_mib "${disk}")
  [[ "${free_mib}" -lt "${QUELO_DU_DATA_MIN_FREE_MIB}" ]] || return 1
  sz=$(lsblk -nbnd -o SIZE "${last}" 2>/dev/null || echo 0)
  min_bytes=$((QUELO_DU_DATA_MIN_FREE_MIB * 1024 * 1024))
  [[ "${sz}" -ge "${min_bytes}" ]] || return 1
  printf '%s\n' "${last}"
}

# Fa vedere al kernel la partizione nuova senza smontare la live.
quelo_kernel_add_new_parts() {
  local disk="$1"
  partprobe "${disk}" 2>/dev/null || true
  if command -v partx >/dev/null 2>&1; then
    partx --update "${disk}" 2>/dev/null || true
    partx -a "${disk}" 2>/dev/null || true
  fi
}

# Controllo: block device, non è il medium live, TYPE=exfat, LABEL corretto.
# blkid sul nodo partizione può fallire se il disco live è montato intero:
# in quel caso usa lsblk (LABEL/FSTYPE).
quelo_verify_data_partition() {
  local part="$1"
  local live_part="${2:-}"
  local typ label
  [[ -b "${part}" ]] || return 1
  if [[ -n "${live_part}" && "${part}" == "${live_part}" ]]; then
    return 1
  fi
  typ=$(blkid -o value -s TYPE "${part}" 2>/dev/null || true)
  label=$(blkid -o value -s LABEL "${part}" 2>/dev/null || true)
  if [[ -z "${typ}" || -z "${label}" ]]; then
    typ=$(lsblk -ndno FSTYPE "${part}" 2>/dev/null || true)
    label=$(lsblk -ndno LABEL "${part}" 2>/dev/null || true)
  fi
  [[ "${typ}" == "exfat" ]] || return 1
  [[ "${label}" == "${QUELO_DU_DATA_LABEL}" ]] || return 1
  return 0
}

# Trova il device QUELO-DATA: mount già fatto, lsblk, poi blkid -L.
# blkid -L da solo è cieco sulla live ibrida (disco intero iso9660).
# lsblk puo' decorare NAME con il carattere dell'albero (└─/dev/sda4) quando
# non scrive su un terminale: quel nome sporco non e' un device, open() fallisce
# e il mount salta. Si tiene solo il campo che comincia per /dev/ e si verifica
# che sia davvero un blocco prima di restituirlo.
quelo_clean_dev() {
  local raw="${1:-}" tok
  # Il prefisso ad albero va tolto prima di guardare il resto: se resta,
  # la stringa non comincia per /dev/ e il caso non entra mai nel match.
  raw="${raw//└─/ }"
  raw="${raw//├─/ }"
  raw="${raw//─/ }"
  for tok in ${raw}; do
    case "${tok}" in
      /dev/*) [[ -b "${tok}" ]] && { printf '%s\n' "${tok}"; return 0; } ;;
    esac
  done
  return 1
}

quelo_find_data_device() {
  local src name fstype label dev
  if mountpoint -q "${QUELO_DU_DATA_MNT}" 2>/dev/null; then
    src=$(findmnt -no SOURCE "${QUELO_DU_DATA_MNT}" 2>/dev/null || true)
    [[ -n "${src}" ]] && { printf '%s\n' "${src}"; return 0; }
  fi
  while read -r name fstype label; do
    [[ "${fstype}" == "exfat" && "${label}" == "${QUELO_DU_DATA_LABEL}" ]] || continue
    dev="$(quelo_clean_dev "${name}")" || continue
    printf '%s\n' "${dev}"
    return 0
  done < <(lsblk -pn -r -o NAME,FSTYPE,LABEL 2>/dev/null)
  name=$(blkid -L "${QUELO_DU_DATA_LABEL}" 2>/dev/null || true)
  dev="$(quelo_clean_dev "${name}" || true)"
  if [[ -n "${dev}" ]]; then
    printf '%s\n' "${dev}"
    return 0
  fi
  return 1
}

quelo_disk_free_mib() {
  # Stima spazio non allocato: size disco - somma partizioni (byte)
  local disk="$1"
  local disk_b parts_b free_bytes
  disk_b=$(lsblk -bn -d -o SIZE "${disk}" 2>/dev/null || echo 0)
  parts_b=$(lsblk -bn -o SIZE,TYPE "${disk}" 2>/dev/null | awk '$2=="part"{s+=$1} END{print s+0}')
  free_bytes=$(( disk_b - parts_b ))
  [[ "${free_bytes}" -lt 0 ]] && free_bytes=0
  printf '%s\n' $(( free_bytes / 1024 / 1024 ))
}

quelo_log_stamp() {
  quelo_date +%Y%m%d-%H%M%S
}

# Stamp della sessione: UNO solo per avvio, condiviso da start_session e attach.
# Senza questo i due processi calcolano orari diversi (1-2 s di distanza) e
# nascono DUE bundle per lo stesso boot. Il file si crea in modo atomico: se
# partono insieme, entrambi finiscono per leggere lo stesso valore.
quelo_log_session_stamp() {
  local run_dir="${QUELO_DU_RUN_DIR:-/run/quelo-du}" f s
  f="${run_dir}/log-session-stamp"
  if [[ ! -d "${run_dir}" || ! -w "${run_dir}" ]]; then
    quelo_log_stamp
    return 0
  fi
  if [[ ! -s "${f}" ]]; then
    # Fuso PRIMA dello stamp: chi arriva primo (start_session o attach) deve
    # produrre l'ora locale, mai un nome di cartella in UTC.
    quelo_tz_ensure_system
    s="$(quelo_log_stamp)"
    printf '%s\n' "${s}" >"${f}.$$" 2>/dev/null && mv -f "${f}.$$" "${f}" 2>/dev/null || true
  fi
  if [[ -s "${f}" ]]; then
    cat "${f}"
  else
    quelo_log_stamp
  fi
}

quelo_log_hostname() {
  hostname 2>/dev/null || echo quelo-du
}

quelo_log_sanitize_host() {
  local h="${1:-$(quelo_log_hostname)}"
  echo "${h}" | tr -c 'A-Za-z0-9._-' '_' | cut -c1-48
}

# Root: /media/quelo-du-data/logs/
quelo_logs_root() {
  local mnt="${1:-${QUELO_DU_DATA_MNT}}"
  printf '%s/%s\n' "${mnt}" "${QUELO_DU_LOGS_DIRNAME}"
}

# Una cartella per sessione/macchina: LOG_YYYYMMDD-HHMMSS_hostname
quelo_log_folder_name() {
  local stamp="$1"
  local host="${2:-$(quelo_log_hostname)}"
  printf 'LOG_%s_%s' "${stamp}" "$(quelo_log_sanitize_host "${host}")"
}

quelo_log_folder_path() {
  local root="$1" stamp="$2" host="${3:-$(quelo_log_hostname)}"
  printf '%s/%s\n' "${root}" "$(quelo_log_folder_name "${stamp}" "${host}")"
}

# Categoria attuale: system/ (prime funzioni). Altre cartelle verranno aggiunte in futuro.
quelo_log_category_dir() {
  local bundle="$1"
  local category="${2:-system}"
  printf '%s/%s\n' "${bundle}" "${category}"
}

# Cartella di una categoria nel bundle della sessione IN CORSO, creata al volo.
# Serve alle funzioni (backup, e poi restore/clone) per depositare il proprio
# log dove sta il resto: senza questo, un log scritto solo in /tmp muore al
# riavvio e la funzione resta non diagnosticabile.
# Se QUELO-DATA non e' ancora montata il bundle vive in /tmp e verra' spostato
# da quelo_logging_attach_to_data insieme a tutto il resto.
quelo_log_session_category_dir() {
  local category="${1:-system}"
  local bundle dir
  bundle=$(cat "${QUELO_DU_RUN_DIR:-/run/quelo-du}/log-session" 2>/dev/null || true)
  if [[ -z "${bundle}" || ! -d "${bundle}" ]]; then
    bundle="${QUELO_DU_LOGS_TMP}/$(quelo_log_folder_name "$(quelo_log_session_stamp)")"
  fi
  dir="$(quelo_log_category_dir "${bundle}" "${category}")"
  mkdir -p "${dir}" 2>/dev/null || return 1
  printf '%s\n' "${dir}"
}

quelo_log_write_manifest() {
  local bundle="$1" stamp="$2" host="$3"
  cat >"${bundle}/manifest.txt" <<EOF
Quelo Disk Utility — bundle log
==============================
Cartella: $(basename "${bundle}")
Avvio sessione: ${stamp}
Hostname: ${host}
Aggiornato: $(quelo_date -Iseconds)

Categorie (sottocartelle):
  system/  → journal, dmesg, rete, mount, var-log, menu-layout (FUNZIONI ATTUALI)
  backup/  → un log per ogni job di backup: livello di controllo usato, durate,
             voci, byte, esito (compresi ERRORE e ANNULLATO)
  (altre cartelle: disk/, ... — verranno aggiunte con nuove funzioni)

Ogni boot/sessione = una cartella LOG_* separata.
Su più macchine i log restano distinti (hostname nel nome).
EOF
}

# Accresce un file di journal usando il CURSORE, invece di riscriverlo tutto.
# $1 = file di output   $2 = file del cursore   $3 = opzioni extra (es. -k)
#
# Perche': prima ogni 15 s si riscrivevano ~340 KB di journal (tutto il boot)
# anche quando le righe nuove erano dieci. Con --cursor-file (systemd >= 246;
# la ISO ha la 257) journalctl scrive solo le righe successive al cursore e
# aggiorna il cursore da solo.
# - cursore mancante o file vuoto => fotografia completa e nuovo cursore;
# - flock su /run/quelo-du/logging.lock: tick e flush non si intrecciano.
#   Se il lucchetto non e' utilizzabile (dir non creabile, fs ro) si procede
#   SENZA: meglio un log senza lock che nessun log.
# Best effort: se qualcosa non va, il file resta quello che c'era.
quelo_log_journal_append() {
  local out="$1" cur="$2" extra="${3:-}" lock="/run/quelo-du/logging.lock"
  [[ -n "${out}" && -n "${cur}" ]] || return 1
  mkdir -p "$(dirname "${out}")" /run/quelo-du 2>/dev/null || true
  exec 9>/dev/null 2>/dev/null || true
  if [[ -w /run/quelo-du ]]; then
    exec 9>"${lock}" 2>/dev/null || exec 9>/dev/null 2>/dev/null || true
  fi
  flock 9 2>/dev/null || true
  if [[ ! -s "${out}" || ! -s "${cur}" ]]; then
    : >"${out}" 2>/dev/null || true
    rm -f "${cur}" 2>/dev/null || true
  fi
  # shellcheck disable=SC2086
  journalctl -b ${extra} --no-pager -o short-iso-precise \
    --cursor-file="${cur}" >>"${out}" 2>/dev/null || true
  exec 9>&- 2>/dev/null || true
  return 0
}

# Millisecondi epoch, per misurare le fasi. Fallback a secondi*1000 se il
# `date` non conosce %3N.
quelo_ms_now() {
  local v
  v=$(date +%s%3N 2>/dev/null) || v=""
  [[ "${v}" =~ ^[0-9]+$ ]] || v=$(( $(date +%s) * 1000 ))
  printf '%s' "${v}"
}

# Log COMPLETI nella categoria system/ (journal intero boot, non troncato).
# $2 = "final" quando lo chiama il flush di spegnimento: e' l'unico giro che
# riscrive dmesg.txt (durante la sessione dmesg e' gia' in journal-kernel.txt).
quelo_collect_complete_logs() {
  local bundle="$1" mode="${2:-tick}"
  local dest
  local t0 t1
  local -a ct=()
  dest=$(quelo_log_category_dir "${bundle}" "system")
  mkdir -p "${dest}"
  quelo_tz_apply_env
  # TZ esportato → journal/dmesg in orario locale distro (es. Europe/Rome), non UTC.
  t0="$(quelo_ms_now)"
  quelo_log_journal_append "${dest}/journal-full.txt" \
    "${dest}/.journal-cursor" "" || true
  t1="$(quelo_ms_now)"; ct+=("journal completo   $((t1 - t0)) ms")
  t0="${t1}"
  quelo_log_journal_append "${dest}/journal-kernel.txt" \
    "${dest}/.journal-kernel-cursor" "-k" || true
  t1="$(quelo_ms_now)"; ct+=("journal kernel     $((t1 - t0)) ms")
  t0="${t1}"
  if [[ "${mode}" == "final" || ! -s "${dest}/dmesg.txt" ]]; then
    dmesg -T >"${dest}/dmesg.txt" 2>/dev/null || true
  fi
  lsblk -a -o NAME,SIZE,TYPE,FSTYPE,LABEL,UUID,MOUNTPOINT,MODEL >"${dest}/lsblk.txt" 2>/dev/null || true
  ip -br a >"${dest}/ip-addr.txt" 2>/dev/null || true
  ip route show >"${dest}/ip-route.txt" 2>/dev/null || true
  nmcli -t dev show >"${dest}/nm-devices.txt" 2>/dev/null || true
  df -h >"${dest}/df.txt" 2>/dev/null || true
  mount >"${dest}/mount.txt" 2>/dev/null || true
  cat /proc/cmdline >"${dest}/cmdline.txt" 2>/dev/null || true
  # Geometria decisa a runtime. Vive solo in /run, quindi senza questa copia un
  # menu fuori posto si diagnostica misurando i pixel degli screenshot: è quanto
  # è costata la regressione del riquadro (a -17 colonne, sopra Quelo).
  # fb0 e stty insieme danno la cella del font, che COLS/ROWS da soli non dicono.
  {
    echo "== /run/quelo-menu-layout =="
    cat /run/quelo-menu-layout 2>/dev/null || echo "assente"
    echo "== console =="
    echo "fb0 virtual_size: $(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null || echo n/d)"
    echo "stty size tty1  : $(stty -F /dev/tty1 size 2>/dev/null || echo n/d)"
  } >"${dest}/menu-layout.txt" 2>/dev/null || true
  # Errori della TUI (stderr) catturati in /run/quelo-du/tui-stderr.log: qui
  # finiscono nel bundle su exFAT, cosi' un "unbound variable" o un comando non
  # trovato non muore troncato a video senza lasciare traccia.
  cat /run/quelo-du/tui-stderr.log >"${dest}/tui-stderr.log" 2>/dev/null || true
  # Diagnosi LED CapsLock (Debian #514464): con keymap IT il keycode 58 diventa
  # CtrlL_Lock e il kernel emette kbd-ctrlllock, ma il trigger sysfs di default
  # resta kbd-capslock -> il LED non si accende. Qui raccogliamo lo stato reale
  # al boot cosi' la conferma arriva senza un secondo PC.
  {
    echo "== /sys/class/leds =="
    ls -1 /sys/class/leds/ 2>/dev/null || echo "n/d"
    echo "== trigger capslock =="
    for t in /sys/class/leds/input*::capslock/trigger; do
      echo "file: ${t}"
      cat "${t}" 2>/dev/null || echo "n/d"
    done
    echo "== keycode 58 =="
    dumpkeys 2>/dev/null | grep -E '^keycode +58' || echo "dumpkeys non disponibile"
    echo "== /etc/default/keyboard =="
    cat /etc/default/keyboard 2>/dev/null || echo "n/d"
  } >"${dest}/capslock-led.txt" 2>/dev/null || true
  # Solo i log testuali: il journal binario di /var/log/journal pesa MB e la
  # sua copia su exFAT e' la parte piu' lenta del flush. journal-full.txt e
  # journal-kernel.txt (sopra) contengono gia' le stesse informazioni in
  # forma leggibile. Quello che serve per diagnosticare e' qui.
  t1="$(quelo_ms_now)"; ct+=("dmesg + altri      $((t1 - t0)) ms")
  t0="${t1}"
  mkdir -p "${dest}/var-log" 2>/dev/null || true
  cp -a /var/log/*.log "${dest}/var-log/" 2>/dev/null || true
  cp -a /var/log/live "${dest}/var-log/" 2>/dev/null || true
  t1="$(quelo_ms_now)"; ct+=("var-log            $((t1 - t0)) ms")
  t0="${t1}"
  # Errori e warning (livello 4 e sopra): un file corto da leggere al posto di
  # 200 KB di journal. Con -p 3 restava vuoto anche su boot con problemi, perche'
  # molti messaggi utili (es. firmware i915) sono di livello warning.
  journalctl -b -p 4 --no-pager -o short-iso-precise >"${dest}/errors.txt" 2>/dev/null || true
  t1="$(quelo_ms_now)"; ct+=("errors.txt         $((t1 - t0)) ms")
  {
    printf 'Quelo Disk Utility — tempi di questa raccolta\n'
    printf 'ora: %s\n\n' "$(quelo_date -Iseconds)"
    printf '%s\n' "${ct[@]}"
  } >"${dest}/collect-timings.txt" 2>/dev/null || true
}

QUELO_DU_RUN_DIR="/run/quelo-du"

quelo_log_journal_follow_stop() {
  # Restato per ISO vecchie: il dump periodico è ora il processo principale del servizio.
  local sys_dir="$1"
  local pid_file pid
  [[ -n "${sys_dir}" ]] || return 0
  pid_file="${sys_dir}/journal-follow.pid"
  pid=$(cat "${pid_file}" 2>/dev/null || true)
  if [[ -n "${pid}" ]]; then
    kill "${pid}" 2>/dev/null || true
    wait "${pid}" 2>/dev/null || true
  fi
  rm -f "${pid_file}" 2>/dev/null || true
}

# Un dump sulla cartella sessione corrente (exFAT se montata, altrimenti /tmp).
# Montata non vuol dire scrivibile: un errore di I/O o un reset del bus USB
# fanno rimontare la exFAT in sola lettura (errors=remount-ro), e da quel
# momento ogni scrittura fallisce. Si prova a scrivere per saperlo.
quelo_data_writable() {
  local mnt="${QUELO_DU_DATA_MNT}" probe
  mountpoint -q "${mnt}" 2>/dev/null || return 1
  probe="${mnt}/.quelo-prova-scrittura"
  # touch e non «: >file»: con la redirezione l'errore lo stampa la shell
  # stessa e 2>/dev/null non lo ferma, finirebbe a sporcare la TUI
  touch "${probe}" 2>/dev/null || return 1
  rm -f "${probe}" 2>/dev/null || true
  return 0
}

# Un tentativo di recupero: se l'errore era di passaggio (bus USB ricomparso)
# il rimontaggio in scrittura riesce e non si perde niente.
quelo_data_try_rw() {
  quelo_data_writable && return 0
  mountpoint -q "${QUELO_DU_DATA_MNT}" 2>/dev/null || return 1
  mount -o remount,rw "${QUELO_DU_DATA_MNT}" >/dev/null 2>&1 || true
  quelo_data_writable
}

# La penna e' andata in sola lettura mentre la sessione ci scriveva dentro:
# il bundle torna in RAM copiando quello che si riesce ancora a leggere, e i
# log continuano ad accumularsi invece di fermarsi in silenzio.
quelo_logging_fallback_to_ram() {
  local old="$1" run_dir="${QUELO_DU_RUN_DIR}" new
  new="${QUELO_DU_LOGS_TMP}/${old##*/}"
  mkdir -p "${new}" 2>/dev/null || { printf '%s' "${old}"; return 0; }
  if [[ -d "${old}" ]]; then
    cp -a "${old}/." "${new}/" 2>/dev/null || true
  fi
  printf '%s\n' "${new}" >"${run_dir}/log-session" 2>/dev/null || true
  printf '%s' "${new}"
}

quelo_logging_tick() {
  local run_dir="${QUELO_DU_RUN_DIR}"
  local bundle
  if mountpoint -q "${QUELO_DU_DATA_MNT}" 2>/dev/null; then
    if quelo_data_try_rw; then
      rm -f "${run_dir}/dati-sola-lettura" 2>/dev/null || true
      quelo_logging_attach_to_data || true
      return 0
    fi
    mkdir -p "${run_dir}" 2>/dev/null || true
    quelo_date -Iseconds >"${run_dir}/dati-sola-lettura" 2>/dev/null || true
    logger -t quelo-du-logging "QUELO-DATA in sola lettura: log tenuti in RAM"
  fi
  bundle=$(cat "${run_dir}/log-session" 2>/dev/null || true)
  if [[ -n "${bundle}" && "${bundle}" == "${QUELO_DU_DATA_MNT}"/* ]]; then
    bundle="$(quelo_logging_fallback_to_ram "${bundle}")"
  fi
  if [[ -n "${bundle}" && -d "${bundle}" ]]; then
    quelo_collect_complete_logs "${bundle}"
    sync
  fi
}

# Scrittura continua su exFAT: se QUELO-DATA è montata, log direttamente lì.
quelo_logging_attach_to_data() {
  local run_dir="${QUELO_DU_RUN_DIR}"
  local stamp host bundle sys_dir log_root new_bundle new_sys

  if ! quelo_data_writable; then
    return 1
  fi

  quelo_write_data_layout "${QUELO_DU_DATA_MNT}"
  log_root=$(quelo_logs_root "${QUELO_DU_DATA_MNT}")
  mkdir -p "${log_root}" "${run_dir}"

  stamp=$(quelo_log_session_stamp)
  host=$(cat "${run_dir}/log-session-host" 2>/dev/null || true)
  bundle=$(cat "${run_dir}/log-session" 2>/dev/null || true)

  [[ -n "${stamp}" ]] || stamp=$(quelo_log_stamp)
  [[ -n "${host}" ]] || host=$(quelo_log_hostname)

  new_bundle=$(quelo_log_folder_path "${log_root}" "${stamp}" "${host}")
  new_sys=$(quelo_log_category_dir "${new_bundle}" "system")

  if [[ -z "${bundle}" ]]; then
    mkdir -p "${new_sys}"
    quelo_log_write_manifest "${new_bundle}" "${stamp}" "${host}"
    quelo_collect_complete_logs "${new_bundle}"
    echo "${stamp}" >"${run_dir}/log-session-stamp"
    echo "${host}" >"${run_dir}/log-session-host"
    echo "${new_bundle}" >"${run_dir}/log-session"
    logger -t quelo-du-logging "LOG bundle (nuovo) -> ${new_bundle}"
    sync
    return 0
  fi

  if [[ "${bundle}" == "${new_bundle}" ]]; then
    mkdir -p "${new_sys}"
    quelo_collect_complete_logs "${new_bundle}"
    sync
    return 0
  fi

  mkdir -p "${new_bundle}"
  if [[ -d "${bundle}" ]]; then
    cp -a "${bundle}/." "${new_bundle}/" 2>/dev/null || true
    sys_dir=$(quelo_log_category_dir "${bundle}" "system")
    quelo_log_journal_follow_stop "${sys_dir}"
  fi

  mkdir -p "${new_sys}"
  quelo_log_write_manifest "${new_bundle}" "${stamp}" "${host}"
  quelo_collect_complete_logs "${new_bundle}"
  {
    echo "relocated: $(quelo_date -Iseconds)"
    echo "from: ${bundle}"
    echo "to: ${new_bundle}"
    echo "DATA mount: $(findmnt -no SOURCE,TARGET "${QUELO_DU_DATA_MNT}" 2>/dev/null || echo none)"
  } >>"${new_sys}/session.txt"

  echo "${bundle}" >"${run_dir}/log-session-prev"
  echo "${new_bundle}" >"${run_dir}/log-session"
  logger -t quelo-du-logging "LOG bundle spostato su exFAT -> ${new_bundle}"
  sync
  return 0
}

quelo_logging_start_session() {
  local run_dir="${QUELO_DU_RUN_DIR}"
  local stamp host bundle sys_dir log_root

  quelo_tz_ensure_system
  stamp=$(quelo_log_session_stamp)
  host=$(quelo_log_hostname)
  mkdir -p "${run_dir}"
  # host/stamp scritti SUBITO: se attach parte mentre start_session sta ancora
  # raccogliendo i log, deve trovare gli stessi valori e quindi la stessa cartella.
  printf '%s\n' "${host}" >"${run_dir}/log-session-host" 2>/dev/null || true
  printf '%s\n' "${stamp}" >"${run_dir}/log-session-stamp" 2>/dev/null || true

  if quelo_data_try_rw; then
    quelo_write_data_layout "${QUELO_DU_DATA_MNT}"
    log_root=$(quelo_logs_root "${QUELO_DU_DATA_MNT}")
  else
    log_root="${QUELO_DU_LOGS_TMP}"
  fi

  mkdir -p "${log_root}"
  bundle=$(quelo_log_folder_path "${log_root}" "${stamp}" "${host}")
  sys_dir=$(quelo_log_category_dir "${bundle}" "system")
  mkdir -p "${sys_dir}"

  quelo_log_write_manifest "${bundle}" "${stamp}" "${host}"
  {
    echo "=== Quelo Disk Utility LOG_${stamp} ==="
    echo "hostname: ${host}"
    echo "bundle: ${bundle}"
    echo "timezone: $(quelo_tz_name)"
    quelo_date -Iseconds
    echo "cmdline: $(cat /proc/cmdline 2>/dev/null)"
    echo "DATA mount: $(findmnt -no SOURCE,TARGET "${QUELO_DU_DATA_MNT}" 2>/dev/null || echo none)"
    echo
  } >"${sys_dir}/session.txt"

  quelo_collect_complete_logs "${bundle}"

  echo "${stamp}" >"${run_dir}/log-session-stamp"
  echo "${host}" >"${run_dir}/log-session-host"
  echo "${bundle}" >"${run_dir}/log-session"
  logger -t quelo-du-logging "LOG bundle -> ${bundle}"
  echo "quelo-du-logging: ${bundle}"
}

quelo_write_logs_readme() {
  local root="$1"
  mkdir -p "${root}"
  cat >"${root}/DOVE-SONO-I-LOG.txt" <<'EOF'
Quelo Disk Utility — DOVE STANNO I LOG (exFAT QUELO-DATA)
===========================================================

ROOT:
  /media/quelo-du-data/logs/

OGNI SESSIONE / MACCHINA = UNA CARTELLA (non si mescolano):
  logs/LOG_YYYYMMDD-HHMMSS_hostname/

Esempio:
  logs/LOG_20260828-140015_radio/
  logs/LOG_20260829-093022_altropc/

Dentro ogni LOG_*:
  manifest.txt     → indice bundle
  system/          → log di sistema (journal COMPLETO, dmesg, rete, ...)
  backup/          → un log per ogni job di backup (BK_*.log)
  (futuro) disk/, ...  → altre funzioni che aggiungeremo

journal-full.txt in system/ = journal INTERO del boot (completo).
menu-layout.txt in system/ = geometria TUI calcolata a runtime (risoluzione,
colonne/righe, riquadro menu): serve per capire subito un menu fuori posto.

BK_*.log in backup/ = un file per job. In testa la pagina finale come si vedeva
a schermo, in testo (passi con la loro percentuale, verdetto, durate: le barre
disegnate no, in un file sarebbero solo rumore); sotto il dettaglio: livello di controllo
scelto, strumento realmente usato, durata di trasferimento e controllo, voci,
byte, e cosa e' stato ESCLUSO: il profilo applicato (linux, windows, macos o
dati) e ogni regola che ha tolto qualcosa, con voci e spazio risparmiato — cosi'
si distingue "quel file non c'era" da "l'abbiamo saltato noi".
In coda il controllo: strumento, esito e le differenze trovate una per una
(a schermo si scrive solo quante sono), fino a 200; se il controllo e' fallito
senza differenze, le ultime righe dello strumento col perche'. L'elenco delle
voci verificate non c'e': per un archivio grande sono centomila righe di "OK".
La mail di avviso porta questo stesso file in allegato.
Senza questo file un dubbio del tipo "il controllo medio ci mette piu' del
completo?" non e' verificabile a posteriori.

Scrittura periodica su exFAT mentre QUELO-DATA è montata (dump ogni 15 s + sync).
Salvataggio finale (reboot/spegnimento): flush prima di umount + FLUSHED.txt.
EOF
}

# Gli screenshot (Alt+S) vanno nella RADICE di QUELO-DATA, accanto a logs/:
# niente sottocartella screens/.
quelo_flush_pending_screens() {
  local mnt="$1"
  local src="/run/quelo-du/screens"
  local dst="${mnt}"
  local f base
  [[ -d "${src}" ]] || return 0
  mkdir -p "${dst}" 2>/dev/null || return 0
  shopt -s nullglob
  for f in "${src}"/screen+*.png; do
    base="${f##*/}"
    if [[ -e "${dst}/${base}" ]]; then
      cp -f "${f}" "${dst}/${base%.png}-pending.png" 2>/dev/null || true
    else
      cp -f "${f}" "${dst}/${base}" 2>/dev/null || true
    fi
    rm -f "${f}" 2>/dev/null || true
  done
  shopt -u nullglob
  rmdir "${src}" 2>/dev/null || true
}

quelo_write_data_layout() {
  local mnt="$1"
  # Solo logs/ e config/ (i profili servono davvero). Niente dumps/files/
  # export/screens: non erano usati da nulla; gli screenshot vanno in radice.
  mkdir -p "${mnt}/logs" "${mnt}/config" "${mnt}/config/profiles"
  quelo_flush_pending_screens "${mnt}"
  quelo_write_logs_readme "${mnt}/logs"
  if [[ ! -f "${mnt}/config/LEGGIMI-CONFIG.txt" ]]; then
    cat >"${mnt}/config/LEGGIMI-CONFIG.txt" <<'EOF'
Quelo Disk Utility — configurazioni (QUELO-DATA/config/)
======================================================

Salvataggio in chiaro (protezione = passo futuro).

profiles/<NOME>/email.conf    → SMTP / mittente
profiles/<NOME>/network.conf  → rete (eth/wifi/wwan)
Il NOME è condiviso: stessa etichetta per rete e email.
Caricamento solo manuale: menu RETE → CARICA CONFIGURAZIONI SALVATE
(niente apply automatico al boot).
EOF
  fi
  if [[ ! -f "${mnt}/LEGGIMI-QUELO-DATA.txt" ]]; then
    cat >"${mnt}/LEGGIMI-QUELO-DATA.txt" <<'EOF'
Quelo Disk Utility — area dati USB (exFAT)
========================================

LOG:  logs/LOG_YYYYMMDD-HHMMSS_hostname/  (una cartella per sessione/macchina)

screen+TIMESTAMP.png → screenshot TUI (Alt+S), direttamente qui nella radice
                       accanto a logs/ (se scattati prima dei dati: prima in
                       RAM, poi copiati qui)
config/  → configurazioni TUI (email, rete, …) in chiaro

Vedi logs/DOVE-SONO-I-LOG.txt
EOF
  fi
}

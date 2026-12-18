# Quelo Disk Utility — stato dischi/partizioni e mount per la pagina DISCHI.
# Helper puri (niente UI): la schermata vive in quelo-tui.
# shellcheck shell=bash

QD_MOUNT_OUT=""
QD_UMOUNT_OUT=""
QD_UMOUNT_RC=1

quelo_disks_trim() {
  local s="${1:-}"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "${s}"
}

quelo_disks_live_disk() {
  if declare -F quelo_live_disk >/dev/null 2>&1; then
    quelo_live_disk
    return $?
  fi
  local mp src pk typ
  for mp in /run/live/medium /lib/live/mount/medium; do
    mountpoint -q "${mp}" 2>/dev/null || continue
    src="$(findmnt -no SOURCE "${mp}" 2>/dev/null || true)"
    [[ -n "${src}" ]] || continue
    src="$(readlink -f "${src}" 2>/dev/null || printf '%s' "${src}")"
    src="${src%%\[*}"
    typ="$(lsblk -ndno TYPE "${src}" 2>/dev/null | head -1 || true)"
    if [[ "${typ}" == "disk" ]]; then
      printf '%s\n' "${src}"
      return 0
    fi
    pk="$(lsblk -ndno PKNAME "${src}" 2>/dev/null | head -1 || true)"
    [[ -n "${pk}" ]] && { printf '/dev/%s\n' "${pk}"; return 0; }
  done
  return 1
}

quelo_disks_system_disks() {
  local mp src typ pk
  for mp in / /boot /boot/efi /usr /var /run/live /lib/live; do
    mountpoint -q "${mp}" 2>/dev/null || continue
    src="$(findmnt -no SOURCE "${mp}" 2>/dev/null | head -1 || true)"
    [[ "${src}" == /dev/* ]] || continue
    src="$(readlink -f "${src}" 2>/dev/null || printf '%s' "${src}")"
    src="${src%%\[*}"
    typ="$(lsblk -ndno TYPE "${src}" 2>/dev/null | head -1 || true)"
    if [[ "${typ}" == "disk" ]]; then
      printf '%s\n' "${src#/dev/}"
    elif [[ "${typ}" == "part" ]]; then
      pk="$(lsblk -ndno PKNAME "${src}" 2>/dev/null | head -1 || true)"
      [[ -n "${pk}" ]] && printf '%s\n' "${pk}"
    fi
  done | sort -u
}

quelo_disks_protected_mount() {
  local mp="${1:-}"
  [[ -n "${mp}" ]] || return 1
  [[ "${mp}" != "/" ]] && mp="${mp%/}"
  case "${mp}" in
    "/"|/boot|/boot/*|/usr|/usr/*|/var|/var/*) return 0 ;;
    /run/live|/run/live/*|/lib/live|/lib/live/*) return 0 ;;
    /media/quelo-du-data|/media/quelo-du-data/*) return 0 ;;
  esac
  if declare -F quelo_bk_mount_is_protected >/dev/null 2>&1; then
    quelo_bk_mount_is_protected "${mp}" && return 0
  fi
  return 1
}

quelo_disks_fstype_mountable() {
  case "${1:-}" in
    ""|swap|crypto_LUKS|LVM2_member|linux_raid_member|zfs_member|squashfs) return 1 ;;
  esac
  return 0
}

# Spazio libero di una partizione, in forma leggibile. Solo se è MONTATA: senza
# montarla non si può sapere. QUELO-DATA sul live è montata via loop (findmnt non
# la vede sul /dev/sdXN), quindi per lei si guarda il suo punto di mount.
# Stampa "—" quando non è misurabile. Solo lettura (df), nessun log.
quelo_disks_free_label() {
  local mp="${1:-}" mounted="${2:-0}" data="${3:-0}" k
  if ((mounted)) && [[ -n "${mp}" ]]; then
    k="$(df -Pk "${mp}" 2>/dev/null | awk 'NR==2{print $4}')"
  elif ((data)) && mountpoint -q "${DATA_MNT:-/media/quelo-du-data}" 2>/dev/null; then
    k="$(df -Pk "${DATA_MNT:-/media/quelo-du-data}" 2>/dev/null | awk 'NR==2{print $4}')"
  else
    printf '—'
    return 0
  fi
  if [[ "${k}" =~ ^[0-9]+$ ]]; then
    printf '%s' "$(quelo_bk_human "$((k * 1024))" 2)"
  else
    printf '—'
  fi
}

quelo_disks_mount_part() {
  local dev="$1" fstype="$2" mp="$3" out="" rc=1
  QD_MOUNT_OUT=""
  if [[ ! -b "${dev}" ]]; then
    QD_MOUNT_OUT="${T_DISKS_OUT_NODEV:-device non trovato}"
    logger -t quelo-disks "mount ${dev} -> ${mp}: device non trovato" 2>/dev/null || true
    return 1
  fi
  case "${fstype}" in
    ntfs|ntfs3)
      out="$(mount -t ntfs-3g -o rw "${dev}" "${mp}" 2>&1)" && rc=0
      if ((rc != 0)); then out="$(mount -t ntfs3 -o rw "${dev}" "${mp}" 2>&1)" && rc=0; fi
      if ((rc != 0)); then out="$(mount -o rw "${dev}" "${mp}" 2>&1)" && rc=0; fi
      ;;
    vfat|fat|fat32|msdos)
      out="$(mount -t vfat -o rw,uid=0,gid=0,umask=022 "${dev}" "${mp}" 2>&1)" && rc=0
      if ((rc != 0)); then out="$(mount -o rw "${dev}" "${mp}" 2>&1)" && rc=0; fi
      ;;
    exfat)
      out="$(mount -t exfat -o rw,uid=0,gid=0,umask=022 "${dev}" "${mp}" 2>&1)" && rc=0
      if ((rc != 0)); then out="$(mount -o rw,uid=0,gid=0,fmask=0022,dmask=0022 "${dev}" "${mp}" 2>&1)" && rc=0; fi
      if ((rc != 0)); then out="$(mount -o rw "${dev}" "${mp}" 2>&1)" && rc=0; fi
      ;;
    iso9660)
      out="$(mount -t iso9660 -o ro "${dev}" "${mp}" 2>&1)" && rc=0
      if ((rc != 0)); then out="$(mount -o ro "${dev}" "${mp}" 2>&1)" && rc=0; fi
      ;;
    -|"")
      out="$(mount -o rw "${dev}" "${mp}" 2>&1)" && rc=0
      ;;
    *)
      out="$(mount -t "${fstype}" -o rw "${dev}" "${mp}" 2>&1)" && rc=0
      if ((rc != 0)); then out="$(mount -o rw "${dev}" "${mp}" 2>&1)" && rc=0; fi
      ;;
  esac
  if mountpoint -q "${mp}" 2>/dev/null; then
    rc=0
  elif ((rc == 0)); then
    rc=1
    out="${T_DISKS_OUT_NOPOINT:-mountpoint non attivo dopo il mount}"
  fi
  QD_MOUNT_OUT="${out}"
  if ((rc == 0)); then
    logger -t quelo-disks "mount ${dev} -> ${mp} (${fstype:-auto}) rc=0" 2>/dev/null || true
  else
    logger -t quelo-disks "mount ${dev} -> ${mp} (${fstype:-auto}) rc=${rc}: ${out}" 2>/dev/null || true
  fi
  return "${rc}"
}

quelo_disks_umount() {
  local mp="$1"
  QD_UMOUNT_OUT="$(umount "${mp}" 2>&1)"
  QD_UMOUNT_RC=$?
  if ((QD_UMOUNT_RC == 0)); then
    logger -t quelo-disks "umount ${mp} rc=0" 2>/dev/null || true
  else
    logger -t quelo-disks "umount ${mp} rc=${QD_UMOUNT_RC}: ${QD_UMOUNT_OUT}" 2>/dev/null || true
  fi
  return "${QD_UMOUNT_RC}"
}

quelo_disks_umount_busy() {
  local mp="${1:-}"
  case "${QD_UMOUNT_OUT,,}" in
    *busy*|*"in use"*|*"in uso"*|*occupat*) return 0 ;;
  esac
  if [[ -n "${mp}" ]] && command -v fuser >/dev/null 2>&1; then
    fuser -m "${mp}" >/dev/null 2>&1 && return 0
  fi
  return 1
}

quelo_disks_add_part() {
  local d="$1" name="$2" dev="$3" fs="$4" label="$5" size="$6" mp="$7"
  local mounted="$8" mountable="$9" pprot="${10}" can_mount="${11}" can_umount="${12}" data="${13}"
  local free="${14:-—}"
  local pi=${#QD_P_NAME[@]}
  QD_P_DISK[pi]="$d"
  QD_P_NAME[pi]="$name"
  QD_P_DEV[pi]="$dev"
  QD_P_FSTYPE[pi]="$fs"
  QD_P_LABEL[pi]="$label"
  QD_P_SIZE[pi]="$size"
  QD_P_MOUNT[pi]="$mp"
  QD_P_MOUNTED[pi]="$mounted"
  QD_P_MOUNTABLE[pi]="$mountable"
  QD_P_PROT[pi]="$pprot"
  QD_P_CAN_MOUNT[pi]="$can_mount"
  QD_P_CAN_UMOUNT[pi]="$can_umount"
  QD_P_DATA[pi]="$data"
  QD_P_FREE[pi]="$free"
  ((mountable)) && QD_D_MOUNTABLE[d]=1
  if ((mounted)); then
    QD_D_MOUNTED[d]=1
    QD_D_MOUNT_COUNT[d]=$(( ${QD_D_MOUNT_COUNT[d]:-0} + 1 ))
    [[ -n "${QD_D_MOUNT[d]:-}" ]] || QD_D_MOUNT[d]="$mp"
  fi
  ((can_mount)) && QD_D_CAN_MOUNT[d]=1
  ((can_umount)) && QD_D_CAN_UMOUNT[d]=1
  ((data)) && QD_D_DATA[d]=1
}

quelo_disks_collect() {
  QD_D_NAME=(); QD_D_SIZE=(); QD_D_MODEL=(); QD_D_TAG=()
  QD_D_LIVE=(); QD_D_SYS=(); QD_D_PROT=(); QD_D_DATA=()
  QD_D_MOUNT=(); QD_D_MOUNTED=(); QD_D_MOUNT_COUNT=()
  QD_D_MOUNTABLE=(); QD_D_CAN_MOUNT=(); QD_D_CAN_UMOUNT=()
  QD_P_DISK=(); QD_P_NAME=(); QD_P_DEV=(); QD_P_FSTYPE=(); QD_P_LABEL=()
  QD_P_SIZE=(); QD_P_MOUNT=(); QD_P_MOUNTED=(); QD_P_MOUNTABLE=()
  QD_P_PROT=(); QD_P_CAN_MOUNT=(); QD_P_CAN_UMOUNT=(); QD_P_DATA=(); QD_P_FREE=()

  local live sys_list name typ dev size model d parts
  local pname pdev pfstype plabel psize pmp pmountable pdata pprot pmounted pcan_mount pcan_umount pfree
  local dfstype is_live is_sys dev_mp

  live="$(quelo_disks_live_disk 2>/dev/null || true)"
  live="${live#/dev/}"
  sys_list=" $(quelo_disks_system_disks 2>/dev/null | tr '\n' ' ') "

  while IFS= read -r name; do
    [[ -n "${name}" ]] || continue
    case "${name}" in loop*|ram*|zram*|fd*|sr*) continue ;; esac
    dev="/dev/${name}"
    typ="$(lsblk -ndno TYPE "${dev}" 2>/dev/null | head -1 || true)"
    [[ "${typ}" == "disk" ]] || continue
    size="$(lsblk -ndno SIZE "${dev}" 2>/dev/null | head -1 || true)"
    model="$(lsblk -ndno MODEL "${dev}" 2>/dev/null | head -1 || true)"
    size="$(quelo_disks_trim "${size}")"
    model="$(quelo_disks_trim "${model}")"
    [[ -n "${size}" ]] || size="-"
    [[ -n "${model}" ]] || model="-"

    is_live=0
    [[ -n "${live}" && "${name}" == "${live}" ]] && is_live=1
    is_sys=0
    [[ "${sys_list}" == *" ${name} "* ]] && is_sys=1

    d=${#QD_D_NAME[@]}
    QD_D_NAME[d]="${name}"
    QD_D_SIZE[d]="${size}"
    QD_D_MODEL[d]="${model}"
    QD_D_LIVE[d]="${is_live}"
    QD_D_SYS[d]="${is_sys}"
    QD_D_PROT[d]=$(( is_live || is_sys ))
    QD_D_DATA[d]=0
    QD_D_MOUNT[d]=""
    QD_D_MOUNTED[d]=0
    QD_D_MOUNT_COUNT[d]=0
    QD_D_MOUNTABLE[d]=0
    QD_D_CAN_MOUNT[d]=0
    QD_D_CAN_UMOUNT[d]=0
    if ((is_live)); then
      QD_D_TAG[d]="LIVE USB"
    elif ((is_sys)); then
      QD_D_TAG[d]="${T_DISKS_TAG_SYS:-SISTEMA}"
    else
      QD_D_TAG[d]=""
    fi

    parts=0
    while IFS= read -r pname; do
      [[ -n "${pname}" ]] || continue
      pdev="/dev/${pname}"
      psize="$(lsblk -ndno SIZE "${pdev}" 2>/dev/null | head -1 || true)"
      pfstype="$(lsblk -ndno FSTYPE "${pdev}" 2>/dev/null | head -1 || true)"
      plabel="$(lsblk -ndno LABEL "${pdev}" 2>/dev/null | head -1 || true)"
      psize="$(quelo_disks_trim "${psize}")"
      pfstype="$(quelo_disks_trim "${pfstype}")"
      plabel="$(quelo_disks_trim "${plabel}")"
      [[ -n "${psize}" ]] || psize="-"
      [[ -n "${plabel}" ]] || plabel="-"
      pmp="$(findmnt -no TARGET "${pdev}" 2>/dev/null | head -1 || true)"
      pmountable=0
      quelo_disks_fstype_mountable "${pfstype}" && pmountable=1
      pdata=0
      [[ "${plabel}" == "${DATA_LABEL:-QUELO-DATA}" ]] && pdata=1
      pprot=0
      ((is_live)) && pprot=1
      ((pdata)) && pprot=1
      [[ -n "${pmp}" ]] && quelo_disks_protected_mount "${pmp}" && pprot=1
      pmounted=0
      [[ -n "${pmp}" ]] && pmounted=1
      pcan_mount=0
      ((pmounted == 0 && pmountable && is_live == 0)) && pcan_mount=1
      pcan_umount=0
      ((pmounted && pprot == 0 && is_live == 0)) && pcan_umount=1
      pfree="$(quelo_disks_free_label "${pmp}" "${pmounted}" "${pdata}")"
      quelo_disks_add_part "${d}" "${pname}" "${pdev}" "${pfstype}" "${plabel}" \
        "${psize}" "${pmp}" "${pmounted}" "${pmountable}" "${pprot}" \
        "${pcan_mount}" "${pcan_umount}" "${pdata}" "${pfree}"
      parts=$((parts + 1))
    done < <(lsblk -ln -o NAME,TYPE "${dev}" 2>/dev/null | awk '$2 == "part" { print $1 }')

    # Caso live ibrida: il disco intero è montato (es. /run/live/medium) e ha
    # comunque partizioni. NIENTE riga "[intero]": è il disco stesso, e il
    # disco ha già la sua riga, che mostra il mount.
    if ((parts > 0)); then
      dev_mp="$(findmnt -no TARGET "${dev}" 2>/dev/null | head -1 || true)"
      if [[ -n "${dev_mp}" ]]; then
        QD_D_MOUNTED[d]=1
        QD_D_MOUNT_COUNT[d]=$(( ${QD_D_MOUNT_COUNT[d]:-0} + 1 ))
        QD_D_MOUNT[d]="${dev_mp}"
        plabel="$(lsblk -ndno LABEL "${dev}" 2>/dev/null | head -1 || true)"
        [[ "$(quelo_disks_trim "${plabel}")" == "${DATA_LABEL:-QUELO-DATA}" ]] && QD_D_DATA[d]=1
      fi
    fi

    if ((parts == 0)); then
      dfstype="$(lsblk -ndno FSTYPE "${dev}" 2>/dev/null | head -1 || true)"
      dfstype="$(quelo_disks_trim "${dfstype}")"
      if [[ -n "${dfstype}" ]]; then
        pmp="$(findmnt -no TARGET "${dev}" 2>/dev/null | head -1 || true)"
        pmountable=0
        quelo_disks_fstype_mountable "${dfstype}" && pmountable=1
        pdata=0
        plabel="$(lsblk -ndno LABEL "${dev}" 2>/dev/null | head -1 || true)"
        plabel="$(quelo_disks_trim "${plabel}")"
        [[ "${plabel}" == "${DATA_LABEL:-QUELO-DATA}" ]] && pdata=1
        pprot=0
        ((is_live)) && pprot=1
        ((pdata)) && pprot=1
        [[ -n "${pmp}" ]] && quelo_disks_protected_mount "${pmp}" && pprot=1
        pmounted=0
        [[ -n "${pmp}" ]] && pmounted=1
        pcan_mount=0
        ((pmounted == 0 && pmountable && is_live == 0)) && pcan_mount=1
        pcan_umount=0
        ((pmounted && pprot == 0 && is_live == 0)) && pcan_umount=1
        pfree="$(quelo_disks_free_label "${pmp}" "${pmounted}" "${pdata}")"
        quelo_disks_add_part "${d}" "${T_DISKS_WHOLE:-[intero]}" "${dev}" "${dfstype}" \
          "${plabel:--}" "${size}" "${pmp}" "${pmounted}" "${pmountable}" \
          "${pprot}" "${pcan_mount}" "${pcan_umount}" "${pdata}" "${pfree}"
      fi
    fi

    if ((QD_D_DATA[d] == 1)) && ((is_live == 0)) && ((is_sys == 0)); then
      QD_D_TAG[d]="QUELO-DATA"
    fi
  done < <(lsblk -dn -o NAME 2>/dev/null)
}

quelo_disks_build_rows() {
  QD_R_KEY=(); QD_R_TYPE=(); QD_R_DISK=(); QD_R_PART=(); QD_R_TEXT=()
  QD_R_PRE=(); QD_R_STAT=(); QD_R_POST=(); QD_R_SCOLOR=(); QD_R_FREE=()
  QD_R_MP=(); QD_R_SUF=()
  local d p status tag color pre post dtext ptext model fs
  local dmp dsuf pmp psuf i2 width budget fixed avail mp2 extra total mk
  for ((d = 0; d < ${#QD_D_NAME[@]}; d++)); do
    status=""; dsuf=""; dmp=""
    if (( ${QD_D_MOUNTED[d]:-0} )); then
      # Il DISCO non mostra il percorso: le partizioni sotto lo dicono, e il
      # disco puo' avere piu' mount (mostrarne uno solo confonde).
      dmp=""
      status="${T_DISKS_ST_MOUNTED_NP:-MONTATO}"
      if (( ${QD_D_MOUNT_COUNT[d]:-0} > 1 )); then
        dsuf+=" (+$(( ${QD_D_MOUNT_COUNT[d]} - 1 )))"
      fi
    else
      status="${T_DISKS_ST_NOTMOUNTED:-NON MONTATO}"
    fi
    if (( ${QD_D_MOUNTED[d]:-0} == 0 && ${QD_D_CAN_MOUNT[d]:-0} == 0 )); then
      dsuf+="${T_DISKS_ST_NOTMOUNTABLE:- - NON MONTABILE}"
    fi
    if (( ${QD_D_LIVE[d]:-0} && ${QD_D_MOUNTED[d]:-0} )); then
      dsuf+="${T_DISKS_ST_NOTUNMOUNTABLE:- - NON SMONTABILE}"
    fi
    status+="${dsuf}"
    tag=""
    [[ -n "${QD_D_TAG[d]:-}" ]] && tag=" [${QD_D_TAG[d]}]"
    model="${QD_D_MODEL[d]:--}"
    if (( ${#model} > 18 )); then
      model="${model:0:15}..."
    fi
    pre="$(printf '%-5s %8s %-18s ' \
      "${QD_D_NAME[d]}" "${QD_D_SIZE[d]}" "${model}")"
    color="${C_MENU}"
    (( ${QD_D_MOUNTED[d]:-0} )) || color="${C_ALARM}"
    dtext="${pre}${status}${tag}"
    QD_R_KEY+=("D:${QD_D_NAME[d]}")
    QD_R_TYPE+=("disk")
    QD_R_DISK+=("${d}")
    QD_R_PART+=("-1")
    QD_R_TEXT+=("${dtext}")
    QD_R_PRE+=("${pre}")
    QD_R_STAT+=("${status}")
    QD_R_POST+=("${tag}")
    QD_R_SCOLOR+=("${color}")
    QD_R_FREE+=("")
    QD_R_MP+=("${dmp}")
    QD_R_SUF+=("${dsuf}")

    if [[ "${QD_OPEN_DISK:-}" == "${QD_D_NAME[d]}" ]]; then
      for ((p = 0; p < ${#QD_P_NAME[@]}; p++)); do
        (( QD_P_DISK[p] == d )) || continue
        status=""; psuf=""; pmp=""
        if (( ${QD_P_MOUNTED[p]:-0} )); then
          pmp="${QD_P_MOUNT[p]}"
          case "${pmp}" in /run/live|/run/live/*|/lib/live|/lib/live/*) pmp="" ;; esac
          if [[ -n "${pmp}" ]]; then
            status="$(quelo_fmt "${T_DISKS_ST_MOUNTED:-MONTATO in @MP@}" "MP=${pmp}")"
          else
            status="${T_DISKS_ST_MOUNTED_NP:-MONTATO}"
          fi
          if (( ${QD_P_CAN_UMOUNT[p]:-0} == 0 )); then
            psuf+="${T_DISKS_ST_NOTUNMOUNTABLE:- - NON SMONTABILE}"
          fi
        elif (( ${QD_P_DATA[p]:-0} )) && mountpoint -q "${DATA_MNT:-/media/quelo-du-data}" 2>/dev/null; then
          # QUELO-DATA sul live è montata via loop: findmnt non la vede su
          # /dev/sdaN, quindi la riga direbbe "NON MONTATO" pur essendo
          # montata. Il testo deve dire il vero: MONTATO.
          # Niente " - NON SMONTABILE": e' gia' sulla riga del disco e, senza
          # il suffisso, il percorso ci sta per intero.
          # SOLO TESTO: QD_P_MOUNTED, QD_P_CAN_MOUNT e QD_P_CAN_UMOUNT non
          # cambiano, quindi la pagina non guadagna nessuna azione.
          pmp="${DATA_MNT:-/media/quelo-du-data}"
          status="$(quelo_fmt "${T_DISKS_ST_MOUNTED:-MONTATO in @MP@}" "MP=${pmp}")"
        else
          status="${T_DISKS_ST_NOTMOUNTED:-NON MONTATO}"
          if (( ${QD_P_CAN_MOUNT[p]:-0} == 0 )); then
            psuf+="${T_DISKS_ST_NOTMOUNTABLE:- - NON MONTABILE}"
          fi
        fi
        status+="${psuf}"
        # Niente tag "[QUELO-DATA]": la colonna etichetta lo dice gia'.
        tag=""
        fs="${QD_P_FSTYPE[p]:--}"
        pre="$(printf '%-9s %8s %-6s %-12s ' \
          "${QD_P_NAME[p]}" "${QD_P_SIZE[p]}" "${fs}" \
          "${QD_P_LABEL[p]}")"
        ptext="${pre}${status}${tag}"
        color="${C_MENU}"
        if (( ${QD_P_MOUNTED[p]:-0} == 0 )); then
          color="${C_ALARM}"
          # QUELO-DATA montata via loop: la riga dice MONTATO, quindi va
          # verde come le altre righe montate (C_MENU), non rossa.
          if (( ${QD_P_DATA[p]:-0} )) && mountpoint -q "${DATA_MNT:-/media/quelo-du-data}" 2>/dev/null; then
            color="${C_MENU}"
          fi
        fi
        QD_R_KEY+=("P:${QD_P_DEV[p]}")
        QD_R_TYPE+=("part")
        QD_R_DISK+=("${d}")
        QD_R_PART+=("${p}")
        QD_R_TEXT+=("${ptext}")
        QD_R_PRE+=("${pre}")
        QD_R_STAT+=("${status}")
        QD_R_POST+=("${tag}")
        QD_R_SCOLOR+=("${color}")
        # Niente spazio libero nella lista: chi lavora a questo
        # livello lo guarda con df/fd. Cosi’ ogni riga ha piu’ spazio per il percorso.
        QD_R_FREE+=("")
        QD_R_MP+=("${pmp}")
        QD_R_SUF+=("${psuf}")
      done
    fi
  done

  # Righe troppo lunghe: si riducono QUI, prima di disegnare.
  # Perche' non basta il troncamento: quelo_put_line_raw taglia il testo base,
  # ma i segmenti colorati (stato e "libero") si scrivono DOPO a colonna
  # calcolata -> testo sfasato e lettere sovrapposte (visto sulla macchina).
  # Ordine: si rinuncia allo "· libero" di quella riga, poi si abbrevia il
  # percorso con tre punti. TRE punti e non l'ellissi: quelo_put_line_raw
  # converte "…" in "..." e la riga risulterebbe 2 caratteri piu' lunga del conto.
  width="$(quelo_menu_line_width 2>/dev/null || echo 80)"
  [[ "${width}" =~ ^[0-9]+$ ]] || width=80
  for ((i2 = 0; i2 < ${#QD_R_KEY[@]}; i2++)); do
    # Sulla riga selezionata si aggiunge "  [ monta ]" / "  [ smonta ]":
    # lo spazio va riservato, altrimenti sfonda appena la si evidenzia.
    extra=0; mk=1
    [[ "${QD_R_TYPE[i2]:-}" == "part" ]] && { extra=10; mk=2; }
    total=$(( mk + extra + ${#QD_R_PRE[i2]} + ${#QD_R_STAT[i2]} + ${#QD_R_POST[i2]} + ${#QD_R_FREE[i2]} ))
    if (( total > width )) && [[ -n "${QD_R_FREE[i2]:-}" ]]; then
      QD_R_FREE[i2]=""
      total=$(( mk + extra + ${#QD_R_PRE[i2]} + ${#QD_R_STAT[i2]} + ${#QD_R_POST[i2]} ))
    fi
    [[ -n "${QD_R_MP[i2]:-}" ]] || continue
    (( total > width )) || continue
    fixed=$(( ${#QD_R_STAT[i2]} - ${#QD_R_MP[i2]} ))
    budget=$(( width - mk - extra - ${#QD_R_PRE[i2]} - ${#QD_R_POST[i2]} ))
    avail=$(( budget - fixed ))
    (( avail < 8 )) && avail=8
    if (( ${#QD_R_MP[i2]} > avail )); then
      mp2="${QD_R_MP[i2]}"
      mp2="...${mp2: -$((avail - 3))}"
      QD_R_STAT[i2]="$(quelo_fmt "${T_DISKS_ST_MOUNTED:-MONTATO in @MP@}" "MP=${mp2}")${QD_R_SUF[i2]}"
      QD_R_TEXT[i2]="${QD_R_PRE[i2]}${QD_R_STAT[i2]}${QD_R_POST[i2]}"
    fi
  done
}

# Azione di partenza valida: mount se non montata e montabile, umount se
# montata e smontabile, vuoto se protetta/non gestibile.
quelo_disks_default_action() {
  local pidx="${1:-}"
  [[ "${pidx}" =~ ^[0-9]+$ ]] || return 0
  if (( ${QD_P_MOUNTED[pidx]:-0} )); then
    (( ${QD_P_CAN_UMOUNT[pidx]:-0} )) && printf '%s\n' umount
  else
    (( ${QD_P_CAN_MOUNT[pidx]:-0} )) && printf '%s\n' mount
  fi
  return 0
}

# Sinistra/destra cambiano l'azione pendente (solo contenuto, mai navigazione).
quelo_disks_toggle_action() {
  case "${1:-}" in
    mount) printf '%s\n' umount ;;
    umount) printf '%s\n' mount ;;
    *) printf '%s\n' "" ;;
  esac
}

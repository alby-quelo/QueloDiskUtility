# Quelo Disk Utility — riga di stato in fondo alla TUI (punto 6).
# Data/ora con due punti lampeggianti, RAM/swap, traffico istantaneo
# Up/Down oppure "non connesso". shellcheck shell=bash
#
# La riga vive dentro la zona menu, sotto la legenda:
#   legenda (MENU_ROW+MENU_HEIGHT-4)
#   vuota   (MENU_ROW+MENU_HEIGHT-3)
#   footer  (MENU_ROW+MENU_HEIGHT-2)
# Il processo di aggiornamento viene fermato prima di shell/mc fullscreen.

QUELO_FOOTER_PID_FILE="/run/quelo-du/footer.pid"
QUELO_FOOTER_ACTIVE=0
QF_MEM_USED="0,0G"; QF_MEM_TOTAL="0,0G"
QF_SWAP_USED="0,0G"; QF_SWAP_TOTAL="0,0G"
QF_UP=0; QF_DOWN=0
QF_TX_PREV=0; QF_RX_PREV=0; QF_NET_T0=""
QF_NET_ERROR=0; QF_NET_LOGGED=0

quelo_footer_row() {
  quelo_load_layout
  printf '%s\n' "$((MENU_ROW + MENU_HEIGHT - 2))"
}

# Vero se esiste almeno un'interfaccia non-loopback con IP globale.
quelo_footer_connected() {
  command -v ip >/dev/null 2>&1 || return 1
  ip -o addr show scope global 2>/dev/null \
    | awk '$2 != "lo" { found=1 } END { exit(found ? 0 : 1) }'
}

quelo_footer_gib() {
  local b="${1:-0}"
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  awk -v b="${b}" 'BEGIN { printf "%.1fG", b / 1073741824 }' | tr '.' ','
}

quelo_footer_rate() {
  local b="${1:-0}"
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  # Sempre KB/s (un decimale) sotto il MB, MB/s sopra: cosi' con la rete ferma
  # non si legge piu' "37B/s" ma "0,0KB/s".
  if (( b >= 1048576 )); then
    awk -v b="${b}" 'BEGIN { printf "%.1fMB/s", b / 1048576 }' | tr '.' ','
  else
    awk -v b="${b}" 'BEGIN { printf "%.1fKB/s", b / 1024 }' | tr '.' ','
  fi
}

quelo_footer_read_mem() {
  local mt="" ma="" st="" sf="" used total sus stot
  read -r mt ma st sf < <(awk '
    /^MemTotal:/{mt=$2}
    /^MemAvailable:/{ma=$2}
    /^MemFree:/{mf=$2}
    /^Buffers:/{bu=$2}
    /^Cached:/{ca=$2}
    /^SwapTotal:/{st=$2}
    /^SwapFree:/{sf=$2}
    END {
      if (ma == "") ma = mf + bu + ca
      printf "%s %s %s %s\n", mt, ma, st, sf
    }' /proc/meminfo 2>/dev/null)
  [[ "${mt}" =~ ^[0-9]+$ ]] || mt=0
  [[ "${ma}" =~ ^[0-9]+$ ]] || ma=0
  [[ "${st}" =~ ^[0-9]+$ ]] || st=0
  [[ "${sf}" =~ ^[0-9]+$ ]] || sf=0
  used=$(( (mt - ma) * 1024 )); (( used < 0 )) && used=0
  total=$(( mt * 1024 ))
  sus=$(( (st - sf) * 1024 )); (( sus < 0 )) && sus=0
  stot=$(( st * 1024 ))
  QF_MEM_USED="$(quelo_footer_gib "${used}")"
  QF_MEM_TOTAL="$(quelo_footer_gib "${total}")"
  QF_SWAP_USED="$(quelo_footer_gib "${sus}")"
  QF_SWAP_TOTAL="$(quelo_footer_gib "${stot}")"
}

# $1=init per fissare solo la base; senza argomento calcola i byte/secondo.
quelo_footer_read_net() {
  local mode="${1:-}" f iface v tx=0 rx=0 now elapsed dtx drx
  local tx_seen=0 tx_ok=0 rx_seen=0 rx_ok=0
  for f in /sys/class/net/*/statistics/tx_bytes; do
    [[ -f "${f}" ]] || continue
    iface="${f#/sys/class/net/}"; iface="${iface%%/*}"
    [[ "${iface}" == "lo" ]] && continue
    (( tx_seen++ ))
    v="$(cat "${f}" 2>/dev/null || true)"
    if [[ "${v}" =~ ^[0-9]+$ ]]; then
      tx=$(( tx + v )); tx_ok=1
    fi
  done
  for f in /sys/class/net/*/statistics/rx_bytes; do
    [[ -f "${f}" ]] || continue
    iface="${f#/sys/class/net/}"; iface="${iface%%/*}"
    [[ "${iface}" == "lo" ]] && continue
    (( rx_seen++ ))
    v="$(cat "${f}" 2>/dev/null || true)"
    if [[ "${v}" =~ ^[0-9]+$ ]]; then
      rx=$(( rx + v )); rx_ok=1
    fi
  done
  if (( tx_seen > 0 && tx_ok == 0 && rx_ok == 0 )); then
    QF_NET_ERROR=1
    if (( QF_NET_LOGGED == 0 )); then
      logger -t quelo-tui "footer: contatori rete non leggibili" 2>/dev/null || true
      QF_NET_LOGGED=1
    fi
  else
    QF_NET_ERROR=0
    QF_NET_LOGGED=0
  fi
  now="$(date +%s%3N 2>/dev/null || date +%s000 2>/dev/null || echo 0)"
  [[ "${now}" =~ ^[0-9]+$ ]] || now=0
  if [[ "${mode}" == "init" || -z "${QF_NET_T0}" || "${QF_NET_T0}" -le 0 ]]; then
    QF_TX_PREV="${tx}"; QF_RX_PREV="${rx}"; QF_NET_T0="${now}"
    QF_UP=0; QF_DOWN=0
    return 0
  fi
  elapsed=$(( now - QF_NET_T0 )); (( elapsed < 1 )) && elapsed=1
  dtx=$(( tx - QF_TX_PREV )); (( dtx < 0 )) && dtx=0
  drx=$(( rx - QF_RX_PREV )); (( drx < 0 )) && drx=0
  QF_UP=$(( dtx * 1000 / elapsed ))
  QF_DOWN=$(( drx * 1000 / elapsed ))
  QF_TX_PREV="${tx}"; QF_RX_PREV="${rx}"; QF_NET_T0="${now}"
}

# $1=1 due punti visibili, 0 due punti spenti.
# Fuso in vigore per il footer: letto a OGNI disegno da /etc/timezone, perche' il
# fuso puo' cambiare dalla pagina [L] mentre il footer gira (questo processo nasce
# all'avvio della TUI e terrebbe il valore di allora).
quelo_footer_zone() {
  local z=""
  [[ -r /etc/timezone ]] && z="$(tr -d '[:space:]' </etc/timezone 2>/dev/null || true)"
  [[ -n "${z}" ]] || z="UTC"
  printf '%s' "${z}"
}

quelo_footer_draw() {
  local stamp line mem swap conn=0 up_txt="--" down_txt="--" z dk fmtd stamped
  [[ "${QUELO_FOOTER_ACTIVE:-0}" == "1" ]] || return 0
  quelo_load_layout
  # Data/ora nel formato del fuso: giorno/mese (Europa), mese/giorno (USA),
  # anno-mese-giorno (Cina/Giappone/Corea). Il formato compatto resta senza anno.
  z="$(quelo_footer_zone)"
  dk="DMY"
  if declare -F quelo_loc_date_kind >/dev/null 2>&1; then dk="$(quelo_loc_date_kind "${z}")"; fi
  if (( MENU_WIDTH < 100 )); then
    case "${dk}" in
      MDY) fmtd="+%m/%d %H:%M" ;;
      YMD) fmtd="+%m-%d %H:%M" ;;
      *) fmtd="+%d/%m %H:%M" ;;
    esac
    stamped="--/-- --:--"
  else
    case "${dk}" in
      MDY) fmtd="+%m/%d/%Y %H:%M" ;;
      YMD) fmtd="+%Y-%m-%d %H:%M" ;;
      *) fmtd="+%d/%m/%Y %H:%M" ;;
    esac
    stamped="--/--/---- --:--"
  fi
  stamp="$(TZ="${z}" date "${fmtd}" 2>/dev/null || true)"
  [[ -n "${stamp}" ]] || stamp="${stamped}"
  [[ "${1:-1}" == "0" ]] && stamp="${stamp/:/ }"
  mem="${QF_MEM_USED}/${QF_MEM_TOTAL}"
  swap="${QF_SWAP_USED}/${QF_SWAP_TOTAL}"
  quelo_footer_connected && conn=1
  if (( conn )); then
    if (( ${QF_NET_ERROR:-0} )); then
      up_txt="--"; down_txt="--"
    else
      up_txt="$(quelo_footer_rate "${QF_UP}")"
      down_txt="$(quelo_footer_rate "${QF_DOWN}")"
    fi
  fi
  # Prima la riga estesa; il compatto (R/S/U/D) solo se davvero non ci sta.
  # La soglia fissa di 100 colonne lasciava le sigle anche quando le parole
  # intere entravano (riquadro da 90 colonne, riga estesa da 82).
  if (( conn )); then
    line="${stamp}  -  RAM ${mem}  swap ${swap}  -  Up ${up_txt}  Down ${down_txt}"
  else
    line="${stamp}  -  RAM ${mem}  swap ${swap}  -  ${T_FTR_NONET:-non connesso}"
  fi
  if (( ${#line} > MENU_WIDTH )); then
    line="${stamp}  R${mem}  S${swap}"
    if (( conn )); then
      line+="  U${up_txt} D${down_txt}"
    else
      line+="  ${T_FTR_NONET:-non connesso}"
    fi
  fi
  quelo_put_line_raw "$(quelo_footer_row)" "${C_AZZURRO}" "${line}"
}

quelo_footer_stop() {
  local pid
  pid="$(cat "${QUELO_FOOTER_PID_FILE}" 2>/dev/null || true)"
  [[ -n "${pid}" ]] && kill -TERM "${pid}" 2>/dev/null || true
  rm -f "${QUELO_FOOTER_PID_FILE}" 2>/dev/null || true
  QUELO_FOOTER_ACTIVE=0
}

quelo_footer_start() {
  local pid
  quelo_footer_stop
  mkdir -p /run/quelo-du 2>/dev/null || true
  QUELO_FOOTER_ACTIVE=1
  # Prima misura nel processo principale: il footer è subito valorizzato.
  quelo_footer_read_mem
  QF_NET_T0=""
  quelo_footer_read_net init
  quelo_footer_draw 1
  (
    set +m 2>/dev/null || true
    QF_PARENT=$$
    QF_COLON=1
    QF_I=0
    while :; do
      kill -0 "${QF_PARENT}" 2>/dev/null || exit 0
      if (( QF_I % 2 == 0 )); then
        quelo_footer_read_mem
        quelo_footer_read_net
      fi
      quelo_footer_draw "${QF_COLON}"
      QF_COLON=$(( 1 - QF_COLON ))
      QF_I=$(( QF_I + 1 ))
      sleep 0.5
    done
  ) >/dev/null 2>&1 &
  pid=$!
  printf '%s\n' "${pid}" >"${QUELO_FOOTER_PID_FILE}" 2>/dev/null || true
  disown "${pid}" 2>/dev/null || true
}

#!/bin/bash
# Splash minimale su tty1 — dopo console-setup (keymap only).
# Font: SEMPRE Lat15-TerminusBold28x14 via quelo-tty-font (verificato).
# Layout bloccato; animazione solo Loading + barra.
set -uo pipefail

TTY=/dev/tty1
STOP_FILE=/run/quelo-boot-splash-stop
PID_FILE=/run/quelo-boot-splash.pid
VERSION_FILE=/etc/quelo-du/version
TTY_FONT=/usr/local/bin/quelo-tty-font

BAR_W=24
fill=4
# Stesso verde erba delle barre della TUI: si ridefinisce la tinta 6 (ciano,
# che non usa nessuno) perché il verde brillante del kernel è un menta pallido.
ERBA_RGB="3ecf3e"
C_ERBA=$'\033[36m'
C_BINARIO=$'\033[1;30m'
dots=("   " " ." " . ." " . . .")
frame=0
pos=0
dir=1

ROWS=24
COLS=80
TITLE_ROW=1
LOAD_ROW=3
BAR_ROW=5
TITLE_PAD=""
LOAD_PAD=""
BAR_PAD=""
TITLE_TXT=""

cleanup() {
  rm -f "${PID_FILE}" "${STOP_FILE}" 2>/dev/null || true
  if [[ -w "${TTY}" ]]; then
    printf '\033[?25h' >"${TTY}" 2>/dev/null || true
  fi
}
trap cleanup EXIT
trap 'exit 0' TERM INT HUP

# --- FASE "LISTA DI BOOT" (argomento --boot-log) ----------------------------
# Chiamata da ExecStartPre della unit: systemd aspetta che questa fase FINISCA
# prima di eseguire ExecStart, quindi quelo-du-start-tui non può fermarla a
# metà (quando l'attesa stava dentro ExecStart veniva uccisa dopo 0,3 s: si
# vedevano 4 righe e nessuno splash).
# systemd scrive le sue righe di stato su /dev/console = tty2: qui le leggiamo
# dal journal e le scriviamo su tty1. La console resta tty2, quindi nessuna
# riga tardiva di systemd può sporcare TUI o splash. Solo letture.
quelo_boot_log_riga() {
  local line="$1" tag="[ .... ]" col=$'\033[1;33m'
  case "${line}" in
    Started*|Finished*|Reached\ target*) tag="[  OK  ]"; col=$'\033[1;32m' ;;
    Failed*)                             tag="[FAILED]"; col=$'\033[1;31m' ;;
  esac
  line="${line%% - *}"          # via la descrizione: a 68 colonne non ci sta
  printf '%s%s\033[0m %s\n' "${col}" "${tag}" "${line:0:$((COLS - 11))}" >&9
}

quelo_boot_log_fase() {
  local i line n=0 max
  if [[ -x "${TTY_FONT}" ]]; then "${TTY_FONT}" splash || true; fi
  sleep 0.15
  read -r ROWS COLS < <(stty -F "${TTY}" size 2>/dev/null || echo "24 80")
  ROWS=${ROWS:-24}
  COLS=${COLS:-80}
  max=$(( ROWS - 4 ))           # 4 righe libere in fondo: la lista non scrolla
  ((max < 6)) && max=6
  [[ -w "${TTY}" ]] || return 0
  exec 9>"${TTY}"
  printf '\033[2J\033[H\033[0m\033[?25l' >&9
  # Marcatore: aspetta la fine dei messaggi di boot (tetto 8 s).
  for ((i = 0; i < 40; i++)); do
    [[ "$(systemctl is-active basic.target 2>/dev/null || true)" == "active" ]] && break
    sleep 0.2
  done
  if command -v journalctl >/dev/null 2>&1; then
    while IFS= read -r line; do
      [[ -n "${line}" ]] || continue
      quelo_boot_log_riga "${line}"
      n=$((n + 1))
      sleep 0.05            # 50 ms/riga: si vede arrivare una alla volta
    done < <(timeout 5 journalctl -b -o cat --no-pager 2>/dev/null \
      | grep -aE '^(Starting|Started|Reached target|Finished|Failed)' \
      | tail -n "${max}")
  fi
  exec 9>&-
  logger -t quelo-boot-splash "lista di boot: ${n} righe su tty1" 2>/dev/null || true
  sleep 0.3                     # pausa breve: poi lo splash pulisce
  return 0
}

for _ in $(seq 1 50); do
  [[ -c "${TTY}" && -w "${TTY}" ]] && break
  sleep 0.1
done
[[ -w "${TTY}" ]] || exit 0

# Fase "lista di boot" (la chiama ExecStartPre della unit): scrive la lista ed
# esce, senza disegnare lo splash.
if [[ "${1:-}" == "--boot-log" ]]; then
  quelo_boot_log_fase
  exit 0
fi

echo $$ >"${PID_FILE}" 2>/dev/null || true
rm -f "${STOP_FILE}" 2>/dev/null || true

if [[ -x /usr/local/bin/quelo-console-quiet.sh ]]; then
  /usr/local/bin/quelo-console-quiet.sh on 2>/dev/null || true
fi

# Font splash obbligatorio (logga se fallisce; non silenzioso).
if [[ -x "${TTY_FONT}" ]]; then
  "${TTY_FONT}" splash || true
else
  logger -t quelo-boot-splash -- "ERRORE: manca quelo-tty-font" 2>/dev/null || true
fi

sleep 0.15
read -r ROWS COLS < <(stty -F "${TTY}" size 2>/dev/null || echo "24 80")
ROWS=${ROWS:-24}
COLS=${COLS:-80}

quelo_center_pad() {
  local text="$1" len pad
  len=${#text}
  pad=$(( (COLS - len) / 2 ))
  ((pad < 0)) && pad=0
  printf '%*s' "${pad}" ''
}

TITLE_TXT="Quelo Disk Utility $(tr -d '\n\r' <"${VERSION_FILE}" 2>/dev/null || echo n/d)"
top=$(( (ROWS - 5) / 2 + 1 ))
((top < 1)) && top=1
TITLE_ROW=${top}
LOAD_ROW=$((top + 2))
BAR_ROW=$((top + 4))
TITLE_PAD="$(quelo_center_pad "${TITLE_TXT}")"
LOAD_PAD="$(quelo_center_pad "Loading . . .")"
BAR_PAD="$(quelo_center_pad "$(printf '%*s' "${BAR_W}" '' | tr ' ' '░')")"

printf '\033]P6%s\033[2J\033[H\033[0m\033[?25l' "${ERBA_RGB}" >"${TTY}"
printf '\033[%d;1H\033[1;32m%s%s\033[0m\033[K\n' "${TITLE_ROW}" "${TITLE_PAD}" "${TITLE_TXT}" >"${TTY}"

while true; do
  [[ -f "${STOP_FILE}" ]] && exit 0

  d="${dots[$((frame % 4))]}"
  load_txt="Loading${d}"
  # Tre pezzi con due colori: binario, blocco che scorre, binario. Il blocco è
  # verde erba come la parte fatta delle barre della TUI.
  pre=""
  blocco=""
  post=""
  for ((i = 0; i < BAR_W; i++)); do
    if ((i < pos)); then
      pre+="░"
    elif ((i < pos + fill)); then
      blocco+="█"
    else
      post+="░"
    fi
  done

  printf '\033[%d;1H\033[1;32m%s%s\033[0m\033[K' "${LOAD_ROW}" "${LOAD_PAD}" "${load_txt}" >"${TTY}"
  printf '\033[%d;1H%s%s%s%s%s%s%s\033[0m\033[K' "${BAR_ROW}" "${BAR_PAD}" \
    "${C_BINARIO}" "${pre}" "${C_ERBA}" "${blocco}" "${C_BINARIO}" "${post}" >"${TTY}"

  pos=$((pos + dir))
  if ((pos + fill >= BAR_W)); then
    dir=-1
    pos=$((BAR_W - fill))
  elif ((pos <= 0)); then
    dir=1
    pos=0
  fi
  frame=$((frame + 1))
  sleep 0.35
done

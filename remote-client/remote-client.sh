#!/usr/bin/env bash
# remote-client.sh — lato ASSISTENTE di Quelo-DiskUtility (NON fa parte della ISO).
#
# Mini-GUI per scegliere i pochi parametri e avviare xterm configurato bene per
# una sessione di assistenza remota:
#   - SIXEL attivo (-ti vt340) e limite immagine alzato (maxGraphicSize 3840x2160)
#   - font leggibile e, se vuoi, geometria pari alla griglia della console Quelo
#   - poi: ssh -t utente@host remote
#
# La griglia della console si calcola dal font TUI di Quelo: cella 8x14 (PSF1,
# verificato in fase di progetto), quindi griglia = larghezza/8 x altezza/14.
#
# Requisiti sul computer dell'assistente: xterm (con SIXEL per le immagini),
# zenity per la GUI (senza GUI funziona lo stesso, con prompt da terminale).
#
# Esempi:
#   ./remote-client.sh
#   ./remote-client.sh --host 192.168.1.20 --ferro-res 1920x1080 --dry-run
#   ./remote-client.sh --host 192.168.1.20 --port 2222 --user root --fullscreen n
set -uo pipefail

PROG="${0##*/}"
# Dove vive questo script: serve per trovare la GUI Tk che gli sta accanto.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quelo-remote-client"
CONF_FILE="${CONF_DIR}/client.conf"
LOG_FILE="${XDG_CACHE_HOME:-$HOME/.cache}/quelo-remote-client.log"
CELL_W=8
CELL_H=14
MAXGRAPHIC="3840x2160"

host=""; port="22"; user="root"; remote_cmd="remote"
font="DejaVu Sans Mono"; size="10"; geom=""; fullscreen="y"; ferro_res=""
DRY=0; ASSUME_YES=0
password=""; PREVIEW=n
PROBE_OK=0; PROBE_ERR=""; PROBE_ONLY=0; PARSE_LAYOUT=""
P_XRES=""; P_YRES=""; P_COLS=""; P_ROWS=""

log() { printf '%s\t%s\n' "$(date -Is)" "$*" >>"${LOG_FILE}" 2>/dev/null || true; }
die() { echo "ERRORE: $*" >&2; log "ERRORE: $*"; exit 2; }

usage() {
  cat <<EOF
Uso: ${PROG} [opzioni]

  --host HOST        host/IP della macchina da assistere (obbligatorio)
  --port PORTA       porta SSH (default 22)
  --user UTENTE      utente SSH (default root)
  --remote-cmd CMD   comando lanciato dopo il login (default: remote)
  --font FAMILY      famiglia font xterm (default "DejaVu Sans Mono")
  --size N           dimensione font, 5-40 (default 10)
  --geom CxR         geometria in caratteri; se vuota e conosco --ferro-res la calcolo io
  --ferro-res WxH    risoluzione dello schermo dell'utente (es. 1920x1080)
  --fullscreen y|n   xterm a schermo intero (default y)
  --dry-run          mostra il comando e esce (niente GUI, niente ssh)
  --yes              non chiedere conferma
  --password PW      password di root (meglio dalla GUI: qui e' visibile in ps)
  --probe-only       sonda il ferro, stampa la griglia e esce
  --parse-layout F   interpreta un file di layout e stampa XRES/YRES/COLS/ROWS
  -h, --help         questo aiuto
EOF
}

load_conf() {
  [[ -r "${CONF_FILE}" ]] || return 0
  local line k v
  while IFS= read -r line; do
    [[ "${line}" == *=* ]] || continue
    k="${line%%=*}"
    v="${line#*=}"
    case "${k}" in
      # L'indirizzo del ferro NON si ricorda (deciso con Alby, 9 nov 2026):
      # va dato con --host o scritto a mano. Gli altri parametri sì.
      host) : ;;
      port) port="${v}" ;;
      user) user="${v}" ;;
      remote_cmd) remote_cmd="${v}" ;;
      font) font="${v}" ;;
      size) size="${v}" ;;
      geom) geom="${v}" ;;
      fullscreen) fullscreen="${v}" ;;
      ferro_res) ferro_res="${v}" ;;
    esac
  done <"${CONF_FILE}"
  return 0
}

save_conf() {
  mkdir -p "${CONF_DIR}" 2>/dev/null || return 0
  {
    printf 'host=\n'
    printf 'port=%s\n' "${port}"
    printf 'user=%s\n' "${user}"
    printf 'remote_cmd=%s\n' "${remote_cmd}"
    printf 'font=%s\n' "${font}"
    printf 'size=%s\n' "${size}"
    printf 'geom=%s\n' "${geom}"
    printf 'fullscreen=%s\n' "${fullscreen}"
    printf 'ferro_res=%s\n' "${ferro_res}"
  } >"${CONF_FILE}" 2>/dev/null || true
}

sixel_ok() {
  local x
  x="$(command -v xterm 2>/dev/null)" || return 1
  [[ -n "${x}" ]] || return 1
  grep -aqi sixel "${x}" 2>/dev/null
}

sixel_state_line() {
  if sixel_ok; then
    printf 'xterm: SIXEL presente (istantanea dello schermo disponibile).'
  else
    printf 'xterm: SIXEL assente — sessione solo TUI, nessuna immagine.'
  fi
}

# Da "WxH" a "CxR" con la cella 8x14; vuoto se non valido.
grid_from_res() {
  [[ "${1:-}" =~ ^([0-9]+)x([0-9]+)$ ]] || return 1
  local w="${BASH_REMATCH[1]}" h="${BASH_REMATCH[2]}"
  (( w >= 320 && h >= 200 )) || return 1
  printf '%dx%d\n' "$(( w / CELL_W ))" "$(( h / CELL_H ))"
}

# --- sonda dal ferro e adattamento della finestra --------------------------

# Helper askpass: nessun segreto dentro il file, legge la password dall'ambiente.
askpass_setup() {
  local f="${CONF_DIR}/askpass.sh"
  mkdir -p "${CONF_DIR}" 2>/dev/null || return 1
  printf '%s\n' '#!/bin/sh' 'printf "%s\n" "${QUELO_SSH_PW:-}"' >"${f}" 2>/dev/null || return 1
  chmod 700 "${f}" 2>/dev/null || true
  printf '%s\n' "${f}"
}

# Dimensione dello schermo del client (es. 1920x1080); vuoto se non la so.
screen_size() {
  local d=""
  if command -v xdpyinfo >/dev/null 2>&1; then
    d="$(xdpyinfo 2>/dev/null | awk '/dimensions:/{print $2; exit}')"
  fi
  [[ "${d}" =~ ^[0-9]+x[0-9]+$ ]] || return 1
  printf '%s\n' "${d}"
}

# Font massimo (stima prudente) che fa stare COLSxROWS in WxH pixel.
# Cella DejaVu Sans Mono ~ 0.80*fs in larghezza, 1.56*fs in altezza.
fit_font_for_grid() {
  local cols="$1" rows="$2" sw="$3" sh="$4" f
  [[ "${cols}" =~ ^[0-9]+$ && "${rows}" =~ ^[0-9]+$ ]] || return 1
  [[ "${sw}" =~ ^[0-9]+$ && "${sh}" =~ ^[0-9]+$ ]] || return 1
  for (( f=40; f>=5; f-- )); do
    if (( cols * 4 * f / 5 <= sw && rows * 39 * f / 25 <= sh )); then
      printf '%d\n' "${f}"
      return 0
    fi
  done
  return 1
}

# Legge da stdin il layout di quelo-setup-display (o virtual_size) e imposta P_*.
parse_layout_text() {
  local line k v txt
  txt="$(cat 2>/dev/null || true)"
  P_XRES=""; P_YRES=""; P_COLS=""; P_ROWS=""
  while IFS= read -r line; do
    [[ "${line}" == *=* ]] || continue
    k="${line%%=*}"
    v="${line#*=}"
    case "${k}" in
      XRES) [[ "${v}" =~ ^[0-9]+$ ]] && P_XRES="${v}" ;;
      YRES) [[ "${v}" =~ ^[0-9]+$ ]] && P_YRES="${v}" ;;
      COLS) [[ "${v}" =~ ^[0-9]+$ ]] && P_COLS="${v}" ;;
      ROWS) [[ "${v}" =~ ^[0-9]+$ ]] && P_ROWS="${v}" ;;
    esac
  done <<<"${txt}"
  # fallback: /sys/class/graphics/fb0/virtual_size contiene "1920,1080"
  if [[ -z "${P_XRES}" && "${txt}" =~ ^([0-9]+),([0-9]+) ]]; then
    P_XRES="${BASH_REMATCH[1]}"
    P_YRES="${BASH_REMATCH[2]}"
  fi
  if [[ -n "${P_XRES}" && -n "${P_YRES}" && -z "${P_COLS}" ]]; then
    local g=""
    g="$(grid_from_res "${P_XRES}x${P_YRES}" 2>/dev/null || true)"
    [[ -n "${g}" ]] && { P_COLS="${g%x*}"; P_ROWS="${g#*x}"; }
  fi
  [[ -n "${P_COLS}" && -n "${P_ROWS}" ]]
}

# Butta il fingerprint del ferro: la live cambia chiave a ogni avvio (ed e' giusto
# cosi'), altrimenti ssh si ferma con "REMOTE HOST IDENTIFICATION HAS CHANGED".
# Con porta diversa da 22 ssh memorizza la voce come "[host]:porta".
forget_host_key() {
  local bersaglio out rc
  [[ -n "${host}" ]] || return 0
  if [[ "${port}" == "22" ]]; then
    bersaglio="${host}"
  else
    bersaglio="[${host}]:${port}"
  fi
  out="$(ssh-keygen -R "${bersaglio}" 2>&1)"
  rc=$?
  log "chiave host ${bersaglio}: rc=${rc} $(printf '%s' "${out}" | tr '\n' '|')"
  return 0
}

# Sonda il ferro via SSH e legge la griglia vera della TUI.
probe_remote() {
  local out rc ap=""
  # Prima di tutto: la chiave vecchia del ferro va buttata (Alby, 10 nov 2026).
  forget_host_key
  local -a opts=(-o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=1)
  local -a envs=()
  local remote_probe='cat /run/quelo-menu-layout 2>/dev/null || cat /sys/class/graphics/fb0/virtual_size 2>/dev/null'
  P_XRES=""; P_YRES=""; P_COLS=""; P_ROWS=""; PROBE_OK=0; PROBE_ERR=""
  if [[ -n "${password}" ]]; then
    ap="$(askpass_setup 2>/dev/null || true)"
    if [[ -n "${ap}" ]]; then
      envs=(SSH_ASKPASS="${ap}" SSH_ASKPASS_REQUIRE=force QUELO_SSH_PW="${password}")
      opts+=(-o PubkeyAuthentication=no -o PreferredAuthentications=password)
    else
      opts+=(-o BatchMode=yes)
    fi
  else
    opts+=(-o BatchMode=yes)
  fi
  out="$(env "${envs[@]}" ssh "${opts[@]}" -p "${port}" "${user}@${host}" "${remote_probe}" 2>&1)"
  rc=$?
  if (( rc != 0 )); then
    PROBE_ERR="$(printf '%s' "${out}" | head -3 | tr '\n' ' ')"
    log "sonda ${host}: FALLITA rc=${rc} (${PROBE_ERR})"
    return 1
  fi
  if ! printf '%s\n' "${out}" | parse_layout_text; then
    PROBE_ERR="layout/virtual_size non leggibile"
    log "sonda ${host}: FALLITA - ${PROBE_ERR}"
    return 1
  fi
  PROBE_OK=1
  log "sonda ${host}: schermo ${P_XRES}x${P_YRES} griglia ${P_COLS}x${P_ROWS}"
  return 0
}

validate() {
  [[ -n "${host}" ]] || die "host mancante (--host oppure GUI)"
  [[ "${host}" =~ ^[A-Za-z0-9._:-]+$ ]] || die "host non valido: ${host}"
  if ! [[ "${port}" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then
    die "porta non valida: ${port}"
  fi
  [[ "${user}" =~ ^[a-z_][a-z0-9._-]*$ ]] || die "utente non valido: ${user}"
  if ! [[ "${size}" =~ ^[0-9]+$ ]] || (( size < 5 || size > 40 )); then
    die "dimensione font non valida: ${size}"
  fi
  [[ -n "${font}" ]] || die "famiglia font mancante"
  if [[ -n "${geom}" && ! "${geom}" =~ ^[0-9]+x[0-9]+$ ]]; then
    die "geometria non valida: ${geom} (es. 240x77)"
  fi
  [[ "${fullscreen}" == y || "${fullscreen}" == n ]] || die "--fullscreen vuole y o n"
  case "${remote_cmd}" in
    *$'\n'* | *'"'* | *"'"* | *\\*)
      die "comando remoto: niente virgolette, apostrofi o backslash" ;;
  esac
  return 0
}

# Se so la risoluzione del suo schermo e non è fullscreen e non c'è geometria:
# imposto la geometria pari alla griglia della console (specchio 1:1).
GRID_NOTE=""
apply_auto_geom() {
  local g=""
  g="$(grid_from_res "${ferro_res}" 2>/dev/null || true)"
  if [[ -n "${g}" ]]; then
    GRID_NOTE="griglia della sua console: ${g} (da ${ferro_res})"
    if [[ -z "${geom}" && "${fullscreen}" == n ]]; then
      geom="${g}"
      log "geometria calcolata da ${ferro_res}: ${geom}"
    fi
  else
    GRID_NOTE=""
  fi
  return 0
}

ARGS=()
build_args() {
  ARGS=(-ti vt340
        -xrm "XTerm*maxGraphicSize: ${MAXGRAPHIC}"
        -fa "${font}" -fs "${size}"
        -T "Quelo remote - ${host}")
  [[ -n "${geom}" ]] && ARGS+=(-geometry "${geom}")
  [[ "${fullscreen}" == y ]] && ARGS+=(-fullscreen)
  ARGS+=(-e ssh -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=1 -p "${port}" -t "${user}@${host}")
  [[ -n "${remote_cmd}" ]] && ARGS+=("${remote_cmd}")
  return 0
}

show_command() {
  printf '%q ' xterm "${ARGS[@]}"
  printf '\n'
}

summary() {
  {
    printf 'Sessione verso %s@%s (porta %s)\n' "${user}" "${host}" "${port}"
    [[ -n "${GRID_NOTE}" ]] && printf '%s\n' "${GRID_NOTE}"
    printf 'Questa finestra: font %s %s' "${font}" "${size}"
    if [[ -n "${geom}" ]]; then
      printf ', geometria %s\n' "${geom}"
    elif [[ "${fullscreen}" == y ]]; then
      printf ', schermo intero\n'
    else
      printf ', geometria automatica\n'
    fi
    printf 'Comando remoto: %s\n' "${remote_cmd:-<nessuno>}"
    printf '\n%s' "$(sixel_state_line)"
  }
}

# Anteprima locale: stessa finestra, ma mostra la griglia reale invece di ssh.
preview_local() {
  local -a pargs=()
  local a
  for a in "${ARGS[@]}"; do
    [[ "${a}" == "-e" ]] && break
    pargs+=("${a}")
  done
  pargs+=(-e bash -c 'printf "Griglia di questa finestra (righe colonne): "; stty size; printf "\nPremi Invio per chiudere..."; read -r _')
  xterm "${pargs[@]}" || true
}

launch() {
  local ap=""
  save_conf
  # Anche qui: se si aggancia senza sonda, la chiave vecchia resta e ssh rifiuta.
  forget_host_key
  log "avvio: $(show_command)"
  if [[ -n "${password}" ]]; then
    ap="$(askpass_setup 2>/dev/null || true)"
    if [[ -n "${ap}" ]]; then
      export SSH_ASKPASS="${ap}" SSH_ASKPASS_REQUIRE=force QUELO_SSH_PW="${password}"
    fi
  fi
  xterm "${ARGS[@]}" &
  disown 2>/dev/null || true
  unset QUELO_SSH_PW
  return 0
}

xml_escape() {
  local s="$1"
  s="${s//&/&amp;}"
  s="${s//</&lt;}"
  s="${s//>/&gt;}"
  printf '%s' "${s}"
}

validate_min() {
  [[ -n "${host}" ]] || die "host mancante"
  [[ "${host}" =~ ^[A-Za-z0-9._:-]+$ ]] || die "host non valido: ${host}"
  if ! [[ "${port}" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then
    die "porta non valida: ${port}"
  fi
  [[ "${user}" =~ ^[a-z_][a-z0-9._-]*$ ]] || die "utente non valido: ${user}"
  return 0
}

gui_connect() {
  local out txt
  local -a f=()
  txt="$(printf 'Indirizzo del ferro e password di root.\nPorta 22 e utente root sono fissi.')"
  out="$(zenity --forms --title="Quelo remote - connetti" --ok-label="Connetti" \
    --text="$(xml_escape "${txt}")" \
    --add-entry="Indirizzo del ferro (IP o nome)" \
    --add-password="Password di root" \
    --add-combo="Prima di collegarmi" \
    --combo-values="Collega subito|Mostra la prova locale" \
    --separator=$'\x1f')" || return 1
  IFS=$'\x1f' read -r -a f <<<"${out}"
  [[ -n "${f[0]:-}" ]] && host="${f[0]}"
  password="${f[1]:-}"
  case "${f[2]:-}" in
    *prova*) PREVIEW=y ;;
    *) PREVIEW=n ;;
  esac
  return 0
}

gui_probe_failed() {
  local txt
  txt="$(printf 'Non riesco a leggere la risoluzione dal ferro.\n%s\n\nInseriscila a mano (o controlla che sia accesa e raggiungibile).' "${PROBE_ERR:-sonda fallita}")"
  zenity --warning --title="Quelo remote" --text="$(xml_escape "${txt}")" 2>/dev/null || true
  gui_form
}

gui_options() {
  local sw my_w my_h ff grid txt sel
  local -a r=()
  sw="$(screen_size 2>/dev/null || true)"
  [[ -n "${sw}" ]] || sw="${P_XRES}x${P_YRES}"
  my_w="${sw%x*}"
  my_h="${sw#*x}"
  if ! [[ "${my_w}" =~ ^[0-9]+$ && "${my_h}" =~ ^[0-9]+$ ]]; then
    my_w="${P_XRES}"
    my_h="${P_YRES}"
  fi
  grid="${P_COLS}x${P_ROWS}"
  ff="$(fit_font_for_grid "${P_COLS}" "${P_ROWS}" "$(( my_w - 16 ))" "$(( my_h - 48 ))" 2>/dev/null || true)"
  txt="$(printf 'Il suo schermo: %sx%s - griglia della console: %s\nIl tuo schermo: %s\n\nCome apriamo la finestra?' \
    "${P_XRES:-?}" "${P_YRES:-?}" "${grid}" "${sw}")"
  if [[ -n "${ff}" ]]; then
    r+=(TRUE "esatta" "Griglia esatta ${grid} - font ${ff} (specchio 1:1)")
    r+=(FALSE "intero" "Schermo intero - font ${ff}")
  else
    r+=(FALSE "intero" "Schermo intero - font 10 (griglia da verificare)")
  fi
  r+=(FALSE "custom" "Personalizza font/geometria...")
  sel="$(zenity --list --radiolist --title="Quelo remote - dimensione" \
    --text="$(xml_escape "${txt}")" \
    --column="" --column="Codice" --column="Opzione" \
    --hide-column=2 --print-column=2 \
    "${r[@]}" --ok-label="Apri" --cancel-label="Annulla")" || return 1
  case "${sel}" in
    esatta) geom="${grid}"; fullscreen=n; size="${ff}" ;;
    intero) geom=""; fullscreen=y; size="${ff:-10}" ;;
    custom) gui_form || return 1 ;;
    *) return 1 ;;
  esac
  ferro_res="${P_XRES}x${P_YRES}"
  return 0
}

gui_form() {
  local out combo txt
  local -a f=()
  combo="Sì|No"
  [[ "${fullscreen}" == n ]] && combo="No|Sì"
  txt="$(printf 'Compila i campi (tra [ ] il valore usato se lasci vuoto).\n%s' "$(sixel_state_line)")"
  out="$(zenity --forms --title="Quelo remote - client" --text="$(xml_escape "${txt}")" \
    --add-entry="Host / IP (obbligatorio)" \
    --add-entry="Porta SSH [${port}]" \
    --add-entry="Utente SSH [${user}]" \
    --add-entry="Comando remoto [${remote_cmd}]" \
    --add-entry="Font [${font}]" \
    --add-entry="Dimensione font [${size}]" \
    --add-entry="Geometria [${geom:-auto}] - es. 240x77" \
    --add-entry="Schermo del suo PC [${ferro_res:-non so}] - es. 1920x1080" \
    --add-combo="Schermo intero" --combo-values="${combo}" \
    --separator=$'\x1f')" || return 1
  IFS=$'\x1f' read -r -a f <<<"${out}"
  [[ -n "${f[0]:-}" ]] && host="${f[0]}"
  [[ -n "${f[1]:-}" ]] && port="${f[1]}"
  [[ -n "${f[2]:-}" ]] && user="${f[2]}"
  [[ -n "${f[3]:-}" ]] && remote_cmd="${f[3]}"
  [[ -n "${f[4]:-}" ]] && font="${f[4]}"
  [[ -n "${f[5]:-}" ]] && size="${f[5]}"
  [[ -n "${f[6]:-}" ]] && geom="${f[6]}"
  [[ -n "${f[7]:-}" ]] && ferro_res="${f[7]}"
  case "${f[8]:-}" in
    Sì|Si|sì|si|y|Y) fullscreen=y ;;
    No|no|n|N) fullscreen=n ;;
  esac
  return 0
}

run_gui() {
  local txt cmd
  if [[ -n "${host}" ]] && (( ! HOST_FROM_CLI )); then
    if ! password="$(zenity --entry --hide-text --title="Quelo remote" \
        --ok-label="Connetti" --cancel-label="Cambia indirizzo" \
        --text="$(xml_escape "Connetti a root@${host} (porta ${port})")")"; then
      gui_connect || exit 0
    fi
    PREVIEW=n
  else
    gui_connect || exit 0
  fi
  validate_min
  if probe_remote; then
    gui_options || exit 0
  else
    gui_probe_failed || exit 0
  fi
  validate
  apply_auto_geom
  build_args
  cmd="$(show_command)"
  if (( ! ASSUME_YES )); then
    txt="$(printf '%s\n\n%s\n\nApro la finestra?' "$(summary)" "${cmd}")"
    if ! zenity --question --title="Quelo remote - conferma" --ok-label="Apri" \
      --cancel-label="Annulla" --text="$(xml_escape "${txt}")"; then
      if command -v xclip >/dev/null 2>&1 && printf '%s' "${cmd}" | xclip -selection clipboard 2>/dev/null; then
        zenity --info --title="Quelo remote" --text="Comando copiato negli appunti." 2>/dev/null || true
      fi
      exit 0
    fi
  fi
  if [[ "${PREVIEW}" == y ]]; then
    preview_local
  fi
  launch
}

run_text() {
  local v
  printf 'Quelo remote - parametri (Invio = valore tra parentesi)\n'
  read -r -p "Host/IP [${host}]: " v; [[ -n "${v}" ]] && host="${v}"
  read -r -p "Porta SSH [${port}]: " v; [[ -n "${v}" ]] && port="${v}"
  read -r -p "Utente SSH [${user}]: " v; [[ -n "${v}" ]] && user="${v}"
  read -r -p "Comando remoto [${remote_cmd}]: " v; [[ -n "${v}" ]] && remote_cmd="${v}"
  read -r -p "Font [${font}]: " v; [[ -n "${v}" ]] && font="${v}"
  read -r -p "Dimensione font [${size}]: " v; [[ -n "${v}" ]] && size="${v}"
  read -r -p "Geometria [${geom:-auto}] (es. 240x77): " v; [[ -n "${v}" ]] && geom="${v}"
  read -r -p "Schermo del suo PC [${ferro_res:-non so}] (es. 1920x1080): " v; [[ -n "${v}" ]] && ferro_res="${v}"
  read -r -p "Schermo intero y/n [${fullscreen}]: " v; [[ -n "${v}" ]] && fullscreen="${v}"
  validate
  apply_auto_geom
  build_args
  printf '\n'
  summary
  printf '\n\nComando:\n'
  show_command
  printf '\n'
  read -r -p "Avviare? [S/n] " v
  case "${v}" in n|N) exit 0 ;; esac
  launch
}

HOST_FROM_CLI=0
load_conf

while (($#)); do
  case "$1" in
    --host) host="${2:-}"; HOST_FROM_CLI=1; shift 2 ;;
    --port) port="${2:-}"; shift 2 ;;
    --user) user="${2:-}"; shift 2 ;;
    --remote-cmd) remote_cmd="${2:-}"; shift 2 ;;
    --font) font="${2:-}"; shift 2 ;;
    --size) size="${2:-}"; shift 2 ;;
    --geom) geom="${2:-}"; shift 2 ;;
    --ferro-res) ferro_res="${2:-}"; shift 2 ;;
    --fullscreen) fullscreen="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --yes) ASSUME_YES=1; shift ;;
    --password) password="${2:-}"; shift 2 ;;
    --probe-only) PROBE_ONLY=1; shift ;;
    --parse-layout) PARSE_LAYOUT="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "opzione sconosciuta: $1 (usa --help)" ;;
  esac
done

main() {
  if [[ -n "${PARSE_LAYOUT}" ]]; then
    if parse_layout_text <"${PARSE_LAYOUT}"; then
      printf 'XRES=%s YRES=%s COLS=%s ROWS=%s\n' "${P_XRES}" "${P_YRES}" "${P_COLS}" "${P_ROWS}"
      exit 0
    fi
    die "layout non leggibile: ${PARSE_LAYOUT}"
  fi
  if (( PROBE_ONLY )); then
    validate_min
    probe_remote || die "sonda fallita: ${PROBE_ERR}"
    printf 'XRES=%s YRES=%s COLS=%s ROWS=%s\n' "${P_XRES}" "${P_YRES}" "${P_COLS}" "${P_ROWS}"
    exit 0
  fi
  if (( DRY )); then
    validate
    apply_auto_geom
    build_args
    show_command
    exit 0
  fi
  command -v xterm >/dev/null 2>&1 || die "xterm non installato"
  # GUI: se c'e' la finestra Tk (quelo-remote-gui.py, accanto a questo script)
  # si usa quella — resta aperta, mostra il log, permette di staccare e di
  # cambiare dimensione senza rifare tutto. Altrimenti la vecchia catena
  # zenity; senza ambiente grafico si va da terminale.
  gui_py="${QUELO_REMOTE_GUI:-${SCRIPT_DIR}/quelo-remote-gui.py}"
  if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" && -r "${gui_py}" ]] \
     && python3 -c 'import tkinter' >/dev/null 2>&1; then
    exec python3 "${gui_py}"
  fi
  if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command -v zenity >/dev/null 2>&1; then
    run_gui
  else
    run_text
  fi
}

main



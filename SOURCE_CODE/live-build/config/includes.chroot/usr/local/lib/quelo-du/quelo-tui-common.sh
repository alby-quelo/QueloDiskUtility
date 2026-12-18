# Quelo Disk Utility Trixie — primitive TUI su console.
# I/O: printf su /dev/tty (scrittura) e read da /dev/tty (lettura), due aperture
# separate. Stesso principio della versione per sid, codice Trixie.

# I/O su tty1 (servizio systemd TTYPath). read su fd 0 dopo exec, così bash -n1
# mette il terminale in raw. Redirect da /dev/tty lascia ICANON acceso.

: "${OUT:=/dev/tty1}"
: "${LAYOUT_FILE:=/run/quelo-menu-layout}"
: "${BG_DONE:=/run/quelo-bg-done}"
: "${SHOW_LOGO:=/usr/local/bin/quelo-show-logo}"
: "${REDRAW_DESKTOP:=/usr/local/bin/quelo-redraw-desktop}"
: "${SETUP_DISPLAY:=/usr/local/bin/quelo-setup-display}"

QUELO_GOTO_MAIN=0
QUELO_STTY_SAVED=""
: "${QUELO_NAV_FILE:=/run/quelo-du/tui-nav}"
: "${QUELO_STATUS_ROW_FILE:=/run/quelo-du/tui-status-row}"
: "${QUELO_BUSY_PID_FILE:=/run/quelo-du/tui-busy-pid}"
: "${QUELO_BUSY_ROW_FILE:=/run/quelo-du/tui-busy-row}"
: "${QUELO_WORK_PID_FILE:=/run/quelo-du/tui-work-pid}"
: "${QUELO_WORK_ROW_FILE:=/run/quelo-du/tui-work-row}"
QUELO_CLEAR_SEQ=""
QUELO_CLEAR_KEY=""

# list_pick/menu_pick girano in $() (subshell): flag e righe in file visibili al padre.
quelo_status_row_write() {
  mkdir -p /run/quelo-du 2>/dev/null || true
  printf '%s' "${1}" >"${QUELO_STATUS_ROW_FILE}"
}

quelo_status_row_read() {
  local row
  row="$(cat "${QUELO_STATUS_ROW_FILE}" 2>/dev/null || true)"
  [[ -n "${row}" && "${row}" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "${row}"
}

quelo_busy_pid_write() {
  mkdir -p /run/quelo-du 2>/dev/null || true
  printf '%s' "${1}" >"${QUELO_BUSY_PID_FILE}"
}

quelo_busy_row_write() {
  mkdir -p /run/quelo-du 2>/dev/null || true
  printf '%s' "${1}" >"${QUELO_BUSY_ROW_FILE}"
}

quelo_busy_pid_read() {
  local p
  p="$(cat "${QUELO_BUSY_PID_FILE}" 2>/dev/null || true)"
  [[ -n "${p}" && "${p}" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "${p}"
}

quelo_busy_row_read() {
  local row
  row="$(cat "${QUELO_BUSY_ROW_FILE}" 2>/dev/null || true)"
  [[ -n "${row}" && "${row}" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "${row}"
}

quelo_work_pid_write() {
  mkdir -p /run/quelo-du 2>/dev/null || true
  printf '%s' "${1}" >"${QUELO_WORK_PID_FILE}"
}

quelo_work_row_write() {
  mkdir -p /run/quelo-du 2>/dev/null || true
  printf '%s' "${1}" >"${QUELO_WORK_ROW_FILE}"
}

quelo_work_pid_read() {
  local p
  p="$(cat "${QUELO_WORK_PID_FILE}" 2>/dev/null || true)"
  [[ -n "${p}" && "${p}" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "${p}"
}

quelo_work_row_read() {
  local row
  row="$(cat "${QUELO_WORK_ROW_FILE}" 2>/dev/null || true)"
  [[ -n "${row}" && "${row}" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "${row}"
}

quelo_nav_write() {
  mkdir -p /run/quelo-du 2>/dev/null || true
  printf '%s' "${1}" >"${QUELO_NAV_FILE}"
}

quelo_nav() {
  cat "${QUELO_NAV_FILE}" 2>/dev/null || printf '%s' ok
}

quelo_tty_bind() {
  # Sotto il supervisore (quelo-session) il terminale della TUI e' il pty
  # indicato in QUELO_TUI_OUT: NON va scavalcato con /dev/tty1, altrimenti la
  # TUI scrive direttamente sulla console, chiude il lato slave del pty e il
  # supervisore esce dal suo ciclo (remote mai agganciabile,
  # tastiera locale persa, /run/quelo-du/remote.sock in ascolto a vuoto).
  if [[ -n "${QUELO_TUI_OUT:-}" && -c "${QUELO_TUI_OUT}" ]]; then
    OUT="${QUELO_TUI_OUT}"
  elif [[ -c /dev/tty1 && -r /dev/tty1 ]]; then
    OUT=/dev/tty1
  elif [[ -c /dev/tty && -r /dev/tty ]]; then
    OUT=/dev/tty
  fi
  exec <"${OUT}" >"${OUT}"
}

quelo_tty_save() {
  QUELO_STTY_SAVED="$(stty -g 2>/dev/null || stty -F "${OUT}" -g 2>/dev/null || true)"
}

quelo_tty_restore() {
  if declare -F quelo_footer_stop >/dev/null 2>&1; then
    quelo_footer_stop
  fi
  if [[ -n "${QUELO_STTY_SAVED}" ]]; then
    stty "${QUELO_STTY_SAVED}" 2>/dev/null || stty -F "${OUT}" "${QUELO_STTY_SAVED}" 2>/dev/null || true
  fi
  quelo_wrap_on
  quelo_palette_reset
}

# A-capo automatico spento finché la TUI comanda il terminale: una scrittura
# che sfonda il margine destro si ferma sul bordo invece di proseguire sulla
# riga sotto, dove dipingerebbe di nero il logo (bande su Quelo). Nella TUI
# nessuno si affida al wrap: ogni riga è posizionata a mano.
# Va riacceso quando il terminale torna all'utente: shell, uscita dalla TUI.
quelo_wrap_off() {
  printf '\033[?7l' >"${OUT}" 2>/dev/null || true
}

quelo_wrap_on() {
  printf '\033[?7h' >"${OUT}" 2>/dev/null || true
}

quelo_tty_raw() {
  stty -icanon -echo -ixon min 1 time 0 2>/dev/null \
    || stty -F "${OUT}" -icanon -echo -ixon min 1 time 0 2>/dev/null \
    || true
  quelo_wrap_off
}

quelo_tty_cooked() {
  stty icanon echo 2>/dev/null || stty -F "${OUT}" icanon echo 2>/dev/null || true
}

quelo_tty_drain() {
  local junk
  # Svuota SOLO i tasti gia' in coda, senza attendere: con la vecchia lettura
  # -t 0.2 ogni Invio/ESC costava 0,2 s e "mangiava" i tasti digitati subito
  # dopo (bug CLONA: Enter sul campo Nome e i primi caratteri sparivano).
  # -t 0.01: consuma davvero (con -t 0 bash controlla soltanto e non legge,
  # quindi il ciclo non finirebbe mai) e al massimo costa 10 ms a vuoto.
  while IFS= read -r -n1 -s -d '' -t 0.01 junk; do
    :
  done
}

quelo_console_text_clear() {
  printf '\033[2J\033[H\033[0m\033[?7l' >"${OUT}"
}

quelo_tty_init() {
  quelo_tty_bind
  quelo_tty_save
  quelo_tty_raw
  quelo_wrap_off
  quelo_palette_erba
  quelo_tty_drain
  if declare -F quelo_footer_start >/dev/null 2>&1; then
    quelo_footer_start
  fi
  # Non \033[2J: su fbcon cancella il logo già dipinto.
}

# Palette Quelo TUI (uniforme su tutte le schermate)
C_MENU=$'\033[2;32m'       # verde tenue — voci selezionabili / 2.4 GHz
C_MENU_SEL=$'\033[1;32m'    # verde brillante — voce selezionata
C_TEXT=$'\033[1;37m'        # bianco — testo da leggere / altre bande
C_HINT=$'\033[37m'          # grigio chiaro — legende / 5 GHz
C_ALARM=$'\033[1;91m'       # rosso molto brillante — allarmi
C_YELLOW=$'\033[1;33m'     # giallo — avvisi / invito azione
C_TITLE=$'\033[1;94m'       # blu brillante — titolo pagina
C_AZZURRO=$'\033[1;96m'     # azzurro — esito APPLICA (distinto dal blu titolo)
C_ROSA=$'\033[1;95m'        # rosa (magenta brillante) — dati di sola lettura (spazio libero)
C_RESET=$'\033[0m'

# Verde erba per la parte fatta delle barre. La tavolozza della console non ce
# l'ha: il «verde brillante» del kernel è un menta pallido (85,255,85) e con i
# codici colore non si scurisce. Si ridefinisce UNA tinta della tavolozza — il
# ciano, che in tutto il progetto non usa nessuno — così menu, voce selezionata
# e avvisi restano identici.
QUELO_ERBA_RGB="3ecf3e"     # 62,207,62 — erba viva
C_ERBA=$'\033[36m'          # parte fatta della barra (ciano ridefinito)
C_BINARIO=$'\033[1;30m'     # binario della barra: nero in grassetto = 85,85,85

# =============================================================================
# LINGUE (catalogo bash).
# I file di lingua NON si eseguono: si leggono riga per riga e si accettano
# solo le righe T_CHIAVE="valore". Un dizionario preso da GitHub, cosi', non
# puo' eseguire codice sulla macchina.
#   it.sh = BASE (ogni chiave deve esistere qui) ; en.sh = SOPRA (le tradotte).
# Chiave non tradotta -> resta l'italiano: fallback naturale, mai un errore.
# =============================================================================
QUELO_LANG_DIR="/usr/local/lib/quelo-du/lang"
QUELO_LANG_FILE_RUN="/run/quelo-du/lingua"
QUELO_LANG_CONF_NAME="locale.conf"   # su QUELO-DATA: config/locale.conf
QUELO_LANG="it"

# Legge UN file di lingua e definisce solo le variabili T_* valide.
# Formato accettato: T_CHIAVE="valore" (niente altro sulla riga).
# Il valore viene COPIATO letteralmente: non si esegue e non si espande nulla,
# quindi un dizionario esterno non puo' far girare codice.
quelo_lang_read_file() {
  local f="$1" line name val
  [[ -r "${f}" ]] || return 0
  while IFS= read -r line; do
    [[ "${line}" == T_*=* ]] || continue
    name="${line%%=*}"
    val="${line#*=}"
    [[ "${name}" =~ ^T_[A-Z0-9_]+$ ]] || continue
    [[ "${val}" == \"*\" && ${#val} -ge 2 ]] || continue
    val="${val:1:${#val}-2}"
    # Doppio apice interno = riga malformata: si scarta.
    [[ "${val}" == *'"'* ]] && continue
    printf -v "${name}" '%s' "${val}"
  done <"${f}"
  return 0
}

# Carica il catalogo: prima la base italiana, poi la lingua scelta (se c'e').
quelo_lang_load() {
  local code="${1:-it}"
  [[ "${code}" =~ ^[a-z]{2}$ ]] || code="it"
  quelo_lang_read_file "${QUELO_LANG_DIR}/it.sh"
  if [[ "${code}" != "it" && -r "${QUELO_LANG_DIR}/${code}.sh" ]]; then
    quelo_lang_read_file "${QUELO_LANG_DIR}/${code}.sh"
  else
    code="it"
  fi
  QUELO_LANG="${code}"
  export QUELO_LANG
  # La legenda universale segue la lingua (T_NAV_LEGEND); se manca
  # resta quella italiana di default.
  QUELO_NAV_LEGEND="${T_NAV_LEGEND:-${QUELO_NAV_LEGEND_DEF}}"
  export QUELO_NAV_LEGEND
  # Il footer gira in un sottoprocesso avviato al tty_init: conserva la copia
  # dei testi del momento del fork. Dopo un cambio lingua va riavviato,
  # altrimenti continua a disegnare nella lingua vecchia.
  # Solo nel processo principale: qui il footer e' gia' attivo.
  if declare -F quelo_footer_start >/dev/null 2>&1 \
    && [[ "${QUELO_FOOTER_ACTIVE:-0}" == "1" ]]; then
    quelo_footer_start
  fi
  return 0
}

# Codici lingua disponibili in lang/ (it sempre per primo, poi A-Z).
quelo_lang_available() {
  local f code
  local -a rest=()
  printf '%s\n' it
  for f in "${QUELO_LANG_DIR}"/*.sh; do
    [[ -r "${f}" ]] || continue
    code="$(basename "${f}" .sh)"
    [[ "${code}" =~ ^[a-z]{2}$ ]] || continue
    [[ "${code}" == "it" ]] || rest+=("${code}")
  done
  (( ${#rest[@]} )) || return 0
  printf '%s\n' "${rest[@]}" | LC_ALL=C sort
}

# Nome nativo della lingua (T_LANG_NAME del suo file), senza caricarla.
quelo_lang_name_of() {
  local code="$1" f name=""
  f="${QUELO_LANG_DIR}/${code}.sh"
  if [[ -r "${f}" ]]; then
    name="$(sed -n 's/^T_LANG_NAME="\([^"]*\)"$/\1/p' "${f}" 2>/dev/null | head -n1)"
  fi
  [[ -n "${name}" ]] || name="${code}"
  printf '%s' "${name}"
}

# --- Persistenza: /run/quelo-du/lingua (sessione) + QUELO-DATA/config/locale.conf ---
quelo_lang_conf_path() {
  printf '%s' "${DATA_MNT:-/media/quelo-du-data}/config/${QUELO_LANG_CONF_NAME}"
}

# Lingua in vigore: QUELO-DATA, poi /run, poi "it".
quelo_lang_get() {
  local f code=""
  for f in "$(quelo_lang_conf_path)" "${QUELO_LANG_FILE_RUN}"; do
    [[ -r "${f}" ]] || continue
    code="$(sed -n 's/^lingua=\([a-z][a-z]\)$/\1/p' "${f}" 2>/dev/null | head -n1)"
    [[ -n "${code}" ]] && break
  done
  [[ -n "${code}" ]] || code="it"
  printf '%s' "${code}"
}

# Scrive chiave=valore in un file, mantenendo le altre chiavi (upsert).
quelo_conf_set() {
  local f="$1" k="$2" v="$3" tmp
  tmp="$(mktemp "${f}.XXXXXX" 2>/dev/null)" || return 1
  if [[ -r "${f}" ]]; then
    grep -v "^${k}=" "${f}" >"${tmp}" 2>/dev/null || true
  fi
  if ! printf '%s=%s\n' "${k}" "${v}" >>"${tmp}"; then
    rm -f "${tmp}"
    return 1
  fi
  if ! mv -f "${tmp}" "${f}"; then
    rm -f "${tmp}"
    return 1
  fi
  return 0
}

# Legge chiave=valore da un file di configurazione (vuoto se manca).
quelo_conf_get() {
  local f="$1" k="$2" v=""
  [[ -r "${f}" ]] || return 0
  v="$(sed -n "s/^${k}=//p" "${f}" 2>/dev/null | head -n1)"
  printf '%s' "${v}"
}

# Lingua della sessione in /run (vive in RAM: c'e' sempre).
quelo_lang_set_run() {
  local code="$1"
  mkdir -p "$(dirname "${QUELO_LANG_FILE_RUN}")" 2>/dev/null || true
  if printf 'lingua=%s\n' "${code}" >"${QUELO_LANG_FILE_RUN}" 2>/dev/null; then
    logger -t quelo-locale "lingua=${code} in ${QUELO_LANG_FILE_RUN} (sessione)" 2>/dev/null || true
    return 0
  fi
  logger -t quelo-locale "ERRORE: non scrivo ${QUELO_LANG_FILE_RUN} (lingua=${code})" 2>/dev/null || true
  return 1
}

# Lingua in persistenza su QUELO-DATA (config/locale.conf).
quelo_lang_persist() {
  local code="$1" f dir
  f="$(quelo_lang_conf_path)"
  dir="$(dirname "${f}")"
  if [[ ! -d "${dir}" ]]; then
    logger -t quelo-locale "persistenza lingua: ${dir} assente, salto (lingua=${code})" 2>/dev/null || true
    return 1
  fi
  if [[ -r "${f}" ]] && grep -qx "lingua=${code}" "${f}" 2>/dev/null; then
    return 0
  fi
  if quelo_conf_set "${f}" lingua "${code}"; then
    logger -t quelo-locale "lingua=${code} salvata in ${f}" 2>/dev/null || true
    return 0
  fi
  logger -t quelo-locale "ERRORE: lingua=${code} NON salvata in ${f}" 2>/dev/null || true
  return 1
}

# Codice locale per i messaggi: italiano -> it_IT.UTF-8, tutto il resto ->
# en_US.UTF-8. Entrambi i locale
# sono generati in build dal hook 0050-quelo-locale-it.
quelo_locale_code_for() {
  case "${1:-it}" in
    it) printf 'it_IT.UTF-8' ;;
    *) printf 'en_US.UTF-8' ;;
  esac
}

# Lingua dei MESSAGGI su tutte le tty:
#  - env del processo TUI: la ereditano i figli (mc, tar, rsync, restic);
#  - /etc/default/locale: lo leggono login/shell di ogni tty.
# LC_ALL va tolto: se resta vince su tutto (la build lo scrive a it_IT.UTF-8).
quelo_locale_apply() {
  local code="${1:-it}" loc f
  loc="$(quelo_locale_code_for "${code}")"
  export LANG="${loc}"
  export LC_MESSAGES="${loc}"
  export LC_COLLATE=C LC_NUMERIC=C LC_TIME=C
  unset LC_ALL
  f="/etc/default/locale"
  [[ -w "$(dirname "${f}")" ]] || return 0
  if printf 'LANG=%s\nLC_MESSAGES=%s\n' "${loc}" "${loc}" >"${f}" 2>/dev/null; then
    logger -t quelo-locale "locale=${loc} in ${f} (tutte le tty)" 2>/dev/null || true
    return 0
  fi
  logger -t quelo-locale "ERRORE: non scrivo ${f} (locale=${loc})" 2>/dev/null || true
  return 1
}

# Applica una lingua: /run + persistenza (se c'e' QUELO-DATA) + catalogo.
quelo_lang_apply() {
  local code="$1"
  quelo_lang_set_run "${code}"
  quelo_lang_persist "${code}" || true
  quelo_lang_load "${code}"
  # Lingua dei messaggi su tutte le tty (env dei figli + /etc/default/locale).
  quelo_locale_apply "${code}" || true
  return 0
}

# Sostituisce i segnaposto @NOME@ nei testi tradotti: il catalogo non puo' contenere
# $, quindi i valori dinamici (es. la label QUELO-DATA) si passano come NOME=valore.
quelo_fmt() {
  local s="$1" kv
  shift
  for kv in "$@"; do
    s="${s//@${kv%%=*}@/${kv#*=}}"
  done
  printf '%s' "${s}"
}

# Formato della data per un fuso: decide la REGIONE, non la lingua (in inglese il
# Regno Unito usa giorno/mese/anno e gli USA mese/giorno/anno; Cina/Giappone/Corea
# anno-mese-giorno). DMY = giorno/mese/anno (default), MDY = mese/giorno/anno,
# YMD = anno-mese-giorno. Sta qui e non dentro la pagina [L] perche' la usa anche
# il FOOTER, che e' un processo a parte.
quelo_loc_date_kind() {
  case "${1:-}" in
    America/New_York | America/Chicago | America/Denver | America/Los_Angeles | Asia/Manila) printf 'MDY' ;;
    Asia/Shanghai | Asia/Hong_Kong | Asia/Seoul | Asia/Tokyo | America/Toronto) printf 'YMD' ;;
    *) printf 'DMY' ;;
  esac
}

# Stacca la sessione remota, se agganciata: stop-remote fa solo il DETACH al
# supervisore -> tastiera all'utente della macchina, TUI dov'e', client chiuso (EOF).
# Va chiamata quando la rete sta per cadere o e' appena caduta: il comando
# remoto passa dall'ssh, che senza rete non arriva piu' — ma questo gira SULLA
# macchina, quindi funziona lo stesso. Se nessun client e' agganciato non fa nulla.
# Vero se c'e' almeno un indirizzo globale (non loopback). Riprova per qualche
# istante: dopo l'applicazione di un profilo la rete puo' metterci un attimo a
# salire (DHCP). Serve a decidere se la sessione remota puo' restare agganciata.
# 40 tentativi x 0,5 s = 20 s: sulla macchina il DHCP lento puo' impiegare ~10 s,
# quindi con 8 s un profilo CON la stessa rete verrebbe staccato per sbaglio.
quelo_net_has_ip() {
  local i n="${QUELO_NET_PROBE_TRIES:-40}"
  for ((i = 0; i < n; i++)); do
    if ip -o addr show scope global 2>/dev/null \
        | awk '$2 != "" && $2 != "lo" { found = 1 } END { exit(found ? 0 : 1) }'; then
      return 0
    fi
    ((i + 1 < n)) && sleep 0.5
  done
  return 1
}

quelo_remote_detach() {
  local motivo="${1:-rete in discesa}"
  if ! command -v stop-remote >/dev/null 2>&1; then
    logger -t quelo-net "stop-remote assente: nessun detach (${motivo})" 2>/dev/null || true
    return 0
  fi
  # NIENTE $( ): se stop-remote si blocca, la sostituzione di comando lascia un
  # sottoprocesso bash APPESO CON TTY1 APERTO (stesso cmdline della TUI). Piu'
  # lettori su tty1 = tasti casuali e in ritardo, remote che non riaggancia.
  # timeout 3 mette un tetto; l'uscita non serve, va solo nel journal.
  timeout 3 stop-remote >/dev/null 2>&1 || true
  logger -t quelo-net "stop-remote (${motivo}): inviato (tetto 3s)" 2>/dev/null || true
  return 0
}

# Traduzione A VIDEO delle righe del motore quelo-du-create-data. Il file di log
# su disco resta in italiano (e' il materiale per l'assistenza): si traduce solo
# cio' che finisce sullo schermo. Solo quando la lingua e' EN: in italiano la
# riga torna identica, byte per byte. Serve una tabella a espansioni di parametro
# perche' molte righe hanno PIU' parti variabili (il meccanismo a segnaposto
# singolo @NOME@ non basterebbe). Il MOTORE non si tocca.
quelo_data_log_tr() {
  local ln="${1:-}" p="quelo-du-create-data: " rest b rc sha a d pr l part sec
  [[ "${QUELO_LANG:-it}" == "en" ]] || { printf '%s' "${ln}"; return 0; }
  case "${ln}" in
    "${p}avvio creazione") printf '%s' "${p}starting creation"; return 0 ;;
    "${p}già presente") printf '%s' "${p}already present"; return 0 ;;
    "FALLIMENTO") printf 'FAILED'; return 0 ;;
    "Dettaglio:") printf 'Detail:'; return 0 ;;
    "PERCHÉ: "*) printf 'WHY: %s' "${ln#PERCHÉ: }"; return 0 ;;
  esac
  rest="${ln#"${p}"partizione vuota già presente }"
  if [[ "${rest}" != "${ln}" ]]; then
    printf '%s' "${p}empty partition already present ${rest% — solo mkfs} - mkfs only"
    return 0
  fi
  rest="${ln#"${p}"tabella salvata }"
  if [[ "${rest}" != "${ln}" ]]; then
    b="${rest%%: rc=*}"; rest="${rest#*: rc=}"
    rc="${rest%% sha256=*}"; rest="${rest#*sha256=}"
    sha="${rest%% *}"; rest="${rest#*(ripristino: }"
    a="${rest#dd if=}"; a="${a%% of=*}"; d="${rest#*of=}"; d="${d%% bs=512*}"
    printf '%s' "${p}table saved ${b}: rc=${rc} sha256=${sha} (restore: dd if=${a} of=${d} bs=512 count=34 conv=notrunc)"
    return 0
  fi
  rest="${ln#"${p}"verifica tabella }"
  if [[ "${rest}" != "${ln}" ]]; then
    d="${rest%%: *}"; pr="${rest#*: }"
    [[ "${pr}" == "nessun problema" ]] && pr="no problems"
    printf '%s' "${p}table check ${d}: ${pr}"
    return 0
  fi
  rest="${ln#"${p}"sfdisk --append tentativo }"
  if [[ "${rest}" != "${ln}" ]]; then
    printf '%s' "${p}sfdisk --append attempt ${rest% fallito} failed"
    return 0
  fi
  rest="${ln#"${p}"creata }"
  if [[ "${rest}" != "${ln}" ]]; then
    l="${rest%% su *}"; rest="${rest#* su }"
    part="${rest%% — log su exFAT, dump ogni *}"
    [[ "${part}" == "${rest}" ]] && part="${rest%% - log su exFAT, dump ogni *}"
    sec="${rest##*ogni }"
    printf '%s' "${p}created ${l} on ${part} - logs on exFAT, dump every ${sec}"
    return 0
  fi
  rest="${ln#LOG: copiati su }"
  if [[ "${rest}" != "${ln}" ]]; then
    sec="${rest##*ogni }"
    d="${rest%% — aggiornamento ogni *}"
    [[ "${d}" == "${rest}" ]] && d="${rest%% - aggiornamento ogni *}"
    printf 'LOG: copied to %s - refresh every %s' "${d}" "${sec}"
    return 0
  fi
  printf '%s' "${ln}"
}

# Stessa traduzione su un testo su PIU' righe (pagine d'errore).
quelo_data_log_tr_lines() {
  local line out=""
  while IFS= read -r line; do
    [[ -n "${out}" ]] && out+=$'\n'
    out+="$(quelo_data_log_tr "${line}")"
  done <<<"${1:-}"
  printf '%s' "${out}"
}

# Marcatore di colore per una riga di log del motore quelo-du-create-data:
#   % = riga LOG (rosa) · ! = FALLIMENTO (rosso allarme) · ~ = AVVISO (giallo)
#   - = passo normale (grigio). Si guarda il testo ITALIANO del motore (prima
# della traduzione), cosi' la classificazione non dipende dalla lingua.
quelo_data_log_mark() {
  local ln="${1:-}"
  case "${ln}" in
    LOG:*) printf '%%'; return 0 ;;
  esac
  case "${ln}" in
    *FALLIMENTO*|"PERCHÉ: "*|"WHY: "*|*Rifiuto:*|*Refuse:*|*impossibile*|*"non ha potuto"*|*"Non riesco"*) printf '!'; return 0 ;;
    *"Spazio insufficiente"*|*fallito*|*fallita*|*"non è più quella di prima"*|*"not the same as before"*) printf '!'; return 0 ;;
    *"non è exFAT"*|*"non si formatta"*|*"non è visibile al kernel"*|*"Controllo fallito"*) printf '!'; return 0 ;;
  esac
  case "${ln}" in
    *"NON ho formattato"*|*"resterebbero in RAM"*|*ATTENZIONE*|*Attenzione*|*cambiat*|*"o è la live"*|*"Dettaglio:"*|*"Detail:"*) printf '~'; return 0 ;;
  esac
  printf '-'
}

# Traduzione + marcatore di colore su un testo su PIU' righe (pagine d'errore).
quelo_data_log_marked_lines() {
  local line out=""
  while IFS= read -r line; do
    [[ -n "${out}" ]] && out+=$'\n'
    out+="$(quelo_data_log_mark "${line}")$(quelo_data_log_tr "${line}")"
  done <<<"${1:-}"
  printf '%s' "${out}"
}

# Layout tastiera in vigore: XKBLAYOUT di /etc/default/keyboard (default it).
# Serve alla voce [L] Locale e, in futuro, alla scelta del layout.
# Lista UNICA dei layout tastiera offerti (prima pagina e [L]): cosi' le due
# pagine non possono proporre liste diverse.
QUELO_KBD_LIST=(it us de fr es gb)

quelo_kbd_get() {
  local l=""
  if [[ -r /etc/default/keyboard ]]; then
    l="$(sed -n 's/^XKBLAYOUT="\([a-zA-Z,_]*\)"$/\1/p' /etc/default/keyboard 2>/dev/null | head -n1)"
  fi
  [[ -n "${l}" ]] || l="it"
  printf '%s' "${l}"
}

# Applica un layout tastiera: loadkeys (effetto immediato) + coerenza in
# /etc/default/keyboard (vive in RAM nella live) + persistenza in locale.conf.
# L'esito va SEMPRE nel journal.
# Applica un layout tastiera: XKBLAYOUT in /etc/default/keyboard + setupcon
# sulla console CORRENTE, poi lo stesso keymap su TUTTE le tty.
# Perche' cosi':
#   - l'immagine NON ha /usr/share/keymaps, quindi `loadkeys it` fallisce;
#   - setupcon scrive la cache /etc/console-setup/cached_*.kmap.gz SOLO con
#     --save (righe 886-893 di setupcon): senza --save ricaricava la cache
#     vecchia costruita all'avvio con `it`, con rc=0 e NESSUN cambiamento.
#     Per questo qui si controlla anche la DATA della cache: se non e' stata
#     riscritta, e' un errore (niente falsi successi);
#   - `--current-tty` perche' /etc/default/console-setup ha ACTIVE_CONSOLES=tty2
#     e la TUI gira su tty1; `-k` = solo tastiera (il font lo gestisce
#     quelo-tty-font).
# Esito SEMPRE nel journal.
quelo_kbd_apply() {
  local code="$1" out="" rc=0 old="" km="" mt_before=0 mt_after=0 t tty_rc lout
  local h_before="" h_after=""
  # Valore precedente: se applicare fallisce si torna indietro.
  old="$(sed -n 's/^XKBLAYOUT="\([a-zA-Z,_]*\)"$/\1/p' /etc/default/keyboard 2>/dev/null | head -n1)"
  if [[ -w /etc/default/keyboard ]]; then
    sed -i "s/^XKBLAYOUT=.*/XKBLAYOUT=\"${code}\"/" /etc/default/keyboard 2>/dev/null || true
  fi
  km="$(ls -1t /etc/console-setup/cached_*.kmap.gz 2>/dev/null | head -n1)"
  if [[ -n "${km}" ]]; then
    mt_before="$(stat -c %Y "${km}" 2>/dev/null || echo 0)"
    h_before="$(md5sum "${km}" 2>/dev/null | cut -d' ' -f1)"
  fi
  if command -v setupcon >/dev/null 2>&1; then
    out="$(setupcon --save --current-tty --force -k 2>&1)" || rc=$?
  else
    rc=127
    out="setupcon non trovato"
  fi
  km="$(ls -1t /etc/console-setup/cached_*.kmap.gz 2>/dev/null | head -n1)"
  if [[ -n "${km}" ]]; then
    mt_after="$(stat -c %Y "${km}" 2>/dev/null || echo 0)"
    h_after="$(md5sum "${km}" 2>/dev/null | cut -d' ' -f1)"
  fi
  # La cache keymap DEVE essere stata riscritta (mtime o contenuto cambiati):
  # senza --save setupcon ricaricava quella vecchia con rc=0 (falso successo).
  if (( rc == 0 )) && [[ -z "${km}" ]]; then
    rc=1
    out="cache keymap assente dopo setupcon: ${out}"
  elif (( rc == 0 )) && (( mt_after <= mt_before )) && [[ "${h_before}" == "${h_after}" ]]; then
    rc=1
    out="cache keymap NON rigenerata (mtime ${mt_before}->${mt_after}): ${out}"
  fi
  logger -t quelo-locale "layout=${code} apply rc=${rc} ${out}" 2>/dev/null || true
  if (( rc != 0 )); then
    if [[ -n "${old}" && -w /etc/default/keyboard ]]; then
      sed -i "s/^XKBLAYOUT=.*/XKBLAYOUT=\"${old}\"/" /etc/default/keyboard 2>/dev/null || true
    fi
    return "${rc}"
  fi
  # TUTTE le console: nel kernel il layout e' per-console.
  if [[ -n "${km}" ]]; then
    for t in /dev/tty1 /dev/tty2 /dev/tty3 /dev/tty4 /dev/tty5 /dev/tty6; do
      [[ -c "${t}" ]] || continue
      tty_rc=0
      lout="$(loadkeys -C "${t}" "${km}" 2>&1)" || tty_rc=$?
      logger -t quelo-locale "layout=${code} console=${t#/dev/} rc=${tty_rc} ${lout}" 2>/dev/null || true
    done
  fi
  # Persistenza: la rilegge main() a ogni avvio.
  quelo_conf_set "$(quelo_lang_conf_path)" tastiera "${code}" || true
  return 0
}


quelo_palette_erba() {
  printf '\033]P6%s' "${QUELO_ERBA_RGB}" >"${OUT}" 2>/dev/null || true
}

# La tavolozza è dello schermo, non del programma: chi resta al terminale dopo
# di noi deve ritrovare il ciano che era.
quelo_palette_reset() { printf '\033]R\007' >"${OUT}" 2>/dev/null || true; }

# Alias retrocompatibilità (script esterni / vecchie chiamate)
C_DIM=$C_MENU
C_GREEN_B=$C_MENU_SEL
C_GREEN=$'\033[32m'
C_WHITE=$C_TEXT
C_RED_B=$C_ALARM
C_RED=$C_ALARM
C_AMBER=$C_HINT
C_AMBER_B=$C_TEXT

# =============================================================================
# NAVIGAZIONE UNIVERSALE (contratto fisso — non reinterpretare per menu nuovi)
#   ESC → indietro un livello (rc 1 / dest back)
#   M   → menu principale (primo: RETE/dischi/shell/riavvia/spegni)  (rc 3 / dest menu)
#   I   → intro se previsto   (rc 2 / dest intro)
#   Invio → conferma/ok       (rc 0)
# Vietato: mescolare i tasti; «nav_from_pause_rc $? && return $?»; 
#          «cmd || return 0» se cmd può uscire con 3.
# =============================================================================
QUELO_NAV_LEGEND_DEF="[ESC] Indietro  ·  [M] Menu principale"
QUELO_NAV_LEGEND="${QUELO_NAV_LEGEND_DEF}"

# Dopo list_pick / menu_pick: rc 1=ESC, 2=Intro, 3=Menu.
quelo_nav_pick() {
  local rc="$1" nav="${2:-$(quelo_nav)}"
  if [[ "${nav}" == "main" || "${rc}" -eq 3 ]]; then
    printf '%s\n' menu
    return 0
  fi
  if [[ "${rc}" -eq 2 ]]; then
    printf '%s\n' intro
    return 0
  fi
  if [[ "${rc}" -ne 0 ]]; then
    printf '%s\n' back
    return 0
  fi
  return 1
}

# Dopo quelo_tui_pause / quelo_pause_msg: rc 1=ESC, 3=Menu.
quelo_nav_pause() {
  local rc="$1"
  [[ "${rc}" -eq 3 ]] && { printf '%s\n' menu; return 0; }
  [[ "${rc}" -eq 1 ]] && { printf '%s\n' back; return 0; }
  return 1
}

# DEPRECATO come gate di return: non usare con «&& return $?».
quelo_nav_from_pause_rc() {
  local prc="$1"
  [[ "${prc}" -eq 3 || "${prc}" -eq 1 ]]
}

# Dopo pause: quelo_return_if_nav $? || return $?
# Propaga ESC(1) e Menu(3) senza azzerare $?.
quelo_return_if_nav() {
  local prc="$1"
  if [[ "${prc}" -eq 3 || "${prc}" -eq 1 ]]; then
    return "${prc}"
  fi
  return 0
}

# Dopo nested (net_*, ask_profile, …): quelo_propagate_nav $? || return $?
# Propaga Menu(3), Intro(2), ESC/back(1).
quelo_propagate_nav() {
  local prc="$1"
  if [[ "${prc}" -eq 3 || "${prc}" -eq 2 || "${prc}" -eq 1 ]]; then
    return "${prc}"
  fi
  return 0
}

MENU_COL=6
MENU_ROW=7
MENU_WIDTH=60
MENU_HEIGHT=20

quelo_load_layout() {
  if [[ -f "${LAYOUT_FILE}" ]]; then
    # shellcheck disable=SC1090
    source "${LAYOUT_FILE}" || true
  fi
  MENU_COL="${MENU_COL:-6}"
  MENU_ROW="${MENU_ROW:-7}"
  MENU_WIDTH="${MENU_WIDTH:-60}"
  MENU_HEIGHT="${MENU_HEIGHT:-20}"
  COLS="${COLS:-0}"
  ROWS="${ROWS:-0}"
  # Nessun clamp su MENU_COL: la colonna arriva già derivata da SAFE_LEFT con la
  # stessa scala e centratura del logo (quelo-setup-display). Forzare un minimo
  # fisso qui sbagliava di 7 colonne a 800x600, dove il valore corretto è 23.
}

quelo_redraw_desktop() {
  [[ -x "${REDRAW_DESKTOP}" ]] || return 1
  OUT="${OUT}" SHOW_LOGO="${SHOW_LOGO}" BG_DONE="${BG_DONE}" "${REDRAW_DESKTOP}"
  quelo_load_layout
}

quelo_ensure_background() {
  if [[ -f "${BG_DONE}" ]]; then
    quelo_load_layout
    return 0
  fi
  # Fallback se il logo non è ancora stato dipinto: wipe + logo-menu.
  [[ -x "${SETUP_DISPLAY}" ]] && "${SETUP_DISPLAY}" 2>/dev/null || true
  quelo_redraw_desktop || {
    [[ -x "${SHOW_LOGO}" ]] && QUELO_FB_WIPE=1 "${SHOW_LOGO}" 2>/dev/null || true
    touch "${BG_DONE}"
    quelo_load_layout
  }
}

quelo_force_background() {
  quelo_redraw_desktop || quelo_ensure_background
}

quelo_menu_scroll_set() {
  local top="${MENU_ROW}"
  local bot=$((MENU_ROW + MENU_HEIGHT - 1))
  ((top < 1)) && top=1
  ((bot <= top)) && bot=$((top + 1))
  printf '\033[%s;%sr' "${top}" "${bot}" >"${OUT}"
}

quelo_menu_scroll_reset() {
  printf '\033[r' >"${OUT}"
}

quelo_cup() {
  printf '\033[%s;%sH' "${1}" "${2}" >"${OUT}"
}

quelo_puts() {
  printf '%s' "$*" >"${OUT}"
}

quelo_hline() {
  # Senza argomento: tutta la larghezza del contenuto (stessa misura delle barre),
  # cosi la riga arriva al bordo destro senza andare a capo.
  local n="${1:-$(quelo_menu_line_width)}" i s=""
  for ((i = 0; i < n; i++)); do s+="-"; done
  printf '%s' "${s}"
}

quelo_clear_menu_zone() {
  local key legend
  quelo_load_layout
  legend="$(quelo_legend_row)"
  key="${MENU_ROW}|${MENU_HEIGHT}|${MENU_COL}|${legend}"
  if [[ "${key}" != "${QUELO_CLEAR_KEY:-}" ]]; then
    local r seq
    QUELO_CLEAR_SEQ=""
    # Cancella menu, legenda e riga vuota; NON il footer (riga successiva),
    # che ha un processo di aggiornamento dedicato.
    for ((r = MENU_ROW; r < legend + 2; r++)); do
      printf -v seq '\033[%s;%sH\033[K' "${r}" "${MENU_COL}"
      QUELO_CLEAR_SEQ+="${seq}"
    done
    QUELO_CLEAR_KEY="${key}"
  fi
  printf '%s' "${QUELO_CLEAR_SEQ}" >"${OUT}"
}

# Larghezza colonna sicura: mai scrivere oltre COLS (wrap = bande nere sul logo).
quelo_menu_line_width() {
  local cols w
  quelo_load_layout
  cols="${COLS:-0}"
  [[ "${cols}" =~ ^[0-9]+$ ]] || cols=0
  w="${MENU_WIDTH}"
  if ((cols > 0)); then
    # Ultima colonna usabile = COLS (cup 1-based); lascia 1 di margine.
    local max=$((cols - MENU_COL))
    ((max < 8)) && max=8
    ((w > max)) && w="${max}"
  fi
  printf '%s\n' "${w}"
}

# Spezza un testo in righe larghe al massimo $width, interrompendo sulle parole
# (mai a meta' parola); le righe vuote restano righe vuote. Serve per gli esiti
# lunghi (es. APPLICA), che quelo_put_line_raw altrimenti troncherebbe.
quelo_text_wrap() {
  local text="$1" width="$2"
  local line cur word first
  local -a words
  [[ "${width}" =~ ^[0-9]+$ && "${width}" -gt 0 ]] || width=80
  while IFS= read -r line || [[ -n "${line}" ]]; do
    if [[ -z "${line}" ]]; then
      printf '\n'
      continue
    fi
    read -ra words <<<"${line}"
    cur=""
    first=1
    for word in "${words[@]}"; do
      if (( first )); then
        cur="${word}"
        first=0
      elif (( ${#cur} + 1 + ${#word} <= width )); then
        cur="${cur} ${word}"
      else
        printf '%s\n' "${cur}"
        cur="${word}"
      fi
    done
    [[ -n "${cur}" ]] && printf '%s\n' "${cur}"
  done <<<"${text}"
}

quelo_put_line_raw() {
  local row="$1" color="$2" text="$3"
  local clip pad width
  # Solo ASCII “sicuri” in clip: glifi box (█░) su fbcon spesso wrap-ano e tagliano Quelo.
  text="${text//█/#}"
  text="${text//░/.}"
  text="${text//·/.}"
  text="${text//…/...}"
  text="${text//—/-}"
  # Apostrofo: obbligatorio \' — un ' nudo apre una stringa e fa fallire il
  # source di TUTTA questa libreria (ogni funzione TUI: «comando non trovato»).
  text="${text//’/\'}"
  width="$(quelo_menu_line_width)"
  clip="${text:0:${width}}"
  pad=$((width - ${#clip}))
  ((pad < 0)) && pad=0
  # Una sola printf: posizione, testo e riempimento devono raggiungere il
  # terminale insieme. Con scritture separate chi disegna in parallelo
  # (l'indicatore di lavoro) si infila in mezzo, gli spazi partono da dove è
  # rimasto il cursore e restano dipinti di nero sul logo.
  printf '\033[%s;%sH%s%s%s%*s' \
    "${row}" "${MENU_COL}" "${color}" "${clip}" "${C_RESET}" "${pad}" '' >"${OUT}"
}

# Scrive testo a riga/colonna ESPLICITE, entro una larghezza data.
# Serve ad affiancare due blocchi nella stessa zona: quelo_put_line_raw parte
# sempre da MENU_COL e riempie fino al bordo destro, questa no.
# $1=riga $2=colonna (1-based, assoluta) $3=colore $4=testo $5=larghezza
quelo_put_at() {
  local row="$1" col="$2" color="$3" text="$4" width="${5:-}"
  local clip pad
  [[ "${width}" =~ ^[0-9]+$ ]] || width="$(quelo_menu_line_width)"
  ((width < 1)) && width=1
  # Stesse sostituzioni di quelo_put_line_raw: glifi che fbcon manda a capo.
  text="${text//█/#}"
  text="${text//░/.}"
  text="${text//·/.}"
  text="${text//…/...}"
  text="${text//—/-}"
  text="${text//’/\'}"
  clip="${text:0:${width}}"
  pad=$((width - ${#clip}))
  ((pad < 0)) && pad=0
  printf '\033[%s;%sH%s%s%s%*s' \
    "${row}" "${col}" "${color}" "${clip}" "${C_RESET}" "${pad}" '' >"${OUT}"
}

# Riga messaggi di lavoro / input: dopo contenuto, 1 riga vuota, SEMPRE sopra la legenda.
# Contratto layout zona menu (tutte le pagine):
#   titolo → contenuto → (vuoto) → status/input → … → legenda (fissa in basso)
QUELO_STATUS_ROW=""
QUELO_BUSY_PID=""
QUELO_BUSY_ROW=""

quelo_legend_row() {
  quelo_load_layout
  printf '%s\n' "$((MENU_ROW + MENU_HEIGHT - 4))"
}

quelo_put_legend() {
  local text="${1:-${QUELO_NAV_LEGEND}}" legend
  # Colore opzionale, default invariato (C_HINT): serve ai messaggi che devono
  # attirare l'attenzione, es. la conferma "ora puoi riavviare".
  local color="${2:-${C_HINT}}"
  # Prefisso @nom@ = non forzare [M] (form testo, es. CONFIGURA EMAIL).
  if [[ "${text}" == "@nom@"* ]]; then
    text="${text#@nom@}"
  elif [[ "${text}" != *"[M]"* ]]; then
    # [M] Menu principale obbligatorio altrove.
    text="${text}  ·  ${T_NAV_MAIN:-[M] Menu principale}"
  fi
  legend="$(quelo_legend_row)"
  quelo_put_line_raw "${legend}" "${color}" "${text}"
  # Riga vuota e riga di stato (footer) sotto la legenda.
  quelo_put_line_raw "$((legend + 1))" "${C_RESET}" ""
  if declare -F quelo_footer_draw >/dev/null 2>&1; then
    quelo_footer_draw 2>/dev/null || true
  fi
}

# Ultima riga del contenuto (menu/campi): prima di riga vuota + status + legenda.
quelo_content_last_row() {
  quelo_load_layout
  printf '%s\n' "$(( $(quelo_legend_row) - 4 ))"
}

# Riga messaggi busy/screenshot/input: subito DOPO il contenuto (next_free+1), mai in basso fisso.
quelo_status_row() {
  local row legend
  quelo_load_layout
  row="$(quelo_status_row_read)" || return 1
  legend="$(quelo_legend_row)"
  ((row >= legend)) && row=$((legend - 1))
  printf '%s\n' "${row}"
}

# $1 = prima riga libera dopo l'ultimo contenuto disegnato.
quelo_status_set_after_content() {
  local next_free="${1:-}" legend row
  quelo_load_layout
  legend="$(quelo_legend_row)"
  [[ -n "${next_free}" && "${next_free}" =~ ^[0-9]+$ ]] || return 1
  row=$((next_free + 1))
  ((row >= legend)) && row=$((legend - 1))
  QUELO_STATUS_ROW="${row}"
  quelo_status_row_write "${row}"
}

# Indicatore "Esecuzione in corso ..." (giallo). PID/riga su file: safe con $() subshell.
quelo_busy_start() {
  local msg="${1:-${T_BUSY_GENERIC:-Esecuzione in corso}}"
  local row col width out pid
  quelo_load_layout
  quelo_tty_drain
  set +m 2>/dev/null || true
  quelo_busy_stop
  row="$(quelo_status_row_read)" || return 0
  QUELO_BUSY_ROW="${row}"
  quelo_busy_row_write "${row}"
  col="${MENU_COL}"
  width="$(quelo_menu_line_width)"
  out="${OUT}"
  (
    set +m 2>/dev/null || true
    local i=0 d clip pad
    local -a dots=("." ".." "..." "...." ".....")
    while true; do
      d="${dots[$((i % ${#dots[@]}))]}"
      clip="${msg} ${d}"
      clip="${clip:0:${width}}"
      pad=$((width - ${#clip}))
      ((pad < 0)) && pad=0
      printf '\033[%s;%sH%s%s\033[0m%*s' \
        "${row}" "${col}" "${C_YELLOW}" "${clip}" "${pad}" '' >"${out}"
      i=$((i + 1))
      sleep 0.35
    done
  ) >/dev/null 2>&1 &
  pid=$!
  QUELO_BUSY_PID="${pid}"
  quelo_busy_pid_write "${pid}"
  disown "${pid}" 2>/dev/null || true
}

quelo_busy_stop() {
  local pid row cur
  set +m 2>/dev/null || true
  pid="$(quelo_busy_pid_read 2>/dev/null || true)"
  [[ -z "${pid}" ]] && pid="${QUELO_BUSY_PID:-}"
  # Niente tty_drain qui (mangerebbe i tasti a ogni ridisegno).
  if [[ -n "${pid}" ]]; then
    # Redirige stderr: evita «Terminato» / «Terminated» sul framebuffer.
    { kill -TERM "${pid}" 2>/dev/null || true
      wait "${pid}" 2>/dev/null || true
    } 2>/dev/null
  fi
  QUELO_BUSY_PID=""
  rm -f "${QUELO_BUSY_PID_FILE}" 2>/dev/null || true
  row="$(quelo_busy_row_read 2>/dev/null || true)"
  [[ -z "${row}" ]] && row="${QUELO_BUSY_ROW:-}"
  QUELO_BUSY_ROW=""
  rm -f "${QUELO_BUSY_ROW_FILE}" 2>/dev/null || true
  # Blank SOLO se la riga busy è ancora la status row. Dopo ESC/M + ridisegno
  # quella riga è spesso una voce di menu: cancellarla lasciava un buco finché
  # non si muovevano le frecce.
  if [[ -n "${row}" ]]; then
    cur="$(quelo_status_row_read 2>/dev/null || true)"
    if [[ "${cur}" == "${row}" ]]; then
      quelo_put_line_raw "${row}" "${C_RESET}" ""
    fi
  fi
}

# Avvio immediato busy su navigazione (ESC/M/…) — evita «tasto non preso» e doppi click.
quelo_nav_busy() {
  quelo_busy_start "${1:-${T_BUSY_GENERIC:-Esecuzione in corso}}"
}

# Riga "STO LAVORANDO ...." per i lavori lunghi: le barre possono sembrare
# ferme (partclone non emette percentuali per lunghi tratti), i puntini
# animati dimostrano che il sistema sta lavorando.
# Posizione: SUBITO SOTTO la riga di stato (quindi sotto le barre), mai sopra
# la legenda. Se non c'e' spazio, lo stato sale di una riga e la riga animata
# prende l'ultima riga utile. PID/riga su file: safe con $() come il busy.
quelo_work_start() {
  local msg="${1:-STO LAVORANDO}" off="${2:-1}"
  local row col width out pid legend srow
  # Messaggio che arriva dal motore (es. «STO LAVORANDO»): si traduce qui, con la
  # guardia, perche' il motore lo passa esplicitamente da piu' punti. Sulle
  # pagine che non caricano la CLONA non cambia nulla.
  if declare -F quelo_cl_tr >/dev/null 2>&1; then
    msg="$(quelo_cl_tr "${msg}")"
  fi
  quelo_load_layout
  quelo_work_stop
  legend="$(quelo_legend_row)"
  srow="$(quelo_status_row_read 2>/dev/null || true)"
  [[ "${srow}" =~ ^[0-9]+$ ]] || srow="${QUELO_STATUS_ROW:-}"
  [[ "${srow}" =~ ^[0-9]+$ ]] || srow=$((legend - 2))
  # off=1 (default): riga animata subito sotto lo stato, come sempre.
  # off=2: una riga vuota in mezzo (serve alla pagina CLONA durante lo SHA).
  row=$((srow + off))
  if ((row >= legend)); then
    # Nessuna riga libera sotto lo stato: stato di una riga in su e riga
    # animata sull'ultima riga utile (subito sopra la legenda).
    srow=$((legend - 1 - off))
    row=$((legend - 1))
    quelo_status_row_write "${srow}"
    QUELO_STATUS_ROW="${srow}"
  fi
  ((row <= MENU_ROW)) && return 1
  QUELO_WORK_ROW="${row}"
  quelo_work_row_write "${row}"
  col="${MENU_COL}"
  width="$(quelo_menu_line_width)"
  out="${OUT}"
  (
    set +m 2>/dev/null || true
    local i=0 d clip pad
    local -a dots=("." ".." "..." "...." ".....")
    while true; do
      d="${dots[$((i % ${#dots[@]}))]}"
      clip=" ${msg} ${d}"
      clip="${clip:0:${width}}"
      pad=$((width - ${#clip}))
      ((pad < 0)) && pad=0
      printf '\033[%s;%sH%s%s\033[0m%*s' \
        "${row}" "${col}" "${C_YELLOW}" "${clip}" "${pad}" '' >"${out}"
      i=$((i + 1))
      sleep 0.35
    done
  ) >/dev/null 2>&1 &
  pid=$!
  QUELO_WORK_PID="${pid}"
  quelo_work_pid_write "${pid}"
  disown "${pid}" 2>/dev/null || true
}

# Ferma la riga animata e la pulisce. Idempotente: si puo' chiamare sempre,
# anche se il lavoro non e' mai partito (uscite anticipate dei motori).
quelo_work_stop() {
  local pid row
  set +m 2>/dev/null || true
  pid="$(quelo_work_pid_read 2>/dev/null || true)"
  [[ -z "${pid}" ]] && pid="${QUELO_WORK_PID:-}"
  if [[ -n "${pid}" ]]; then
    { kill -TERM "${pid}" 2>/dev/null || true
      wait "${pid}" 2>/dev/null || true
    } 2>/dev/null
  fi
  QUELO_WORK_PID=""
  rm -f "${QUELO_WORK_PID_FILE}" 2>/dev/null || true
  row="$(quelo_work_row_read 2>/dev/null || true)"
  [[ -z "${row}" ]] && row="${QUELO_WORK_ROW:-}"
  QUELO_WORK_ROW=""
  rm -f "${QUELO_WORK_ROW_FILE}" 2>/dev/null || true
  if [[ -n "${row}" ]]; then
    quelo_put_line_raw "${row}" "${C_RESET}" ""
  fi
  return 0
}

quelo_draw_header_block() {
  local title="$1"
  local color="${2:-${C_TITLE}}"
  local r="${MENU_ROW}"
  # Titoli che arrivano dal MOTORE (es. «CLONA DISCO — …»): se la tabella del
  # traduttore li conosce, si mostrano nella lingua attiva. Se quelo_cl_tr non
  # esiste (pagine che non caricano la CLONA) non succede nulla.
  if declare -F quelo_cl_tr >/dev/null 2>&1; then
    title="$(quelo_cl_tr "${title}")"
  fi
  quelo_put_line_raw "${r}" "${color}" "${title}"
  r=$((r + 1))
  quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_hline)"
  printf '%s\n' "$((r + 1))"
}

quelo_submenu_frame() {
  # Ferma spinner PRIMA del clear/disegno: altrimenti scrive sopra le voci.
  quelo_work_stop
  quelo_busy_stop
  quelo_ensure_background
  quelo_clear_menu_zone
}

# Tasto singolo da stdin (tty1). -d '' tiene il newline: read senza -d lo
# scarta, k resta vuoto e Invio non conferma mai (ESC sì).
# Alt+S → screenshot framebuffer in QUELO-DATA/ (radice) o in RAM (trasparente a tutti i menu).
quelo_screenshot_try() {
  local out rc msg row legend
  quelo_load_layout
  row="$(quelo_status_row_read)" || return 0
  legend="$(quelo_legend_row)"
  ((row >= legend)) && row=$((legend - 1))
  quelo_put_line_raw "${row}" "${C_YELLOW}" "Screenshot…"
  out="$(/usr/local/bin/quelo-fb-screenshot 2>&1)"
  rc=$?
  if [[ "${rc}" -eq 0 && -n "${out}" ]]; then
    if [[ "${out}" == /run/quelo-du/screens/* ]]; then
      msg="$(quelo_fmt "${T_SS_RAM:-In RAM: @F@ (copia su dati al CREA)}" "F=${out##*/}")"
      quelo_put_line_raw "${row}" "${C_YELLOW}" "${msg}"
    else
      msg="$(quelo_fmt "${T_SS_SAVED:-Salvato: @F@}" "F=${out##*/}")"
      quelo_put_line_raw "${row}" "${C_YELLOW}" "${msg}"
    fi
  else
    msg="${out:-${T_SS_FAIL:-screenshot fallito}}"
    [[ "${#msg}" -gt "${MENU_WIDTH}" ]] && msg="${msg:0:$((MENU_WIDTH - 1))}"
    quelo_put_line_raw "${row}" "${C_ALARM}" "${msg}"
  fi
  sleep 0.8
  quelo_put_line_raw "${row}" "${C_RESET}" ""
}

quelo_read_key() {
  local k rest rc ord
  quelo_tty_raw
  IFS= read -r -n1 -s -d '' k
  rc=$?
  ((rc != 0)) && return 1
  if [[ -z "${k}" || "${k}" == $'\n' || "${k}" == $'\r' ]]; then
    echo enter
    return 0
  fi
  # TAB: cambio colonna (lista <-> menu). Prima arrivava come carattere grezzo
  # e nessuna pagina lo usava: nominarlo non cambia il comportamento altrove.
  if [[ "${k}" == $'\t' ]]; then
    echo tab
    return 0
  fi
  # Alt+lettera con 8° bit (alcune console Linux)
  printf -v ord '%d' "'${k}"
  if ((ord == 243 || ord == 211)); then
    # 243 = 's'|0x80, 211 = 'S'|0x80
    quelo_screenshot_try
    quelo_read_key
    return $?
  fi
  if [[ "${k}" == $'\033' ]]; then
    IFS= read -r -n1 -s -d '' -t 0.1 rest || true
    if [[ "${rest}" == "[" ]]; then
      IFS= read -r -n1 -s -d '' -t 0.1 rest || true
      case "${rest}" in
        A) echo up ;;
        B) echo down ;;
        C) echo right ;;
        D) echo left ;;
        [0-9])
          # PgUp / PgDn (ESC [ 5 ~ / ESC [ 6 ~): consuma la sequenza.
          local seq="${rest}" ch
          while IFS= read -r -n1 -s -d '' -t 0.1 ch; do
            [[ "${ch}" == "~" ]] && break
            [[ "${ch}" =~ ^[0-9\;]$ ]] || break
            seq+="${ch}"
          done
          case "${seq%%;*}" in
            5) echo pgup ;;
            6) echo pgdown ;;
            *) echo esc ;;
          esac
          ;;
        *) echo esc ;;
      esac
      return 0
    fi
    # Alt+S: meta-sends-escape → ESC + s
    if [[ "${rest}" == "s" || "${rest}" == "S" ]]; then
      quelo_screenshot_try
      quelo_read_key
      return $?
    fi
    echo esc
    return 0
  fi
  printf '%s\n' "${k}"
}

quelo_tui_pause() {
  local msg="${1:-${T_LEG_CONTINUE:-[Invio] continua}}"
  local color="${2:-${C_HINT}}"
  local key hdest
  # La pause hint è la legenda in basso (non un messaggio di stato).
  if [[ "${msg}" != *"[M]"* ]]; then
    msg="${msg}  ·  ${T_NAV_MAIN:-[M] Menu principale}"
  fi
  while true; do
    quelo_put_line_raw "$(quelo_legend_row)" "${color}" "${msg}"
    quelo_busy_stop
    while true; do
      key="$(quelo_read_key 2>/dev/null || true)"
      [[ -z "${key}" ]] && continue
      case "${key}" in
        enter) quelo_nav_busy; quelo_nav_write ok; return 0 ;;
        esc) quelo_nav_busy; quelo_nav_write esc; return 1 ;;
        m|M) quelo_nav_busy; quelo_nav_write main; return 3 ;;
        h|H)
          # Help anche dalle pause; al ritorno si ridisegna la pausa.
          quelo_busy_stop
          hdest="$(quelo_nav_help_page)"
          case "${hdest}" in
            menu) quelo_nav_write main; return 3 ;;
            intro) quelo_nav_write intro; return 2 ;;
          esac
          break
          ;;
        i|I)
          # INFO anche dalle pause; al ritorno si ridisegna la pausa e si resta
          # dov'eravamo. Autocontenuto: nessun codice di ritorno nuovo, quindi
          # nessun chiamante da toccare.
          quelo_busy_stop
          hdest="$(quelo_nav_info_page)"
          case "${hdest}" in
            menu) quelo_nav_write main; return 3 ;;
          esac
          break
          ;;
      esac
    done
  done
}

quelo_want_main() {
  [[ "${QUELO_GOTO_MAIN:-0}" == "1" ]]
}

quelo_tui_yesno() {
  local title="$1" prompt="$2" def="${4:-n}"
  local r key def_lbl bottom hdest
  # $3 (nav_text) ignorato: una sola legenda in basso.
  QUELO_GOTO_MAIN=0
  case "${def}" in
    y|Y|s|S) def=y; def_lbl="${T_YN_YES_LBL:-Sì}" ;;
    *)       def=n; def_lbl="${T_YN_NO_LBL:-No}" ;;
  esac
  while true; do
  quelo_submenu_frame
  r="$(quelo_draw_header_block "${title}")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  local limit body_src
  limit="$(quelo_content_last_row)"
  # Il corpo va a capo: una riga piu' larga dello schermo NON va troncata
  # (messaggi mai troncati). quelo_pause_wrap_lines lascia identiche
  # le righe che ci stanno, spazi compresi, e spezza solo quelle piu' larghe.
  # Se la funzione non c'e' (script senza quelo-tui) si usa il testo com'e'.
  # Esempio: T_PWR_SLOW_2 (93 IT / 105 EN) era tagliato.
  body_src="${prompt}"
  if declare -F quelo_pause_wrap_lines >/dev/null 2>&1; then
    body_src="$(quelo_pause_wrap_lines "${prompt}" "$(quelo_menu_line_width)")"
  fi
  while IFS= read -r line; do
    ((r > limit)) && break
    if [[ -z "${line}" ]]; then
      r=$((r + 1))
      continue
    fi
    quelo_put_line_raw "${r}" "${C_TEXT}" "${line}"
    r=$((r + 1))
  done <<<"${body_src}"
  quelo_status_set_after_content "${r}"
  # Legenda: SOLO il tasto della lingua attiva ([S] in IT, [Y] in EN).
  bottom="${T_YN_LEG_YN:-[S] Si   [N] No}   ·   $(quelo_fmt "${T_YN_LEG_ENTER:-Invio = @DEF@}" "DEF=${def_lbl}")   ·   ${QUELO_NAV_LEGEND}"
  quelo_put_legend "${bottom}"
  quelo_busy_stop
  while true; do
    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -z "${key}" ]] && continue
    case "${key}" in
      s|S|y|Y) quelo_nav_busy; return 0 ;;
      n|N) quelo_nav_busy; return 1 ;;
      enter)
        quelo_nav_busy
        [[ "${def}" == "y" ]] && return 0
        return 1
        ;;
      esc) quelo_nav_busy; quelo_nav_write esc; return 1 ;;
      m|M) quelo_nav_busy; quelo_nav_write main; return 3 ;;
      h|H)
        # Help anche dai dialoghi Sì/No; al ritorno si ridisegna il dialogo.
        quelo_busy_stop
        hdest="$(quelo_nav_help_page)"
        case "${hdest}" in
          menu) quelo_nav_write main; return 3 ;;
          intro) quelo_nav_write intro; return 2 ;;
        esac
        break
        ;;
      i|I)
        # INFO anche dai dialoghi sì/no; al ritorno si ridisegna il dialogo e la
        # scelta in corso non si perde. Autocontenuto: nessun codice di ritorno
        # nuovo, quindi nessuno dei 98 chiamanti va toccato.
        quelo_busy_stop
        hdest="$(quelo_nav_info_page)"
        case "${hdest}" in
          menu) quelo_nav_write main; return 3 ;;
        esac
        break
        ;;
    esac
  done
  done
}

# Prefisso colore opzionale nelle voci list_pick: #5# #2# #6# #w# (strippato in display).
# 2=verde tenue (2.4 GHz), 5=grigio (5 GHz), 6/w=bianco (6 GHz / altro).
quelo_tui_list_item_style() {
  local raw="$1"
  case "${raw}" in
    \#2\#*)
      QLI_COLOR="${C_MENU}"
      QLI_TEXT="${raw:3}"
      ;;
    \#5\#*)
      QLI_COLOR="${C_HINT}"
      QLI_TEXT="${raw:3}"
      ;;
    \#6\#*|\#w\#*|\#o\#*)
      QLI_COLOR="${C_TEXT}"
      QLI_TEXT="${raw:3}"
      ;;
    *)
      QLI_COLOR="${C_MENU}"
      QLI_TEXT="${raw}"
      ;;
  esac
}

# Stampa indice 1-based su stdout. return: 0 ok, 1 ESC, 2 Intro, 3 Menu.
# Nav anche su QUELO_NAV_FILE: $() perde le variabili del subshell.
# Opzioni: --menu-first → voci menu poi status; --no-main → ignora M (form email).
# Tasto H universale: apre la pagina Help se esiste (definita in quelo-tui) e
# stampa la destinazione scelta dal chiamante: menu | back | intro.
# Se la Help non e' disponibile (script senza quelo-tui) stampa "back", cosi'
# il chiamante ridisegna e resta dov'e' (H uguale ovunque).
quelo_nav_help_page() {
  if declare -F screen_help >/dev/null 2>&1; then
    local dest
    logger -t quelo-nav "help: apertura" 2>/dev/null || true
    dest="$(screen_help)"
    logger -t quelo-nav "help: aperta, ritorno [${dest:-<vuoto>}]" 2>/dev/null || true
    printf '%s\n' "${dest}"
  else
    logger -t quelo-nav "help: non disponibile (screen_help assente)" 2>/dev/null || true
    printf 'back\n'
  fi
}

# Tasto I universale: apre la pagina INFO se esiste (definita in quelo-tui) e
# stampa la destinazione scelta: menu | back | intro. Gemella di
# quelo_nav_help_page: il chiamante ridisegna SE STESSO e resta dov'e', quindi
# nessun codice di ritorno nuovo e nessun chiamante da toccare.
quelo_nav_info_page() {
  if declare -F screen_info >/dev/null 2>&1; then
    local dest
    logger -t quelo-nav "info: apertura" 2>/dev/null || true
    dest="$(screen_info)"
    logger -t quelo-nav "info: aperta, ritorno [${dest:-<vuoto>}]" 2>/dev/null || true
    printf '%s\n' "${dest}"
  else
    logger -t quelo-nav "info: non disponibile (screen_info assente)" 2>/dev/null || true
    printf 'back\n'
  fi
}


# Ridisegna UNA riga di una lista (la usano le frecce di quelo_tui_list_pick).
# Usa le variabili locali del chiamante (scope dinamico di bash).
quelo_list_paint_item() {
  local i="$1" idx
  [[ -n "${row_of[i]:-}" ]] || return 0
  idx=$((i + 1))
  quelo_tui_list_item_style "${items[i]}"
  if [[ ${idx} -eq ${sel} ]]; then
    quelo_put_line_raw "${row_of[i]}" "${C_MENU_SEL}" " > [${idx}]  ${QLI_TEXT}"
  else
    quelo_put_line_raw "${row_of[i]}" "${QLI_COLOR}" "   [${idx}]  ${QLI_TEXT}"
  fi
}

quelo_tui_list_pick() {
  local title="$1" nav_text="$2"
  shift 2
  local menu_first=0 no_main=0 item_gap=0
  while [[ "${1:-}" == --* ]]; do
    case "$1" in
      --menu-first) menu_first=1 ;;
      --no-main) no_main=1 ;;
      --gap) item_gap=1 ;;
      *) break ;;
    esac
    shift
  done
  local -a status=() items=()
  while [[ $# -gt 0 && "$1" != "--" ]]; do
    status+=("$1")
    shift
  done
  [[ "${1:-}" == "--" ]] && shift
  items=("$@")

  local n=${#items[@]} sel=1 offset=0 max_body key idx i hdest
  local status_gap=0 arg color avail_body last_row
  local drawn=0 prev=0 oldoff=0 row_cnt=0
  local -a row_of=()
  QUELO_GOTO_MAIN=0
  ((n == 0)) && return 1
  if ((menu_first)); then
    status_gap=1
  fi
  max_body=$(( $(quelo_content_last_row) - MENU_ROW - 4 - ${#status[@]} - status_gap ))
  last_row="$(quelo_content_last_row)"
  if ((item_gap)); then
    # Con una riga vuota dopo ogni voce, una voce occupa 2 righe.
    avail_body="${max_body}"
    max_body=$(( (avail_body + 1) / 2 ))
  fi
  ((max_body < 3)) && max_body=3

  while true; do
    # Disegno pieno solo quando serve: le frecce riscrivono due righe soltanto
    # (niente flash a ogni tasto).
    if (( ! drawn )); then
    row_of=()
    row_cnt=0
    quelo_submenu_frame
    local r
    r="$(quelo_draw_header_block "${title}")"
    r="${r//[^0-9]/}"
    [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
    if ((menu_first)); then
      r=$((r + 1))
      for ((i = 0; i < n; i++)); do
        (( r > last_row )) && break
        if ((i >= offset && i < offset + max_body)); then
          idx=$((i + 1))
          row_of[i]="${r}"
          quelo_tui_list_item_style "${items[i]}"
          if [[ ${idx} -eq ${sel} ]]; then
            quelo_put_line_raw "${r}" "${C_MENU_SEL}" " > [${idx}]  ${QLI_TEXT}"
          else
            quelo_put_line_raw "${r}" "${QLI_COLOR}" "   [${idx}]  ${QLI_TEXT}"
          fi
          r=$((r + 1))
          if ((item_gap)) && (( i + 1 < n )); then
            quelo_put_line_raw "${r}" "${C_RESET}" ""
            r=$((r + 1))
          fi
        fi
      done
      if ((n > max_body)); then
        row_cnt="${r}"
        quelo_put_line_raw "${r}" "${C_HINT}" "(${sel}/${n})"
        r=$((r + 1))
      fi
      r=$((r + 1))
      for arg in "${status[@]}"; do
        if [[ "${arg}" == "+"* ]]; then
          color="${C_TEXT}"
          arg="${arg#+}"
        elif [[ "${arg}" == "~"* ]]; then
          # giallo: avvisi / invito azione
          color="${C_YELLOW}"
          arg="${arg#\~}"
        elif [[ "${arg}" == "%"* ]]; then
          # rosa: dati di sola lettura / spiegazioni
          color="${C_ROSA}"
          arg="${arg#%}"
        elif [[ "${arg}" == "!"* ]]; then
          color="${C_ALARM}"
          arg="${arg#!}"
        elif [[ "${arg}" == *"NON VALIDA"* || "${arg}" == *"FALLITA"* \
          || "${arg}" == *"NESSUNA connessione"* || "${arg}" == *"ERRORE"* \
          || "${arg}" == *"ATTENZIONE"* || "${arg}" == *"PERDERAI"* \
          || "${arg}" == *"RISCHIO"* \
          || "${arg}" == *"NOT VALID"* || "${arg}" == *"FAILED"* \
          || "${arg}" == *"ERROR"* || "${arg}" == *"WARNING"* \
          || "${arg}" == *"YOU WILL LOSE"* || "${arg}" == *"RISK"* \
          || "${arg}" == *"no connection"* ]]; then
          color="${C_ALARM}"
        else
          color="${C_TEXT}"
        fi
        quelo_put_line_raw "${r}" "${color}" "${arg}"
        r=$((r + 1))
      done
    else
      for arg in "${status[@]}"; do
        if [[ "${arg}" == "+"* ]]; then
          color="${C_TEXT}"
          arg="${arg#+}"
        elif [[ "${arg}" == "~"* ]]; then
          # giallo: avvisi / invito azione
          color="${C_YELLOW}"
          arg="${arg#\~}"
        elif [[ "${arg}" == "%"* ]]; then
          # rosa: dati di sola lettura / spiegazioni
          color="${C_ROSA}"
          arg="${arg#%}"
        elif [[ "${arg}" == "!"* ]]; then
          color="${C_ALARM}"
          arg="${arg#!}"
        elif [[ "${arg}" == *"NON VALIDA"* || "${arg}" == *"FALLITA"* \
          || "${arg}" == *"NESSUNA connessione"* || "${arg}" == *"ERRORE"* \
          || "${arg}" == *"ATTENZIONE"* || "${arg}" == *"PERDERAI"* \
          || "${arg}" == *"RISCHIO"* \
          || "${arg}" == *"NOT VALID"* || "${arg}" == *"FAILED"* \
          || "${arg}" == *"ERROR"* || "${arg}" == *"WARNING"* \
          || "${arg}" == *"YOU WILL LOSE"* || "${arg}" == *"RISK"* \
          || "${arg}" == *"no connection"* ]]; then
          color="${C_ALARM}"
        else
          color="${C_TEXT}"
        fi
        quelo_put_line_raw "${r}" "${color}" "${arg}"
        r=$((r + 1))
      done
      for ((i = 0; i < n; i++)); do
        (( r > last_row )) && break
        if ((i >= offset && i < offset + max_body)); then
          idx=$((i + 1))
          row_of[i]="${r}"
          quelo_tui_list_item_style "${items[i]}"
          if [[ ${idx} -eq ${sel} ]]; then
            quelo_put_line_raw "${r}" "${C_MENU_SEL}" " > [${idx}]  ${QLI_TEXT}"
          else
            quelo_put_line_raw "${r}" "${QLI_COLOR}" "   [${idx}]  ${QLI_TEXT}"
          fi
          r=$((r + 1))
          if ((item_gap)) && (( i + 1 < n )); then
            quelo_put_line_raw "${r}" "${C_RESET}" ""
            r=$((r + 1))
          fi
        fi
      done
      if ((n > max_body)); then
        row_cnt="${r}"
        quelo_put_line_raw "${r}" "${C_HINT}" "(${sel}/${n})"
        r=$((r + 1))
      fi
    fi
    quelo_status_set_after_content "${r}"
    quelo_put_legend "${nav_text}"
    quelo_busy_stop
    drawn=1
    fi

    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -n "${key}" ]] || continue
    case "${key}" in
      up)
        prev=$((sel - 1))
        oldoff="${offset}"
        sel=$((sel - 1))
        ((sel < 1)) && sel=${n}
        ((sel - 1 < offset)) && offset=$((sel - 1))
        ((sel - 1 >= offset + max_body)) && offset=$((sel - max_body))
        if [[ "${offset}" != "${oldoff}" ]]; then
          drawn=0
        else
          quelo_list_paint_item "${prev}"
          quelo_list_paint_item $((sel - 1))
          if (( row_cnt > 0 )); then
            quelo_put_line_raw "${row_cnt}" "${C_HINT}" "(${sel}/${n})"
          fi
        fi
        ;;
      down)
        prev=$((sel - 1))
        oldoff="${offset}"
        sel=$((sel + 1))
        ((sel > n)) && sel=1
        ((sel - 1 >= offset + max_body)) && offset=$((sel - max_body))
        ((sel - 1 < offset)) && offset=$((sel - 1))
        if [[ "${offset}" != "${oldoff}" ]]; then
          drawn=0
        else
          quelo_list_paint_item "${prev}"
          quelo_list_paint_item $((sel - 1))
          if (( row_cnt > 0 )); then
            quelo_put_line_raw "${row_cnt}" "${C_HINT}" "(${sel}/${n})"
          fi
        fi
        ;;
      enter)
        quelo_nav_busy
        quelo_nav_write ok
        printf '%s\n' "${sel}"
        return 0
        ;;
      esc)
        quelo_nav_busy
        quelo_nav_write esc
        return 1
        ;;
      m|M)
        if ((no_main)); then
          continue
        fi
        quelo_nav_busy
        quelo_nav_write main
        return 3
        ;;
      i|I)
        quelo_nav_busy
        quelo_nav_write intro
        return 2
        ;;
      h|H)
        # Help dalla lista: al ritorno si ridisegna la lista
        quelo_busy_stop
        drawn=0
        hdest="$(quelo_nav_help_page)"
        case "${hdest}" in
          menu) quelo_nav_write main; return 3 ;;
          intro) quelo_nav_write intro; return 2 ;;
        esac
        continue
        ;;
      [1-9])
        if ((key <= n)); then
          quelo_nav_busy
          quelo_nav_write ok
          printf '%s\n' "${key}"
          return 0
        fi
        ;;
    esac
  done
}

# Riordina voci menu: numeri 1…N poi 0 in coda; poi il resto nell'ordine dato
# (separatori -- e lettere, es. H → ---- → TIMESTAMP).
quelo_tui_menu_sort_number_first() {
	local -n _mk=$1 _mi=$2
	local -a nk=() ni=() rk=() ri=()
	local i k tmp a b va vb
	for ((i = 0; i < ${#_mk[@]}; i++)); do
		k="${_mk[i]}"
		if [[ "${k}" =~ ^[0-9]+$ ]]; then
			nk+=("${k}")
			ni+=("${_mi[i]}")
		else
			rk+=("${k}")
			ri+=("${_mi[i]}")
		fi
	done
	for ((a = 0; a < ${#nk[@]}; a++)); do
		for ((b = a + 1; b < ${#nk[@]}; b++)); do
			va=$((10#${nk[a]}))
			vb=$((10#${nk[b]}))
			if ((va == 0)); then va=1000000; fi
			if ((vb == 0)); then vb=1000000; fi
			if ((vb < va)); then
				tmp="${nk[a]}"; nk[a]="${nk[b]}"; nk[b]="${tmp}"
				tmp="${ni[a]}"; ni[a]="${ni[b]}"; ni[b]="${tmp}"
			fi
		done
	done
	_mk=()
	_mi=()
	for ((i = 0; i < ${#nk[@]}; i++)); do
		_mk+=("${nk[i]}")
		_mi+=("${ni[i]}")
	done
	for ((i = 0; i < ${#rk[@]}; i++)); do
		_mk+=("${rk[i]}")
		_mi+=("${ri[i]}")
	done
}

# Menu con tasti espliciti (es. 1 RETE, A aggiorna, 0 spegni).
# Regola: numeri 1…N poi 0; poi lettere/separatori nell'ordine passato.
# Opzione solo RETE: --menu-first status... -- key label ...
quelo_tui_menu_pick() {
  local title="$1" nav_text="$2"
  shift 2
  local menu_first=0 status_gap=0
  local -a status=() keys=() items=() pickable=()
  if [[ "${1:-}" == "--menu-first" ]]; then
    menu_first=1
    shift
    while [[ $# -gt 0 && "$1" != "--" ]]; do
      status+=("$1")
      shift
    done
    [[ "${1:-}" == "--" ]] && shift
  fi
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == "--" ]]; then
      keys+=("--")
      items+=("--")
      shift 1
    elif [[ $# -ge 2 ]]; then
      keys+=("$1")
      items+=("$2")
      shift 2
    else
      break
    fi
  done
  quelo_tui_menu_sort_number_first keys items

  local n=${#items[@]} sel=1 offset=0 max_body key idx i k pi arg color cur hdest
  local drawn=0 row_cnt=0 prev
  local -a row_of=()
  QUELO_GOTO_MAIN=0
  ((n == 0)) && return 1
  for ((i = 0; i < n; i++)); do
    # Non selezionabili: "--" (linea tratteggiata) e "" (riga vuota).
    [[ "${keys[i]}" == "--" || -z "${keys[i]}" ]] || pickable+=("$i")
  done
  local np=${#pickable[@]}
  ((np == 0)) && return 1
  # Preselezione da un'altra pagina: QUELO_MENU_PRESELECT=<chiave>.
  # Serve al ritorno da [L] con APPLICA: l'utente ritrova [L] evidenziata
  # invece della prima voce. Si consuma una volta sola.
  if [[ -n "${QUELO_MENU_PRESELECT:-}" ]]; then
    local pj
    for ((i = 0; i < n; i++)); do
      [[ "${keys[i]}" == "${QUELO_MENU_PRESELECT}" ]] || continue
      for ((pj = 0; pj < np; pj++)); do
        if (( pickable[pj] == i )); then
          sel=$((pj + 1))
          break
        fi
      done
      break
    done
    QUELO_MENU_PRESELECT=""
  fi
  if ((menu_first)); then
    status_gap=1
    max_body=$(( $(quelo_content_last_row) - MENU_ROW - 4 - ${#status[@]} - status_gap ))
  else
    max_body=$(( $(quelo_content_last_row) - MENU_ROW - 4 ))
  fi
  ((max_body < 3)) && max_body=3

  while true; do
    # Disegno completo UNA volta sola; la navigazione Su/Giu' riscrive solo le
    # righe che cambiano (vedi rami up/down). Prima si rifaceva tutto il menu a
    # ogni freccia: 18 righe svuotate + titolo + voci + legenda + footer.
    if (( ! drawn )); then
      quelo_submenu_frame
      local r
      r="$(quelo_draw_header_block "${title}")"
      r="${r//[^0-9]/}"
      [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
      for ((i = 0; i < n; i++)); do
        if [[ -z "${keys[i]}" ]]; then
          # Separatore MUTO: riga vuota, per distanziare le voci come nelle pagine
          # BACKUP e RESTORE. Non e' selezionabile.
          quelo_put_line_raw "${r}" "${C_RESET}" ""
          r=$((r + 1))
          continue
        fi
        if [[ "${keys[i]}" == "--" ]]; then
          quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_hline)"
          r=$((r + 1))
          continue
        fi
        row_of[i]="${r}"
        k="${keys[i]}"
        if ((pickable[sel - 1] == i)); then
          quelo_put_line_raw "${r}" "${C_MENU_SEL}" " > [${k}]  ${items[i]}"
        else
          quelo_put_line_raw "${r}" "${C_MENU}" "   [${k}]  ${items[i]}"
        fi
        r=$((r + 1))
      done
      if ((np > max_body)); then
        quelo_put_line_raw "${r}" "${C_HINT}" "(${sel}/${np})"
        row_cnt="${r}"
        r=$((r + 1))
      fi
      if ((menu_first)); then
        r=$((r + 1))
        for arg in "${status[@]}"; do
          if [[ "${arg}" == "+"* ]]; then
            color="${C_TEXT}"
            arg="${arg#+}"
          elif [[ "${arg}" == "!"* ]]; then
            color="${C_ALARM}"
            arg="${arg#!}"
          elif [[ "${arg}" == *"NON VALIDA"* || "${arg}" == *"FALLITA"* \
            || "${arg}" == *"NESSUNA connessione"* || "${arg}" == *"ERRORE"* \
            || "${arg}" == *"ATTENZIONE"* || "${arg}" == *"PERDERAI"* \
            || "${arg}" == *"RISCHIO"* \
          || "${arg}" == *"NOT VALID"* || "${arg}" == *"FAILED"* \
          || "${arg}" == *"ERROR"* || "${arg}" == *"WARNING"* \
          || "${arg}" == *"YOU WILL LOSE"* || "${arg}" == *"RISK"* \
          || "${arg}" == *"no connection"* ]]; then
            color="${C_ALARM}"
          else
            color="${C_TEXT}"
          fi
          quelo_put_line_raw "${r}" "${color}" "${arg}"
          r=$((r + 1))
        done
      fi
      quelo_status_set_after_content "${r}"
      quelo_put_legend "${nav_text}"
      quelo_busy_stop
      drawn=1
    fi

    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -n "${key}" ]] || continue
    # H universale: apre la Help. Il menu principale ha una voce "H" sua, che
    # continua a gestirla come sempre; negli altri menu (SETTING, RETE, partizioni)
    # H non faceva nulla e ora apre la Help, ridisegnando il menu al ritorno.
    if [[ "${key}" == "h" || "${key}" == "H" ]]; then
      local hkey=0
      for ((i = 0; i < n; i++)); do
        [[ "${keys[i],,}" == "h" ]] && { hkey=1; break; }
      done
      if ((hkey == 0)); then
        quelo_busy_stop
        hdest="$(quelo_nav_help_page)"
        case "${hdest}" in
          menu) quelo_nav_write main; return 3 ;;
          intro) quelo_nav_write intro; return 2 ;;
        esac
        # La Help ha coperto lo schermo: senza questo il menu NON si ridisegna
        # (menu_pick disegna una volta sola) e sembra che ESC non sia tornato
        # indietro.
        drawn=0
        continue
      fi
    fi
    case "${key}" in
      up)
        prev="${pickable[sel - 1]}"
        sel=$((sel - 1))
        ((sel < 1)) && sel=${np}
        cur="${pickable[sel - 1]}"
        quelo_put_line_raw "${row_of[prev]}" "${C_MENU}" "   [${keys[prev]}]  ${items[prev]}"
        quelo_put_line_raw "${row_of[cur]}" "${C_MENU_SEL}" " > [${keys[cur]}]  ${items[cur]}"
        if (( row_cnt > 0 )); then
          quelo_put_line_raw "${row_cnt}" "${C_HINT}" "(${sel}/${np})"
        fi
        continue
        ;;
      down)
        prev="${pickable[sel - 1]}"
        sel=$((sel + 1))
        ((sel > np)) && sel=1
        cur="${pickable[sel - 1]}"
        quelo_put_line_raw "${row_of[prev]}" "${C_MENU}" "   [${keys[prev]}]  ${items[prev]}"
        quelo_put_line_raw "${row_of[cur]}" "${C_MENU_SEL}" " > [${keys[cur]}]  ${items[cur]}"
        if (( row_cnt > 0 )); then
          quelo_put_line_raw "${row_cnt}" "${C_HINT}" "(${sel}/${np})"
        fi
        continue
        ;;
      enter)
        quelo_nav_busy
        quelo_nav_write ok
        printf '%s\n' "${keys[pickable[sel - 1]]}"
        return 0
        ;;
      esc)
        quelo_nav_busy
        quelo_nav_write esc
        return 1
        ;;
      m|M)
        quelo_nav_busy
        quelo_nav_write main
        return 3
        ;;
      i|I)
        quelo_nav_busy
        quelo_nav_write intro
        return 2
        ;;
      [0-9])
        for ((i = 0; i < n; i++)); do
          [[ "${keys[i]}" == "--" ]] && continue
          if [[ "${keys[i]}" == "${key}" ]]; then
            quelo_nav_busy
            quelo_nav_write ok
            printf '%s\n' "${key}"
            return 0
          fi
        done
        ;;
      [a-zA-Z])
        kl="${key,,}"
        for ((i = 0; i < n; i++)); do
          [[ "${keys[i]}" == "--" ]] && continue
          if [[ "${keys[i],,}" == "${kl}" ]]; then
            quelo_nav_busy
            quelo_nav_write ok
            printf '%s\n' "${keys[i]}"
            return 0
          fi
        done
        ;;
    esac
  done
}

# Tanti '*' quanti i caratteri (maschera password, Ctrl+V).
quelo_mask_stars() {
  local s="$1" out="" i
  for ((i = 0; i < ${#s}; i++)); do out+='*'; done
  printf '%s' "${out}"
}

quelo_tui_input_line() {
  local title="$1" prompt="$2" label="$3" default="${4:-}" secret="${5:-0}"
  local input="" r pr col key rest mask=0 pline
  quelo_submenu_frame
  r="$(quelo_draw_header_block "${title}")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  # Il prompt va a capo se e' piu' largo dello schermo: un prompt lungo NON va
  # troncato. Le righe che ci stanno restano identiche, spazi
  # compresi, poi si calcola la riga del campo come prima.
  while IFS= read -r pline; do
    quelo_put_line_raw "${r}" "${C_TEXT}" "${pline}"
    r=$((r + 1))
  done < <(quelo_pause_wrap_lines "${prompt}" "$(quelo_menu_line_width)")
  quelo_status_set_after_content "${r}"
  pr="$(quelo_status_row)"
  quelo_put_line_raw "${pr}" "${C_MENU_SEL}" "${label}"
  quelo_put_legend "${QUELO_NAV_LEGEND}"
  quelo_busy_stop
  col=$((MENU_COL + ${#label}))
  quelo_cup "${pr}" "${col}"
  quelo_puts "${C_TEXT}"
  # Raw a carattere singolo: su fbcon (keymap IT) il backspace in cooked non
  # cancella, la line discipline riceve il codice sbagliato e lo stampa nudo.
  # Qui si gestisce \177/\b in place (come la password), eco visibile.
  quelo_tty_raw
  while true; do
    IFS= read -r -n1 -s key || break
    if [[ -z "${key}" ]]; then
      break
    fi
    if [[ "${key}" == $'\033' ]]; then
      IFS= read -r -n1 -s -t 0.05 rest || true
      if [[ "${rest}" == "[" ]]; then
        IFS= read -r -n1 -s -t 0.05 rest || true
        continue
      fi
      quelo_puts "${C_RESET}"
      quelo_nav_busy
      quelo_nav_write esc
      return 1
    fi
    # Ctrl+V: mostra/nascondi il campo password.
    # Byte 0x16 identico con shift e con Caps Lock: v e V valgono uguale.
    if [[ "${key}" == $'\026' && "${secret}" == "1" ]]; then
      if [[ "${mask}" == "1" ]]; then mask=0; else mask=1; fi
      quelo_cup "${pr}" "${col}"
      if [[ "${mask}" == "1" ]]; then
        quelo_puts "${C_TEXT}$(quelo_mask_stars "${input}")"
      else
        quelo_puts "${C_TEXT}${input}"
      fi
      quelo_cup "${pr}" "$((col + ${#input}))"
      continue
    fi
    # Niente scorciatoia M: il testo puo' contenere m/M.
    if [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
      if [[ -n "${input}" ]]; then
        input="${input%?}"
        # Il footer si ridisegna ogni 0,5 s e lascia il cursore sulla sua riga:
        # riportarlo al campo PRIMA di stampare, altrimenti non si vede nulla.
        quelo_cup "${pr}" "$((col + ${#input}))"
        quelo_puts ' '
        quelo_cup "${pr}" "$((col + ${#input}))"
      fi
      continue
    fi
    if [[ "${key}" == $'\n' || "${key}" == $'\r' ]]; then
      quelo_nav_busy
      break
    fi
    if [[ "${#key}" -eq 1 && "${key}" =~ ^[[:print:]]$ ]]; then
      input+="${key}"
      # Il footer si ridisegna ogni 0,5 s e lascia il cursore sulla sua riga:
      # riportarlo al campo PRIMA di stampare, altrimenti il carattere
      # finisce sul footer e sparisce al tick successivo.
      quelo_cup "${pr}" "$((col + ${#input} - 1))"
      # In chiaro di default; con Ctrl+V gli asterischi.
      if [[ "${mask}" == "1" ]]; then
        quelo_puts '*'
      else
        quelo_puts "${key}"
      fi
    fi
  done
  quelo_puts "${C_RESET}"
  if [[ -z "${input}" && -n "${default}" ]]; then
    input="${default}"
  fi
  printf '%s\n' "${input}"
  return 0
}

quelo_tui_input_password() {
  local title="$1" prompt="$2" nav_text="${3:-${QUELO_NAV_LEGEND}}"
  local pwd="" r row key rest label col mask=0
  QUELO_GOTO_MAIN=0
  label="Password: "
  quelo_submenu_frame
  r="$(quelo_draw_header_block "${title}")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  quelo_put_line_raw "${r}" "${C_TEXT}" "${prompt}"
  r=$((r + 1))
  # Input DOPO il contenuto (riga vuota), legenda SEMPRE in basso — mai sotto la legenda.
  quelo_status_set_after_content "${r}"
  row="$(quelo_status_row)"
  quelo_put_line_raw "${row}" "${C_MENU_SEL}" "${label}"
  quelo_put_legend "${nav_text}"
  quelo_busy_stop
  col=$((MENU_COL + ${#label}))
  quelo_cup "${row}" "${col}"
  quelo_puts "${C_TEXT}"
  quelo_tty_raw
  while true; do
    IFS= read -r -n1 -s key || break
    if [[ -z "${key}" ]]; then
      break
    fi
    if [[ "${key}" == $'\033' ]]; then
      IFS= read -r -n1 -s -t 0.05 rest || true
      if [[ "${rest}" == "[" ]]; then
        IFS= read -r -n1 -s -t 0.05 rest || true
        continue
      fi
      quelo_puts "${C_RESET}"
      quelo_nav_busy
      quelo_nav_write esc
      return 1
    fi
    # Ctrl+V: mostra/nascondi (byte 0x16, uguale con shift e Caps Lock).
    if [[ "${key}" == $'\026' ]]; then
      if [[ "${mask}" == "1" ]]; then mask=0; else mask=1; fi
      quelo_cup "${row}" "${col}"
      if [[ "${mask}" == "1" ]]; then
        quelo_puts "${C_TEXT}$(quelo_mask_stars "${pwd}")"
      else
        quelo_puts "${C_TEXT}${pwd}"
      fi
      quelo_cup "${row}" "$((col + ${#pwd}))"
      continue
    fi
    # Niente scorciatoia M: la password può iniziare per m/M.
    if [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
      if [[ -n "${pwd}" ]]; then
        pwd="${pwd%?}"
        # Footer attivo: riposiziona al campo prima di cancellare (vedi sopra).
        quelo_cup "${row}" "$((col + ${#pwd}))"
        quelo_puts ' '
        quelo_cup "${row}" "$((col + ${#pwd}))"
      fi
      continue
    fi
    if [[ "${key}" == $'\n' || "${key}" == $'\r' ]]; then
      quelo_nav_busy
      break
    fi
    if [[ "${#key}" -eq 1 && "${key}" =~ ^[[:print:]]$ ]]; then
      pwd+="${key}"
      # In chiaro di default; con Ctrl+V gli asterischi.
      quelo_cup "${row}" "$((col + ${#pwd} - 1))"
      if [[ "${mask}" == "1" ]]; then
        quelo_puts '*'
      else
        quelo_puts "${key}"
      fi
    fi
  done
  quelo_puts "${C_RESET}"
  printf '%s\n' "${pwd}"
  return 0
}

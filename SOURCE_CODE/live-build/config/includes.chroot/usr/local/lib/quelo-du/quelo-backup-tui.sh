# Quelo Disk Utility — TUI BACKUP (file-level). Solo questa feature.
# Tutto sulla stessa pagina BACKUP (campi che “esplodono”). Niente sottopagine.
# shellcheck shell=bash

QUELO_BK_TIPO="totale"
QUELO_BK_MODELLO="rsync"
QUELO_BK_MOTORE="rsync"        # restic|rsync|tar.gz|zip — la voce unica del menu
QUELO_BK_CONTENITORE="cartella"
QUELO_BK_SRC_KIND=""
QUELO_BK_SRC_SUMMARY=""
QUELO_BK_SRC_PATH=""
QUELO_BK_DST_KIND=""
QUELO_BK_DST_SUMMARY=""
QUELO_BK_DST_PATH=""
QUELO_BK_CTRL="senza"
QUELO_BK_CTRL_LVL="veloce"   # veloce|medio|completo — vedi quelo_bk_run_ctrl
QUELO_BK_CTRL_LOG="/tmp/quelo-bk-ctrl.out"
# Le differenze hanno un file loro. Nel log dello strumento sono mescolate
# all'elenco delle voci verificate e per contenuto non si distinguono: «tar -t»
# stampa un percorso per voce e «tar -d» stampa un percorso per differenza.
QUELO_BK_CTRL_DIFF_LOG="/tmp/quelo-bk-ctrl-diff.out"
QUELO_BK_EXCL_OS=""          # profilo di esclusioni applicato: linux|windows|macos|dati
QUELO_BK_EXCL_ROWS=()        # «percorso|voci|byte» per ogni regola che ha tolto qualcosa
QUELO_BK_EXCL_ENTRIES=0
QUELO_BK_EXCL_BYTES=0
QUELO_BK_CTRL_MSG=""         # esito leggibile del controllo (barra + log)
QUELO_BK_CTRL_N=0            # voci verificate, o differenze trovate
QUELO_BK_CTRL_TOOL=""        # strumento realmente usato dal livello scelto
QUELO_BK_CTRL_ERR=0          # quanti problemi ha trovato il controllo (0 = nessuno)
QUELO_BK_MAIL_TO=""          # AVVISO MAIL (facoltativo)
QUELO_BK_MSG=""
QUELO_BK_MSG_OK=0
QUELO_BK_SRC_BYTES=0
QUELO_BK_SIM_ROOT="/run/quelo-du/backup-sim"
QUELO_BK_JOB_NAME=""
QUELO_BK_JOB_DIRNAME=""      # base nome (+ suffisso data); archivi: .tar.gz|.zip
# Nome copia dato subito dalla lista della destinazione: NAME_ONLY = registra
# soltanto (nessun job), NAME_SET = il nome è pronto per AVVIA.
QUELO_BK_NAME_ONLY=0
QUELO_BK_NAME_SET=0
QUELO_BK_MNT_ROOT="/mnt/quelo-bk"
QUELO_BK_SRC_MOUNTROOT=""
QUELO_BK_DST_MOUNTROOT=""
QUELO_BK_SRC_OWNED=0
QUELO_BK_DST_OWNED=0
QUELO_BK_LAST_OP=""          # SIMULAZIONE | AVVIA
QUELO_BK_LAST_ESITO=""
QUELO_BK_LAST_DETAIL=""
QUELO_BK_LAST_OUT=""
QUELO_BK_ABORT_LOG=""         # path log scritto su annullamento ESC/M
QUELO_BK_JOB_LOG=""           # path log del job nel bundle (categoria backup/)
QUELO_BK_VERDICT_LINE=""      # riga finale: esito + nome del log
QUELO_BK_VERDICT_COLOR=""
QUELO_BK_VERDICT_ROW=""       # riga usata (vuota = non c'era spazio sotto le barre)
QUELO_BK_MAIL_SENT=0          # 1 = avviso già inviato (evita doppioni / trap)
QUELO_BK_LIST_OFF=0           # prima voce disegnata dell'elenco aperto
QUELO_BK_LIST_MAX=0           # quante voci ci stanno davvero nella zona nera
QUELO_BK_REPORT=""            # pagina finale in testo: la mail e il log dicono la stessa cosa
QUELO_BK_LAST_HINT=""         # riga "Lettura sorgente · scrittura su ..." della pagina job
QUELO_BK_T0=0                 # epoch inizio job: le durate si ricavano anche in mezzo

# Ultimo stato di ogni barra, per riga: la mail rilegge queste e non ricompone
# nulla per conto suo, cosi' non puo' raccontare una cosa diversa dallo schermo.
declare -A QUELO_BK_BAR_TXT=()
QUELO_BK_BAR_ROWS=()
QUELO_BK_BAR_ROW_LAST=0       # prima riga libera dopo l'ultima barra disegnata

# Expand inline: idle|kind|disk|part|dir|opt_copy|opt_dst_list|name|mail|umount_*|sim|run
QUELO_BK_MODE="idle"
QUELO_BK_ROLE="src"          # src|dst|sim|avvia
QUELO_BK_SUB=0
QUELO_BK_DISK=""
QUELO_BK_PART=""
QUELO_BK_FSTYPE=""
QUELO_BK_MOUNT=""
QUELO_BK_CUR=""
QUELO_BK_NAME_DRAFT=""
QUELO_BK_INC_COPY=""         # copia riconosciuta scelta per l'incrementale
QUELO_BK_INC_ACTION=""       # aggiorna | nuova — vuota finche' non conferma
QUELO_BK_DST_FS=""           # FSTYPE della destinazione (findmnt), per l'avviso link
QUELO_BK_LINKS_NOTE=""       # se il job ha saltato i collegamenti (exFAT/FAT)
QUELO_BK_RESTIC_KIND=""      # nuovo | esistente
QUELO_BK_RESTIC_PASS_FILE="" # ${repo}/QUELO-RESTIC.pass
QUELO_BK_RESTIC_PASS=""      # solo in RAM, per la conferma del repo nuovo
QUELO_BK_RESTIC_FILES=0      # file nello snapshot (restic, non find)
QUELO_BK_RESTIC_DIRS=0       # cartelle nello snapshot

# ESCLUSIONI — percorsi relativi alla radice della sorgente, con jolly.
#
# Regola: si esclude solo ciò che non si può ripristinare (pseudo-filesystem,
# swap, ibernazione), ciò che il sistema si rifà da sé (cache, pacchetti
# scaricati) e i cestini. Nient'altro: in particolare NON i log, che sono
# l'unica cosa che spiega perché un sistema è morto, e non var/lib/docker né le
# macchine virtuali, dove stanno dati veri.
#
# Prima era un elenco di NOMI: non sapeva dire var/cache/apt/archives,
# e applicato a ogni profondità buttava via una cartella di dati chiamata media
# o tmp. Ora sono percorsi, e un profilo si aggiunge al comune solo se il disco
# è riconosciuto come quel sistema.
#
# Un percorso che finisce con /* toglie il contenuto e lascia la cartella.
QUELO_BK_EXCL_COMUNE=(
  'lost+found'
  '$Recycle.Bin' '$RECYCLE.BIN' 'RECYCLER'
  'System Volume Information'
  '.Trash' '.Trash-*' '.Trashes'
  '.Spotlight-V100' '.fseventsd' '.TemporaryItems'
)
QUELO_BK_EXCL_LINUX=(
  'proc/*' 'sys/*' 'dev/*' 'run/*'
  'swapfile' 'swap.img' 'var/swap' 'swap/swapfile'
  'tmp/*'
  'var/tmp'
  'var/cache/apt/archives'
  'var/lib/apt/lists'
  'var/cache/fontconfig' 'var/cache/man'
  'home/*/.cache' 'root/.cache'
  'home/*/.local/share/Trash'
)
QUELO_BK_EXCL_WINDOWS=(
  'pagefile.sys' 'swapfile.sys' 'hiberfil.sys'
  'Windows/Temp' 'Users/*/AppData/Local/Temp'
  'Windows/SoftwareDistribution/Download'
  'Windows/Prefetch' 'Windows/CSC'
  'Users/*/AppData/Local/Microsoft/Windows/INetCache'
  'Users/*/AppData/Local/Microsoft/Windows/WebCache'
  'Users/*/AppData/Local/Microsoft/Windows/Explorer'
  'Users/*/AppData/Local/CrashDumps'
  'ProgramData/Microsoft/Windows/WER'
  'MEMORY.DMP' 'Windows/MEMORY.DMP' 'Windows/Minidump' 'DumpStack.log*'
  'Config.Msi' '$WINDOWS.~BT' '$WINDOWS.~WS' '$GetCurrent'
)
QUELO_BK_EXCL_MACOS=(
  'private/var/vm'
  'Library/Caches' 'Users/*/Library/Caches'
  '.DocumentRevisions-V100'
)
# Nascoste quando si sfoglia per scegliere la sorgente: nomi che nessuno usa per
# i propri dati. Qui NON vanno tmp, media, mnt e dev: prima li nascondeva e la
# cartella dell'utente chiamata media non si poteva nemmeno selezionare.
QUELO_BK_HIDE_NAMES=(
  'lost+found' '$Recycle.Bin' '$RECYCLE.BIN' 'RECYCLER'
  'System Volume Information' '.Trashes' '.Spotlight-V100' '.fseventsd'
  '.TemporaryItems' '.DocumentRevisions-V100'
)

# shellcheck disable=SC1091
[[ -f /usr/local/lib/quelo-du/quelo-du-data-lib.sh ]] && . /usr/local/lib/quelo-du/quelo-du-data-lib.sh

quelo_bk_busy() { quelo_busy_start "${1:-${T_BUSY_GENERIC:-Esecuzione in corso}}"; }

# Suffisso data nel nome della copia. Per rsync si aggiunge «_Rsync» PRIMA di
# «_BAK_» (es. PROVA_Rsync_BAK_2026_10_24_21_07): si capisce subito che e' una
# copia rsync e resta compatibile col riconoscimento delle copie nostre, che
# cerca «_BAK_<data>» (quelo_bk_copy_base_name).
# Se il nome passato ($1) finisce gia' per «_Rsync» il suffisso resta il solo
# «_BAK_»: altrimenti a ogni aggiornamento il nome crescerebbe
# (PROVA_Rsync_Rsync_BAK_…). Gli archivi (tar.gz/zip) restano col solo «_BAK_».
quelo_bk_timestamp_suffix() {
  local base="${1:-}" tag="_BAK"
  if [[ "${QUELO_BK_MOTORE}" == "rsync" && "${base}" != *_Rsync ]]; then
    tag="_Rsync_BAK"
  fi
  quelo_date "+${tag}_%Y_%m_%d_%H_%M"
}

quelo_bk_sanitize_basename() {
  local n="$1"
  n="${n#"${n%%[![:space:]]*}"}"
  n="${n%"${n##*[![:space:]]}"}"
  n="${n// /_}"
  n="$(printf '%s' "${n}" | tr -cd 'A-Za-z0-9._-')"
  n="${n:0:40}"
  [[ -n "${n}" && "${n}" =~ ^[A-Za-z0-9] ]] || return 1
  printf '%s' "${n}"
}

quelo_bk_is_excluded_name() {
  local name="$1" n
  for n in "${QUELO_BK_HIDE_NAMES[@]}"; do
    [[ "${name}" == "${n}" ]] && return 0
  done
  return 1
}

# Che sistema c'è sul disco montato: decide quale profilo si aggiunge al comune.
# Se la sorgente è una cartella dentro un disco, e non la radice, resta «dati» e
# si applica solo il comune: i percorsi tipo var/tmp non avrebbero senso.
quelo_bk_src_os() {
  local s="${1%/}"
  [[ -n "${s}" && -d "${s}" ]] || { printf 'dati'; return 0; }
  if [[ -d "${s}/Windows/System32" || -d "${s}/Windows/WinSxS" || -f "${s}/pagefile.sys" ]]; then
    printf 'windows'
    return 0
  fi
  if [[ -d "${s}/System/Library/CoreServices" || -d "${s}/private/var/vm" ]]; then
    printf 'macos'
    return 0
  fi
  if [[ -f "${s}/etc/os-release" || -d "${s}/etc/apt" || -d "${s}/usr/lib/systemd" ]]; then
    printf 'linux'
    return 0
  fi
  printf 'dati'
}

# I percorsi da escludere per QUESTA sorgente: comune + profilo del sistema.
# Uno per riga: i percorsi contengono spazi (System Volume Information).
quelo_bk_exclude_list() {
  local src="${1:-${QUELO_BK_SRC_PATH}}" os
  os="$(quelo_bk_src_os "${src}")"
  printf '%s\n' "${QUELO_BK_EXCL_COMUNE[@]}"
  case "${os}" in
    linux) printf '%s\n' "${QUELO_BK_EXCL_LINUX[@]}" ;;
    windows) printf '%s\n' "${QUELO_BK_EXCL_WINDOWS[@]}" ;;
    macos) printf '%s\n' "${QUELO_BK_EXCL_MACOS[@]}" ;;
  esac
}

quelo_bk_path_forbidden() {
  local p="${1%/}"
  case "${p}" in
    /dev|/proc|/sys|/run|/tmp|/lost+found|/mnt|/media) return 0 ;;
    /dev/*|/proc/*|/sys/*|/run/*) return 0 ;;
  esac
  return 1
}

# Il file che riconosce una copia fatta da noi. Dentro ogni copia «cartella»
# finisce un file di testo con la storia della copia: quando e' nata, quando e
# quante volte e' stata aggiornata, da quale sorgente, con quale profilo di
# esclusioni. Serve per tre cose, e la terza e' la meno ovvia:
#   1. l'incrementale propone solo copie nostre, perche' rsync --delete su una
#      cartella qualsiasi la svuoterebbe di tutto cio' che non sta in sorgente;
#   2. l'elenco mostra data e dimensione senza dover misurare le cartelle;
#   3. il profilo di esclusioni registrato permette di accorgersi se cambia: con
#      un profilo diverso l'aggiornamento cancellerebbe dalla copia quello che
#      oggi si esclude, e senza questo file nessuno saprebbe perche'.
QUELO_BK_COPY_MARK="QUELO-BACKUP.txt"

# rsync: /percorso è ancorato alla radice del trasferimento.
quelo_bk_rsync_exclude_args() {
  local n
  # Il file di riconoscimento vive nella destinazione e non nella sorgente:
  # senza questa riga il primo --delete lo cancellerebbe, e al giro dopo la
  # copia non sarebbe piu' riconoscibile. Escluso, rsync lo lascia stare.
  printf '%s\n' "--exclude=/${QUELO_BK_COPY_MARK}"
  while IFS= read -r n; do
    [[ -n "${n}" ]] && printf '%s\n' "--exclude=/${n}"
  done < <(quelo_bk_exclude_list)
}

# restic: gli exclude sono in stile gitignore, /nome = solo in radice della
# sorgente, come --exclude=/nome di rsync.
quelo_bk_restic_exclude_args() {
  local n
  while IFS= read -r n; do
    [[ -n "${n}" ]] && printf '%s\n' "--exclude=/${n}"
  done < <(quelo_bk_exclude_list)
}

QUELO_BK_RESTIC_PASS_NAME="QUELO-RESTIC.pass"

quelo_bk_is_restic() {
  [[ "${QUELO_BK_MODELLO}" == "restic" ]]
}

# Un repo restic ha config + data + snapshots + keys. Un file sciolto col
# nome "config" non basta: non dobbiamo scambiare una cartella qualsiasi.
quelo_bk_restic_is_repo() {
  local d="${1%/}"
  [[ -n "${d}" && -d "${d}" ]] || return 1
  [[ -f "${d}/config" && -d "${d}/data" && -d "${d}/snapshots" && -d "${d}/keys" ]]
}

# Vuota, oppure solo il file password che abbiamo scritto noi prima di init.
# Senza questo, AVVIA salva QUELO-RESTIC.pass e subito dopo rifiuta la cartella.
quelo_bk_restic_dir_empty() {
  local d="${1%/}" f
  [[ -d "${d}" ]] || return 1
  while IFS= read -r f; do
    [[ -n "${f}" ]] || continue
    [[ "$(basename "${f}")" == "${QUELO_BK_RESTIC_PASS_NAME}" ]] && continue
    return 1
  done < <(find "${d}" -mindepth 1 -maxdepth 1 -print 2>/dev/null)
  return 0
}

quelo_bk_restic_pass_path() {
  printf '%s/%s' "${1%/}" "${QUELO_BK_RESTIC_PASS_NAME}"
}

quelo_bk_restic_snap_n() {
  local d="${1%/}" n
  n="$(find "${d}/snapshots" -type f 2>/dev/null | wc -l)"
  n="${n// /}"
  [[ "${n}" =~ ^[0-9]+$ ]] || n=0
  printf '%s' "${n}"
}

# Etichetta per l'elenco: nome, quanti snapshot, ultima modifica.
quelo_bk_restic_repo_label() {
  local d="${1%/}" n last
  n="$(quelo_bk_restic_snap_n "${d}")"
  last="$(find "${d}/snapshots" -type f -printf '%TY-%Tm-%Td %TH:%TM\n' 2>/dev/null | sort | tail -1)"
  if [[ -n "${last}" ]]; then
    quelo_fmt "${T_BK_REPO_LABEL_DATE:-@NAME@  restic · @N@ snapshot · ultimo @DATE@}" \
      "NAME=$(basename "${d}")" "N=${n}" "DATE=${last}"
  else
    quelo_fmt "${T_BK_REPO_LABEL:-@NAME@  restic · @N@ snapshot}" \
      "NAME=$(basename "${d}")" "N=${n}"
  fi
}

# Repo restic figli di una cartella (un livello).
quelo_bk_restic_scan() {
  local parent="${1%/}" d
  [[ -d "${parent}" ]] || return 0
  while IFS= read -r d; do
    [[ -n "${d}" ]] || continue
    quelo_bk_restic_is_repo "${d}" && printf '%s\n' "${d}"
  done < <(find "${parent}" -mindepth 1 -maxdepth 1 -xdev -type d -printf '%p\n' 2>/dev/null | LC_ALL=C sort)
}

# Ultima riga JSON di restic --json: percento (0-10000) e i conteggi per le barre.
# I contatori si prendono come MASSIMO su tutte le righe, non come ultima riga
# letta. Quando il job viene annullato restic muore a meta' e l'ultima riga
# puo' essere uno status parziale, con bytes_done assente o a zero: leggendo
# solo quella, il log di un abort diceva «file 1973 / byte scritti 0» anche
# quando aveva gia' letto centinaia di MB. I contatori di restic crescono e
# non tornano indietro, quindi il massimo e' il progresso vero.
quelo_bk_restic_progress_line() {
  python3 - "${1}" <<'PY'
import json, sys
path = sys.argv[1]
rows = []
try:
    with open(path, "r", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                o = json.loads(line)
            except Exception:
                continue
            if o.get("message_type") in ("status", "summary"):
                rows.append(o)
except OSError:
    pass

def pick(keys):
    best = 0
    for o in rows:
        for k in keys:
            v = o.get(k)
            if v is None:
                continue
            try:
                i = int(float(v))
            except Exception:
                continue
            if i > best:
                best = i
            break
    return best

pct = 0
for o in rows:
    v = o.get("percent_done")
    if v is None:
        continue
    try:
        i = int(float(v) * 10000)
    except Exception:
        continue
    if i > pct:
        pct = i
if pct > 10000:
    pct = 10000
if pct < 0:
    pct = 0
fd = pick(("files_done", "files_restored", "total_files_processed", "files_new"))
tf = pick(("total_files", "total_files_processed", "files_new"))
bd = pick(("bytes_done", "bytes_restored", "total_bytes_processed"))
tb = pick(("total_bytes", "total_bytes_processed"))
ad = pick(("bytes_added", "data_added"))
ndirs = pick(("dirs_new",))
nnew = pick(("files_new",))
print(pct, fd, tf, bd, tb, ad, ndirs, nnew)
PY
}

# Ultimo «N / M packs» di restic check (stdout su file, anche con \\r).
# Stampa: percento 0-10000, N, M. Senza numeri: 0 0 0.
quelo_bk_restic_check_prog() {
  python3 - "${1}" <<'PY'
import re, sys
path = sys.argv[1]
try:
    data = open(path, "r", errors="replace").read().replace("\r", "\n")
except OSError:
    print("0 0 0")
    raise SystemExit
n = m = 0
for match in re.finditer(r"(\d+)\s*/\s*(\d+)\s+packs?\b", data, re.I):
    n, m = int(match.group(1)), int(match.group(2))
if m > 0:
    pct = (n * 10000) // m
    if pct > 10000:
        pct = 10000
else:
    pct = 0
print(pct, n, m)
PY
}

# Valore di una riga «chiave: valore» del file di riconoscimento.
quelo_bk_copy_field() {
  local dir="${1%/}" key="$2" f
  f="${dir}/${QUELO_BK_COPY_MARK}"
  [[ -n "${dir}" && -f "${f}" ]] || return 1
  awk -v k="${key}" '
    index($0, k ":") == 1 {
      v = substr($0, length(k) + 2)
      sub(/^[ \t]+/, "", v)
      print v
      exit
    }' "${f}" 2>/dev/null
}

# 0 = questa cartella e' una copia nostra. Il campo che conta e' la sorgente:
# un file col nome giusto ma vuoto non basta per far puntare lì un --delete.
quelo_bk_copy_is() {
  local dir="${1%/}" src
  [[ -n "${dir}" && -d "${dir}" ]] || return 1
  src="$(quelo_bk_copy_field "${dir}" sorgente 2>/dev/null || true)"
  [[ -n "${src}" ]]
}

# Scrive o aggiorna il file dentro la copia.
# $1=cartella  $2=voci  $3=byte  $4=esito del controllo (facoltativo)
# La data di nascita non si tocca e gli aggiornamenti si contano: se il file
# c'e' gia', la copia ha una storia e va conservata.
quelo_bk_copy_mark_write() {
  local dir="${1%/}" voci="${2:-0}" byte="${3:-0}" ctrl="${4:-}"
  local f nata="" n_agg=0 ora ver=""
  [[ -n "${dir}" && -d "${dir}" ]] || return 1
  f="${dir}/${QUELO_BK_COPY_MARK}"
  ora="$(quelo_date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date '+%Y-%m-%d %H:%M:%S')"
  if [[ -f "${f}" ]]; then
    nata="$(quelo_bk_copy_field "${dir}" creata 2>/dev/null || true)"
    n_agg="$(quelo_bk_copy_field "${dir}" aggiornamenti 2>/dev/null || true)"
    [[ "${n_agg}" =~ ^[0-9]+$ ]] || n_agg=0
    n_agg=$((n_agg + 1))
  fi
  [[ -n "${nata}" ]] || nata="${ora}"
  [[ -r /etc/quelo-du/version ]] && ver="$(head -1 /etc/quelo-du/version 2>/dev/null || true)"
  {
    printf 'Quelo Disk Utility — COPIA DI BACKUP\n'
    printf '===================================\n\n'
    printf '%s\n' "Questa cartella contiene una copia di backup fatta da Quelo Disk Utility."
    printf '%s\n' "Il file serve a riconoscerla: senza di lui la copia non compare tra quelle"
    printf '%s\n' "che il backup incrementale sa aggiornare. Cancellarlo non rovina i dati,"
    printf '%s\n\n' "e non va spostato dentro le sottocartelle."
    printf 'sorgente: %s\n' "${QUELO_BK_SRC_PATH}"
    printf 'creata: %s\n' "${nata}"
    printf 'aggiornata: %s\n' "${ora}"
    printf 'aggiornamenti: %s\n' "${n_agg}"
    printf 'esclusioni: %s\n' "${QUELO_BK_EXCL_OS:-dati}"
    printf 'voci: %s\n' "${voci}"
    printf 'byte: %s\n' "${byte}"
    printf 'controllo: %s\n' "${ctrl:-nessuno}"
    printf 'host: %s\n' "$(hostname 2>/dev/null || echo n/d)"
    printf 'versione: %s\n' "${ver:-n/d}"
  } >"${f}" 2>/dev/null || return 1
  # Su exFAT il file appena scritto puo' restare nella cache: se la corrente
  # va via prima dello smontaggio, la copia perde il riconoscimento.
  sync -f "${f}" 2>/dev/null || sync 2>/dev/null || true
  return 0
}

# Una riga per la scansione: path|creata|aggiornata|byte|sorgente
quelo_bk_copy_scan_line() {
  local dir="${1%/}"
  printf '%s|%s|%s|%s|%s\n' \
    "${dir}" \
    "$(quelo_bk_copy_field "${dir}" creata 2>/dev/null || true)" \
    "$(quelo_bk_copy_field "${dir}" aggiornata 2>/dev/null || true)" \
    "$(quelo_bk_copy_field "${dir}" byte 2>/dev/null || true)" \
    "$(quelo_bk_copy_field "${dir}" sorgente 2>/dev/null || true)"
}

# 0 se la copia e' della sorgente scelta adesso. Senza sorgente ancora scelta
# ogni copia va bene: la verifica si fara' quando la sorgente arriva.
quelo_bk_copy_src_match() {
  local marked="${1:-}" want
  [[ -n "${QUELO_BK_SRC_PATH}" ]] || return 0
  want="$(quelo_bk_path_norm "${QUELO_BK_SRC_PATH}")"
  [[ "$(quelo_bk_path_norm "${marked}")" == "${want}" ]]
}

# Copie riconosciute in $1: la cartella stessa e i figli diretti.
# Non si scende piu' in basso: una copia puo' contenere altre copie (backup
# di un disco che gia' ne aveva) e quelle non si devono aggiornare da qui.
# Ordine: nate prima. La prima e' la piu' vecchia, quella da aggiornare se
# si fa la rotazione a due copie.
quelo_bk_copy_scan() {
  local root="${1%/}" d
  [[ -n "${root}" && -d "${root}" ]] || return 0
  (
    shopt -s nullglob
    if quelo_bk_copy_is "${root}"; then
      quelo_bk_copy_scan_line "${root}"
    fi
    for d in "${root}"/*/; do
      d="${d%/}"
      quelo_bk_copy_is "${d}" || continue
      quelo_bk_copy_scan_line "${d}"
    done
  ) | LC_ALL=C sort -t'|' -k2,2
}

# Testo di una voce nell'elenco copie. $1=path $2=creata $3=byte $4=1 se consigliata
quelo_bk_copy_list_label() {
  local dir="${1%/}" creata="${2:-}" byte="${3:-0}" cons="${4:-0}"
  local name date sz mark=""
  name="$(basename "${dir}")"
  date="${creata%% *}"
  [[ -n "${date}" ]] || date="?"
  sz="$(quelo_bk_human "${byte}" 2)"
  [[ "${cons}" == "1" ]] && mark="${T_BK_COPY_CONS:-consigliata · }"
  [[ "${name}" == *_IN_CORSO* ]] && mark="${mark}${T_BK_COPY_BROKEN:-interrotta · }"
  printf '%s%s  %s  %s' "${mark}" "${name}" "${date}" "${sz}"
}

# Nome della copia senza timestamp e senza il suffisso di lavoro interrotto.
# Da winsozz_BAK_2026_09_11_21_42 nasce di nuovo winsozz, e ci si riattacca
# la data di oggi. Se il nome non e' nostro, si lascia com'e'.
quelo_bk_copy_base_name() {
  local n
  n="$(basename "${1:-}")"
  n="${n%_IN_CORSO}"
  if [[ "${n}" =~ ^(.*)_BAK_[0-9]{4}_[0-9]{2}_[0-9]{2}_[0-9]{2}_[0-9]{2}$ ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
    return 0
  fi
  printf '%s' "${n}"
}

# Testo della scelta a/b, per il riassunto e la riga TIPO.
quelo_bk_inc_action_label() {
  case "${1:-}" in
    aggiorna) printf '%s' "${T_BK_INC_AGG:-Aggiorna destinazione}" ;;
    nuova) printf '%s' "${T_BK_INC_NEW:-Crea nuova destinazione}" ;;
    *) printf '%s' "${T_BK_INC_NONE:-non scelta}" ;;
  esac
}

# Prefisso da tenere nel nome: quello della copia (tutto prima di _BAK_data).
# Senza copia, la piu' vecchia nella cartella dest della stessa sorgente;
# se non c'e' ancora niente, il nome della cartella sorgente.
quelo_bk_inc_name_prefix() {
  local crow cdir rest ccreata cagg cbyte csrc
  if [[ -n "${QUELO_BK_INC_COPY}" ]]; then
    quelo_bk_copy_base_name "${QUELO_BK_INC_COPY}"
    return 0
  fi
  if [[ -n "${QUELO_BK_DST_PATH}" ]]; then
    while IFS= read -r crow; do
      [[ -n "${crow}" ]] || continue
      cdir="${crow%%|*}"
      rest="${crow#*|}"
      ccreata="${rest%%|*}"
      rest="${rest#*|}"
      cagg="${rest%%|*}"
      rest="${rest#*|}"
      cbyte="${rest%%|*}"
      csrc="${rest#*|}"
      quelo_bk_copy_src_match "${csrc}" || continue
      quelo_bk_copy_base_name "${cdir}"
      return 0
    done < <(quelo_bk_copy_scan "${QUELO_BK_DST_PATH}")
  fi
  if [[ -n "${QUELO_BK_SRC_PATH}" && "${QUELO_BK_SRC_PATH}" != "/" ]]; then
    printf '%s' "$(basename "${QUELO_BK_SRC_PATH}")"
    return 0
  fi
  printf 'backup'
}

# Dove nasce la cartella del job. Aggiorna: accanto alla copia scelta.
# Crea nuova: nella cartella destinazione, senza toccare le copie gia' li'.
quelo_bk_inc_job_parent() {
  local p
  if [[ "${QUELO_BK_INC_ACTION}" == "nuova" ]]; then
    p="${QUELO_BK_DST_PATH%/}"
    [[ -n "${p}" && -d "${p}" && -w "${p}" ]] || {
      printf 'Cartella non scrivibile: %s' "${p:-(vuota)}"
      return 1
    }
    printf '%s' "${p}"
    return 0
  fi
  quelo_bk_inc_parent "${QUELO_BK_INC_COPY}"
}

# Percorso normalizzato per i confronti: via i link, niente slash finale.
# Senza realpath un /mnt/disco/./dati o un link passerebbero i controlli.
quelo_bk_path_norm() {
  local p="${1%/}" r
  [[ -n "${p}" ]] || p="/"
  if command -v realpath >/dev/null 2>&1; then
    r="$(realpath -m "${p}" 2>/dev/null || true)"
    [[ -n "${r}" ]] && {
      printf '%s' "${r}"
      return 0
    }
  fi
  printf '%s' "${p}"
}

# Filesystem della cartella: quello del mount, non quello dell'ultima partizione
# scelta (che puo' essere rimasto quello della sorgente).
quelo_bk_path_fstype() {
  local p="$1" t
  [[ -n "${p}" ]] || { printf ''; return 1; }
  t="$(findmnt -no FSTYPE -T "${p}" 2>/dev/null | head -1 || true)"
  printf '%s' "${t}"
}

quelo_bk_fs_label() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" in
    exfat | fuseexfat) printf 'exFAT' ;;
    vfat | fat32 | fat) printf 'FAT32' ;;
    msdos) printf 'FAT' ;;
    *) printf '%s' "${1:-?}" ;;
  esac
}

# 0 = questo FS non tiene collegamenti (ne' permessi Unix). NTFS da Linux
# spesso li tiene: non sta in questo elenco finche' non lo vediamo sulla macchina.
quelo_bk_fs_no_links() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" in
    exfat | fuseexfat | vfat | msdos | fat | fat32) return 0 ;;
    *) return 1 ;;
  esac
}

# Avviso da mostrare PRIMA del job. Vuoto se la dest tiene i link o se si
# scrive un archivio (tar.gz/zip tengono i link dentro il file).
quelo_bk_dst_links_avviso() {
  local fs="${QUELO_BK_DST_FS:-}"
  [[ "${QUELO_BK_CONTENITORE}" == "cartella" || "${QUELO_BK_TIPO}" == "incrementale" ]] || return 1
  [[ -n "${fs}" ]] || fs="$(quelo_bk_path_fstype "${QUELO_BK_DST_PATH}")"
  quelo_bk_fs_no_links "${fs}" || return 1
  printf '%s' "$(quelo_fmt "${T_BK_LINKS_WARN:-ATTENZIONE STAI SALVANDO SU @FS@ CHE NON SUPPORTA I LINK}" "FS=$(quelo_bk_fs_label "${fs}")")"
}

# Dest accettata: il messaggio diventa l'avviso (rosso), la destinazione resta.
quelo_bk_dst_apply_links_avviso() {
  local a
  a="$(quelo_bk_dst_links_avviso || true)"
  [[ -n "${a}" ]] || return 1
  QUELO_BK_MSG="${a}"
  QUELO_BK_MSG_OK=0
  return 0
}

# 0 = nel log di rsync gli unici errori sono link/speciali/attributi che quel
# FS non sa tenere. 1 = c'e' un errore vero (I/O, spazio, file non scritto)
# oppure il log non si legge. La riga-riassunto "code 23" non conta: e' il
# sommario, non un file.
quelo_bk_rsync_only_nolink_errs() {
  local log="${1:-/tmp/quelo-bk-job.out}"
  [[ -f "${log}" ]] || return 1
  awk '
    BEGIN { bad=0; skip=0 }
    /^[[:space:]]*$/ { next }
    /^rsync error: some files\/attrs were not transferred/ { next }
    /symlink .* failed: Operation not permitted/ { skip++; next }
    /hard link .* failed: Operation not permitted/ { skip++; next }
    /mkfifo .* failed: Operation not permitted/ { skip++; next }
    /failed to set permissions/ { skip++; next }
    /failed to set times/ { skip++; next }
    /failed to set owner/ { skip++; next }
    /failed to set ownership/ { skip++; next }
    /chown .* failed: Operation not permitted/ { skip++; next }
    /chmod .* failed: Operation not permitted/ { skip++; next }
    /xattr/ && /Operation not permitted/ { skip++; next }
    /^rsync: / { bad++; next }
    END { if (bad > 0) exit 1; if (skip == 0) exit 1; exit 0 }
  ' "${log}"
}

# 0 se "$1" e' dentro "$2", o uguale.
quelo_bk_path_inside() {
  local a b
  a="$(quelo_bk_path_norm "$1")"
  b="$(quelo_bk_path_norm "$2")"
  [[ "${a}" == "${b}" || "${a}" == "${b%/}/"* ]]
}

# Conflitto fra output del job e sorgente. Stampa il motivo; rc 1 = da bloccare.
#
# Due guai distinti:
#  - output DENTRO la sorgente: l'archivio che cresce e' un file nuovo dentro
#    l'albero da archiviare, quindi tar finisce per archiviare se stesso e in
#    cartella rsync copia dentro se stesso. E' il loop.
#  - output che CONTIENE la sorgente: peggio, perche' il ramo cartella fa
#    "rm -rf ${dest_out}" prima di copiare. Con sorgente /mnt/d/dati,
#    destinazione /mnt/d e nome job "dati" l'output e' /mnt/d/dati: la sorgente
#    verrebbe cancellata. Il controllo su destinazione = sorgente non lo vedeva,
#    perche' il nome del job entra nel percorso solo dopo.
quelo_bk_out_conflict() {
  local out="${1:-}" src="${2:-}"
  [[ -n "${out}" && -n "${src}" ]] || return 0
  if quelo_bk_path_inside "${src}" "${out}"; then
    printf 'Uscita del job dentro/uguale alla sorgente: verrebbe cancellata.'
    return 1
  fi
  if quelo_bk_path_inside "${out}" "${src}"; then
    printf 'Backup dentro la cartella da salvare: si creerebbe un loop.'
    return 1
  fi
  return 0
}

# Path output job: sim→RAM, avvia→DEST. cartella=dir; tar.gz/zip=file unico.
quelo_bk_job_out_path() {
  local op="$1" base parent
  if [[ "${op}" == "sim" ]]; then
    parent="${QUELO_BK_SIM_ROOT}"
  else
    parent="${QUELO_BK_DST_PATH}"
  fi
  base="${QUELO_BK_JOB_DIRNAME}"
  case "${QUELO_BK_CONTENITORE}" in
    tar.gz) printf '%s/%s.tar.gz' "${parent}" "${base}" ;;
    zip) printf '%s/%s.zip' "${parent}" "${base}" ;;
    *) printf '%s/%s' "${parent}" "${base}" ;;
  esac
}

# tar gira come «tar -C sorgente ... -cvzf dest .»: le voci si chiamano ./nome.
# Il ./ ancora l'esclusione alla radice. Senza, --exclude=tmp valeva per ogni
# cartella chiamata tmp a qualunque profondità e il backup la saltava in
# silenzio (anche il controllo Completo, che usa gli stessi esclusi, non poteva
# accorgersene).
quelo_bk_tar_exclude_args() {
  local n
  while IFS= read -r n; do
    [[ -n "${n}" ]] && printf '%s\n' "--exclude=./${n}"
  done < <(quelo_bk_exclude_list)
}

# zip vuole due schemi per togliere una cartella: la cartella e il contenuto.
# Per i percorsi che finiscono con /* (togli il contenuto, tieni la cartella)
# serve /?*: per zip il jolly accetta anche il vuoto, quindi «proc/*» prendeva
# pure la voce «proc/» e il guscio della cartella non arrivava nell'archivio —
# e un Linux senza /proc non si avvia.
quelo_bk_zip_exclude_args() {
  local n
  while IFS= read -r n; do
    [[ -n "${n}" ]] || continue
    printf '%s\n' "-x"
    if [[ "${n}" == */\* ]]; then
      printf '%s\n' "${n%/\*}/?*"
      continue
    fi
    printf '%s\n' "${n}"
    printf '%s\n' "-x"
    printf '%s\n' "${n}/*"
  done < <(quelo_bk_exclude_list)
}

# Poll tasto non bloccante (timeout ~0.3s). Usato durante AVVIA/SIM.
# Alt+S = screenshot (non ESC). ESC = annulla. M = menu.
quelo_bk_poll_key() {
  local k rest ord
  quelo_tty_raw
  if ! IFS= read -r -n1 -s -d '' -t 0.3 k 2>/dev/null; then
    printf '\n'
    return 0
  fi
  if [[ -z "${k}" || "${k}" == $'\n' || "${k}" == $'\r' ]]; then
    echo enter
    return 0
  fi
  # Alt+S a 8° bit (come quelo_read_key)
  printf -v ord '%d' "'${k}"
  if ((ord == 243 || ord == 211)); then
    quelo_screenshot_try
    printf '\n'
    return 0
  fi
  if [[ "${k}" == $'\033' ]]; then
    IFS= read -r -n1 -s -d '' -t 0.05 rest || true
    if [[ "${rest}" == "[" ]]; then
      IFS= read -r -n1 -s -d '' -t 0.05 rest || true
      case "${rest}" in
        A) echo up ;;
        B) echo down ;;
        C) echo right ;;
        D) echo left ;;
        *) echo esc ;;
      esac
      return 0
    fi
    # Alt+S: ESC + s/S → screenshot, NON annullare il job
    if [[ "${rest}" == "s" || "${rest}" == "S" ]]; then
      quelo_screenshot_try
      printf '\n'
      return 0
    fi
    echo esc
    return 0
  fi
  printf '%s\n' "${k}"
}

quelo_bk_stop_job_pid() {
  local pid="$1" i
  [[ -n "${pid}" ]] || return 0
  # I FIGLI PRIMA DEL PADRE: uccidendo prima la subshell, i suoi figli
  # (partclone, zstd, tar, ...) vengono riadottati da init e pkill -P non li
  # trova piu'. Restavano vivi dopo un ESC e tenevano aperta la pipe dello
  # stdout della TUI: la schermata si bloccava su "Working" (18 dic 2026).
  pkill -TERM -P "${pid}" 2>/dev/null || true
  for i in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -P "${pid}" >/dev/null 2>&1 || break
    sleep 0.15
  done
  # Figli ancora vivi (ignorano TERM): KILL, sempre col padre ancora vivo.
  if pgrep -P "${pid}" >/dev/null 2>&1; then
    pkill -KILL -P "${pid}" 2>/dev/null || true
  fi
  # Solo ora il padre (la subshell della pipeline).
  kill -TERM "${pid}" 2>/dev/null || true
  for i in 1 2 3 4 5 6 7 8; do
    kill -0 "${pid}" 2>/dev/null || return 0
    sleep 0.15
  done
  pkill -KILL -P "${pid}" 2>/dev/null || true
  kill -KILL "${pid}" 2>/dev/null || true
}

# Log di cosa stava succedendo al momento dello stop (ESC/M).
# Arg: motivo · dettaglio lettura · dettaglio compr · dettaglio scrittura · pct_l · pct_c · pct_s · nfiles · n_done · need · done · pid
quelo_bk_write_abort_log() {
  local reason="$1" det_l="$2" det_c="$3" det_s="$4"
  local pct_l="$5" pct_c="$6" pct_s="$7" nfiles="$8" n_done="$9" need="${10}" done="${11}" jpid="${12}"
  local logf stamp dest_copy job_tail
  stamp="$(quelo_date '+%Y%m%d-%H%M%S')"
  logf="/tmp/quelo-bk-abort-${stamp}.log"
  job_tail=""
  if [[ -f /tmp/quelo-bk-job.out ]]; then
    job_tail="$(tail -n 80 /tmp/quelo-bk-job.out 2>/dev/null || true)"
  fi
  {
    printf 'Quelo Disk Utility — LOG ABORT BACKUP\n'
    printf 'Motivo: %s\n' "${reason}"
    printf 'Data: %s\n' "$(quelo_date '+%Y-%m-%d %H:%M:%S')"
    printf 'Host: %s\n' "$(hostname 2>/dev/null || echo n/d)"
    printf 'Operazione: %s\n' "${QUELO_BK_LAST_OP}"
    printf 'Scrittura: %s\n' "$(quelo_bk_label_tipo)"
    printf 'Motore: %s\n' "$(quelo_bk_label_modello_line)"
    printf 'Contenitore: %s\n' "${QUELO_BK_CONTENITORE}"
    printf 'Controllo: %s\n' "$(quelo_bk_label_ctrl)"
    printf 'Sorgente: %s\n' "${QUELO_BK_SRC_PATH}"
    printf 'Destinazione: %s\n' "${QUELO_BK_DST_PATH}"
    printf 'Output: %s\n' "${QUELO_BK_LAST_OUT}"
    printf 'Nome job: %s\n' "${QUELO_BK_JOB_DIRNAME}"
    printf 'PID job: %s\n' "${jpid:-n/d}"
    printf '\nStato barre al momento dello stop:\n'
    if quelo_bk_is_restic; then
      printf '  Stato avanzamento: %s  %s\n' "$(quelo_bk_pct_fmt "${pct_l:-0}")" "${det_l:-—}"
    else
      printf '  Lettura:      %s  %s\n' "$(quelo_bk_pct_fmt "${pct_l:-0}")" "${det_l:-—}"
      if [[ "${QUELO_BK_CONTENITORE}" == "tar.gz" || "${QUELO_BK_CONTENITORE}" == "zip" ]]; then
        printf '  Compressione: %s  %s\n' "$(quelo_bk_pct_fmt "${pct_c:-0}")" "${det_c:-—}"
      fi
      printf '  Scrittura:    %s  %s\n' "$(quelo_bk_pct_fmt "${pct_s:-0}")" "${det_s:-—}"
    fi
    printf '\nContatori: file %s / %s · byte scritti %s · stima sorgente %s\n' \
      "${n_done:-0}" "${nfiles:-0}" "${done:-0}" "${need:-0}"
    printf '\n--- Ultime righe output strumento (/tmp/quelo-bk-job.out) ---\n'
    if [[ -n "${job_tail}" ]]; then
      printf '%s\n' "${job_tail}"
    else
      printf '(vuoto — nessuno output dallo strumento prima dello stop)\n'
    fi
  } >"${logf}"
  QUELO_BK_ABORT_LOG="${logf}"
  # Copia su DEST se scrivibile (accanto all'output).
  if [[ -n "${QUELO_BK_DST_PATH}" && -d "${QUELO_BK_DST_PATH}" && -w "${QUELO_BK_DST_PATH}" ]]; then
    dest_copy="${QUELO_BK_DST_PATH}/${QUELO_BK_JOB_DIRNAME:-backup}_ABORT_${stamp}.log"
    cp -f "${logf}" "${dest_copy}" 2>/dev/null && QUELO_BK_ABORT_LOG="${dest_copy}" || true
  fi
  printf '%s' "${QUELO_BK_ABORT_LOG}"
}

# Accoda l'esito mail al log del job. Il file e' gia' chiuso (e magari
# allegato): si scrive DOPO msmtp, cosi' su QUELO-DATA si legge il vero esito.
quelo_job_log_mail_note() {
  local logf="$1" line="$2"
  [[ -n "${logf}" && -f "${logf}" && -n "${line}" ]] || return 0
  {
    printf '\n-- Mail --\n'
    printf 'Avviso: %s\n' "${line}"
  } >>"${logf}" 2>/dev/null || true
}

# Mail avviso (facoltativa). Usa SMTP già configurato in RETE.
#
# Il corpo e' la pagina finale del job in testo (QUELO_BK_REPORT), non un elenco
# di campi: chi la legge dal telefono vede quello che avrebbe visto a schermo.
# I dettagli - differenze una per una, uscita degli strumenti - stanno nel log
# allegato, e l'ultima riga lo dice.
quelo_bk_send_notify_mail() {
  local to="${QUELO_BK_MAIL_TO}" subject body html msgfile rc errs
  local can_attach=0
  local -a att=()
  if [[ -z "${to}" ]]; then
    quelo_job_log_mail_note "${QUELO_BK_JOB_LOG}" "non richiesta (nessun destinatario)"
    return 0
  fi
  [[ "${QUELO_BK_MAIL_SENT:-0}" -eq 1 ]] && return 0
  if ! command -v msmtp >/dev/null 2>&1; then
    QUELO_BK_MSG="${QUELO_BK_MSG:+${QUELO_BK_MSG} · }${T_BK_MAIL_NO_MSMTP:-Mail: msmtp assente}"
    quelo_job_log_mail_note "${QUELO_BK_JOB_LOG}" "FALLITA: msmtp assente"
    return 1
  fi
  if ! command -v quelo_email_load >/dev/null 2>&1; then
    QUELO_BK_MSG="${QUELO_BK_MSG:+${QUELO_BK_MSG} · }${T_BK_MAIL_NO_LIB:-Mail: lib email assente}"
    quelo_job_log_mail_note "${QUELO_BK_JOB_LOG}" "FALLITA: lib email assente"
    return 1
  fi
  quelo_email_load 2>/dev/null || true
  if ! quelo_email_is_configured 2>/dev/null; then
    QUELO_BK_MSG="${QUELO_BK_MSG:+${QUELO_BK_MSG} · }${T_BK_MAIL_NO_CFG:-Mail: configura email in RETE}"
    quelo_job_log_mail_note "${QUELO_BK_JOB_LOG}" "FALLITA: email non configurata in RETE"
    return 1
  fi
  quelo_email_write_msmtprc "$(quelo_profile_session_get 2>/dev/null || true)" 2>/dev/null || true

  # Il log deve esistere prima di annunciarlo. I rami che si fermano prima del
  # trasferimento (spazio, conflitto di percorsi) mandano la mail senza esser
  # passati da qui: allora lo si scrive adesso, con le misure a zero perche' il
  # job non e' partito.
  if [[ -z "${QUELO_BK_JOB_LOG}" ]] && command -v quelo_bk_write_job_log >/dev/null 2>&1; then
    quelo_bk_write_job_log 0 0 0 0 0 0 || true
  fi
  [[ -n "${QUELO_BK_REPORT}" ]] || quelo_bk_compose_report 0 0 0 0 0 0

  [[ -n "${QUELO_BK_JOB_LOG}" && -f "${QUELO_BK_JOB_LOG}" ]] && att+=("${QUELO_BK_JOB_LOG}")
  if [[ -n "${QUELO_BK_ABORT_LOG}" && -f "${QUELO_BK_ABORT_LOG}" ]]; then
    att+=("${QUELO_BK_ABORT_LOG}")
  fi
  command -v base64 >/dev/null 2>&1 && ((${#att[@]} > 0)) && can_attach=1

  errs="$(quelo_bk_errs_now)"
  # Quanti errori già nell'oggetto: in casella si vede quello, prima di aprire.
  # L esito va tradotto: la chiave dell oggetto e la stessa in IT/EN, ma il valore
  # dentro viene da QUELO_BK_LAST_ESITO (OK/ANNULLATO/ERRORE): senza traduzione
  # in inglese usciva "Quelo BACKUP ANNULLATO/ERRORE".
  subject="$(quelo_fmt "${T_BK_MAIL_SUBJECT:-Quelo BACKUP @ESITO@: @DIRNAME@}" "ESITO=$(quelo_cl_tr "${QUELO_BK_LAST_ESITO}" 2>/dev/null || echo "${QUELO_BK_LAST_ESITO}")" "DIRNAME=${QUELO_BK_JOB_DIRNAME}")"
  if [[ "${QUELO_BK_LAST_ESITO}" == "ERRORE" ]]; then
    if [[ "${errs}" == "1" ]]; then
      subject+="${T_BK_MAIL_1ERR:- · 1 errore}"
    else
      subject+="$(quelo_fmt "${T_BK_MAIL_NERR:- · @N@ errori}" "N=${errs}")"
    fi
  fi

  body="${QUELO_BK_REPORT}
"
  if ((can_attach == 1)); then
    body+=$'\n'"$(quelo_fmt "${T_BK_MAIL_ATT:----> vedi log allegato (@FILE@)}" "FILE=${att[0]##*/}")"
    ((${#att[@]} > 1)) && body+=$'\n'"$(quelo_fmt "${T_BK_MAIL_ATT2:-     in allegato anche @FILE@}" "FILE=${att[1]##*/}")"
  elif [[ -n "${QUELO_BK_JOB_LOG}" ]]; then
    # Senza base64 non si allega: almeno si dice dove sta il file sulla macchina.
    body+=$'\n'"$(quelo_fmt "${T_BK_MAIL_NOATT:----> log non allegabile su questo sistema: @PATH@}" "PATH=${QUELO_BK_JOB_LOG}")"
  else
    body+=$'\n'"${T_BK_MAIL_NOLOG:----> nessun log scritto (destinazione non scrivibile?)}"
  fi
  body+="
"

  msgfile="$(mktemp /tmp/quelo-bk-mail.XXXXXX)" || return 1
  html="$(quelo_email_report_html "BACKUP" "${QUELO_BK_JOB_DIRNAME}" \
    "${QUELO_BK_LAST_ESITO}" "${body}" 2>/dev/null || true)"
  if ((can_attach == 1)); then
    quelo_email_compose "${msgfile}" "${to}" "${subject}" "${body}" "${html}" "${att[@]}"
  else
    quelo_email_compose "${msgfile}" "${to}" "${subject}" "${body}" "${html}"
  fi || {
    rm -f "${msgfile}"
    QUELO_BK_MSG="${QUELO_BK_MSG:+${QUELO_BK_MSG} · }${T_BK_MAIL_COMP_FAIL:-Mail: composizione fallita}"
    quelo_job_log_mail_note "${QUELO_BK_JOB_LOG}" "FALLITA: composizione del messaggio"
    return 1
  }
  msmtp --read-envelope-from -t <"${msgfile}"
  rc=$?
  rm -f "${msgfile}"
  if [[ "${rc}" -eq 0 ]]; then
    QUELO_BK_MAIL_SENT=1
    QUELO_BK_MSG="${QUELO_BK_MSG:+${QUELO_BK_MSG} · }$(quelo_fmt "${T_BK_MAIL_SENT:-Mail inviata a @TO@}" "TO=${to}")"
    quelo_job_log_mail_note "${QUELO_BK_JOB_LOG}" "inviata a ${to}"
  else
    QUELO_BK_MSG="${QUELO_BK_MSG:+${QUELO_BK_MSG} · }$(quelo_fmt "${T_BK_MAIL_FAIL:-Mail FALLITA (rc=@RC@)}" "RC=${rc}")"
    quelo_job_log_mail_note "${QUELO_BK_JOB_LOG}" "FALLITA (rc=${rc}) · a ${to}"
  fi
  return "${rc}"
}

# Opzione mount «ro» esatta (non matcha errors=remount-ro).
quelo_bk_opts_is_ro() {
  local opts="$1" o
  local IFS=','
  # shellcheck disable=SC2086
  for o in ${opts}; do
    o="${o#"${o%%[![:space:]]*}"}"
    o="${o%"${o##*[![:space:]]}"}"
    [[ "${o}" == "ro" ]] && return 0
  done
  return 1
}

quelo_bk_mount_is_protected() {
  local mp="${1%/}" src live_info live_part data_mnt
  [[ -n "${mp}" ]] || return 1
  mountpoint -q "${mp}" 2>/dev/null || return 1
  case "${mp}" in
    /run/live|/run/live/*|/lib/live/mount|/lib/live/mount/*) return 0 ;;
  esac
  data_mnt="${QUELO_DU_DATA_MNT:-/media/quelo-du-data}"
  [[ "${mp}" == "${data_mnt}" ]] && return 0
  if command -v quelo_live_usb_disk_part >/dev/null 2>&1; then
    live_info="$(quelo_live_usb_disk_part 2>/dev/null || true)"
    if [[ -n "${live_info}" ]]; then
      live_part="${live_info#*|}"
      src="$(findmnt -no SOURCE "${mp}" 2>/dev/null || true)"
      src="$(readlink -f "${src}" 2>/dev/null || printf '%s' "${src}")"
      [[ -n "${src}" && "${src}" == "${live_part}" ]] && return 0
    fi
  fi
  return 1
}

quelo_bk_part_label() {
  local part="$1"
  lsblk -ndno LABEL "/dev/${part}" 2>/dev/null | head -1
}

# Mount partizione. QUELO-DATA → quelo_ensure_data_mounted (rw corretto).
quelo_bk_mount_part() {
  local part="$1" fstype="$2" want_rw="${3:-0}"
  local dev="/dev/${part}" mp opts lab existing
  [[ -b "${dev}" ]] || return 1
  lab="$(quelo_bk_part_label "${part}")"
  lab="${lab%"${lab##*[![:space:]]}"}"

  if [[ "${lab}" == "QUELO-DATA" ]] || [[ "$(blkid -s LABEL -o value "${dev}" 2>/dev/null || true)" == "QUELO-DATA" ]]; then
    if command -v quelo_ensure_data_mounted >/dev/null 2>&1 && quelo_ensure_data_mounted 2>/dev/null; then
      mp="${QUELO_DU_DATA_MNT:-/media/quelo-du-data}"
      if [[ "${want_rw}" -eq 1 ]]; then
        opts="$(findmnt -no OPTIONS "${mp}" 2>/dev/null || true)"
        quelo_bk_opts_is_ro "${opts}" && return 1
      fi
      printf '%s\n' "${mp}"
      return 0
    fi
  fi

  mp="${QUELO_BK_MNT_ROOT}/${part}"
  mkdir -p "${QUELO_BK_MNT_ROOT}" "${mp}" 2>/dev/null || return 1

  if mountpoint -q "${mp}" 2>/dev/null; then
    if [[ "${want_rw}" -eq 1 ]]; then
      opts="$(findmnt -no OPTIONS "${mp}" 2>/dev/null || true)"
      quelo_bk_opts_is_ro "${opts}" && return 1
    fi
    printf '%s\n' "${mp}"
    return 0
  fi

  existing="$(findmnt -no TARGET "${dev}" 2>/dev/null | head -1 || true)"
  if [[ -n "${existing}" && -d "${existing}" ]]; then
    if [[ "${want_rw}" -eq 1 ]]; then
      opts="$(findmnt -no OPTIONS "${existing}" 2>/dev/null || true)"
      quelo_bk_opts_is_ro "${opts}" && return 1
    fi
    printf '%s\n' "${existing}"
    return 0
  fi

  case "${fstype}" in
    ntfs|ntfs3)
      mount -t ntfs-3g -o rw "${dev}" "${mp}" 2>/dev/null \
        || mount -t ntfs3 -o rw "${dev}" "${mp}" 2>/dev/null \
        || mount -o rw "${dev}" "${mp}" 2>/dev/null || return 1
      ;;
    vfat|fat|fat32|msdos)
      mount -t vfat -o rw,uid=0,gid=0,umask=022 "${dev}" "${mp}" 2>/dev/null \
        || mount -o rw "${dev}" "${mp}" 2>/dev/null || return 1
      ;;
    exfat)
      mount -t exfat -o rw,uid=0,gid=0,umask=022 "${dev}" "${mp}" 2>/dev/null \
        || mount -o rw,uid=0,gid=0,fmask=0022,dmask=0022 "${dev}" "${mp}" 2>/dev/null \
        || mount -o rw "${dev}" "${mp}" 2>/dev/null || return 1
      ;;
    -|"")
      mount -o rw "${dev}" "${mp}" 2>/dev/null || return 1
      ;;
    *)
      mount -t "${fstype}" -o rw "${dev}" "${mp}" 2>/dev/null \
        || mount -o rw "${dev}" "${mp}" 2>/dev/null || return 1
      ;;
  esac
  if [[ "${want_rw}" -eq 1 ]]; then
    opts="$(findmnt -no OPTIONS "${mp}" 2>/dev/null || true)"
    if quelo_bk_opts_is_ro "${opts}"; then
      umount "${mp}" 2>/dev/null || true
      return 1
    fi
  fi
  printf '%s\n' "${mp}"
  return 0
}

quelo_bk_scan_disks() {
  local name size model typ rest
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    name="${line%%|*}"
    rest="${line#*|}"
    size="${rest%%|*}"
    rest="${rest#*|}"
    model="${rest%%|*}"
    typ="${rest##*|}"
    [[ "${typ}" == "disk" ]] || continue
    case "${name}" in loop*|zram*|ram*|fd*) continue ;; esac
    printf '%s\n' "${name}|${size}|${model}"
  done < <(lsblk -dnbo NAME,SIZE,MODEL,TYPE 2>/dev/null | awk '{
    n=$1; sz=$2; t=$NF; mod="";
    for(i=3;i<NF;i++){ if(mod!="") mod=mod" "; mod=mod$i }
    gsub(/^[ \t]+|[ \t]+$/,"",mod); if(mod=="") mod="-";
    print n"|"sz"|"mod"|"t
  }')
}

quelo_bk_scan_parts() {
  local disk="$1" name fstype size mp label
  [[ -n "${disk}" ]] || return 1
  lsblk -lnbo NAME,FSTYPE,SIZE,MOUNTPOINT,LABEL "/dev/${disk}" 2>/dev/null | while read -r name fstype size mp label; do
    [[ "${name}" == "${disk}" ]] && continue
    [[ -n "${fstype}" ]] || fstype="-"
    [[ -n "${mp}" ]] || mp="-"
    [[ -n "${label}" ]] || label="-"
    printf '%s\n' "${name}|${fstype}|${size}|${mp}|${label}"
  done
}

quelo_bk_list_dirs() {
  local base="$1" d
  [[ -d "${base}" ]] || return 1
  printf '%s\n' "."
  printf '%s\n' ".."
  while IFS= read -r d; do
    [[ -n "${d}" ]] || continue
    quelo_bk_is_excluded_name "${d}" && continue
    printf '%s\n' "${d}"
  done < <(find "${base}" -mindepth 1 -maxdepth 1 -xdev -type d -printf '%f\n' 2>/dev/null | LC_ALL=C sort)
}

# Elenca i FILE (non cartelle) dentro base, uno per riga, filtrando i nomi
# esclusi. Con un suffisso (es. ".tar.gz") mostra solo i file che finiscono
# cosi': serve al restore da archivio, dove la sorgente e' un file e non una
# cartella. Come quelo_bk_list_dirs: -xdev, sort stabile.
quelo_bk_list_files() {
  local base="$1" suffix="${2:-}" f
  [[ -d "${base}" ]] || return 1
  while IFS= read -r f; do
    [[ -n "${f}" ]] || continue
    quelo_bk_is_excluded_name "${f}" && continue
    [[ -z "${suffix}" || "${f}" == *"${suffix}" ]] || continue
    printf '%s\n' "${f}"
  done < <(find "${base}" -mindepth 1 -maxdepth 1 -xdev -type f -printf '%f\n' 2>/dev/null | LC_ALL=C sort)
}

# Byte leggibili. Secondo argomento = decimali (default 0 = comportamento di
# sempre). Con decimali si toglie il ",0": "41,0GB" -> "41GB", cosi' il numero
# resta corto quando il decimale non dice niente.
quelo_bk_human() {
  local b="${1:-0}" dec="${2:-0}" out
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  [[ "${dec}" =~ ^[0-9]+$ ]] || dec=0
  if command -v numfmt >/dev/null 2>&1; then
    if ((dec > 0)); then
      out="$(numfmt --to=iec --suffix=B --format="%.${dec}f" "${b}" 2>/dev/null)"
      if [[ -n "${out}" ]]; then
        out="${out//./,}"
        # Due decimali; "40,00GB" -> "40GB": si toglie solo lo ",00".
        [[ "${out}" =~ ^(.*),00([A-Za-z]+)$ ]] && out="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
        printf '%s' "${out}"
        return 0
      fi
    fi
    numfmt --to=iec --suffix=B "${b}" 2>/dev/null && return 0
  fi
  printf '%s B' "${b}"
}

quelo_bk_path_bytes() {
  local p="$1" b n
  local -a du_args=(-sbx)
  [[ -e "${p}" ]] || { printf '0'; return 1; }
  # du confronta lo schema col percorso relativo, come lo scriviamo noi.
  while IFS= read -r n; do
    [[ -n "${n}" ]] && du_args+=(--exclude="${n}")
  done < <(quelo_bk_exclude_list "${p}")
  b=$(du "${du_args[@]}" "${p}" 2>/dev/null | awk '{print $1; exit}')
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  printf '%s' "${b}"
}

# find sulla sorgente con gli stessi exclude del backup (-xdev + prune nomi).
# Le esclusioni valgono SOLO sulla radice della sorgente, come per rsync
# (--exclude=/tmp) e zip (-x tmp/*). Con -name la potatura colpiva il nome a
# qualunque profondità: l'indice saltava usr/lib/modules/.../drivers/media e
# gutenprint/.../media, che zip invece archiviava — da lì la stima più bassa
# del reale (119510 contro 120976 voci). E con tar, che esclude a ogni
# livello come find, quelle cartelle non finivano nel backup per davvero:
# domani sarebbe toccato a una cartella di dati chiamata media o tmp.
quelo_bk_find_src() {
  local src="$1" n
  local -a prune=()
  shift
  while IFS= read -r n; do
    [[ -n "${n}" ]] || continue
    ((${#prune[@]} > 0)) && prune+=(-o)
    prune+=(-path "${src%/}/${n}")
  done < <(quelo_bk_exclude_list "${src}")
  ((${#prune[@]} > 0)) || { find "${src}" -xdev -mindepth 1 "$@" 2>/dev/null; return 0; }
  # -mindepth 1: la cartella radice non è una voce dell'archivio (zip la salta,
  # rsync non la elenca), contarla falsava la stima di uno.
  find "${src}" -xdev -mindepth 1 \( "${prune[@]}" \) -prune -o "$@" 2>/dev/null
}

# Indice sorgente: voci (file+dir+symlink, stesso universo di zip/tar) + byte file regolari.
# Stampa: "NENTRIES BYTES"
quelo_bk_src_index() {
  local src="$1" nent=0 bytes=0 sz typ
  if [[ -f "${src}" ]]; then
    bytes=$(stat -c%s "${src}" 2>/dev/null || echo 0)
    printf '1 %s' "${bytes}"
    return 0
  fi
  [[ -d "${src}" ]] || { printf '0 0'; return 1; }
  # %y: f=file d=dir l=symlink — zip -ry / tar -c li includono tutti
  while IFS=$'\t' read -r sz typ; do
    nent=$((nent + 1))
    if [[ "${typ}" == "f" && "${sz}" =~ ^[0-9]+$ ]]; then
      bytes=$((bytes + sz))
    fi
  done < <(quelo_bk_find_src "${src}" -printf '%s\t%y\n')
  ((nent < 1)) && nent=1
  printf '%s %s' "${nent}" "${bytes}"
}

# Cosa hanno tolto le esclusioni, regola per regola. Un'esclusione che non si
# vede nel log e' una bugia silenziosa: il giorno che un file manca non sapresti
# se non c'era o se gliel'hai detto tu di saltarlo.
# Riempie QUELO_BK_EXCL_ROWS/_ENTRIES/_BYTES/_OS. Niente stdout: i globali
# dentro $() si perderebbero.
quelo_bk_excl_measure() {
  local src="${1%/}" p m e b nent nbytes tot_e=0 tot_b=0
  QUELO_BK_EXCL_ROWS=()
  QUELO_BK_EXCL_ENTRIES=0
  QUELO_BK_EXCL_BYTES=0
  QUELO_BK_EXCL_OS="$(quelo_bk_src_os "${src}")"
  [[ -n "${src}" && -d "${src}" ]] || return 0
  while IFS= read -r p; do
    [[ -n "${p}" ]] || continue
    nent=0
    nbytes=0
    # compgen -G fa il confronto senza espandere le variabili: nei percorsi
    # Windows c'e' un $ letterale ($Recycle.Bin) e ci sono gli spazi.
    while IFS= read -r m; do
      [[ -n "${m}" && -e "${m}" ]] || continue
      read -r e b < <(find "${m}" -xdev -printf '%s\t%y\n' 2>/dev/null |
        awk -F'\t' '{n++; if ($2 == "f") s += $1} END {printf "%d %d\n", n + 0, s + 0}')
      [[ "${e}" =~ ^[0-9]+$ ]] || e=0
      [[ "${b}" =~ ^[0-9]+$ ]] || b=0
      nent=$((nent + e))
      nbytes=$((nbytes + b))
    done < <(compgen -G "${src}/${p}" 2>/dev/null || true)
    ((nent > 0)) || continue
    QUELO_BK_EXCL_ROWS+=("${p}|${nent}|${nbytes}")
    tot_e=$((tot_e + nent))
    tot_b=$((tot_b + nbytes))
  done < <(quelo_bk_exclude_list "${src}")
  QUELO_BK_EXCL_ENTRIES="${tot_e}"
  QUELO_BK_EXCL_BYTES="${tot_b}"
}

# Conta voci già processate dal log job (zip: adding/updating; tar -v / rsync: una riga ciascuna).
# tar con «-C sorgente … .» e rsync con --out-format='%n' stampano la riga «./»
# (radice): non è una voce della stima find (-mindepth 1). Senza saltarla si
# vede N+1 / N sotto le barre. Zip non ha questo problema.
# Conteggi dal log di un rsync col doppio itemize, che stampa una riga per ogni
# voce guardata: undici caratteri di flag, uno spazio, poi il percorso.
#   esaminate: tutte, tranne la radice "./" — l'indice della sorgente non la
#              conta (find gira con -mindepth 1) e i due numeri devono parlare
#              dello stesso universo, altrimenti la barra arriva in fondo prima.
#   mosse:     quelle con una differenza vera. Sulle identiche i nove caratteri
#              degli attributi sono tutti bianchi, quindi basta guardare il
#              terzo: se non e' uno spazio, qualcosa e' stato scritto.
#   levate:    le righe *deleting.
# Stampa "esaminate mosse levate".
quelo_bk_rsync_job_counts() {
  local log="${1:-/tmp/quelo-bk-job.out}"
  [[ -f "${log}" ]] || {
    printf '0 0 0'
    return 0
  }
  awk '
    /^\*deleting/ { del++; next }
    /^[<>ch.][fdLDS]/ {
      if (substr($0, 13) == "./") next
      seen++
      if (substr($0, 3, 1) != " ") moved++
    }
    END { printf "%d %d %d", seen + 0, moved + 0, del + 0 }' "${log}" 2>/dev/null ||
    printf '0 0 0'
}

quelo_bk_job_log_files_done() {
  local log="${1:-/tmp/quelo-bk-job.out}" kind="${2:-auto}" n=0
  [[ -f "${log}" ]] || { printf '0'; return 0; }
  case "${kind}" in
    zip) n=$(grep -cE '(adding|updating):' "${log}" 2>/dev/null || echo 0) ;;
    tar|rsync) n=$(awk 'NF && $0 != "." && $0 != "./" { c++ } END { print c + 0 }' "${log}" 2>/dev/null || echo 0) ;;
    *)
      if grep -qE '(adding|updating):' "${log}" 2>/dev/null; then
        n=$(grep -cE '(adding|updating):' "${log}" 2>/dev/null || echo 0)
      else
        n=$(grep -cE '.' "${log}" 2>/dev/null || echo 0)
      fi
      ;;
  esac
  [[ "${n}" =~ ^[0-9]+$ ]] || n=0
  printf '%s' "${n}"
}

# Byte già su DEST (archivio o cartella). Zip può scrivere .zip o temp accanto.
quelo_bk_dest_bytes() {
  local dest="$1" cont="${2:-}" sz=0 t s
  if [[ "${cont}" == "cartella" ]]; then
    sz=$(du -sbx "${dest}" 2>/dev/null | awk '{print $1; exit}')
  else
    if [[ -f "${dest}" ]]; then
      sz=$(stat -c%s "${dest}" 2>/dev/null || echo 0)
    else
      # zip a volte lascia .zip# / .zXX finché non chiude
      shopt -s nullglob
      for t in "${dest}" "${dest}."* "$(dirname "${dest}")"/zi*; do
        [[ -f "${t}" ]] || continue
        s=$(stat -c%s "${t}" 2>/dev/null || echo 0)
        [[ "${s}" =~ ^[0-9]+$ ]] || continue
        ((s > sz)) && sz="${s}"
      done
      shopt -u nullglob
    fi
  fi
  [[ "${sz}" =~ ^[0-9]+$ ]] || sz=0
  printf '%s' "${sz}"
}

# --- byte davvero atterrati sul disco (barra Scrittura onesta) ---
# rsync consegna i byte alla cache RAM (page cache), il disco li accetta dopo.
# Il metro dei settori (/sys/block/<d>/stat, campo 7) contava anche l'overhead
# del filesystem (slack dei cluster exFAT/FAT): la barra Scrittura toccava il
# 100% prima di Lettura, sembrando "scrive piu' di quanto legge". Il metro
# giusto e' logico: byte copiati (du) meno quelli ancora in cache
# (Dirty+Writeback) = byte davvero su disco. Mai oltre du, quindi mai oltre
# Lettura, e il 100% scatta solo a cache svuotata.

# Byte ancora in attesa di scrittura su disco (page cache sporca + writeback),
# da /proc/meminfo (valori in kB -> byte). Globale di sistema: sul live l'unico
# che scrive e' il job in corso, quindi la misura e' affidabile.
quelo_bk_dirty_bytes() {
  local v
  v="$(awk '/^(Dirty|Writeback):/{s+=$2} END{print s*1024}' /proc/meminfo 2>/dev/null || true)"
  [[ "${v}" =~ ^[0-9]+$ ]] || v=0
  printf '%s' "${v}"
}

# Byte logici davvero su disco: copiati (done) meno quelli ancora in cache
# (dirty), clampato a [0, tot]. Mai oltre done, quindi mai oltre Lettura.
quelo_bk_flushed_bytes() {
  local done="${1:-0}" dirty="${2:-0}" tot="${3:-0}" flushed=0
  [[ "${done}" =~ ^[0-9]+$ ]] || done=0
  [[ "${dirty}" =~ ^[0-9]+$ ]] || dirty=0
  [[ "${tot}" =~ ^[0-9]+$ ]] || tot=0
  flushed=$((done - dirty))
  ((flushed < 0)) && flushed=0
  ((flushed > tot)) && flushed=tot
  printf '%s' "${flushed}"
}

# --- barra Scrittura a settori reali (stesso metro del restore restic) ---
# Il metro logico (done - Dirty-Writeback) si incolla su una cifretta bassa
# finche' la RAM resta piena, poi crolla a zero in un colpo quando sync svuota
# la page cache: la barra Scrittura restava ferma all'8% per minuti e poi
# schizzava al 100%. Il metro giusto e' quello del restore restic (verificato
# sulla macchina): i settori scritti dal disco (/sys/block/<d>/stat, campo 7)
# salgono monotoni e lisci, e il min() col du impedisce alla barra di sforare
# oltre Lettura anche su exFAT/FAT (dove i settori includono lo slack dei
# cluster). Uguali alle quelo_rs_* di quelo-restore-tui.sh, tenute separate per
# non toccare il motore restic.

# Disco fisico sotto la cartella di destinazione, o niente se non c'e' un
# device a blocchi (rete, mapper): in quel caso si misura col filesystem.
quelo_bk_dest_disk() {
  local path="$1" src name backing
  src="$(findmnt -n -o SOURCE --target "${path}" 2>/dev/null | head -1)"
  [[ -n "${src}" ]] || return 1
  src="${src%%\[*}"
  [[ -b "${src}" ]] || return 1
  # Risolve i loop come quelo_bk_write_disk: sul loop i settori letti (campo 3)
  # sono quelli del backing, non del supporto reale. Si risale al disco fisico
  # cosi' la barra di controllo misura il lato lento vero.
  if [[ "${src}" == /dev/loop* ]]; then
    backing="$(losetup -n -O BACK-FILE "${src}" 2>/dev/null | head -1 | tr -d ' ')"
    [[ -b "${backing}" ]] && src="${backing}"
  fi
  name="$(lsblk -ndno PKNAME "${src}" 2>/dev/null | head -1)"
  [[ -n "${name}" ]] || name="$(lsblk -ndno NAME "${src}" 2>/dev/null | head -1)"
  [[ -n "${name}" ]] || name="$(lsblk -sndo NAME "${src}" 2>/dev/null | tail -1)"
  [[ -n "${name}" ]] || return 1
  [[ -r "/sys/block/${name}/stat" ]] || return 1
  printf '%s' "${name}"
}

# Disco REALE sotto la destinazione per la barra Scrittura. Uguale a
# quelo_bk_dest_disk ma risolve i loop: quando il disco live e' montato intero,
# QUELO-DATA sta su /dev/loopN e il contatore settori del loop (campo 7) conta
# "scritto" appena il bio e' inoltrato al backing, non quando la chiavetta ha
# davvero posato i byte -> la barra scatta a 100% in pochi secondi.
# Si risale al backing file reale (/dev/sda) e da li' al disco: li' i settori
# scritti avanzano alla velocita' vera del supporto.
quelo_bk_write_disk() {
  local path="$1" src name backing
  src="$(findmnt -n -o SOURCE --target "${path}" 2>/dev/null | head -1)"
  [[ -n "${src}" ]] || return 1
  src="${src%%\[*}"
  [[ -b "${src}" ]] || return 1
  if [[ "${src}" == /dev/loop* ]]; then
    backing="$(losetup -n -O BACK-FILE "${src}" 2>/dev/null | head -1 | tr -d ' ')"
    [[ -b "${backing}" ]] && src="${backing}"
  fi
  name="$(lsblk -ndno PKNAME "${src}" 2>/dev/null | head -1)"
  [[ -n "${name}" ]] || name="$(lsblk -ndno NAME "${src}" 2>/dev/null | head -1)"
  [[ -n "${name}" ]] || name="$(lsblk -sndo NAME "${src}" 2>/dev/null | tail -1)"
  [[ -n "${name}" ]] || return 1
  [[ -r "/sys/block/${name}/stat" ]] || return 1
  printf '%s' "${name}"
}

quelo_bk_disk_wsect() {
  local disk="$1" v
  v="$(awk '{print $7}' "/sys/block/${disk}/stat" 2>/dev/null)"
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  printf '%s' "${v}"
}

# Occupato del filesystem di destinazione (KiB): ripiego quando manca il disco.
quelo_bk_fs_used_kib() {
  local path="$1" v
  v="$(df -Pk "${path}" 2>/dev/null | awk 'NR==2{print $3}')"
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  printf '%s' "${v}"
}

QUELO_BK_W_DISK=""
QUELO_BK_W_SECT0=0
QUELO_BK_W_KIB0=0
QUELO_BK_W_PATH=""

quelo_bk_written_start() {
  local path="$1" v
  QUELO_BK_W_PATH="${path}"
  QUELO_BK_W_DISK=""
  QUELO_BK_W_SECT0=0
  QUELO_BK_W_KIB0=0
  if QUELO_BK_W_DISK="$(quelo_bk_write_disk "${path}")" && [[ -n "${QUELO_BK_W_DISK}" ]]; then
    v="$(quelo_bk_disk_wsect "${QUELO_BK_W_DISK}")" && QUELO_BK_W_SECT0="${v}"
    return 0
  fi
  QUELO_BK_W_DISK=""
  v="$(quelo_bk_fs_used_kib "${path}")" && QUELO_BK_W_KIB0="${v}"
  return 0
}

# Byte davvero posati sulla destinazione da quando e' partito il job.
# Vuoto se non si riesce a misurare: chi chiama tiene il dato di du.
quelo_bk_written_now() {
  local v
  if [[ -n "${QUELO_BK_W_DISK}" ]]; then
    v="$(quelo_bk_disk_wsect "${QUELO_BK_W_DISK}")" || return 1
    ((v < QUELO_BK_W_SECT0)) && return 1
    printf '%s' $(((v - QUELO_BK_W_SECT0) * 512))
    return 0
  fi
  [[ -n "${QUELO_BK_W_PATH}" ]] || return 1
  v="$(quelo_bk_fs_used_kib "${QUELO_BK_W_PATH}")" || return 1
  ((v < QUELO_BK_W_KIB0)) && return 1
  printf '%s' $(((v - QUELO_BK_W_KIB0) * 1024))
}

# Il minore fra il pct della Lettura (du) e i byte davvero su disco: il disco
# impedisce alla barra di correre avanti, il du le impedisce di sballare oltre
# il totale quando il filesystem scrive anche i suoi metadati (slack exFAT).
quelo_bk_write_pct() {
  local pct="${1:-0}" wrote="${2:-}" tot="${3:-0}" dp
  [[ "${pct}" =~ ^[0-9]+$ ]] || pct=0
  ((pct < 0)) && pct=0
  ((pct > 10000)) && pct=10000
  if [[ "${wrote}" =~ ^[0-9]+$ ]] && ((tot > 0)); then
    dp=$((wrote * 10000 / tot))
    ((dp > 10000)) && dp=10000
    ((dp < pct)) && pct="${dp}"
  fi
  printf '%s' "${pct}"
}

# Flush della scrittura CARTELLA: continua a misurare i settori REALI posati dal
# supporto (quelo_bk_written_now), lo stesso metro usato durante rsync. La barra
# sale mentre "restano X" (need - wrote) cala, con spinner e tempo trascorso dal
# via del job: quando il driver exFAT su USB lenta stalla per minuti l'utente
# vede la barra avanzare alla velocita' vera della chiavetta, non un salto 0->100.
# sync globale (non sync -f): su una CARTELLA fsync flusherebbe solo i metadati
# della directory, non i dati dei file dentro.
# $1=riga barra  $2=etichetta  $3=need byte  $4=start epoch  $5=dettaglio
# Ritorna 0 = completato · 130 = ESC · 3 = M (decide chi chiama).
quelo_bk_flush_dir() {
  local row="$1" label="${2:-Scrittura}" need="${3:-0}" start="${4:-0}" det="${5:-}"
  local spid nav_key wrote=0 remain=0 pct=0 pct_max=0 now frame=0 sp
  sp='|/-\'
  [[ "${need}" =~ ^[0-9]+$ ]] && ((need > 0)) || need=0
  sync 2>/dev/null &
  spid=$!
  while kill -0 "${spid}" 2>/dev/null; do
    nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav_key}" in
      esc)
        quelo_bk_stop_job_pid "${spid}"
        wait "${spid}" 2>/dev/null || true
        return 130
        ;;
      m|M)
        quelo_bk_stop_job_pid "${spid}"
        wait "${spid}" 2>/dev/null || true
        return 3
        ;;
    esac
    wrote="$(quelo_bk_written_now 2>/dev/null || true)"
    [[ "${wrote}" =~ ^[0-9]+$ ]] || wrote=0
    ((wrote > need)) && wrote="${need}"
    ((wrote < 0)) && wrote=0
    remain=$((need - wrote))
    ((remain < 0)) && remain=0
    if ((need > 0)); then
      pct=$((wrote * 10000 / need))
    else
      pct=0
    fi
    ((pct < 0)) && pct=0
    ((pct > 10000)) && pct=10000
    ((pct > pct_max)) && pct_max="${pct}"
    pct="${pct_max}"
    now=$(quelo_date +%s)
    quelo_bk_draw_bar "${row}" "${label}" "${pct}" "${det}" \
      "$(quelo_fmt "${T_BK_ST_WRITING:-scrivo su disco... @SP@ restano @REM@ · da @T@}" "SP=${sp:frame:1}" "REM=$(quelo_bk_human "${remain}" 2)" "T=$(quelo_bk_dur $((now - start)))")" 0 >/dev/null
    frame=$(((frame + 1) % 4))
    sleep 0.25
  done
  wait "${spid}" 2>/dev/null || true
  return 0
}

# --- barra Controllo "completo" ancorata ai settori LETTI dal disco ---
# Il checksum (rsync --dry-run --checksum) rilegge sorgente E destinazione.
# La sorgente (disco interno) e' veloce, la destinazione (USB) e' la parte
# lenta: rchar (quelo_bk_read_bytes) conta entrambe e corre sul lato veloce,
# facendo sembrare il controllo istantaneo mentre la chiavetta legge ancora.
# I settori LETTI dalla destinazione (/sys/block/<d>/stat, campo 3) salgono
# alla velocita' vera del supporto lento. btot per la barra = byte della
# destinazione da rileggere (= sorgente).

# Settori letti dal disco (campo 3).
quelo_bk_disk_rsect() {
  local disk="$1" v
  v="$(awk '{print $3}' "/sys/block/${disk}/stat" 2>/dev/null)"
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  printf '%s' "${v}"
}

QUELO_BK_R_DISK=""
QUELO_BK_R_SECT0=0
# Percorso della destinazione passato al watch del controllo (per ancorare la
# barra ai settori letti). Settato dal chiamante, consumato e azzerato dal watch.
QUELO_BK_CTRL_RDPATH=""

quelo_bk_read_start() {
  local path="$1" v
  QUELO_BK_R_DISK=""
  QUELO_BK_R_SECT0=0
  if QUELO_BK_R_DISK="$(quelo_bk_dest_disk "${path}")" && [[ -n "${QUELO_BK_R_DISK}" ]]; then
    v="$(quelo_bk_disk_rsect "${QUELO_BK_R_DISK}")" && QUELO_BK_R_SECT0="${v}"
    return 0
  fi
  QUELO_BK_R_DISK=""
  return 1
}

# Byte letti dal disco di destinazione da quando e' partito il controllo.
# Vuoto se non misurabile: chi chiama ripiega su rchar.
quelo_bk_read_now() {
  local v
  [[ -n "${QUELO_BK_R_DISK}" ]] || return 1
  v="$(quelo_bk_disk_rsect "${QUELO_BK_R_DISK}")" || return 1
  ((v < QUELO_BK_R_SECT0)) && return 1
  printf '%s' $(((v - QUELO_BK_R_SECT0) * 512))
}

# Byte letti dal job: serve per far avanzare le barre col peso dei file invece
# che col loro numero. Contare le voci fa una barra che mente. Misurato su una
# sorgente da 4002 voci con un file da 700 MB in mezzo: la barra a voci e'
# rimasta ferma su 50,0% per 56 secondi su 58 (il file grosso vale 1 come un
# file da 200 byte) e sarebbe saltata a fondo scala nell'ultimo secondo; la
# stessa cosa misurata a byte e' salita liscia dal 2% al 99%.
#
# rchar e non read_bytes: sono i byte che il processo ha davvero consumato,
# anche quando arrivano dalla cache invece che dal piatto — read_bytes su una
# sorgente gia' in cache resterebbe a zero.
#
# Si prende il MASSIMO dell'albero dei processi, non la somma: i processi di un
# job si passano lo stesso flusso e sommarli lo conterebbe due volte. tar legge
# la sorgente e gzip rilegge lo stesso flusso dalla pipe; rsync si divide in
# mittente (legge la sorgente) e destinatario (rilegge tutto dal socket); zip
# gira dentro una sotto-shell che non legge niente. Chi macina il carico vero e'
# il massimo, gli altri al piu' lo pareggiano.
quelo_bk_read_bytes() {
  local root="${1:-0}" max=0 p v kid
  local -a todo=()
  [[ "${root}" =~ ^[0-9]+$ ]] && ((root > 0)) || { printf '0'; return 0; }
  todo=("${root}")
  while ((${#todo[@]} > 0)); do
    p="${todo[0]}"
    todo=("${todo[@]:1}")
    [[ -d "/proc/${p}" ]] || continue
    v=$(awk '/^rchar:/{print $2; exit}' "/proc/${p}/io" 2>/dev/null || true)
    [[ "${v}" =~ ^[0-9]+$ ]] && ((v > max)) && max="${v}"
    for kid in $(cat /proc/"${p}"/task/*/children 2>/dev/null || true); do
      [[ "${kid}" =~ ^[0-9]+$ ]] && todo+=("${kid}")
    done
  done
  printf '%s' "${max}"
}

# Come quelo_bk_read_bytes, ma SOMMA l'albero dei processi invece di prendere il
# massimo. Serve al RESTORE rsync --checksum: rsync legge sorgente e
# destinazione e le letture possono stare in processi DIVERSI, quindi il massimo
# copre una facciata sola e il totale (2*need) non verrebbe mai raggiunto.
# La BACKUP continua a usare quelo_bk_read_bytes (massimo): per lei nulla cambia.
quelo_bk_read_bytes_sum() {
  local root="${1:-0}" tot=0 p v kid
  local -a todo=()
  [[ "${root}" =~ ^[0-9]+$ ]] && ((root > 0)) || { printf '0'; return 0; }
  todo=("${root}")
  while ((${#todo[@]} > 0)); do
    p="${todo[0]}"
    todo=("${todo[@]:1}")
    [[ -d "/proc/${p}" ]] || continue
    v=$(awk '/^rchar:/{print $2; exit}' "/proc/${p}/io" 2>/dev/null || true)
    [[ "${v}" =~ ^[0-9]+$ ]] && tot=$((tot + v))
    for kid in $(cat /proc/"${p}"/task/*/children 2>/dev/null || true); do
      [[ "${kid}" =~ ^[0-9]+$ ]] && todo+=("${kid}")
    done
  done
  printf '%s' "${tot}"
}

# Percentuale in centesimi di punto dai byte, con ripiego sul conteggio delle
# voci quando i byte non dicono niente: sorgente di sole cartelle, /proc/<pid>/io
# non leggibile, job appena partito. Una barra ferma a zero e' peggio di una che
# avanza a scatti. Si fermano a 99,99: il fondo scala lo mette chi constata che
# il comando e' finito bene, non una stima.
quelo_bk_pct_bytes() {
  local fatti="${1:-0}" tot="${2:-0}" n="${3:-0}" ntot="${4:-1}" pct=0
  [[ "${fatti}" =~ ^[0-9]+$ ]] || fatti=0
  [[ "${tot}" =~ ^[0-9]+$ ]] || tot=0
  [[ "${n}" =~ ^[0-9]+$ ]] || n=0
  [[ "${ntot}" =~ ^[0-9]+$ ]] && ((ntot > 0)) || ntot=1
  if ((tot > 0 && fatti > 0)); then
    pct=$((fatti * 10000 / tot))
  else
    pct=$((n * 10000 / ntot))
  fi
  ((pct > 9999)) && pct=9999
  ((pct < 0)) && pct=0
  printf '%s' "${pct}"
}

# Conta righe di verifica dal log controllo (unzip -t / tar -t).
# Stesso salto di ./ per tar: tar -t elenca la radice come «./».
quelo_bk_ctrl_log_done() {
  local log="${1:-/tmp/quelo-bk-ctrl.out}" kind="${2:-zip}" n=0
  [[ -f "${log}" ]] || { printf '0'; return 0; }
  case "${kind}" in
    zip) n=$(grep -cE 'testing:' "${log}" 2>/dev/null || echo 0) ;;
    tar) n=$(awk 'NF && $0 != "." && $0 != "./" { c++ } END { print c + 0 }' "${log}" 2>/dev/null || echo 0) ;;
    # rsync col doppio itemize: undici caratteri di flag, uno spazio, poi il
    # percorso. La radice «./» non e' una voce dell'indice sorgente (find parte
    # da -mindepth 1) e contarla darebbe N+1 / N sotto la barra.
    rsync) n=$(awk '/^[<>ch.*][fdLDS]/ { if (substr($0, 13) != "./") c++ } END { print c + 0 }' "${log}" 2>/dev/null || echo 0) ;;
    *) n=$(grep -cE '.' "${log}" 2>/dev/null || echo 0) ;;
  esac
  [[ "${n}" =~ ^[0-9]+$ ]] || n=0
  printf '%s' "${n}"
}

# Nel log del job del controllo serve l'essenziale: strumento, esito e le
# differenze. L'elenco delle voci verificate non ci va: nel livello medio su zip
# sono 120978 righe di «testing: ... OK» e finivano nel log sotto il titolo
# «differenze trovate dal controllo», dove differenze non erano. Le differenze
# vere arrivano dal file loro, riempito da ogni livello.
quelo_bk_ctrl_log_report() {
  local log="${1:-}" dlog="${2:-}" nd=0
  printf 'Strumento: %s\n' "${QUELO_BK_CTRL_TOOL:--}"
  printf 'Esito: %s\n' "${QUELO_BK_CTRL_MSG:--}"
  if [[ -s "${dlog}" ]]; then
    nd=$(grep -cve '^[[:space:]]*$' "${dlog}" 2>/dev/null || true)
    [[ "${nd}" =~ ^[0-9]+$ ]] || nd=0
  fi
  if ((nd == 0)); then
    printf 'Differenze: nessuna\n'
  elif ((nd > 200)); then
    printf 'Differenze: %s (qui le prime 200)\n' "${nd}"
    head -n 200 "${dlog}" 2>/dev/null || true
  else
    printf 'Differenze: %s\n' "${nd}"
    cat "${dlog}" 2>/dev/null || true
  fi
  # Controllo fallito senza differenze: il perche' sta nelle ultime righe dello
  # strumento (archivio illeggibile, CRC, permessi).
  if ((${QUELO_BK_CTRL_ERR:-0} > 0)) && ((nd == 0)) && [[ -s "${log}" ]]; then
    printf '\nUltime righe dello strumento:\n'
    tail -n 20 "${log}" 2>/dev/null || true
  fi
}

# Esegue in background un comando di verifica e muove la barra mentre gira.
#
# La barra del controllo lavora a finestre, perche' il livello completo fa due
# cose di durata simile: prima rilegge l'archivio salvato, poi lo confronta con
# la sorgente. Prima la prima parte si prendeva da 0 a 99% e la seconda — la
# piu' lenta, che rilegge archivio e sorgente — viveva tutta dentro un 99%
# scritto una volta sola e mai piu' toccato. Ora la lettura occupa 0-50% e il
# confronto 50-100%, ognuno col suo avanzamento vero.
#
# Tipo «byte»: per i comandi che non stampano una riga per voce e quindi non
# hanno niente da contare (tar -d e rsync -n parlano solo se trovano una
# differenza). Li' l'avanzamento sono i byte letti, e il dettaglio lo dice.
#
# $1=riga barra  $2=voci attese  $3=tipo (tar|zip|byte)  $4=status a destra
# $5=file di log  $6=base in centesimi  $7=ampiezza in centesimi
# $8=byte attesi (0=sconosciuti)  $9=testo davanti ai byte letti (tipo byte)
# $10…=comando
# Stampa le voci contate; rc = rc del comando.
quelo_bk_ctrl_watch() {
  local row="$1" ntot="${2:-1}" kind="$3" hint="$4" log="$5"
  local base="${6:-0}" span="${7:-10000}" btot="${8:-0}" det_pre="${9:-}"
  shift 9
  local pid n=0 pct=0 rc=0 rb=0 frac=0 det nav_key dread=0 rraw=""
  local rdpath="${QUELO_BK_CTRL_RDPATH:-}"
  QUELO_BK_CTRL_ABORT=""
  QUELO_BK_CTRL_RDPATH=""
  QUELO_BK_R_DISK=""
  QUELO_BK_R_SECT0=0
  ((ntot > 0)) || ntot=1
  [[ "${base}" =~ ^[0-9]+$ ]] || base=0
  [[ "${span}" =~ ^[0-9]+$ ]] || span=10000
  : >"${log}"
  # Controllo "completo" (checksum): la parte lenta e' la destinazione. Se la
  # destinazione e' su un disco misurabile, la barra si ancora ai suoi settori
  # letti (campo 3), non a rchar che corre sul lato veloce (sorgente).
  if [[ "${kind}" == "rsync" ]] && ((btot > 0)) && [[ -n "${rdpath}" ]]; then
    quelo_bk_read_start "${rdpath}" || true
  fi
  # Verso file rsync bufferizza a blocchi: senza -oL la riga «0 / N voci» resta
  # vera per minuti, finche' non esce il primo blocco (o il processo).
  if command -v stdbuf >/dev/null 2>&1; then
    stdbuf -oL -eL "$@" >"${log}" 2>&1 &
  else
    "$@" >"${log}" 2>&1 &
  fi
  pid=$!
  while kill -0 "${pid}" 2>/dev/null; do
    nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav_key}" in
      esc)
        quelo_bk_stop_job_pid "${pid}"
        wait "${pid}" 2>/dev/null || true
        QUELO_BK_CTRL_ABORT="esc"
        printf '%s' "${n}"
        return 130
        ;;
      m|M)
        quelo_bk_stop_job_pid "${pid}"
        wait "${pid}" 2>/dev/null || true
        QUELO_BK_CTRL_ABORT="menu"
        printf '%s' "${n}"
        return 3
        ;;
    esac
    rb=$(quelo_bk_read_bytes "${pid}")
    if [[ "${kind}" == "byte" ]]; then
      det="${det_pre}$(quelo_fmt "${T_BK_D_READ:-letti @SIZE@}" "SIZE=$(quelo_bk_human "${rb}" 2)")"
      frac=$(quelo_bk_pct_bytes "${rb}" "${btot}" 0 1)
    elif [[ "${kind}" == "rsync" ]] && ((btot > 0)); then
      # Completo (checksum): barra a byte, ancorata ai settori letti dalla
      # destinazione (lato lento). btot = byte della destinazione da rileggere.
      n=$(quelo_bk_ctrl_log_done "${log}" "${kind}")
      dread="$(quelo_bk_read_now 2>/dev/null || true)"
      if [[ "${dread}" =~ ^[0-9]+$ ]]; then
        ((dread > btot)) && dread="${btot}"
        det="$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${dread}" 2)" "TOT=$(quelo_bk_human "${btot}" 2)")"
        frac=$(quelo_bk_pct_bytes "${dread}" "${btot}" 0 1)
      else
        # Fallback: disco non misurabile. rb e' il MAX di rchar dell'albero dei
        # processi: per rsync e' UN lato solo (mittente e destinatario leggono
        # ognuno il proprio lato). Il totale e' quindi btot, non btot*2: il *2
        # faceva comparire «di 6,6 GB» (due fonti da 3,3 GB) e la barra ferma a
        # meta'. Si clamp rb a btot: il numero non supera mai un lato.
        [[ "${rb}" =~ ^[0-9]+$ ]] || rb=0
        ((rb > btot)) && rb="${btot}"
        det="$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${rb}" 2)" "TOT=$(quelo_bk_human "${btot}" 2)")"
        frac=$(quelo_bk_pct_bytes "${rb}" "${btot}" 0 1)
      fi
    elif [[ "${kind}" == "rsrc" ]]; then
      # rsync del RESTORE: si misura il lavoro VERO di rsync.
      #  - completo (btot>0): byte letti da rsync stesso (rchar, conta anche la
      #    cache) contro btot = una faccia. PRIMA si usavano i settori letti
      #    dall'INTERO disco sorgente: ci finiva dentro qualunque altra lettura,
      #    e il totale era una faccia sola mentre --checksum ne legge due, cosi'
      #    la barra arrivava al 100% a meta' del lavoro vero.
      #  - veloce (btot=0): rsync --size-only non legge dati, si contano le VOCI
      #    (n/ntot) con n limitato a ntot, perche' -ii stampa anche le cartelle.
      n=$(quelo_bk_ctrl_log_done "${log}" rsync)
      if ((btot > 0)); then
        # SOMMA dell'albero (non il massimo): con --checksum rsync legge sorgente
        # e destinazione e le letture possono stare in due processi diversi
        # Il massimo copriva una facciata sola.
        rb="$(quelo_bk_read_bytes_sum "${pid}" 2>/dev/null || true)"
        [[ "${rb}" =~ ^[0-9]+$ ]] || rb=0
        rraw="${rb}"
        ((rb > btot)) && rb="${btot}"
        det="$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${rb}" 2)" "TOT=$(quelo_bk_human "${btot}" 2)")"
        frac=$(quelo_bk_pct_bytes "${rb}" "${btot}" 0 1)
      else
        ((n > ntot)) && n="${ntot}"
        det="$(quelo_fmt "${T_BK_D_ITEMS_OF:-@N@ / @M@ voci}" "N=${n}" "M=${ntot}")"
        frac=$(quelo_bk_pct_bytes 0 0 "${n}" "${ntot}")
      fi
      # W: la barra non torna indietro. All'uscita del processo rchar
      # va a 0 e senza questo l'ultimo giro mostrava pct=0.
      if ((frac > ${QUELO_RS_CTRL_FRAC_MAX:-0})); then
        QUELO_RS_CTRL_FRAC_MAX="${frac}"
      else
        frac="${QUELO_RS_CTRL_FRAC_MAX:-0}"
        [[ -n "${QUELO_RS_CTRL_DET:-}" ]] && det="${QUELO_RS_CTRL_DET}"
      fi
    else
      n=$(quelo_bk_ctrl_log_done "${log}" "${kind}")
      det="$(quelo_fmt "${T_BK_D_ITEMS_OF:-@N@ / @M@ voci}" "N=${n}" "M=${ntot}")"
      frac=$(quelo_bk_pct_bytes "${rb}" "${btot}" "${n}" "${ntot}")
    fi
    pct=$((base + frac * span / 10000))
    quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" "${pct}" "${det}" "${hint}" 0 >/dev/null
    # CAMPIONI per il RESTORE: solo se il chiamante e' il restore,
    # che imposta QUELO_RS_CTRL_SAMPLES_T0. Quando chiama la BACKUP la variabile
    # e' vuota e questo blocco non fa NIENTE: la BACKUP resta identica.
    if [[ -n "${QUELO_RS_CTRL_SAMPLES_T0:-}" ]]; then
      QUELO_RS_CTRL_SAMPLES+=("$(printf '%(%H:%M:%S)T' -1) motore=${kind} n=${n:-0}/${ntot} btot=${btot} rchar=${rraw:-${rb:-0}} dread=${dread:-0} frac=${frac:-0} pct=${pct}")
      ((${#QUELO_RS_CTRL_SAMPLES[@]} > 24)) && QUELO_RS_CTRL_SAMPLES=("${QUELO_RS_CTRL_SAMPLES[@]:1}")
      QUELO_RS_CTRL_DISK_SRC="${QUELO_BK_R_DISK:-}"
      QUELO_RS_CTRL_SECT0_SRC="${QUELO_BK_R_SECT0:-0}"
      QUELO_RS_CTRL_DONE="${n:-0}"
      ((pct > ${QUELO_RS_CTRL_PCT:-0})) && QUELO_RS_CTRL_PCT="${pct}"
      QUELO_RS_CTRL_DET="${det}"
      QUELO_RS_CTRL_RCHAR="${rb:-0}"
    fi
    sleep 0.25
  done
  wait "${pid}"
  rc=$?
  [[ "${kind}" == "byte" ]] || n=$(quelo_bk_ctrl_log_done "${log}" "${kind}")
  printf '%s' "${n}"
  return "${rc}"
}

# CONTROLLO del job, tre livelli con lavoro davvero diverso:
#   veloce   = la destinazione e' leggibile nella sua struttura (header/indice)
#   medio    = integrita' del dato scritto (CRC/decompressione, dimensioni)
#   completo = confronto del contenuto con la sorgente
#
# Prima i livelli erano solo un'etichetta: il blocco di esecuzione
# leggeva unicamente QUELO_BK_CTRL (con/senza), quindi Veloce, Medio e Completo
# facevano lo stesso lavoro. Le differenze di tempo che si notavano erano rumore
# (cache, stato del supporto), non un livello piu' pesante dell'altro.
#
# $1=riga barra  $2=voci attese  $3=output del job  $4=livello
# Imposta QUELO_BK_CTRL_MSG / _N / _TOOL. rc 0 = OK.
quelo_bk_run_ctrl() {
  local row="$1" ntot="${2:-1}" out="$3" lvl="${4:-medio}"
  local log="${QUELO_BK_CTRL_LOG}"
  local dlog="${QUELO_BK_CTRL_DIFF_LOG}"
  local rc=1 n=0 diffs=0 src="${QUELO_BK_SRC_PATH}"
  local -a rsync_ex=() rs_ctrl=()
  QUELO_BK_CTRL_MSG="-"
  QUELO_BK_CTRL_N=0
  QUELO_BK_CTRL_TOOL="-"
  QUELO_BK_CTRL_ERR=0
  QUELO_BK_CTRL_ABORT=""
  ((ntot > 0)) || ntot=1
  : >"${log}"
  : >"${dlog}"

  case "${QUELO_BK_CONTENITORE}" in
    cartella)
      case "${lvl}" in
        veloce)
          QUELO_BK_CTRL_TOOL="find -print -quit"
          quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 5000 "${T_BK_CS_DST:-destinazione…}" "${T_BK_CS_FAST:-veloce…}" 0 >/dev/null
          if [[ -d "${out}" ]] && [[ -n "$(find "${out}" -mindepth 1 -print -quit 2>/dev/null)" ]]; then
            rc=0
            QUELO_BK_CTRL_MSG="${T_BK_CM_FAST_DST_OK:-veloce: destinazione presente e non vuota}"
          else
            rc=1
            QUELO_BK_CTRL_MSG="${T_BK_CM_FAST_DST_KO:-veloce: destinazione vuota o assente}"
          fi
          ;;
        *)
          # medio    = confronto per dimensione (rapido, niente lettura dati)
          # completo = confronto per checksum (rilegge tutto da entrambi i lati)
          #
          # --size-only / --checksum e non -a: la destinazione tipica e' exFAT,
          # che non tiene permessi ne' proprietario, quindi confrontando i
          # metadati ogni file risulterebbe da aggiornare a ogni controllo.
          local cmp_flag hint btot
          if [[ "${lvl}" == "completo" ]]; then
            cmp_flag="--checksum"
            hint="rsync -nc…"
            # Checksum rilegge sorgente E destinazione. La destinazione (USB)
            # e' la parte lenta: la barra si ancora ai suoi settori letti, con
            # btot = byte della destinazione da rileggere (= sorgente). La
            # sorgente, veloce, non la fa correre.
            btot="${QUELO_BK_SRC_BYTES:-0}"
            [[ "${btot}" =~ ^[0-9]+$ ]] || btot=0
          else
            cmp_flag="--size-only"
            hint="rsync -n…"
            # Confronto per dimensione: legge solo i metadati, di byte non ne
            # macina: qui l'avanzamento sono le voci guardate.
            btot=0
          fi
          QUELO_BK_CTRL_TOOL="rsync --dry-run ${cmp_flag}"
          # Completo = veritiero: butta la page cache, altrimenti il checksum
          # rilegge la RAM e "0 differenze" non dimostra che il disco ha i dati.
          if [[ "${lvl}" == "completo" ]]; then
            quelo_bk_drop_pagecache || true
          fi
          mapfile -t rsync_ex < <(quelo_bk_rsync_exclude_args)
          # -ii e non -i: col doppio itemize rsync stampa una riga anche per le
          # voci identiche, ed e' l'unico modo di sapere quanto ha guardato
          # mentre lo sta guardando. Con -i parla solo quando trova una
          # differenza, quindi su un backup sano non stampava nulla e la barra
          # restava piantata su 30% per tutto il controllo.
          #
          # Su exFAT/FAT i link non ci sono (e non li abbiamo copiati): senza
          # -l il controllo non li pretende, altrimenti Immagini/Musica/Video
          # (puntatori Windows) farebbero fallire un job che ha copiato i file.
          rs_ctrl=(-r -x)
          if ! quelo_bk_fs_no_links "$(quelo_bk_path_fstype "${out}")"; then
            rs_ctrl+=(-l)
          fi
          # La barra "completo" si ancora ai settori letti dalla destinazione:
          # si passa il percorso via variabile (non parametro, per non cambiare
          # la firma usata anche dal restore rsync).
          QUELO_BK_CTRL_RDPATH="${out}"
          if [[ -d "${src}" ]]; then
            quelo_bk_ctrl_watch "${row}" "${ntot}" rsync "${hint}" "${log}" 0 10000 "${btot}" "" \
              rsync "${rs_ctrl[@]}" --delete --dry-run "${cmp_flag}" -ii "${rsync_ex[@]}" \
              "${src}/" "${out}/" >/dev/null
          else
            quelo_bk_ctrl_watch "${row}" "${ntot}" rsync "${hint}" "${log}" 0 10000 "${btot}" "" \
              rsync "${rs_ctrl[@]}" --dry-run "${cmp_flag}" -ii "${rsync_ex[@]}" \
              "${src}" "${out}/" >/dev/null
          fi
          rc=$?
          # Differenze vere: la cancellazione, o una riga con almeno un flag
          # acceso. Le voci identiche del doppio itemize hanno i nove flag tutti
          # a spazio («.f          nome») e qui non devono entrare, altrimenti un
          # backup perfetto risulterebbe con 120860 differenze.
          # Su FS senza link la L (symlink) non e' una differenza: non ci sta.
          if quelo_bk_fs_no_links "$(quelo_bk_path_fstype "${out}")"; then
            grep -E '^(\*deleting|[<>ch.*][fdDS][^ ])' "${log}" >"${dlog}" 2>/dev/null || true
          else
            grep -E '^(\*deleting|[<>ch.*][fdLDS][^ ])' "${log}" >"${dlog}" 2>/dev/null || true
          fi
          diffs=$(grep -cve '^[[:space:]]*$' "${dlog}" 2>/dev/null || true)
          [[ "${diffs}" =~ ^[0-9]+$ ]] || diffs=0
          n="${diffs}"
          if ((rc == 0 && diffs == 0)); then
            QUELO_BK_CTRL_MSG="$(quelo_bk_lvl_label "${lvl}"): ${T_BK_CM_ALIGNED_TAIL:-allineato . 0 differenze}"
          else
            ((rc == 0)) && rc=1
            QUELO_BK_CTRL_ERR="${diffs}"
            QUELO_BK_CTRL_MSG="$(quelo_bk_lvl_label "${lvl}"): $(quelo_fmt "${T_BK_CM_DIFFS_TAIL:-differenze @N@}" "N=${diffs}")"
          fi
          ;;
      esac
      ;;
    tar.gz)
      case "${lvl}" in
        veloce)
          # gzip -l legge header e coda: non decomprime il flusso.
          QUELO_BK_CTRL_TOOL="gzip -l"
          quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 5000 "${T_BK_CS_HDR:-header archivio…}" "gzip -l…" 0 >/dev/null
          if [[ -s "${out}" ]] && gzip -l "${out}" >"${log}" 2>&1; then
            rc=0
            QUELO_BK_CTRL_MSG="$(quelo_fmt "${T_BK_CM_FAST_GZIP:-veloce: header gzip valido . @SIZE@}" "SIZE=$(quelo_bk_human "$(quelo_bk_dest_bytes "${out}" tar.gz)" 2)")"
          else
            rc=1
            QUELO_BK_CTRL_MSG="${T_BK_CM_UNREADABLE:-veloce: archivio illeggibile o vuoto}"
          fi
          ;;
        medio)
          QUELO_BK_CTRL_TOOL="tar -tzf"
          # Un solo lavoro, quindi tutta la barra: qui la lettura dell'archivio
          # E' il controllo, non la sua prima meta'.
          n=$(quelo_bk_ctrl_watch "${row}" "${ntot}" tar "${T_BK_CS_READ:-legge archivio…}" "${log}" \
            0 10000 "${QUELO_BK_SRC_BYTES:-0}" "" tar -tzf "${out}")
          rc=$?
          if ((rc == 0)); then
            QUELO_BK_CTRL_MSG="$(quelo_fmt "${T_BK_CM_TAR_OK:-medio: tar -t OK (@N@ voci)}" "N=${n}")"
          else
            QUELO_BK_CTRL_MSG="${T_BK_CM_TAR_KO:-medio: tar -t FALLITO}"
          fi
          ;;
        *)
          # Indice + CRC gzip, poi confronto del contenuto col filesystem.
          QUELO_BK_CTRL_TOOL="tar -tzf + tar -dzf"
          # Due lavori di durata simile, mezza barra ciascuno. La lettura
          # dell'archivio: 0-50%.
          n=$(quelo_bk_ctrl_watch "${row}" "${ntot}" tar "${T_BK_CS_READ:-legge archivio…}" "${log}" \
            0 5000 "${QUELO_BK_SRC_BYTES:-0}" "" tar -tzf "${out}")
          rc=$?
          if ((rc != 0)); then
            QUELO_BK_CTRL_MSG="${T_BK_CM_FULL_TAR_KO:-completo: tar -t FALLITO}"
          else
            # Il confronto col filesystem: 50-100%. tar -d non stampa una riga
            # per voce — parla solo se trova una differenza — quindi qui si
            # contano i byte letti. Sono circa il doppio della sorgente: scorre
            # il flusso dell'archivio (che decompresso pesa come la sorgente) e
            # in parallelo rilegge i file veri da confrontare.
            local btot2=$(( ${QUELO_BK_SRC_BYTES:-0} * 2 ))
            # Avviso in rosa: «letti» somma archivio + confronto
            # (2,3 + 2,3 = 4,6GB) e non è la dimensione del backup. Qui non c'è
            # animazione di stato: si disegna e si sposta lo stato, entrambi liberi.
            quelo_put_line_raw "$((row + 4))" "${C_ROSA}" \
              "${T_BK_NOTE_READ:-AVVISO · «letti» = archivio + confronto (due letture):}"
            quelo_put_line_raw "$((row + 5))" "${C_ROSA}" \
              "${T_BK_NOTE_READ2:-non è la dimensione del backup.}"
            QUELO_BK_NOTE_R1="$((row + 4))"
            QUELO_BK_NOTE_R2="$((row + 5))"
            quelo_status_set_after_content "$((row + 6))"
            if [[ -d "${src}" ]]; then
              quelo_bk_ctrl_watch "${row}" "${ntot}" byte "${T_BK_CS_CMP_SRC:-confronta con sorgente…}" "${log}.diff" \
                5000 5000 "${btot2}" "${T_BK_D_CMP:-confronto: }" \
                tar -C "${src}" -dzf "${out}" >/dev/null
            else
              quelo_bk_ctrl_watch "${row}" "${ntot}" byte "${T_BK_CS_CMP_SRC:-confronta con sorgente…}" "${log}.diff" \
                5000 5000 "${btot2}" "${T_BK_D_CMP:-confronto: }" \
                tar -C "$(dirname "${src}")" -dzf "${out}" >/dev/null
            fi
            rc=$?
            diffs=$(grep -cve '^[[:space:]]*$' "${log}.diff" 2>/dev/null || true)
            [[ "${diffs}" =~ ^[0-9]+$ ]] || diffs=0
            # Nel file delle differenze, non in coda all'elenco delle voci: là
            # erano indistinguibili dai percorsi stampati da tar -t.
            cat "${log}.diff" >"${dlog}" 2>/dev/null || true
            rm -f "${log}.diff" 2>/dev/null || true
            if ((rc == 0 && diffs == 0)); then
              QUELO_BK_CTRL_MSG="$(quelo_fmt "${T_BK_CM_FULL_SAME:-completo: contenuto uguale (@N@ voci)}" "N=${n}")"
            else
              ((rc == 0)) && rc=1
              QUELO_BK_CTRL_ERR="${diffs}"
              QUELO_BK_CTRL_MSG="$(quelo_fmt "${T_BK_CM_FULL_DIFFS:-completo: differenze @N@}" "N=${diffs}")"
            fi
          fi
          ;;
      esac
      ;;
    zip)
      case "${lvl}" in
        veloce)
          # unzip -Z1 legge solo la central directory.
          QUELO_BK_CTRL_TOOL="unzip -Z1"
          quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 5000 "${T_BK_CS_IDX:-indice archivio…}" "unzip -Z…" 0 >/dev/null
          if [[ -s "${out}" ]] && unzip -Z1 "${out}" >"${log}" 2>&1; then
            n=$(grep -cve '^[[:space:]]*$' "${log}" 2>/dev/null || true)
            [[ "${n}" =~ ^[0-9]+$ ]] || n=0
            rc=0
            QUELO_BK_CTRL_MSG="$(quelo_fmt "${T_BK_CM_FAST_IDX:-veloce: indice leggibile (@N@ voci)}" "N=${n}")"
          else
            rc=1
            QUELO_BK_CTRL_MSG="${T_BK_CM_UNREADABLE:-veloce: archivio illeggibile o vuoto}"
          fi
          ;;
        medio)
          QUELO_BK_CTRL_TOOL="unzip -t"
          # unzip legge il file compresso e lo decomprime dentro di se': i byte
          # attesi sono quelli dell'archivio, non della sorgente.
          n=$(quelo_bk_ctrl_watch "${row}" "${ntot}" zip "${T_BK_CS_READ:-legge archivio…}" "${log}" \
            0 10000 "$(quelo_bk_dest_bytes "${out}" zip)" "" unzip -t "${out}")
          rc=$?
          if ((rc == 0)); then
            QUELO_BK_CTRL_MSG="$(quelo_fmt "${T_BK_CM_ZIP_OK:-medio: zip -t OK (@N@ voci)}" "N=${n}")"
          else
            QUELO_BK_CTRL_MSG="${T_BK_CM_ZIP_KO:-medio: zip -t FALLITO}"
          fi
          ;;
        *)
          # CRC di tutte le voci, poi confronto dei NOMI con la sorgente: zip non
          # ha un confronto col filesystem come tar -d. Gli -x di zip e la
          # potatura di quelo_bk_find_src sono entrambi ancorati alla radice,
          # quindi i due elenchi coprono lo stesso universo.
          QUELO_BK_CTRL_TOOL="unzip -t + confronto nomi"
          # CRC di tutte le voci: prima meta' della barra.
          n=$(quelo_bk_ctrl_watch "${row}" "${ntot}" zip "${T_BK_CS_READ:-legge archivio…}" "${log}" \
            0 5000 "$(quelo_bk_dest_bytes "${out}" zip)" "" unzip -t "${out}")
          rc=$?
          if ((rc != 0)); then
            QUELO_BK_CTRL_MSG="${T_BK_CM_FULL_ZIP_KO:-completo: zip -t FALLITO}"
          else
            local lst_src lst_zip
            lst_src="$(mktemp)" || lst_src=""
            lst_zip="$(mktemp)" || lst_zip=""
            if [[ -z "${lst_src}" || -z "${lst_zip}" ]]; then
              rc=1
              QUELO_BK_CTRL_MSG="${T_BK_CM_NOTMP:-completo: impossibile creare file temporanei}"
            else
              # Seconda meta' della barra: qui non c'e' un flusso da misurare,
              # sono due elenchi da costruire e confrontare. Niente numero
              # inventato: ogni passo sposta la barra quando comincia, e il
              # dettaglio dice quale passo e'.
              quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 5000 "${T_BK_CS_LIST_SRC:-elenco della sorgente…}" "${T_BK_CS_CMP_NAMES:-confronta nomi…}" 0 >/dev/null
              if [[ -d "${src}" ]]; then
                (cd "${src}" 2>/dev/null && quelo_bk_find_src . -printf '%P\n') 2>/dev/null |
                  sed '/^$/d' | LC_ALL=C sort -u >"${lst_src}"
              else
                basename "${src}" >"${lst_src}"
              fi
              quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 7500 "${T_BK_CS_LIST_ZIP:-elenco archivio…}" "${T_BK_CS_CMP_NAMES:-confronta nomi…}" 0 >/dev/null
              unzip -Z1 "${out}" 2>/dev/null | sed 's|/$||' | sed '/^$/d' |
                LC_ALL=C sort -u >"${lst_zip}"
              quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 9000 "${T_BK_CS_NAMES_CMP:-confronto dei nomi…}" "${T_BK_CS_CMP_NAMES:-confronta nomi…}" 0 >/dev/null
              diffs=$(LC_ALL=C comm -23 "${lst_src}" "${lst_zip}" | grep -cve '^[[:space:]]*$' || true)
              [[ "${diffs}" =~ ^[0-9]+$ ]] || diffs=0
              {
                echo "${T_BK_REP_EXTRA_HDR:-== voci della sorgente assenti nell archivio ==}"
                LC_ALL=C comm -23 "${lst_src}" "${lst_zip}"
              } >"${dlog}" 2>/dev/null || true
              rm -f "${lst_src}" "${lst_zip}" 2>/dev/null || true
              if ((diffs == 0)); then
                QUELO_BK_CTRL_MSG="$(quelo_fmt "${T_BK_CM_ZIP_NAMES:-completo: zip -t OK e nomi allineati (@N@ voci)}" "N=${n}")"
              else
                rc=1
                QUELO_BK_CTRL_ERR="${diffs}"
                QUELO_BK_CTRL_MSG="$(quelo_fmt "${T_BK_CM_ZIP_MISS:-completo: @N@ voci mancanti (archivio)}" "N=${diffs}")"
              fi
            fi
          fi
          ;;
      esac
      ;;
  esac

  # Annullamento durante il controllo (ESC/M): la verifica si ferma ma i dati
  # sono gia' scritti e restano validi. Codice dedicato al chiamante: 130 = ESC,
  # 3 = menu principale.
  if [[ -n "${QUELO_BK_CTRL_ABORT}" ]]; then
    QUELO_BK_CTRL_N="${n}"
    QUELO_BK_CTRL_ERR=0
    QUELO_BK_CTRL_MSG="${T_BK_CM_CANCEL:-controllo annullato (verifica saltata)}"
    [[ "${QUELO_BK_CTRL_ABORT}" == "menu" ]] && return 3
    return 130
  fi

  QUELO_BK_CTRL_N="${n}"
  # Nei livelli che contano le differenze QUELO_BK_CTRL_ERR le riporta una per
  # una (serve al riepilogo: "riscontrati 3 errori"). Dove il verdetto e' solo
  # si/no — indice illeggibile, CRC fallito — il problema e' uno.
  ((rc != 0 && QUELO_BK_CTRL_ERR == 0)) && QUELO_BK_CTRL_ERR=1
  return "${rc}"
}

# Durata in forma leggibile: i secondi nudi non si confrontano a occhio.
quelo_bk_dur() {
  local s="${1:-0}"
  [[ "${s}" =~ ^[0-9]+$ ]] || s=0
  if ((s < 60)); then
    printf '%ss' "${s}"
  elif ((s < 3600)); then
    printf '%dm %02ds' "$((s / 60))" "$((s % 60))"
  else
    printf '%dh %02dm %02ds' "$((s / 3600))" "$(((s % 3600) / 60))" "$((s % 60))"
  fi
}

# La pagina finale del job in testo semplice: stessa intestazione, stessi passi,
# stesso verdetto di quello che l'utente ha davanti — ma senza le barre disegnate.
# In una mail o in un log non c'e' niente da guardare avanzare: contano la
# percentuale a cui ogni passo e' arrivato e il suo esito.
# I numeri non si ricalcolano qui: si rileggono da QUELO_BK_BAR_TXT, cioe'
# dall'ultimo disegno vero. Se il job si e' fermato prima di disegnare, l'elenco
# e' vuoto, ed e' corretto: a schermo non c'era niente.
#
# Lo usano sia la mail sia la testa del log, cosi' i due si leggono uguale.
# Risultato in QUELO_BK_REPORT (da chiamare senza $(): scrive globali).
# $1=durata totale s (0 = calcolala da QUELO_BK_T0)  $2=durata controllo s
# $3=voci attese  $4=voci fatte  $5=byte sorgente  $6=byte scritti
quelo_bk_compose_report() {
  local t_tot="${1:-0}" t_ctrl="${2:-0}" nfiles="${3:-0}" n_done="${4:-0}"
  local need="${5:-0}" wrote="${6:-0}"
  local r lbl pct det st line now errs
  local -a rows=() out=()

  [[ "${t_tot}" =~ ^[0-9]+$ ]] || t_tot=0
  if ((t_tot == 0)) && ((QUELO_BK_T0 > 0)); then
    now="$(quelo_date +%s)"
    [[ "${now}" =~ ^[0-9]+$ ]] && ((now > QUELO_BK_T0)) && t_tot=$((now - QUELO_BK_T0))
  fi
  errs="$(quelo_bk_errs_now)"

  out+=("${T_BK_R_TITLE:-Quelo Disk Utility — BACKUP}")
  out+=("==========================")
  out+=("")
  out+=("${QUELO_BK_LAST_OP} · $(quelo_bk_label_modello_line) · ${QUELO_BK_JOB_DIRNAME}")
  [[ -n "${QUELO_BK_LAST_HINT}" ]] && out+=("${QUELO_BK_LAST_HINT}")
  out+=("→ ${QUELO_BK_LAST_OUT}")
  out+=("")

  if ((${#QUELO_BK_BAR_ROWS[@]} > 0)); then
    mapfile -t rows < <(printf '%s\n' "${QUELO_BK_BAR_ROWS[@]}" | sort -n -u)
    for r in "${rows[@]}"; do
      line="${QUELO_BK_BAR_TXT[${r}]:-}"
      [[ -n "${line}" ]] || continue
      lbl="${line%%|*}"
      line="${line#*|}"
      pct="${line%%|*}"
      line="${line#*|}"
      det="${line%%|*}"
      st="${line#*|}"
      [[ "${pct}" =~ ^[0-9]+$ ]] || pct=0
      pct="$(quelo_bk_pct_fmt "${pct}")"
      # Niente barra disegnata: qui non c'e' niente da guardare avanzare, e in
      # una riga di testo [####--------] e' solo rumore davanti ai dati.
      # Il trattino e' il segnaposto del dettaglio a schermo: nel testo va via.
      [[ "${det}" == "—" || "${det}" == "-" ]] && det=""
      if [[ -n "${st}" && -n "${det}" ]]; then
        out+=("$(printf '%-13s %7s  %s · %s' "${lbl}" "${pct}" "${st}" "${det}")")
      elif [[ -n "${st}" ]]; then
        out+=("$(printf '%-13s %7s  %s' "${lbl}" "${pct}" "${st}")")
      else
        out+=("$(printf '%-13s %7s  %s' "${lbl}" "${pct}" "${det}")")
      fi
    done
  else
    out+=("${T_BK_R_NOSTEPS:-(il job si è fermato prima di partire: nessun passo eseguito)}")
  fi

  out+=("")
  out+=("$(quelo_bk_verdict_text "${errs}")")
  out+=("")
  out+=("${T_BK_R_JOB:--- Il job --}")
  if quelo_bk_is_restic; then
    out+=("$(printf "${T_BK_R_SETTINGS:-Impostazioni:  }restic · %s" "$(quelo_bk_label_ctrl)")")
  else
    out+=("$(printf "${T_BK_R_SETTINGS:-Impostazioni:  }%s · %s · %s" "$(quelo_bk_label_tipo)" \
      "$(quelo_bk_label_modello_line)" "$(quelo_bk_label_ctrl)")")
  fi
  out+=("$(printf "${T_BK_R_SRC:-Sorgente:      }%s" "${QUELO_BK_SRC_PATH}")")
  out+=("$(printf "${T_BK_R_DST:-Destinazione:  }%s" "${QUELO_BK_DST_PATH}")")
  if quelo_bk_is_restic; then
    if ((${QUELO_BK_RESTIC_DIRS:-0} > 0)); then
      out+=("$(printf "${T_BK_R_ITEMS:-Voci:          }%s ${T_BK_R_UNIT_FILES:-file} · %s ${T_BK_R_UNIT_DIRS:-cartelle}" \
        "${QUELO_BK_RESTIC_FILES:-${n_done}}" "${QUELO_BK_RESTIC_DIRS}")")
    else
      out+=("$(printf "${T_BK_R_ITEMS:-Voci:          }%s ${T_BK_R_UNIT_FILES:-file}" "${QUELO_BK_RESTIC_FILES:-${n_done}}")")
    fi
  fi
  if [[ "${QUELO_BK_CONTENITORE}" == "tar.gz" || "${QUELO_BK_CONTENITORE}" == "zip" ]]; then
    out+=("$(printf "${T_BK_R_WROTE:-Scritti:       }%s  (${T_BK_R_ARCH_IN:-archivio compresso · sorgente} %s)" \
      "$(quelo_bk_human "${wrote}" 2)" "$(quelo_bk_human "${need}" 2)")")
  else
    out+=("$(printf "${T_BK_R_WROTE:-Scritti:       }%s  (${T_BK_R_EST_IN:-sorgente stimata} %s)" \
      "$(quelo_bk_human "${wrote}" 2)" "$(quelo_bk_human "${need}" 2)")")
  fi
  if ((t_ctrl > 0)); then
    out+=("$(printf "${T_BK_R_DUR:-Durata:        }%s  (${T_BK_R_OF_CHECK:-di cui controllo} %s)" \
      "$(quelo_bk_dur "${t_tot}")" "$(quelo_bk_dur "${t_ctrl}")")")
  else
    out+=("$(printf "${T_BK_R_DUR:-Durata:        }%s" "$(quelo_bk_dur "${t_tot}")")")
  fi
  out+=("$(printf "${T_BK_R_HOST:-Host e data:   }%s · %s" "$(hostname 2>/dev/null || echo n/d)" \
    "$(quelo_date '+%Y-%m-%d %H:%M:%S')")")

  QUELO_BK_REPORT="$(printf '%s\n' "${out[@]}")"
}

# Le esclusioni scritte nel log: quali regole hanno tolto qualcosa, quante voci
# e quanto spazio. Chi rilegge il log deve poter distinguere «quel file non
# c'era» da «l'abbiamo saltato noi».
quelo_bk_excl_log_block() {
  local row p e b
  printf '\n--- escluso dal backup ---\n'
  printf 'Profilo: %s\n' "${QUELO_BK_EXCL_OS:-dati}"
  if ((${#QUELO_BK_EXCL_ROWS[@]} == 0)); then
    printf 'Niente: nessuna regola ha trovato qualcosa da escludere\n'
    return 0
  fi
  for row in "${QUELO_BK_EXCL_ROWS[@]}"; do
    p="${row%%|*}"
    row="${row#*|}"
    e="${row%%|*}"
    b="${row##*|}"
    printf '  %-44s %8s voci  %10s\n' "${p}" "${e}" "$(quelo_bk_human "${b}" 2)"
  done
  printf 'In tutto: %s voci, %s non copiati\n' \
    "${QUELO_BK_EXCL_ENTRIES}" "$(quelo_bk_human "${QUELO_BK_EXCL_BYTES}" 2)"
}

# Un log per ogni job, nella categoria backup/ del bundle di sessione.
# Prima di questo del backup non restava traccia: ne' il livello di controllo
# usato, ne' le durate, quindi un dubbio sul tempo di un livello non era
# verificabile a posteriori. Scritto per OGNI esito, compresi ERRORE e
# ANNULLATO. Imposta QUELO_BK_JOB_LOG.
# $1=durata totale s  $2=durata controllo s  $3=voci attese  $4=voci fatte
# $5=byte stimati sorgente  $6=byte scritti
quelo_bk_write_job_log() {
  local t_tot="${1:-0}" t_ctrl="${2:-0}" nfiles="${3:-0}" n_done="${4:-0}"
  local need="${5:-0}" wrote="${6:-0}" now
  # t_tot 0 = "calcolala tu": i rami di annullamento ed errore scrivono il log
  # prima della fine del job, e la sua durata la sa solo QUELO_BK_T0.
  [[ "${t_tot}" =~ ^[0-9]+$ ]] || t_tot=0
  if ((t_tot == 0)) && ((QUELO_BK_T0 > 0)); then
    now="$(quelo_date +%s)"
    [[ "${now}" =~ ^[0-9]+$ ]] && ((now > QUELO_BK_T0)) && t_tot=$((now - QUELO_BK_T0))
  fi
  # dir inizializzata: quelo-tui gira con set -u e la si legge anche quando
  # quelo_log_session_category_dir non c'e' (ISO vecchia o libreria non caricata).
  local dir="" logf="" esito job
  QUELO_BK_JOB_LOG=""
  esito="${QUELO_BK_LAST_ESITO:-IGNOTO}"
  # Il nome del job porta già il timestamp al minuto (_BAK_%Y_%m_%d_%H_%M):
  # aggiungerne un altro allungava il nome di 16 caratteri per nulla, e la riga
  # di verdetto che lo mostra veniva tagliata a 800x600.
  job="${QUELO_BK_JOB_DIRNAME:-job}"
  job="$(printf '%s' "${job}" | tr -cd 'A-Za-z0-9._-')"
  job="${job:0:64}"
  [[ -n "${job}" ]] || job="job"

  if command -v quelo_log_session_category_dir >/dev/null 2>&1; then
    dir="$(quelo_log_session_category_dir backup 2>/dev/null || true)"
  fi
  [[ -n "${dir}" ]] || dir="/tmp/quelo-du-logs/backup"
  mkdir -p "${dir}" 2>/dev/null || return 1
  logf="${dir}/BK_${job}_${esito}.log"

  # In testa la pagina finale come la vede l'utente, identica alla mail: chi apre il
  # log ritrova quello che aveva a schermo, poi il dettaglio che a schermo non
  # entrava.
  quelo_bk_compose_report "${t_tot}" "${t_ctrl}" "${nfiles}" "${n_done}" "${need}" "${wrote}"

  {
    printf '%s\n' "${QUELO_BK_REPORT}"
    printf '\n-- Dettaglio --\n'
    printf 'Esito: %s\n' "${esito}"
    printf 'Output: %s\n' "${QUELO_BK_LAST_OUT}"
    if [[ "${QUELO_BK_CONTENITORE}" == "tar.gz" || "${QUELO_BK_CONTENITORE}" == "zip" ]]; then
      printf 'Byte scritti (archivio compresso): %s\n' "${wrote}"
      printf 'Byte sorgente (non compressi): %s\n' "${need}"
    else
      printf 'Byte scritti: %s\n' "${wrote}"
      printf 'Byte stimati sorgente: %s\n' "${need}"
    fi
    printf 'Durata totale: %ss · controllo %ss\n' "${t_tot}" "${t_ctrl}"
    if ((t_ctrl > 0 && t_tot >= t_ctrl)); then
      printf 'Di cui trasferimento: %s\n' "$(quelo_bk_dur "$((t_tot - t_ctrl))")"
    fi
    if [[ "${QUELO_BK_CTRL}" == "con" ]]; then
      printf 'Livello controllo: %s\n' "${QUELO_BK_CTRL_LVL}"
      printf 'Strumento usato: %s\n' "${QUELO_BK_CTRL_TOOL:-n/d}"
      printf 'Esito controllo: %s\n' "${QUELO_BK_CTRL_MSG:-n/d}"
      # Il numero qui dentro e' "differenze" per la cartella (rsync) e "voci
      # verificate" per gli archivi (tar/zip, dove le differenze stanno gia' in
      # "Esito controllo"). Un'etichetta unica per entrambi mentirebbe su uno
      # dei due: si sceglie in base al modello.
      if [[ "${QUELO_BK_CONTENITORE}" == "cartella" ]]; then
        printf 'Differenze: %s\n' "${QUELO_BK_CTRL_N:-0}"
      else
        printf 'Voci verificate: %s\n' "${QUELO_BK_CTRL_N:-0}"
      fi
    else
      printf 'Controllo: non richiesto\n'
    fi
    printf 'Messaggio: %s\n' "${QUELO_BK_LAST_DETAIL:-n/d}"
    if [[ -n "${QUELO_BK_LINKS_NOTE}" ]]; then
      printf 'Collegamenti: %s\n' "${QUELO_BK_LINKS_NOTE}"
    fi
    if [[ -n "${QUELO_BK_ABORT_LOG}" ]]; then
      printf 'Log annullamento: %s\n' "${QUELO_BK_ABORT_LOG}"
    fi
    quelo_bk_excl_log_block
    printf '\n--- ultime righe strumento job ---\n'
    tail -n 40 /tmp/quelo-bk-job.out 2>/dev/null || printf '(nessun output)\n'
    if [[ "${QUELO_BK_CTRL}" == "con" ]]; then
      printf '\n--- controllo ---\n'
      quelo_bk_ctrl_log_report "${QUELO_BK_CTRL_LOG}" "${QUELO_BK_CTRL_DIFF_LOG}"
    fi
  } >"${logf}" 2>/dev/null || return 1

  # Il log di annullamento nasce in /tmp: senza copia muore al riavvio.
  if [[ -n "${QUELO_BK_ABORT_LOG}" && -f "${QUELO_BK_ABORT_LOG}" ]]; then
    cp -f "${QUELO_BK_ABORT_LOG}" "${dir}/" 2>/dev/null || true
  fi
  sync 2>/dev/null || true
  QUELO_BK_JOB_LOG="${logf}"
  return 0
}

# Quanti errori mostrare, dai soli globali: cosi' lo dicono uguale la riga a
# schermo, la mail e il log, e i rami di uscita anticipata non devono calcolarlo.
# Il controllo conta le differenze una per una (QUELO_BK_CTRL_ERR); dove il
# verdetto e' solo si/no il problema resta uno.
quelo_bk_errs_now() {
  local n=0
  [[ "${QUELO_BK_CTRL}" == "con" ]] && n="${QUELO_BK_CTRL_ERR:-0}"
  [[ "${n}" =~ ^[0-9]+$ ]] || n=0
  [[ "${QUELO_BK_LAST_ESITO}" == "ERRORE" ]] && ((n == 0)) && n=1
  printf '%s' "${n}"
}

# Testo del verdetto, scritto una volta sola: schermo, mail e log non possono
# divergere. Il puntatore al log lo aggiunge chi lo mostra.
quelo_bk_verdict_text() {
  local errs="${1:-0}"
  case "${QUELO_BK_LAST_ESITO}" in
    OK) printf '%s' "${T_BK_V_OK:----> TUTTO OK}" ;;
    ANNULLATO) printf '%s' "${T_BK_V_CANCEL:----> ANNULLATO}" ;;
    *)
      if ((errs == 1)); then
        printf '%s' "${T_BK_V_1ERR:----> RISCONTRATO 1 ERRORE}"
      else
        printf '%s' "$(quelo_fmt "${T_BK_V_NERR:----> RISCONTRATI @N@ ERRORI}" "N=${errs}")"
      fi
      ;;
  esac
}

# Verdetto finale nello spazio vuoto sotto le barre: UNA riga, esito piu' nome
# del file di log dove stanno i dettagli. Gli errori non si elencano qui, il
# posto per quelli e' il log: la zona nera non ne terrebbe piu' di poche righe e
# un elenco troncato ingannerebbe.
#
# Compone il testo anche quando non c'e' spazio (800x600 con archivio: quattro
# barre non lasciano righe libere) e lo lascia in QUELO_BK_VERDICT_LINE, cosi'
# quelo_bk_run_job lo mette sulla riga di stato senza ricomporlo.
#
# Riga usata in QUELO_BK_VERDICT_ROW e non su stdout: da chiamare senza $(),
# altrimenti la sotto-shell si porta via le variabili appena composte e il
# ripiego stamperebbe il verdetto del job precedente.
#
# $1=prima riga libera  $2=errori trovati. rc 0 = disegnato.
quelo_bk_draw_verdict() {
  local row0="$1" errs="${2:-0}"
  local last row logname
  QUELO_BK_VERDICT_ROW=""
  # Y: se c'era l'avviso in rosa (BACKUP tar.gz completo) va via tutto.
  # Il verdetto si disegna a row+4 e ne coprirebbe solo la prima riga.
  if [[ -n "${QUELO_BK_NOTE_R1:-}" ]]; then
    quelo_put_line_raw "${QUELO_BK_NOTE_R1}" "${C_RESET}" ""
    quelo_put_line_raw "${QUELO_BK_NOTE_R2:-}" "${C_RESET}" ""
    QUELO_BK_NOTE_R1=""; QUELO_BK_NOTE_R2=""
  fi

  logname="-"
  [[ -n "${QUELO_BK_JOB_LOG}" ]] && logname="${QUELO_BK_JOB_LOG##*/}"

  QUELO_BK_VERDICT_LINE="$(quelo_bk_verdict_text "${errs}")"
  case "${QUELO_BK_LAST_ESITO}" in
    OK) QUELO_BK_VERDICT_COLOR="${C_MENU_SEL}" ;;
    ANNULLATO)
      QUELO_BK_VERDICT_COLOR="${C_YELLOW}"
      QUELO_BK_VERDICT_LINE+=" · log: ${logname}"
      ;;
    *)
      QUELO_BK_VERDICT_COLOR="${C_ALARM}"
      QUELO_BK_VERDICT_LINE+=" · log: ${logname}"
      ;;
  esac

  [[ "${row0}" =~ ^[0-9]+$ ]] || return 1
  last="$(quelo_content_last_row 2>/dev/null || true)"
  [[ "${last}" =~ ^[0-9]+$ ]] || return 1
  ((row0 > last)) && return 1

  # Una riga vuota di respiro sotto le barre, se avanza.
  row=$((row0 + 1))
  ((row > last)) && row="${row0}"
  quelo_put_line_raw "${row}" "${QUELO_BK_VERDICT_COLOR}" "${QUELO_BK_VERDICT_LINE}"
  QUELO_BK_VERDICT_ROW="${row}"
  return 0
}

quelo_bk_fs_free() {
  local p="$1" f
  [[ -e "${p}" ]] || p=$(dirname "${p}")
  f=$(df -B1 --output=avail "${p}" 2>/dev/null | tail -1 | tr -d ' ')
  [[ "${f}" =~ ^[0-9]+$ ]] || f=0
  printf '%s' "${f}"
}

quelo_bk_space_ok() {
  local need free
  [[ -n "${QUELO_BK_SRC_PATH}" && -n "${QUELO_BK_DST_PATH}" ]] || return 1
  need="${QUELO_BK_SRC_BYTES}"
  ((need > 0)) || need=$(quelo_bk_path_bytes "${QUELO_BK_SRC_PATH}")
  QUELO_BK_SRC_BYTES="${need}"
  free=$(quelo_bk_fs_free "${QUELO_BK_DST_PATH}")
  (( free > $(quelo_bk_need_with_margin "${need}") )) && return 0
  return 1
}

# Spazio richiesto per una COPIA COMPLETA: la sorgente + 15% di sicurezza
# (metadati del filesystem, arrotondamenti della stima, indice nuovo). Meglio
# fermarsi prima che a meta' per pochi GB.
quelo_bk_need_with_margin() {
  local need="${1:-0}"
  [[ "${need}" =~ ^[0-9]+$ ]] || need=0
  printf '%s' $((need + need * 15 / 100))
}

# Aggiornare una copia non richiede lo spazio di tutta la sorgente: i file che
# ci sono gia' restano dove sono e si scrivono solo le novita'. Non si puo'
# sapere in anticipo quanto peseranno, ma un minimo serve sempre: i metadati
# dell'indice nuovo. Si pretende almeno il 15% della sorgente, con un pavimento
# di 256 MiB, cosi' l'aggiornamento su disco pieno si ferma prima invece che a
# meta'. La copia nuova invece si paga tutta (+15%).
quelo_bk_update_margin() {
  local need="${1:-0}"
  [[ "${need}" =~ ^[0-9]+$ ]] || need=0
  local margine=$((need * 15 / 100))
  ((margine < 268435456)) && margine=268435456
  printf '%s' "${margine}"
}

quelo_bk_space_ok_update() {
  local need free
  [[ -n "${QUELO_BK_SRC_PATH}" && -n "${QUELO_BK_DST_PATH}" ]] || return 1
  need="${QUELO_BK_SRC_BYTES}"
  ((need > 0)) || need=$(quelo_bk_path_bytes "${QUELO_BK_SRC_PATH}")
  QUELO_BK_SRC_BYTES="${need}"
  free=$(quelo_bk_fs_free "${QUELO_BK_DST_PATH}")
  ((free > $(quelo_bk_update_margin "${need}"))) && return 0
  return 1
}
quelo_bk_space_ok_for_job() {
  if [[ "${QUELO_BK_TIPO}" == "incrementale" && "${QUELO_BK_INC_ACTION}" == "aggiorna" ]]; then
    quelo_bk_space_ok_update && return 0
    return 1
  fi
  quelo_bk_space_ok
}

# Cosa fare con la destinazione scelta: lo decide il PATH, non una voce del form.
#   - non esiste                      -> copia completa (TIPO=totale)
#   - esiste ed e' una copia NOSTRA
#     di QUESTA sorgente              -> aggiornamento (solo le novita')
#   - esiste ma non e' una copia nostra -> RIFIUTATA (mai toccare dati non nostri)
# Imposta TIPO / INC_ACTION / INC_COPY.
# rc 1 = rifiutata: messaggio gia' scritto e **campo DESTINAZIONE del form
# svuotato** (torna "(scegli…)"): si svuota SOLO il campo di input, la cartella
# sul disco NON viene toccata (niente rm, niente scritture, niente rinomine).
quelo_bk_tipo_from_dest() {
  local path="${1%/}" marked
  QUELO_BK_INC_ACTION=""
  QUELO_BK_INC_COPY=""
  if [[ -z "${path}" || ! -e "${path}" ]]; then
    QUELO_BK_TIPO="totale"
    return 0
  fi
  marked="$(quelo_bk_copy_field "${path}" sorgente 2>/dev/null || true)"
  if [[ -n "${marked}" ]] && quelo_bk_copy_src_match "${marked}"; then
    QUELO_BK_TIPO="incrementale"
    QUELO_BK_INC_ACTION="aggiorna"
    QUELO_BK_INC_COPY="${path}"
    return 0
  fi
  # Cartella esistente che NON è una copia di questa sorgente: non è un rifiuto,
  # è il CONTENITORE della copia nuova (il job scrive <dest>/<nome>_Rsync_BAK_
  # <data> dentro, senza toccare il resto). Il chiamante apre la lista delle
  # nostre copie trovate lì dentro + «Copia nuova qui dentro…».
  # Prima veniva rifiutata, e una radice di disco con altri dati non si poteva
  # usare come destinazione.
  QUELO_BK_TIPO="totale"
  QUELO_BK_DST_NEEDS_LIST=1
  QUELO_BK_DST_SUMMARY="${path}"
  QUELO_BK_MSG=""
  QUELO_BK_MSG_OK=1
  return 1
}

# Dove nasce il nome nuovo: accanto alla copia scelta, non dentro la cartella
# in cui si e' cercato. Le due coincidono quasi sempre, ma se si e' indicata
# come "cerca qui" una cartella che e' lei stessa una copia, costruire il nome
# nuovo li' dentro vorrebbe dire spostarla dentro se stessa.
# Stampa la cartella madre, oppure il motivo con rc 1.
quelo_bk_inc_parent() {
  local copy="${1%/}" parent
  [[ -n "${copy}" && -d "${copy}" ]] || {
    printf '%s' "$(quelo_fmt "${T_BK_M_COPY_NOTFOUND:-Copia non trovata: @PATH@}" "PATH=${copy:-(vuota)}")"
    return 1
  }
  if mountpoint -q "${copy}" 2>/dev/null; then
    printf "%s" "${T_BK_M_COPY_ROOT:-La copia e la radice del disco: torna su di un livello e scegli la copia dall elenco.}"
    return 1
  fi
  parent="$(dirname "${copy}")"
  [[ -d "${parent}" && -w "${parent}" ]] || {
    printf '%s' "$(quelo_fmt "${T_BK_M_PARENT_RO:-Cartella non scrivibile: @PATH@}" "PATH=${parent}")"
    return 1
  }
  printf '%s' "${parent}"
}

# La riga DESTINAZIONE del totale dice dove si scrive, quella dell'incrementale
# dice dove si cerca. Tornando al totale il riassunto va rifatto, altrimenti
# resta a schermo la frase dell'altro tipo: "cerco in /media/disco" davanti a
# un totale, che invece li' dentro ci scrive.
quelo_bk_dst_summary_reset() {
  if [[ -z "${QUELO_BK_DST_PATH}" ]]; then
    QUELO_BK_DST_SUMMARY=""
    return 0
  fi
  QUELO_BK_DST_SUMMARY="LOCALE / ${QUELO_BK_DISK} / ${QUELO_BK_PART} / ${QUELO_BK_DST_PATH}"
}

# Errore prima ancora di toccare il disco: messaggio, esito e avviso in un
# posto solo, cosi' non puo' capitare che uno dei tre manchi.
quelo_bk_job_fail_early() {
  QUELO_BK_MSG="$1"
  QUELO_BK_MSG_OK=0
  QUELO_BK_LAST_ESITO="ERRORE"
  QUELO_BK_LAST_DETAIL="${2:-$1}"
  quelo_bk_send_notify_mail || true
}

# Stato di una barra messo da parte per il riepilogo (mail e log). La chiave e'
# la riga: ridisegnare la stessa barra aggiorna, non accoda.
quelo_bk_bar_remember() {
  local row="$1"
  [[ "${row}" =~ ^[0-9]+$ ]] || return 0
  [[ -n "${QUELO_BK_BAR_TXT[${row}]+x}" ]] || QUELO_BK_BAR_ROWS+=("${row}")
  QUELO_BK_BAR_TXT["${row}"]="$2|$3|$4|$5"
}

# Attenzione: chiamata dentro $() la registrazione si perde con la sotto-shell.
# Per la riga finale usare QUELO_BK_BAR_ROW_LAST invece di catturare stdout.
# Quale pezzo di una lista lunga si vede. La finestra e' "appiccicosa": si sposta
# solo quando il cursore ne uscirebbe, cosi' scorrendo con le frecce l'elenco non
# salta a ogni tasto. Prima non esisteva affatto: il disegno partiva sempre dalla
# prima voce, quindi dalla nona in giu' si sceglieva alla cieca.
#
# Risultato in QUELO_BK_LIST_OFF e QUELO_BK_LIST_MAX, non su stdout: dentro $()
# la sotto-shell si porterebbe via l'offset e la finestra si riazzererebbe a ogni
# disegno. L'offset viene anche riallineato qui, e questo copre i dodici punti
# che rimettono QUELO_BK_SUB a 0 senza sapere che esiste una finestra.
#
# $1=voce scelta (da 0)  $2=quante voci  $3=righe disponibili
quelo_bk_list_window() {
  local sel="${1:-0}" n="${2:-0}" avail="${3:-1}"
  local off="${QUELO_BK_LIST_OFF:-0}" max
  [[ "${sel}" =~ ^[0-9]+$ ]] || sel=0
  [[ "${n}" =~ ^[0-9]+$ ]] || n=0
  [[ "${avail}" =~ ^-?[0-9]+$ ]] || avail=1
  [[ "${off}" =~ ^[0-9]+$ ]] || off=0
  ((avail < 1)) && avail=1
  max="${avail}"
  ((max > n)) && max="${n}"
  if ((max <= 0)); then
    QUELO_BK_LIST_OFF=0
    QUELO_BK_LIST_MAX=0
    return 0
  fi
  ((sel >= n)) && sel=$((n - 1))
  ((off > sel)) && off="${sel}"
  ((sel >= off + max)) && off=$((sel - max + 1))
  # Ultima pagina: nessuna riga vuota in coda se ci sono voci da mostrare sopra.
  ((off + max > n)) && off=$((n - max))
  ((off < 0)) && off=0
  QUELO_BK_LIST_OFF="${off}"
  QUELO_BK_LIST_MAX="${max}"
}

# Percentuale in centesimi (0..10000) scritta con due decimali: "99,98%".
# A numeri interi un passo dell'1% valeva 1195 voci su 119510, e su disco lento
# la barra restava ferma per minuti senza dire se stava lavorando. Con i
# centesimi ogni scatto vale una dozzina di voci: il numero si muove sempre.
quelo_bk_pct_fmt() {
  local bp="${1:-0}"
  [[ "${bp}" =~ ^[0-9]+$ ]] || bp=0
  ((bp > 10000)) && bp=10000
  printf '%d,%02d%%' "$((bp / 100))" "$((bp % 100))"
}

# La percentuale arriva in centesimi: 0 = 0,00% · 9999 = 99,99% · 10000 = 100,00%
# Ripeti un glifo n volte. Non con tr: tr lavora a byte e █ ░ ne occupano tre,
# ne uscirebbero tre glifi rotti al posto di uno.
quelo_bk_rep() {
  local n="${1:-0}" g="$2" sp
  ((n > 0)) || return 0
  sp="$(printf '%*s' "${n}" '')"
  printf '%s' "${sp// /${g}}"
}

# La riga della barra ha due colori, quindi non può passare per
# quelo_put_line_raw (che scrive una riga di un colore solo e riporta █ ░ ad
# ASCII). Le celle si contano qui, dove sono numeri interi noti: i codici
# colore non occupano posto e non vanno mai contati, e la riga resta UNA
# printf — con scritture separate l'indicatore di lavoro si infila in mezzo e
# gli spazi di riempimento finiscono dipinti sul logo.
quelo_bk_put_bar_raw() {
  local row="$1" filled="${2:-0}" empty="${3:-0}" pct_txt="${4:-}"
  local width cells pad testa coda
  width="$(quelo_menu_line_width)"
  # Con la percentuale vuota (ora sta nella riga sotto) i due spazi e i suoi
  # caratteri non si contano: la barra arriva a fondo riga come in CLONA.
  if [[ -n "${pct_txt}" ]]; then
    cells=$((filled + empty + 2 + ${#pct_txt}))
  else
    cells=$((filled + empty))
  fi
  # Zona stretta (monitor piccolo): si accorcia il binario, non si sfonda il
  # margine destro — di là c'è Quelo.
  while ((cells > width && empty > 0)); do
    empty=$((empty - 1))
    cells=$((cells - 1))
  done
  while ((cells > width && filled > 0)); do
    filled=$((filled - 1))
    cells=$((cells - 1))
  done
  pad=$((width - cells))
  ((pad < 0)) && pad=0
  # Una sola scrittura (guardia dell'assert): barra e coda si compongono prima.
  testa="${C_ERBA}$(quelo_bk_rep "${filled}" '█')${C_RESET}${C_BINARIO}$(quelo_bk_rep "${empty}" '░')${C_RESET}"
  coda=""
  if [[ -n "${pct_txt}" ]]; then
    coda="${C_TEXT}  ${pct_txt}${C_RESET}"
  fi
  printf '\033[%s;%sH%s%s%*s' \
    "${row}" "${MENU_COL}" "${testa}" "${coda}" "${pad}" '' >"${OUT}"
}

quelo_bk_draw_bar() {
  local row="$1" label="$2" pct="$3" detail="$4" status="$5" st_ok="${6:-0}"
  local width=28 filled empty riga pct_txt destra testo colore
  [[ "${pct}" =~ ^[0-9]+$ ]] || pct=0
  ((pct > 10000)) && pct=10000
  ((pct < 0)) && pct=0
  # Larghezza = tutta la zona menu, come la barra di CLONA e PARTIZIONA; la
  # percentuale va nella riga sotto, allineata al bordo destro.
  # Solo estetica: il motore non c'entra nulla.
  riga="$(quelo_menu_line_width)"
  [[ "${riga}" =~ ^[0-9]+$ ]] || riga=28
  width="${riga}"
  ((width < 10)) && width=10
  filled=$((pct * width / 10000))
  empty=$((width - filled))
  pct_txt="$(quelo_bk_pct_fmt "${pct}")"
  quelo_bk_bar_remember "${row}" "${label}" "${pct}" "${detail}" "${status}"
  quelo_put_line_raw "${row}" "${C_TEXT}" "${label}"
  row=$((row + 1))
  # barra a fondo riga: la percentuale non sta piu' qui
  quelo_bk_put_bar_raw "${row}" "${filled}" "${empty}" ""
  row=$((row + 1))
  if [[ -n "${status}" ]]; then
    if [[ "${st_ok}" -eq 1 ]]; then colore="${C_MENU_SEL}"
    elif [[ "${status}" == "${T_BK_ST_ERROR:-ERRORE}"* ]]; then colore="${C_ALARM}"
    else colore="${C_HINT}"; fi
    testo="${detail}   ${status}"
  else
    colore="${C_HINT}"
    testo="${detail}"
  fi
  # dettaglio a sinistra, percentuale allineata a destra sulla stessa riga
  destra=$((riga - ${#pct_txt}))
  ((destra < 1)) && destra=1
  printf -v testo '%-*s%s' "${destra}" "${testo:0:${destra}}" "${pct_txt}"
  quelo_put_line_raw "${row}" "${colore}" "${testo}"
  QUELO_BK_BAR_ROW_LAST="$((row + 1))"
  printf '%s\n' "$((row + 1))"
}

# Dettaglio della barra Lettura: solo il peso della sorgente. Niente conteggio
# voci: l'indice sorgente (find) e le righe che rsync/tar/zip stampano contano
# universi diversi e non combaciano mai (es. 2869 righe rsync contro 2238 voci
# dell'indice). I byte tornano esatti: si mostra solo quello.
quelo_bk_det_lettura() {
  local byte="${3:-0}"
  printf '%s' "$(quelo_bk_human "${byte}" 2)"
}

# Lettura/Scrittura col totale a destra: stesso metro a byte, niente voci.
quelo_bk_det_lettura_di() {
  local done="${3:-0}" tot="${4:-0}"
  printf '%s' "$(quelo_fmt "${T_BK_DET_OF:-@DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${done}" 2)" "TOT=$(quelo_bk_human "${tot}" 2)")"
}

# Veloce e Completo: i pack appena scritti stanno in cache. Senza buttarla
# il check rilegge la RAM e non dice se la chiavetta ha davvero i dati.
quelo_bk_restic_drop_pagecache() {
  sync 2>/dev/null || true
  if [[ -w /proc/sys/vm/drop_caches ]]; then
    printf '3\n' >/proc/sys/vm/drop_caches 2>/dev/null || return 1
    return 0
  fi
  return 1
}

# Controllo "completo" VERITIERO del ramo cartella (rsync): senza buttare la
# page cache, rsync --dry-run --checksum rilegge sorgente e destinazione dalla
# RAM e "0 differenze" sarebbe una bugia (non dimostra che il supporto fisico
# abbia davvero quei byte). sync + drop_caches (3 = page cache, dentries, inode)
# forza la rilettura dal supporto. Stessa logica del ramo restic, tenuta
# separata per non toccare il motore restic che funziona.
quelo_bk_drop_pagecache() {
  sync 2>/dev/null || true
  if [[ -w /proc/sys/vm/drop_caches ]]; then
    printf '3\n' >/proc/sys/vm/drop_caches 2>/dev/null || return 1
    return 0
  fi
  return 1
}

# Flush della scrittura cartella (metro logico): la barra Scrittura continua
# a salire coi byte davvero su disco (done - dirty) finche' sync non svuota la
# cache. Coerente col loop di scrittura (stesso metro), niente salti
# 40%->0->100%. sync globale (non sync -f): su una CARTELLA fsync flusherebbe
# solo i metadati della directory, non i dati dei file dentro.
# $1=riga barra  $2=etichetta  $3=n_done  $4=nfiles  $5=tot
# Ritorna 0 = completato · 130 = ESC · 3 = M (decide chi chiama).
# Globale (non annidata in screen_backup): il restore rsync la chiama da un
# subshell diverso, dove le funzioni annidate in screen_backup non esistono
# piu' -> "comando non trovato" (messaggio "restore-tui.sh: o").
quelo_bk_flush_write() {
  local row="$1" label="${2:-Scrittura}" n_done="$3" nfiles="$4" tot="$5"
  local spid nav_key dirty=0 flushed=0 pct=0 det=""
  ((tot > 0)) || tot=1
  sync 2>/dev/null &
  spid=$!
  while kill -0 "${spid}" 2>/dev/null; do
    nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav_key}" in
      esc)
        quelo_bk_stop_job_pid "${spid}"
        wait "${spid}" 2>/dev/null || true
        return 130
        ;;
      m|M)
        quelo_bk_stop_job_pid "${spid}"
        wait "${spid}" 2>/dev/null || true
        return 3
        ;;
    esac
    dirty="$(quelo_bk_dirty_bytes)"
    flushed="$(quelo_bk_flushed_bytes "${tot}" "${dirty}" "${tot}")"
    det="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${flushed}" "${tot}")"
    if ((dirty > 0)); then
      pct=$((flushed * 10000 / tot))
      quelo_bk_draw_bar "${row}" "${label}" "${pct}" "${det}" \
        "$(quelo_fmt "${T_BK_ST_WRITING2:-scrivo su disco... restano @REM@}" "REM=$(quelo_bk_human "${dirty}" 2)")" 0 >/dev/null
    else
      quelo_bk_draw_bar "${row}" "${label}" 10000 "${det}" "${T_BK_ST_ONDISK:-sul disco}" 0 >/dev/null
    fi
    sleep 0.25
  done
  wait "${spid}" 2>/dev/null || true
  return 0
}

quelo_bk_label_tipo() {
  # La scelta non e' piu' nel form: la decide la destinazione scelta. Il testo
  # quindi dice COSA si scrive, non come si chiama la modalita'.
  case "${QUELO_BK_TIPO}" in
    incrementale) printf '%s' "${T_BK_TIPO_UPD:-aggiorna la copia (solo novità)}" ;;
    *) printf '%s' "${T_BK_TIPO_FULL:-copia completa}" ;;
  esac
}
quelo_bk_label_ctrl() {
  if [[ "${QUELO_BK_CTRL}" == "senza" ]]; then printf '%s' "${T_BK_CTRL_NONE:-Senza controllo}"
  else
    case "${QUELO_BK_CTRL_LVL}" in
      veloce) printf '%s' "${T_BK_CTRL_FAST:-Controllo · Veloce}" ;;
      medio) printf '%s' "${T_BK_CTRL_MED:-Controllo · Medio}" ;;
      completo) printf '%s' "${T_BK_CTRL_FULL:-Controllo · Completo}" ;;
      *) printf '%s' "${T_BK_CTRL_ANY:-Con controllo}" ;;
    esac
  fi
}

# Nome del livello per il testo mostrato (solo visualizzazione): il valore
# interno resta "veloce"/"medio"/"completo" e non cambia da lingua a lingua.
quelo_bk_lvl_label() {
  case "${1:-}" in
    veloce) printf '%s' "${T_BK_LVL_FAST:-veloce}" ;;
    medio) printf '%s' "${T_BK_LVL_MED:-medio}" ;;
    completo) printf '%s' "${T_BK_LVL_FULL:-completo}" ;;
    *) printf '%s' "${1:-}" ;;
  esac
}

quelo_bk_label_modello_line() {
  case "${QUELO_BK_MOTORE}" in
    restic) printf 'restic' ;;
    rsync)  printf 'rsync' ;;
    tar.gz) printf 'tar.gz' ;;
    zip)    printf 'zip' ;;
    *)      printf '%s' "${QUELO_BK_MOTORE}" ;;
  esac
}

# Stessa necessita' del restore: restic senza HOME ne' XDG_CACHE_HOME si
# lamenta a ogni job e tiene la cache in /tmp, effimera nella live. La cache
# va su QUELO-DATA se c'e', altrimenti /tmp.
quelo_bk_restic_home() {
  local base="/media/quelo-du-data"
  if mountpoint -q "${base}" 2>/dev/null && [[ -w "${base}" ]]; then
    printf '%s' "${base}/cache-restic"
    return 0
  fi
  printf '%s' "/tmp/quelo-bk-cache"
}

quelo_bk_restic_cmd() {
  local cache
  cache="$(quelo_bk_restic_home)"
  mkdir -p "${cache}" 2>/dev/null || cache="/tmp/quelo-bk-cache"
  mkdir -p "${cache}" 2>/dev/null || true
  HOME="$(dirname "${cache}")" XDG_CACHE_HOME="${cache}" \
    command restic --repo "${QUELO_BK_DST_PATH}" \
    --password-file "${QUELO_BK_RESTIC_PASS_FILE}" \
    "$@"
}

# op=sim|avvia — una barra di avanzamento (restic non separa lettura e scrittura).
quelo_bk_run_restic_job() {
  local op="$1"
  local dest_out need free pct_l=0 det_l rc=0 rpid
  local nfiles=1 n_done=0 done=0 row row_l row_k=0
  local bar_av="Stato avanzamento"
  local abort_reason="" abort_nav=0 nav_key key
  local t0 t_ctrl=0 t_ctrl0 prog fd tf bd tb ad ndirs nnew idx_out rest src_tot
  local drop_cache_rc=0 pct_k=0 npack=0 mpack=0 det_k
  local -a restic_ex=()
  local srow job_errs=0 ctrl_ok=1

  t0=$(quelo_date +%s)
  [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
  QUELO_BK_T0="${t0}"
  QUELO_BK_LAST_OP="$([[ "${op}" == "sim" ]] && echo "${T_BK_OP_SIM:-SIMULAZIONE}" || echo "${T_BK_F_START:-AVVIA}")"
  QUELO_BK_LAST_ESITO=""
  QUELO_BK_LAST_DETAIL=""
  QUELO_BK_ABORT_LOG=""
  QUELO_BK_LINKS_NOTE=""
  QUELO_BK_MAIL_SENT=0
  QUELO_BK_BAR_TXT=()
  QUELO_BK_BAR_ROWS=()
  QUELO_BK_REPORT=""
  QUELO_BK_JOB_LOG=""
  QUELO_BK_LAST_HINT=""
  QUELO_BK_CTRL_ERR=0
  QUELO_BK_CTRL_MSG=""
  QUELO_BK_CTRL_N=0
  QUELO_BK_CTRL_TOOL=""
  QUELO_BK_RESTIC_FILES=0
  QUELO_BK_RESTIC_DIRS=0

  dest_out="${QUELO_BK_DST_PATH}"
  QUELO_BK_LAST_OUT="${dest_out}"
  QUELO_BK_JOB_NAME="$(basename "${dest_out}")"
  QUELO_BK_JOB_DIRNAME="${QUELO_BK_JOB_NAME}"

  if ! command -v restic >/dev/null 2>&1; then
    quelo_bk_job_fail_early "${T_BK_M_RESTIC_MISSING:-restic non e in questa ISO.}" \
      "Manca il comando restic"
    return 1
  fi
  if [[ -z "${dest_out}" || -z "${QUELO_BK_SRC_PATH}" ]]; then
    quelo_bk_job_fail_early "${T_BK_M_SET_SRC_DST:-Imposta SORGENTE e DESTINAZIONE.}"
    return 1
  fi
  if [[ -z "${QUELO_BK_RESTIC_PASS_FILE}" || ! -s "${QUELO_BK_RESTIC_PASS_FILE}" ]]; then
    quelo_bk_job_fail_early "${T_BK_M_NO_PASS:-Manca la password del repo.}"
    return 1
  fi

  if [[ "${op}" == "sim" ]]; then
    QUELO_BK_LAST_HINT="${T_BK_HINT_SIM:-Simulazione · non scrive nel repo}"
  elif [[ "${QUELO_BK_RESTIC_KIND}" == "esistente" ]]; then
    QUELO_BK_LAST_HINT="${T_BK_HINT_REPO_UPD:-Lettura sorgente · novita nel repo}"
  else
    QUELO_BK_LAST_HINT="${T_BK_HINT_REPO_NEW:-Lettura sorgente · primo snapshot nel repo}"
  fi

  QUELO_BK_MODE="run"
  quelo_submenu_frame
  row="$(quelo_draw_header_block "BACKUP")"
  row="${row//[^0-9]/}"
  [[ -n "${row}" ]] || row=$((MENU_ROW + 2))
  quelo_put_line_raw "${row}" "${C_MENU_SEL}" \
    "${QUELO_BK_LAST_OP} · restic · ${QUELO_BK_JOB_DIRNAME}"
  row=$((row + 2))
  quelo_put_line_raw "${row}" "${C_HINT}" "${QUELO_BK_LAST_HINT}"
  row=$((row + 2))
  quelo_put_line_raw "${row}" "${C_TEXT}" "← ${QUELO_BK_SRC_PATH}"
  row=$((row + 1))
  quelo_put_line_raw "${row}" "${C_TEXT}" "→ ${dest_out}"
  row=$((row + 2))
  row_l="${row}"
  quelo_bk_draw_bar "${row_l}" "${bar_av}" 0 "${T_BK_D_SRC:-sorgente}" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
  row_k=$((QUELO_BK_BAR_ROW_LAST + 1))
  if [[ "${QUELO_BK_CTRL}" == "con" ]]; then
    quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
  else
    quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "—" "${T_BK_ST_SKIP:-saltato}" 1 >/dev/null
  fi
  quelo_status_set_after_content "$((QUELO_BK_BAR_ROW_LAST + 1))"
  quelo_put_legend "${T_BK_LEG_CANCEL:-[ESC] Annulla  ·  [M] Menu principale}"
  quelo_busy_stop

  quelo_bk_busy "${T_BK_B_READ:-LETTURA}"
  quelo_bk_draw_bar "${row_l}" "${bar_av}" 0 "${T_BK_ST_INDEX:-indice file…}" "${T_BK_ST_PREP:-preparazione…}" 0 >/dev/null
  idx_out="$(quelo_bk_src_index "${QUELO_BK_SRC_PATH}")"
  nfiles="${idx_out%% *}"
  need="${idx_out#* }"
  [[ "${nfiles}" =~ ^[0-9]+$ ]] || nfiles=1
  [[ "${need}" =~ ^[0-9]+$ ]] || need=0
  ((nfiles < 1)) && nfiles=1
  QUELO_BK_SRC_BYTES="${need}"
  quelo_bk_excl_measure "${QUELO_BK_SRC_PATH}"

  if ! quelo_bk_space_ok_for_job; then
    quelo_busy_stop
    quelo_bk_draw_bar "${row_l}" "${bar_av}" 0 "$(quelo_bk_human "${need}" 2)" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
    QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_NOSPACE:-SPAZIO INSUFFICIENTE su @NAME@: servono ~@NEED@ (sorgente + 15%), liberi @FREE@. Scegli unaltra destinazione.}" "NAME=$(basename "${QUELO_BK_DST_PATH}")" "NEED=$(quelo_bk_human "$(quelo_bk_need_with_margin "${need}")" 2)" "FREE=$(quelo_bk_human "$(quelo_bk_fs_free "${QUELO_BK_DST_PATH}")" 2)")"
    QUELO_BK_MSG_OK=0
    QUELO_BK_LAST_ESITO="ERRORE"
    QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
    quelo_bk_write_job_log 0 0 "${nfiles}" 0 "${need}" 0 || true
    quelo_bk_send_notify_mail || true
    quelo_put_legend "${T_BK_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
    while true; do
      key="$(quelo_read_key 2>/dev/null || true)"
      case "${key}" in enter|""|esc) break ;; m|M) return 3 ;; esac
    done
    quelo_bk_begin_umounts
    return 1
  fi

  if [[ "${op}" != "sim" ]]; then
    mkdir -p "${dest_out}" || {
      quelo_busy_stop
      quelo_bk_mode_idle
      quelo_bk_job_fail_early "$(quelo_fmt "${T_BK_M_ERR_CREATE:-ERRORE: crea @PATH@}" "PATH=${dest_out}")"
      return 1
    }
    if ! quelo_bk_restic_is_repo "${dest_out}"; then
      if ! quelo_bk_restic_dir_empty "${dest_out}"; then
        quelo_busy_stop
        quelo_bk_mode_idle
        quelo_bk_job_fail_early "${T_BK_M_DST_NOTREPO:-DESTINAZIONE non e un repo restic e non e vuota.}"
        return 1
      fi
      quelo_bk_busy "INIT REPO"
      quelo_bk_restic_cmd init --repository-version 2 >/tmp/quelo-bk-job.out 2>&1 || {
        quelo_busy_stop
        quelo_bk_mode_idle
        quelo_bk_job_fail_early "${T_BK_M_RESTIC_INIT:-ERRORE: restic init}" \
          "$(tail -n 5 /tmp/quelo-bk-job.out 2>/dev/null | tr '\n' ' ')"
        return 1
      }
      QUELO_BK_RESTIC_KIND="nuovo"
    else
      QUELO_BK_RESTIC_KIND="esistente"
    fi
  elif [[ "${QUELO_BK_RESTIC_KIND}" != "esistente" ]]; then
    quelo_busy_stop
    QUELO_BK_MSG="${T_BK_M_SIM_NEWREPO:-SIMULAZIONE: il repo nuovo si crea solo con AVVIA.}"
    QUELO_BK_MSG_OK=1
    QUELO_BK_LAST_ESITO="OK"
    QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
    quelo_bk_draw_bar "${row_l}" "${bar_av}" 10000 "$(quelo_bk_det_lettura 0 "${nfiles}" "${need}")" "${T_BK_ST_SKIPPED:-saltata}" 1 >/dev/null
    quelo_bk_write_job_log 0 0 "${nfiles}" 0 "${need}" 0 || true
    job_errs="$(quelo_bk_errs_now)"
    if quelo_bk_draw_verdict "$((row_k + 3))" "${job_errs}"; then
      quelo_status_set_after_content "$((QUELO_BK_VERDICT_ROW + 1))" || true
    fi
    quelo_bk_send_notify_mail || true
    quelo_put_legend "${T_BK_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
    while true; do
      key="$(quelo_read_key 2>/dev/null || true)"
      case "${key}" in
        enter|""|esc) break ;;
        m|M) abort_nav=3; break ;;
      esac
    done
    quelo_bk_begin_umounts
    [[ "${abort_nav}" -eq 3 ]] && return 3
    return 0
  fi

  mapfile -t restic_ex < <(quelo_bk_restic_exclude_args)
  : >/tmp/quelo-bk-job.out
  quelo_bk_busy "${T_BK_B_PROGRESS:-AVANZAMENTO}"
  quelo_bk_draw_bar "${row_l}" "${bar_av}" 0 \
    "$(quelo_bk_det_lettura_di 0 "${nfiles}" 0 "${need}")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null

  if [[ "${op}" == "sim" ]]; then
    quelo_bk_restic_cmd backup --json --one-file-system --compression auto --dry-run \
      "${restic_ex[@]}" "${QUELO_BK_SRC_PATH}" >/tmp/quelo-bk-job.out 2>&1 &
  else
    quelo_bk_restic_cmd backup --json --one-file-system --compression auto \
      "${restic_ex[@]}" "${QUELO_BK_SRC_PATH}" >/tmp/quelo-bk-job.out 2>&1 &
  fi
  rpid=$!
  while kill -0 "${rpid}" 2>/dev/null; do
    prog="$(quelo_bk_restic_progress_line /tmp/quelo-bk-job.out)"
    read -r pct_l fd tf bd tb ad ndirs nnew _ <<< "${prog}"
    [[ "${pct_l}" =~ ^[0-9]+$ ]] || pct_l=0
    [[ "${fd}" =~ ^[0-9]+$ ]] || fd=0
    [[ "${tf}" =~ ^[0-9]+$ ]] || tf="${nfiles}"
    [[ "${bd}" =~ ^[0-9]+$ ]] || bd=0
    [[ "${tb}" =~ ^[0-9]+$ ]] || tb="${need}"
    [[ "${ad}" =~ ^[0-9]+$ ]] || ad=0
    [[ "${ndirs}" =~ ^[0-9]+$ ]] || ndirs=0
    ((tf < 1)) && tf="${nfiles}"
    src_tot="${tb}"
    ((src_tot > 0)) || src_tot="${need}"
    n_done="${fd}"
    done="${ad}"
    det_l="$(quelo_bk_det_lettura_di "${fd}" "${tf}" "${bd}" "${src_tot}")"
    quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
    nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav_key}" in
      esc)
        quelo_bk_stop_job_pid "${rpid}"
        wait "${rpid}" 2>/dev/null || true
        abort_reason="ESC (annullato dall'utente)"
        abort_nav=1
        rc=130
        break
        ;;
      m|M)
        quelo_bk_stop_job_pid "${rpid}"
        wait "${rpid}" 2>/dev/null || true
        abort_reason="${T_BK_ABORT_MENU:-M (menu principale — job interrotto)}"
        abort_nav=3
        rc=130
        break
        ;;
    esac
  done
  if [[ -z "${abort_reason}" ]]; then
    wait "${rpid}"
    rc=$?
  fi
  quelo_busy_stop
  prog="$(quelo_bk_restic_progress_line /tmp/quelo-bk-job.out)"
  read -r pct_l fd tf bd tb ad ndirs nnew _ <<< "${prog}"
  [[ "${fd}" =~ ^[0-9]+$ ]] || fd="${nfiles}"
  [[ "${tf}" =~ ^[0-9]+$ ]] || tf="${nfiles}"
  [[ "${bd}" =~ ^[0-9]+$ ]] || bd="${need}"
  [[ "${tb}" =~ ^[0-9]+$ ]] || tb="${need}"
  [[ "${ad}" =~ ^[0-9]+$ ]] || ad=0
  [[ "${ndirs}" =~ ^[0-9]+$ ]] || ndirs=0
  [[ "${nnew}" =~ ^[0-9]+$ ]] || nnew=0
  src_tot="${tb}"
  ((src_tot > 0)) || src_tot="${need}"
  n_done="${fd}"
  done="${ad}"
  if ((nnew > 0)); then
    QUELO_BK_RESTIC_FILES="${nnew}"
  else
    QUELO_BK_RESTIC_FILES="${fd}"
  fi
  QUELO_BK_RESTIC_DIRS="${ndirs}"
  det_l="$(quelo_bk_det_lettura_di "${fd}" "${tf}" "${bd}" "${src_tot}")"
  if ((ad > 0)); then
    det_l="${det_l} · $(quelo_fmt "${T_BK_D_NEW_REPO:-@SIZE@ nuovi nel repo}" "SIZE=$(quelo_bk_human "${ad}" 2)")"
  fi

  if [[ -n "${abort_reason}" ]]; then
    quelo_bk_write_abort_log "${abort_reason}" "${det_l}" "${det_l}" "${det_l}" \
      "${pct_l}" "${pct_l}" "${pct_l}" "${nfiles}" "${n_done}" "${need}" "${done}" "${rpid}" >/dev/null
    quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
    QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_CANCEL_PRE:-ANNULLATO: @R@}" "R=${abort_reason}")"
    QUELO_BK_MSG_OK=0
    QUELO_BK_LAST_ESITO="ANNULLATO"
    QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
    quelo_bk_write_job_log 0 0 "${nfiles}" "${n_done}" "${need}" "${done}" || true
    quelo_bk_send_notify_mail || true
  elif [[ "${rc}" -ne 0 ]]; then
    QUELO_BK_MSG="$(quelo_fmt "${T_BK_MSG_RESTIC_ERR:-ERRORE restic (rc=@RC@).}" "RC=${rc}")"
    quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" "$(quelo_fmt "${T_BK_ST_ERROR_RC:-ERRORE: rc=@RC@}" "RC=${rc}")" 0 >/dev/null
    QUELO_BK_MSG_OK=0
    QUELO_BK_LAST_ESITO="ERRORE"
    QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
    quelo_bk_write_job_log 0 0 "${nfiles}" "${n_done}" "${need}" "${done}" || true
    quelo_bk_send_notify_mail || true
  else
    quelo_bk_draw_bar "${row_l}" "${bar_av}" 10000 "${det_l}" "OK" 1 >/dev/null
    if [[ "${QUELO_BK_CTRL}" == "con" && "${op}" != "sim" ]]; then
      quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "repo…" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      quelo_bk_busy "${T_BK_B_CHECK:-CONTROLLO}"
      : >"${QUELO_BK_CTRL_LOG}"
      quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 \
        "${T_BK_D_CACHE:-svuoto la cache, poi rileggo la chiavetta}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      quelo_bk_restic_drop_pagecache
      drop_cache_rc=$?
      t_ctrl0=$(quelo_date +%s)
      if [[ "${QUELO_BK_CTRL_LVL}" == "completo" ]]; then
        QUELO_BK_CTRL_TOOL="restic check --read-data"
        RESTIC_PROGRESS_FPS=4 quelo_bk_restic_cmd -v check --read-data \
          >"${QUELO_BK_CTRL_LOG}" 2>&1 &
      else
        QUELO_BK_CTRL_TOOL="restic check"
        RESTIC_PROGRESS_FPS=4 quelo_bk_restic_cmd -v check \
          >"${QUELO_BK_CTRL_LOG}" 2>&1 &
      fi
      rpid=$!
      while kill -0 "${rpid}" 2>/dev/null; do
        prog="$(quelo_bk_restic_check_prog "${QUELO_BK_CTRL_LOG}")"
        read -r pct_k npack mpack _ <<< "${prog}"
        [[ "${pct_k}" =~ ^[0-9]+$ ]] || pct_k=0
        [[ "${npack}" =~ ^[0-9]+$ ]] || npack=0
        [[ "${mpack}" =~ ^[0-9]+$ ]] || mpack=0
        if ((mpack > 0)); then
          det_k="${npack} / ${mpack} pack"
        elif [[ "${QUELO_BK_CTRL_LVL}" == "completo" ]]; then
          det_k="${T_BK_CS_REREAD_STICK:-rileggo la chiavetta…}"
        else
          det_k="${T_BK_CS_REREAD_IDX:-rileggo gli indici dal disco…}"
        fi
        quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" "${pct_k}" "${det_k}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
        nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
        case "${nav_key}" in
          esc|m|M)
            quelo_bk_stop_job_pid "${rpid}"
            wait "${rpid}" 2>/dev/null || true
            ;;
        esac
        sleep 0.25
      done
      wait "${rpid}"
      ctrl_ok=$?
      t_ctrl=$(($(quelo_date +%s) - t_ctrl0))
      ((t_ctrl < 0)) && t_ctrl=0
      quelo_busy_stop
      if ((drop_cache_rc != 0)); then
        printf '%s\n' "ATTENZIONE: drop_caches non disponibile, check puo' leggere dalla cache." \
          >>"${QUELO_BK_CTRL_LOG}"
      fi
      if ((ctrl_ok == 0)); then
        if [[ "${QUELO_BK_CTRL_LVL}" == "completo" ]]; then
          if ((drop_cache_rc == 0)); then
            QUELO_BK_CTRL_MSG="${T_BK_CM_REPO_OK:-completo: repo integro (riletto dal disco)}"
          else
            QUELO_BK_CTRL_MSG="${T_BK_CM_REPO_OK_NC:-completo: repo integro (cache non svuotata)}"
          fi
        elif ((drop_cache_rc == 0)); then
          QUELO_BK_CTRL_MSG="${T_BK_CM_IDX_OK:-veloce: indici integri (dal disco)}"
        else
          QUELO_BK_CTRL_MSG="${T_BK_CM_IDX_OK_NC:-veloce: indici integri (cache non svuotata)}"
        fi
        QUELO_BK_CTRL_ERR=0
        QUELO_BK_CTRL_N=0
        quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_BK_CTRL_MSG}" "OK" 1 >/dev/null
      else
        QUELO_BK_CTRL_MSG="$(quelo_bk_lvl_label "${QUELO_BK_CTRL_LVL}"): ${T_BK_CM_REPO_BAD_TAIL:-repo non integro}"
        QUELO_BK_CTRL_ERR=1
        QUELO_BK_CTRL_N=1
        quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_BK_CTRL_MSG}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
        QUELO_BK_MSG="${T_BK_MSG_CTRL_ERR:-ERRORE controllo.}"
        QUELO_BK_MSG_OK=0
        QUELO_BK_LAST_ESITO="ERRORE"
        QUELO_BK_LAST_DETAIL="Controllo fallito: ${QUELO_BK_CTRL_MSG}"
      fi
    fi
    if [[ -z "${QUELO_BK_LAST_ESITO}" ]]; then
      if [[ "${op}" == "sim" ]]; then
        QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_SIM_OK:-SIM OK · @PATH@}" "PATH=${dest_out}")"
      else
        QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_RUN_OK:-AVVIA OK · @PATH@}" "PATH=${dest_out}")"
      fi
      QUELO_BK_MSG_OK=1
      QUELO_BK_LAST_ESITO="OK"
      QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
    fi
  fi

  local t_tot
  t_tot=$(($(quelo_date +%s) - t0))
  ((t_tot < 0)) && t_tot=0
  quelo_bk_write_job_log "${t_tot}" "${t_ctrl}" \
    "${nfiles}" "${n_done}" "${need}" "${done}" || true
  job_errs="$(quelo_bk_errs_now)"
  if quelo_bk_draw_verdict "$((row_k + 3))" "${job_errs}"; then
    quelo_status_set_after_content "$((QUELO_BK_VERDICT_ROW + 1))" || true
  else
    srow="$(quelo_status_row 2>/dev/null || true)"
    if [[ "${srow}" =~ ^[0-9]+$ ]]; then
      quelo_put_line_raw "${srow}" "${QUELO_BK_VERDICT_COLOR}" "${QUELO_BK_VERDICT_LINE}"
    fi
  fi
  quelo_bk_send_notify_mail || true
  quelo_put_legend "${T_BK_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
  while true; do
    key="$(quelo_read_key 2>/dev/null || true)"
    case "${key}" in
      enter|""|esc) break ;;
      m|M) abort_nav=3; break ;;
    esac
  done
  quelo_bk_begin_umounts
  if [[ "${abort_nav}" -eq 3 ]]; then
    return 3
  fi
  return 0
}

# --- screen ---
screen_backup() {
  local sel=0 nsel=0 nsel_pre=0 key r col mark line prc need free
  local -a fields=() expand_items=() expand_vals=()
  local fi i stamp raw san
  local pend_fi="" pend_idx=0 pend_val="" field_row0=0 mail_exit="" mail_old="" tgt="" prev="" hpend=0 hdest field_step=1
  local QUELO_BK_REPAINT=0 QUELO_BK_PREV_SEL="" QUELO_BK_MSG_ROW=0 QUELO_BK_VAL_ROW=0
  # Geometria della lista: la registra quelo_bk_draw, la usa il ridisegno
  # mirato delle frecce (quelo_bk_list_paint).
  local QUELO_BK_EXP_TITLE_BASE="" QUELO_BK_EXP_TITLE_ROW=0 QUELO_BK_EXP_FIRST_ROW=0
  local QUELO_BK_EXP_AVAIL=0 QUELO_BK_EXP_OFF=0 QUELO_BK_PREV_SUB=0

  # Solo righe riassuntive; le sotto-scelte esplodono sotto e poi si richiudono.
  quelo_bk_fields_build() {
    if quelo_bk_is_restic; then
      fields=("SORGENTE" "DESTINAZIONE" "CONTROLLO" "AVVISO_MAIL" "AVVIA")
    elif [[ "${QUELO_BK_MOTORE}" == "rsync" ]]; then
      fields=("MODELLO" "SORGENTE" "DESTINAZIONE" "CONTROLLO" "AVVISO_MAIL" "AVVIA")
    else
      fields=("MODELLO" "SORGENTE" "DESTINAZIONE" "CONTROLLO" "AVVISO_MAIL" "AVVIA")
    fi
    nsel=${#fields[@]}
    ((sel >= nsel)) && sel=$((nsel - 1))
    ((sel < 0)) && sel=0
  }

  quelo_bk_expand_load() {
    expand_items=()
    expand_vals=()
    local line name size model part fstype psz mp lab rest
    case "${QUELO_BK_MODE}" in
      opt_modello)
        expand_items=("restic" "rsync" "tar.gz" "zip")
        expand_vals=("restic" "rsync" "tar.gz" "zip")
        ;;
      opt_ctrl)
        # Il testo fra parentesi dice cosa fa davvero il livello.
        if quelo_bk_is_restic; then
          expand_items=("${T_BK_CTRL_NONE:-Senza controllo}" "${T_BK_CTRL_I_FAST_REPO:-Controllo · Veloce (struttura del repo)}" \
            "${T_BK_CTRL_I_FULL_READ:-Controllo · Completo (rilegge i dati)}")
          expand_vals=("senza" "veloce" "completo")
        else
          expand_items=("${T_BK_CTRL_NONE:-Senza controllo}" "${T_BK_CTRL_I_FAST:-Controllo · Veloce (struttura)}" \
            "${T_BK_CTRL_I_MED:-Controllo · Medio (dato scritto)}" "${T_BK_CTRL_I_FULL_SRC:-Controllo · Completo (confronto sorgente)}")
          expand_vals=("senza" "veloce" "medio" "completo")
        fi
        ;;
      kind)
        # Niente lettere come scorciatoia: solo frecce+Invio.
        expand_items=("${T_BK_SRC_KIND_LOCAL:-Locale}" "${T_BK_SRC_KIND_NET:-In rete (future)}")
        expand_vals=("locale" "rete")
        ;;
      disk)
        while IFS= read -r line; do
          [[ -n "${line}" ]] || continue
          name="${line%%|*}"
          rest="${line#*|}"
          size="${rest%%|*}"
          model="${rest#*|}"
          expand_items+=("${name}  ${size}  ${model}")
          expand_vals+=("${name}")
        done < <(quelo_bk_scan_disks)
        ;;
      part)
        while IFS= read -r line; do
          [[ -n "${line}" ]] || continue
          part="${line%%|*}"
          rest="${line#*|}"
          fstype="${rest%%|*}"
          rest="${rest#*|}"
          psz="${rest%%|*}"
          rest="${rest#*|}"
          mp="${rest%%|*}"
          lab="${rest#*|}"
          if [[ "${mp}" == "-" || -z "${mp}" ]]; then
            expand_items+=("${part}  ${fstype}  ${psz}  ${T_BK_SRC_PART_NOMOUNT:-(mount)}  ${lab}")
          else
            expand_items+=("${part}  ${fstype}  ${psz}  ${mp}  ${lab}")
          fi
          expand_vals+=("${line}")
        done < <(quelo_bk_scan_parts "${QUELO_BK_DISK}")
        ;;
      dir)
        local d
        while IFS= read -r d; do
          [[ -n "${d}" ]] || continue
          if [[ "${d}" == "." ]]; then
            expand_items+=("$(quelo_fmt "${T_BK_SRC_DIR_HERE:-(questa cartella)  @PATH@}" "PATH=${QUELO_BK_CUR}")")
          elif [[ "${d}" == ".." ]]; then
            expand_items+=("${T_BK_SRC_DIR_UP:-..  (su)}")
          else
            expand_items+=("${d}/")
          fi
          expand_vals+=("${d}")
        done < <(quelo_bk_list_dirs "${QUELO_BK_CUR}")
        ;;
      umount_dst)
        expand_items=("$(quelo_fmt "${T_BK_UMNT_YES_DST:-Sì — smonta DEST @ROOT@}" "ROOT=${QUELO_BK_DST_MOUNTROOT}")" "${T_BK_UMNT_NO:-No — lascia montata}")
        expand_vals=("yes" "no")
        ;;
      umount_src)
        expand_items=("$(quelo_fmt "${T_BK_UMNT_YES_SRC:-Sì — smonta SRC @ROOT@}" "ROOT=${QUELO_BK_SRC_MOUNTROOT}")" "${T_BK_UMNT_NO:-No — lascia montata}")
        expand_vals=("yes" "no")
        ;;
      opt_copy)
        local crow cdir ccreata cagg cbyte csrc nkeep=0 first=1
        while IFS= read -r crow; do
          [[ -n "${crow}" ]] || continue
          cdir="${crow%%|*}"
          rest="${crow#*|}"
          ccreata="${rest%%|*}"
          rest="${rest#*|}"
          cagg="${rest%%|*}"
          rest="${rest#*|}"
          cbyte="${rest%%|*}"
          csrc="${rest#*|}"
          quelo_bk_copy_src_match "${csrc}" || continue
          if [[ -n "${QUELO_BK_SRC_PATH}" ]] && quelo_bk_path_inside "${cdir}" "${QUELO_BK_SRC_PATH}"; then
            continue
          fi
          expand_items+=("$(quelo_bk_copy_list_label "${cdir}" "${ccreata}" "${cbyte}" "${first}")")
          expand_vals+=("${cdir}")
          nkeep=$((nkeep + 1))
          first=0
        done < <(quelo_bk_copy_scan "${QUELO_BK_DST_PATH}")
        if ((nkeep == 0)); then
          expand_items+=("${T_BK_COPY_NONE:-Nessuna copia da aggiornare}")
          expand_vals+=("__nessuna__")
        fi
        expand_items+=("${T_BK_COPY_OTHER_DIR:-Cerco in una cartella diversa}")
        expand_vals+=("__altra__")
        ;;
      opt_dst_list)
        # Copie nostre di questa sorgente dentro la cartella scelta + «nuova».
        local drow ddir dcreata dagg dbyte dsrc dn=0 dfirst=1
        while IFS= read -r drow; do
          [[ -n "${drow}" ]] || continue
          ddir="${drow%%|*}"
          rest="${drow#*|}"
          dcreata="${rest%%|*}"
          rest="${rest#*|}"
          dagg="${rest%%|*}"
          rest="${rest#*|}"
          dbyte="${rest%%|*}"
          dsrc="${rest#*|}"
          quelo_bk_copy_src_match "${dsrc}" || continue
          if [[ -n "${QUELO_BK_SRC_PATH}" ]] && quelo_bk_path_inside "${ddir}" "${QUELO_BK_SRC_PATH}"; then
            continue
          fi
          expand_items+=("$(quelo_bk_copy_list_label "${ddir}" "${dcreata}" "${dbyte}" "${dfirst}")")
          expand_vals+=("${ddir}")
          dn=$((dn + 1))
          dfirst=0
        done < <(quelo_bk_copy_scan "${QUELO_BK_DST_PATH}")
        expand_items+=("${T_BK_COPY_NEW_HERE:-Copia nuova qui dentro…}")
        expand_vals+=("__nuova__")
        ;;
      opt_inc_act)
        expand_items=("${T_BK_INC_AGG:-Aggiorna destinazione}" \
          "${T_BK_INC_NEW:-Crea nuova destinazione}")
        expand_vals=("aggiorna" "nuova")
        ;;
      opt_inc_ctrl)
        expand_items=("${T_BK_INC_MED:-Medio (dimensione e data)}" \
          "${T_BK_INC_FULL:-Completo (confronto del contenuto)}")
        expand_vals=("medio" "completo")
        ;;
      opt_inc_ok)
        expand_items=("${T_BK_INC_YES:-Sì, parti}" "${T_BK_INC_NO:-No, esci}")
        expand_vals=("si" "no")
        ;;
      opt_restic_repo)
        local rd
        while IFS= read -r rd; do
          [[ -n "${rd}" ]] || continue
          expand_items+=("$(quelo_bk_restic_repo_label "${rd}")")
          expand_vals+=("${rd}")
        done < <(quelo_bk_restic_scan "${QUELO_BK_DST_PATH}")
        expand_items+=("${T_BK_DST_NEW_REPO:-Nuovo repo in questa cartella}")
        expand_vals+=("__nuovo__")
        ;;
    esac
    ((${#expand_items[@]} == 0)) && return 1
    ((QUELO_BK_SUB >= ${#expand_items[@]})) && QUELO_BK_SUB=$((${#expand_items[@]} - 1))
    ((QUELO_BK_SUB < 0)) && QUELO_BK_SUB=0
    return 0
  }

  quelo_bk_mode_idle() {
    QUELO_BK_MODE="idle"
    QUELO_BK_SUB=0
    expand_items=()
    expand_vals=()
  }

  # --- Scelte con ←/→: valore "pendente", applicato spostandosi con ↑/↓ ---
  quelo_bk_choice_mode() {
    case "$1" in
      MODELLO) printf 'opt_modello' ;;
      CONTROLLO) printf 'opt_ctrl' ;;
      *) return 1 ;;
    esac
  }

  quelo_bk_choice_cur() {
    case "$1" in
      MODELLO) printf '%s' "${QUELO_BK_MOTORE}" ;;
      CONTROLLO)
        if [[ "${QUELO_BK_CTRL}" == "senza" ]]; then
          printf 'senza'
        else
          printf '%s' "${QUELO_BK_CTRL_LVL:-veloce}"
        fi
        ;;
    esac
  }

  quelo_bk_choice_label() {
    local fi="$1" v="$2"
    case "${fi}" in
      MODELLO)
        case "${v}" in
          restic) printf 'restic' ;;
          rsync) printf 'rsync' ;;
          tar.gz) printf 'tar.gz' ;;
          zip) printf 'zip' ;;
          *) printf '%s' "${v}" ;;
        esac
        ;;
      CONTROLLO)
        case "${v}" in
          senza) printf '%s' "${T_BK_CTRL_NONE:-Senza controllo}" ;;
          veloce) printf '%s' "${T_BK_CTRL_FAST:-Controllo · Veloce}" ;;
          medio) printf '%s' "${T_BK_CTRL_MED:-Controllo · Medio}" ;;
          completo) printf '%s' "${T_BK_CTRL_FULL:-Controllo · Completo}" ;;
          *) printf '%s' "${T_BK_CTRL_ANY:-Con controllo}" ;;
        esac
        ;;
    esac
  }

  # Testo da mostrare: pendente se c'è, con « » sulla riga selezionata.
  quelo_bk_choice_disp() {
    local fi="$1" lbl="$2" v
    if [[ "${pend_fi}" == "${fi}" && -n "${pend_val}" ]]; then
      v="$(quelo_bk_choice_label "${fi}" "${pend_val}")"
    else
      v="${lbl}"
    fi
    if [[ "${QUELO_BK_MODE}" == "idle" && -n "${fields[sel]:-}" && "${fields[sel]}" == "${fi}" ]]; then
      v="« ${v} »"
    fi
    printf '%s' "${v}"
  }

  # Carica le opzioni del campo senza toccare lo stato della pagina.
  quelo_bk_choice_load() {
    local m sm sv
    m="$(quelo_bk_choice_mode "$1")" || return 1
    sm="${QUELO_BK_MODE}"
    sv="${QUELO_BK_SUB}"
    QUELO_BK_MODE="${m}"
    if ! quelo_bk_expand_load; then
      QUELO_BK_MODE="${sm}"
      QUELO_BK_SUB="${sv}"
      return 1
    fi
    QUELO_BK_MODE="${sm}"
    QUELO_BK_SUB="${sv}"
    return 0
  }

  quelo_bk_choice_cycle() {
    local dir="$1" fi cur i n idx=-1
    fi="${fields[sel]}"
    quelo_bk_choice_load "${fi}" || return 0
    n=${#expand_vals[@]}
    ((n > 0)) || return 0
    if [[ "${pend_fi}" == "${fi}" && -n "${pend_val}" ]]; then
      cur="${pend_val}"
    else
      cur="$(quelo_bk_choice_cur "${fi}")"
    fi
    for i in "${!expand_vals[@]}"; do
      [[ "${expand_vals[i]}" == "${cur}" ]] && { idx="${i}"; break; }
    done
    ((idx < 0)) && idx=0
    if [[ "${dir}" == "right" ]]; then
      idx=$(((idx + 1) % n))
    else
      idx=$(((idx - 1 + n) % n))
    fi
    if [[ "${expand_vals[idx]}" == "$(quelo_bk_choice_cur "${fi}")" ]]; then
      # Tornato al valore già attivo: niente pendente (evita reset inutili).
      pend_fi=""
      pend_idx=0
      pend_val=""
      QUELO_BK_MSG=""
      return 0
    fi
    pend_fi="${fi}"
    pend_idx="${idx}"
    pend_val="${expand_vals[idx]}"
    QUELO_BK_MSG=""
  }

  # Applica il pendente con la STESSA funzione che usa Invio da sempre.
  # 0 = applicato e si resta in pagina; 1 = si è aperta una sottopagina.
  quelo_bk_choice_accept() {
    local m
    [[ -n "${pend_fi}" ]] || return 0
    m="$(quelo_bk_choice_mode "${pend_fi}")" || { pend_fi=""; pend_val=""; return 0; }
    QUELO_BK_MODE="${m}"
    if quelo_bk_expand_load; then
      QUELO_BK_SUB="${pend_idx}"
      ((QUELO_BK_SUB >= ${#expand_items[@]})) && QUELO_BK_SUB=$((${#expand_items[@]} - 1))
      ((QUELO_BK_SUB < 0)) && QUELO_BK_SUB=0
      quelo_bk_expand_enter
    else
      QUELO_BK_MODE="idle"
    fi
    pend_fi=""
    pend_idx=0
    pend_val=""
    quelo_bk_fields_build
    ((sel >= nsel)) && sel=$((nsel - 1))
    ((sel < 0)) && sel=0
    [[ "${QUELO_BK_MODE}" == "idle" ]] && return 0
    return 1
  }

  # --- AVVISO MAIL: digitazione direttamente in riga ---
  quelo_bk_is_text_key() {
    [[ "$1" == $'\177' || "$1" == $'\b' ]] && return 0
    [[ "${#1}" -eq 1 && "$1" =~ ^[[:print:]]$ ]] && return 0
    return 1
  }

  quelo_bk_mail_apply_key() {
    local k="$1"
    if [[ "${k}" == $'\177' || "${k}" == $'\b' ]]; then
      QUELO_BK_MAIL_TO="${QUELO_BK_MAIL_TO%?}"
      return 0
    fi
    if [[ "${#k}" -eq 1 && "${k}" =~ ^[[:print:]]$ ]]; then
      ((${#QUELO_BK_MAIL_TO} < 64)) || return 1
      QUELO_BK_MAIL_TO+="${k}"
      return 0
    fi
    return 1
  }

  # Toglie gli spazi iniziali/finali (come faceva l'input a riga intera).
  quelo_bk_mail_commit() {
    local v="${QUELO_BK_MAIL_TO}"
    v="${v#"${v%%[![:space:]]*}"}"
    v="${v%"${v##*[![:space:]]}"}"
    QUELO_BK_MAIL_TO="${v}"
    # Se un indirizzo c e, la @ e obbligatoria (come in CLONE, PARTIZIONA, RESTORE).
    [[ -z "${v}" || "${v}" == *@* ]] && return 0
    return 1
  }

  # Ridisegna SOLO la riga AVVISO MAIL (niente refresh della pagina).
  quelo_bk_mail_paint() {
    local row line col maxcol
    row=$((field_row0 + sel * field_step))
    ((row > 0)) || return 0
    line=$(printf " >    ${T_BK_F_MAIL:-AVVISO MAIL}    %s_" "${QUELO_BK_MAIL_TO}")
    quelo_put_line_raw "${row}" "${C_MENU_SEL}" "${line:0:${MENU_WIDTH}}"
    col=$((MENU_COL + ${#line} - 1))
    maxcol=$((MENU_COL + $(quelo_menu_line_width) - 1))
    ((col > maxcol)) && col="${maxcol}"
    quelo_cup "${row}" "${col}"
  }

  # Loop di digitazione: ↑/↓ applica e torna al loop principale; ESC/M scarta.
  quelo_bk_mail_edit() {
    local k
    mail_old="${QUELO_BK_MAIL_TO}"
    quelo_bk_mail_apply_key "$1" || true
    quelo_bk_mail_paint
    while true; do
      k="$(quelo_read_key 2>/dev/null || true)"
      [[ -n "${k}" ]] || continue
      case "${k}" in
        up|down)
          if ! quelo_bk_mail_commit; then
            quelo_put_line_raw "$(quelo_status_row)" "${C_ALARM}" "${T_BK_MAIL_BAD:-Indirizzo non valido: serve la @.}"
            quelo_bk_mail_paint
            continue
          fi
          mail_exit="${k}"
          return 0
          ;;
        esc)
          QUELO_BK_MAIL_TO="${mail_old}"
          quelo_bk_mail_paint
          mail_exit="esc"
          return 0
          ;;
        enter)
          if ! quelo_bk_mail_commit; then
            quelo_put_line_raw "$(quelo_status_row)" "${C_ALARM}" "${T_BK_MAIL_BAD:-Indirizzo non valido: serve la @.}"
            quelo_bk_mail_paint
            continue
          fi
          mail_exit="enter"
          return 0
          ;;
        *) quelo_bk_mail_apply_key "${k}" && quelo_bk_mail_paint ;;
      esac
    done
  }

  # Dopo AVVIA il ruolo resta "avvia". Se poi si sceglie una cartella per
  # CERCARCI le copie, commit_path la scriverebbe come sorgente: la chiavetta
  # diventa SRC e DST insieme, e scatta "Destinazione = sorgente" anche sulla
  # cartella giusta. Qui il ruolo torna a destinazione.
  quelo_bk_inc_role_dst() {
    QUELO_BK_ROLE="dst"
  }

  # Destinazione scelta che è una cartella esistente (radice di un disco,
  # cartella con altri dati…): NON è un errore. Si mostra l'elenco delle nostre
  # copie di QUESTA sorgente trovate lì dentro (aggiornabili) + «Copia nuova qui
  # dentro…», che chiede subito il nome e crea <dest>/<nome>_Rsync_BAK_<data>.
  # Stesso spirito del «— repo restic —». Additivo: il modo opt_copy esistente
  # (Incrementale → Aggiorna → quale copia) non viene toccato.
  # Quante copie NOSTRE di questa sorgente ci sono nella cartella destinazione:
  # decide se mostrare l'elenco (≥1) o andare dritti al nome (0).
  quelo_bk_dst_copies_count() {
    local row dir rest csrc n=0
    while IFS= read -r row; do
      [[ -n "${row}" ]] || continue
      dir="${row%%|*}"
      rest="${row#*|}"
      rest="${rest#*|}"
      rest="${rest#*|}"
      csrc="${rest#*|}"
      quelo_bk_copy_src_match "${csrc}" || continue
      if [[ -n "${QUELO_BK_SRC_PATH}" ]] && quelo_bk_path_inside "${dir}" "${QUELO_BK_SRC_PATH}"; then
        continue
      fi
      n=$((n + 1))
    done < <(quelo_bk_copy_scan "${QUELO_BK_DST_PATH}")
    printf '%s' "${n}"
  }

  quelo_bk_dst_list_open() {
    QUELO_BK_ROLE="dst"
    QUELO_BK_TIPO="totale"
    QUELO_BK_INC_COPY=""
    QUELO_BK_INC_ACTION=""
    QUELO_BK_NAME_SET=0
    QUELO_BK_DST_FS="$(quelo_bk_path_fstype "${QUELO_BK_DST_PATH}")"
    QUELO_BK_DST_SUMMARY="${QUELO_BK_DST_PATH}"
    # Nessuna copia da aggiornare qui: niente elenco con una sola voce, si
    # chiede subito il nome della copia nuova (come per il repo restic).
    if [[ "$(quelo_bk_dst_copies_count)" == "0" ]]; then
      QUELO_BK_NAME_ONLY=1
      quelo_bk_read_name_inline
      return 0
    fi
    QUELO_BK_MODE="opt_dst_list"
    QUELO_BK_SUB=0
    QUELO_BK_MSG="${T_BK_MSG_COPIES:-Aggiorna una copia qui dentro, oppure creane una nuova.}"
    QUELO_BK_MSG_OK=1
  }

  # A/B subito dopo Incrementale. Non azzera la scelta: AVVIA non deve
  # far rivedere la domanda come se non l'avessi fatta.
  quelo_bk_inc_page_open() {
    QUELO_BK_MODE="opt_inc_act"
    QUELO_BK_SUB=0
    [[ "${QUELO_BK_INC_ACTION}" == "nuova" ]] && QUELO_BK_SUB=1
    QUELO_BK_MSG=""
  }

  # Dopo A/B si torna alla pagina BACKUP (stesso giro: sorgente, dest, AVVIA).
  # Aggiorna + dest gia' scelta: quale copia. Crea nuova: non chiede una copia.
  quelo_bk_inc_after_ab() {
    QUELO_BK_INC_COPY=""
    if [[ "${QUELO_BK_INC_ACTION}" == "aggiorna" && -n "${QUELO_BK_DST_PATH}" ]]; then
      quelo_bk_inc_role_dst
      QUELO_BK_MODE="opt_copy"
      QUELO_BK_SUB=0
      QUELO_BK_MSG="${T_BK_MSG_WHICH_COPY:-Quale copia aggiorno?}"
      QUELO_BK_MSG_OK=1
      return 0
    fi
    if [[ "${QUELO_BK_INC_ACTION}" == "aggiorna" ]]; then
      QUELO_BK_MSG="${T_BK_MSG_PICK_WHERE:-Scegli DESTINAZIONE (dove stanno le copie).}"
    else
      QUELO_BK_MSG="${T_BK_MSG_PICK_CREATE:-Scegli DESTINAZIONE (dove creare la copia nuova).}"
    fi
    QUELO_BK_MSG_OK=1
    quelo_bk_mode_idle
  }

  quelo_bk_draw_inc() {
    local exp_title="" n_exp=0 avail=0
    local copy nata byte src_m free need next base avviso
    quelo_submenu_frame
    r="$(quelo_draw_header_block "${T_BK_INC_TITLE:-BACKUP — INCREMENTALE}")"
    r="${r//[^0-9]/}"
    [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
    copy="${QUELO_BK_INC_COPY}"
    if [[ "${QUELO_BK_MODE}" != "opt_inc_act" && -n "${copy}" ]]; then
      nata="$(quelo_bk_copy_field "${copy}" creata 2>/dev/null || true)"
      byte="$(quelo_bk_copy_field "${copy}" byte 2>/dev/null || true)"
      src_m="$(quelo_bk_copy_field "${copy}" sorgente 2>/dev/null || true)"
      [[ -n "${src_m}" ]] || src_m="${QUELO_BK_SRC_PATH}"
      quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_BK_INC_COPY_LINE:-Copia: @NAME@}" "NAME=$(basename "${copy}")")"
      r=$((r + 1))
      quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_BK_INC_SRC_LINE:-Sorgente: @PATH@}" "PATH=${src_m}")"
      r=$((r + 1))
      quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_BK_INC_BORN:-Nata @DATA@  ·  @SIZE@}" "DATA=${nata%% *}" "SIZE=$(quelo_bk_human "${byte:-0}" 2)")"
      r=$((r + 2))
    fi
    case "${QUELO_BK_MODE}" in
      opt_inc_act)
        exp_title="${T_BK_INC_WHAT:-Incrementale — cosa faccio?}"
        ;;
      opt_inc_ctrl)
        exp_title="${T_BK_INC_CTRL_TITLE:-Controllo dopo il lavoro}"
        quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_BK_INC_CHOICE:-Scelta: @V@}" "V=$(quelo_bk_inc_action_label "${QUELO_BK_INC_ACTION}")")"
        r=$((r + 2))
        ;;
      opt_inc_ok)
        exp_title="${T_BK_INC_SUMMARY:-Riassunto — confermi?}"
        base="$(quelo_bk_inc_name_prefix)"
        next="${base}$(quelo_bk_timestamp_suffix "${base}")"
        if [[ "${QUELO_BK_INC_ACTION}" == "aggiorna" ]]; then
          quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_BK_INC_UPD_NAME:-Aggiorna e rinomina: @NAME@}" "NAME=${next}")"
          r=$((r + 1))
          quelo_put_line_raw "${r}" "${C_ALARM}" "${T_BK_INC_DEL_WARN:-Cancellati in sorgente = cancellati nella copia.}"
        else
          quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_BK_INC_NEW_NAME:-Copia nuova: @NAME@}" "NAME=${next}")"
          r=$((r + 1))
          if [[ -n "${copy}" ]]; then
            quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_BK_INC_OLD_KEPT:-La vecchia resta: @NAME@}" "NAME=$(basename "${copy}")")"
          else
            quelo_put_line_raw "${r}" "${C_HINT}" "${T_BK_INC_COPIES_KEPT:-Le copie già qui restano.}"
          fi
        fi
        r=$((r + 1))
        quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_BK_CTRL_LINE:-Controllo: @V@}" "V=$(quelo_bk_label_ctrl)")"
        r=$((r + 1))
        if [[ "${QUELO_BK_INC_ACTION}" == "nuova" ]]; then
          need="${QUELO_BK_SRC_BYTES}"
          ((need > 0)) || need=$(quelo_bk_path_bytes "${QUELO_BK_SRC_PATH}")
          QUELO_BK_SRC_BYTES="${need}"
          free=$(quelo_bk_fs_free "${QUELO_BK_DST_PATH}")
          if (( free > $(quelo_bk_need_with_margin "${need}") )); then
            quelo_put_line_raw "${r}" "${C_MENU_SEL}" \
              "$(quelo_fmt "${T_BK_SP_INC_OK:-Spazio OK · @FREE@ liberi · servono ~@NEED@}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "$(quelo_bk_need_with_margin "${need}")" 2)")"
          else
            quelo_put_line_raw "${r}" "${C_ALARM}" \
              "$(quelo_fmt "${T_BK_SP_INC_KO:-Spazio INSUFFICIENTE · liberi @FREE@ / servono ~@NEED@ (sorgente + 15%). Scegli una destinazione diversa.}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "$(quelo_bk_need_with_margin "${need}")" 2)")"
          fi
        else
          need="${QUELO_BK_SRC_BYTES}"
          ((need > 0)) || need=$(quelo_bk_path_bytes "${QUELO_BK_SRC_PATH}")
          QUELO_BK_SRC_BYTES="${need}"
          free=$(quelo_bk_fs_free "${QUELO_BK_DST_PATH}")
          if quelo_bk_space_ok_for_job; then
            quelo_put_line_raw "${r}" "${C_MENU_SEL}" \
              "$(quelo_fmt "${T_BK_SP_UPD_OK:-Spazio OK · @FREE@ liberi · aggiornamento: bastano le novità}" "FREE=$(quelo_bk_human "${free}" 2)")"
          else
            quelo_put_line_raw "${r}" "${C_ALARM}" \
              "$(quelo_fmt "${T_BK_SP_UPD_KO:-Spazio INSUFFICIENTE · liberi @FREE@ / minimo ~@NEED@ (15% della sorgente)}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "$(quelo_bk_update_margin "${need}")" 2)")"
          fi
        fi
        r=$((r + 1))
        if avviso="$(quelo_bk_dst_links_avviso || true)"; [[ -n "${avviso}" ]]; then
          quelo_put_line_raw "${r}" "${C_ALARM}" "${avviso}"
          r=$((r + 1))
        fi
        r=$((r + 1))
        ;;
    esac
    quelo_bk_expand_load || true
    n_exp="${#expand_items[@]}"
    avail=$(($(quelo_content_last_row) - r))
    [[ -n "${QUELO_BK_MSG}" ]] && avail=$((avail - 2))
    quelo_bk_list_window "${QUELO_BK_SUB}" "${n_exp}" "${avail}"
    quelo_put_line_raw "${r}" "${C_TITLE}" "${exp_title}"
    r=$((r + 1))
    for ((i = QUELO_BK_LIST_OFF; i < n_exp && i < QUELO_BK_LIST_OFF + QUELO_BK_LIST_MAX; i++)); do
      if ((i == QUELO_BK_SUB)); then
        quelo_put_line_raw "${r}" "${C_MENU_SEL}" " > ${expand_items[i]}"
      else
        quelo_put_line_raw "${r}" "${C_MENU}" "   ${expand_items[i]}"
      fi
      r=$((r + 1))
    done
    if [[ -n "${QUELO_BK_MSG}" ]]; then
      r=$((r + 1))
      if [[ "${QUELO_BK_MSG_OK}" -eq 1 ]]; then col="${C_MENU_SEL}"; else col="${C_ALARM}"; fi
      quelo_put_line_raw "${r}" "${col}" "${QUELO_BK_MSG:0:${MENU_WIDTH}}"
      r=$((r + 1))
    fi
    quelo_status_set_after_content "${r}"
    quelo_put_legend "${T_BK_LEG_ARROWS:-↑↓ + Invio  ·  [ESC] Indietro  ·  [M] Menu}"
    quelo_busy_stop
  }

  # Dipinge UNA riga del form. Testo identico a quelo_bk_draw: serve alle
  # frecce per riscrivere solo le righe che cambiano davvero.
  quelo_bk_field_paint() {
    local i="$1" fi mark col line
    [[ "${i}" =~ ^[0-9]+$ ]] || return 0
    (( i >= 0 && i < nsel )) || return 0
    fi="${fields[i]}"
    if [[ "${QUELO_BK_MODE}" == "idle" && "${i}" -eq "${sel}" ]]; then
      mark=">"
      col="${C_MENU_SEL}"
    else
      mark=" "
      col="${C_MENU}"
    fi
    case "${fi}" in
      MODELLO)
        line=$(printf " %s    ${T_BK_F_ENGINE:-MOTORE}         %s" "${mark}" "$(quelo_bk_choice_disp "${fi}" "$(quelo_bk_label_modello_line)")")
        ;;
      SORGENTE)
        if [[ -n "${QUELO_BK_SRC_SUMMARY}" ]]; then
          line=$(printf " %s    ${T_BK_F_SRC:-SORGENTE}       %s" "${mark}" "${QUELO_BK_SRC_SUMMARY}")
        else
          line=$(printf " %s    ${T_BK_F_SRC:-SORGENTE}       ${T_BK_PICK:-(scegli…)}" "${mark}")
        fi
        ;;
      DESTINAZIONE)
        if quelo_bk_is_restic; then
          if [[ -n "${QUELO_BK_DST_SUMMARY}" ]]; then
            line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   %s" "${mark}" "${QUELO_BK_DST_SUMMARY}")
          else
            line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   ${T_BK_REPO_NEW:-(repo: nuovo o esistente…)}" "${mark}")
          fi
        elif [[ "${QUELO_BK_TIPO}" == "incrementale" ]]; then
          if [[ -n "${QUELO_BK_INC_COPY}" ]]; then
            line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   %s" "${mark}" "${QUELO_BK_DST_SUMMARY}")
          elif [[ -n "${QUELO_BK_DST_PATH}" ]]; then
            if [[ "${QUELO_BK_INC_ACTION}" == "nuova" ]]; then
              line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   %s" "${mark}" "$(quelo_fmt "${T_BK_NEW_IN:-nuova in @PATH@}" "PATH=${QUELO_BK_DST_PATH}")")
            else
              line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   %s" "${mark}" "$(quelo_fmt "${T_BK_SEARCH_IN:-cerco in @PATH@}" "PATH=${QUELO_BK_DST_PATH}")")
            fi
          elif [[ "${QUELO_BK_INC_ACTION}" == "nuova" ]]; then
            line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   ${T_BK_WHERE_NEW:-(dove creare…)}" "${mark}")
          else
            line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   ${T_BK_WHERE_SEARCH:-(dove cercare…)}" "${mark}")
          fi
        elif [[ -n "${QUELO_BK_DST_SUMMARY}" ]]; then
          line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   %s" "${mark}" "${QUELO_BK_DST_SUMMARY}")
        else
          line=$(printf " %s    ${T_BK_F_DST:-DESTINAZIONE}   ${T_BK_PICK:-(scegli…)}" "${mark}")
        fi
        ;;
      CONTROLLO) line=$(printf " %s    ${T_BK_F_CHECK:-CONTROLLO}      %s" "${mark}" "$(quelo_bk_choice_disp "${fi}" "$(quelo_bk_label_ctrl)")") ;;
      AVVISO_MAIL)
        if [[ "${i}" -eq "${sel}" && "${QUELO_BK_MODE}" == "idle" ]]; then
          line=$(printf " %s    ${T_BK_F_MAIL:-AVVISO MAIL}    %s_" "${mark}" "${QUELO_BK_MAIL_TO}")
        elif [[ -n "${QUELO_BK_MAIL_TO}" ]]; then
          line=$(printf " %s    ${T_BK_F_MAIL:-AVVISO MAIL}    %s" "${mark}" "${QUELO_BK_MAIL_TO}")
        else
          line=$(printf " %s    ${T_BK_F_MAIL:-AVVISO MAIL}    ${T_BK_OPTIONAL:-(facoltativo)}" "${mark}")
        fi
        ;;
      AVVIA) line=$(printf " %s    ${T_BK_F_START:-AVVIA}" "${mark}") ;;
    esac
    quelo_put_line_raw "$((field_row0 + i * field_step))" "${col}" "${line:0:${MENU_WIDTH}}"
  }

  # Legenda della pagina BACKUP: stessa catena di prima, in una funzione per
  # poterla ridisegnare da sola quando cambia il campo selezionato.
  quelo_bk_legend_paint() {
    if [[ "${QUELO_BK_MODE}" == "name" ]]; then
      quelo_put_legend "${T_BK_LEG_TYPE:-Digita+Invio  ·  [ESC] Indietro  ·  [M] Menu}"
    elif [[ "${QUELO_BK_MODE}" != "idle" ]]; then
      quelo_put_legend "${T_BK_LEG_ARROWS:-↑↓ + Invio  ·  [ESC] Indietro  ·  [M] Menu}"
    elif [[ "${fields[sel]:-}" == "AVVISO_MAIL" ]]; then
      quelo_put_legend "${T_BK_LEG_MAIL:-Digita la mail  ·  ↑↓ accetta  ·  [ESC] Indietro  ·  [M] Menu}"
    else
      quelo_put_legend "${T_BK_LEG_NAV:-↑↓ naviga  ·  ←→ cambia  ·  [ESC] Indietro  ·  [M] Menu}"
    fi
  }

  # Riga del messaggio: quella salvata dal disegno (sotto i campi possono
  # esserci anche le righe di spazio/avviso), altrimenti il calcolo diretto.
  quelo_bk_msg_paint() {
    local row="${QUELO_BK_MSG_ROW:-0}" col
    (( row > 0 )) || row=$((field_row0 + (nsel - 1) * field_step + 2))
    if [[ -n "${QUELO_BK_MSG}" ]]; then
      if [[ "${QUELO_BK_MSG_OK}" -eq 1 ]]; then col="${C_MENU_SEL}"; else col="${C_ALARM}"; fi
      quelo_put_line_raw "${row}" "${col}" "${QUELO_BK_MSG:0:${MENU_WIDTH}}"
    else
      quelo_put_line_raw "${row}" "${C_RESET}" ""
    fi
  }

  # Ridisegna SOLO il blocco lista (riga del titolo + voci visibili). Serve alle
  # frecce dentro le liste: prima ogni tasto passava dal disegno pieno, che
  # cancella tutta la zona menu e la riscrive (il "refresh totale" a ogni
  # freccia). Usa la geometria registrata da quelo_bk_draw.
  # rc=1 = geometria assente: non scrive niente e il chiamante fa il pieno.
  quelo_bk_list_paint() {
    local n_exp title off hid_below i row
    (( QUELO_BK_EXP_TITLE_ROW > 0 && QUELO_BK_EXP_FIRST_ROW > 0 )) || return 1
    (( QUELO_BK_EXP_AVAIL > 0 )) || return 1
    n_exp="${#expand_items[@]}"
    ((n_exp > 0)) || return 1
    quelo_bk_list_window "${QUELO_BK_SUB}" "${n_exp}" "${QUELO_BK_EXP_AVAIL}"
    off="${QUELO_BK_LIST_OFF}"
    title="${QUELO_BK_EXP_TITLE_BASE}"
    if ((n_exp > QUELO_BK_LIST_MAX)); then
      title+="   $((QUELO_BK_SUB + 1))/${n_exp}"
      ((off > 0)) && title+=" ^${off}"
      hid_below=$((n_exp - off - QUELO_BK_LIST_MAX))
      ((hid_below > 0)) && title+=" v${hid_below}"
    fi
    quelo_put_line_raw "${QUELO_BK_EXP_TITLE_ROW}" "${C_TITLE}" "${title}"
    if (( off == QUELO_BK_EXP_OFF )); then
      # Finestra ferma: basta la voce che perde il '>' e quella che lo prende.
      for i in "${QUELO_BK_PREV_SUB}" "${QUELO_BK_SUB}"; do
        [[ "${i}" =~ ^[0-9]+$ ]] || continue
        (( i >= off && i < off + QUELO_BK_LIST_MAX && i < n_exp )) || continue
        row=$((QUELO_BK_EXP_FIRST_ROW + i - off))
        if (( i == QUELO_BK_SUB )); then
          quelo_put_line_raw "${row}" "${C_MENU_SEL}" " > ${expand_items[i]}"
        else
          quelo_put_line_raw "${row}" "${C_MENU}" "   ${expand_items[i]}"
        fi
      done
    else
      # Finestra spostata (scorrimento): si riscrive quello che si vede.
      for ((i = off; i < n_exp && i < off + QUELO_BK_LIST_MAX; i++)); do
        row=$((QUELO_BK_EXP_FIRST_ROW + i - off))
        if ((i == QUELO_BK_SUB)); then
          quelo_put_line_raw "${row}" "${C_MENU_SEL}" " > ${expand_items[i]}"
        else
          quelo_put_line_raw "${row}" "${C_MENU}" "   ${expand_items[i]}"
        fi
      done
    fi
    # L'offset appena disegnato è quello del prossimo confronto.
    QUELO_BK_EXP_OFF="${off}"
    return 0
  }

  quelo_bk_draw() {
    local exp_title="" n_exp=0 avail=0 hid_below=0 avviso last_row=0
    case "${QUELO_BK_MODE}" in
      opt_inc_act|opt_inc_ctrl|opt_inc_ok)
        quelo_bk_draw_inc
        return 0
        ;;
    esac
    # Geometria della lista: la registra questo disegno, la usa il ridisegno
    # mirato delle frecce. Azzerata qui, così una pagina senza lista non
    # lascia in giro una geometria vecchia (si torna al disegno pieno).
    QUELO_BK_EXP_TITLE_BASE=""
    QUELO_BK_EXP_TITLE_ROW=0
    QUELO_BK_EXP_FIRST_ROW=0
    QUELO_BK_EXP_AVAIL=0
    QUELO_BK_EXP_OFF=0
    quelo_bk_fields_build
    quelo_submenu_frame
    r="$(quelo_draw_header_block "${T_BK_TITLE:-BACKUP}")"
    r="${r//[^0-9]/}"
    [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
    if quelo_bk_is_restic; then
      quelo_put_line_raw "${r}" "${C_HINT}" "${T_BK_RESTIC_HINT:-restic · primo = totale, poi incrementale}"
      r=$((r + 1))
    fi

    # Riga della prima voce: usata per ridisegnare solo AVVISO MAIL digitando.
    field_row0="${r}"
    # Una riga vuota tra una voce e l'altra. Solo se ci sta
    # nella zona nera: a 800x600 le righe sono poche e i campi restano compatti
    # (niente righe vuote piuttosto che l'ultimo campo sopra la legenda).
    field_step=1
    last_row="$(quelo_content_last_row 2>/dev/null || echo 0)"
    [[ "${last_row}" =~ ^[0-9]+$ ]] || last_row=0
    if (( last_row > 0 && field_row0 + (nsel - 1) * 2 <= last_row )); then
      field_step=2
    fi
    for ((i = 0; i < nsel; i++)); do
      quelo_bk_field_paint "$i"
      r=$((r + 1))
      if (( i < nsel - 1 && field_step > 1 )); then
        r=$((r + 1))
      fi
    done

    if [[ -n "${QUELO_BK_SRC_PATH}" && -n "${QUELO_BK_DST_PATH}" && "${QUELO_BK_MODE}" == "idle" ]]; then
      need="${QUELO_BK_SRC_BYTES}"
      ((need > 0)) || need=$(quelo_bk_path_bytes "${QUELO_BK_SRC_PATH}")
      QUELO_BK_SRC_BYTES="${need}"
      free=$(quelo_bk_fs_free "${QUELO_BK_DST_PATH}")
      if quelo_bk_is_restic; then
        if [[ "${QUELO_BK_RESTIC_KIND}" == "esistente" ]]; then
          quelo_put_line_raw "${r}" "${C_HINT}" \
            "$(quelo_fmt "${T_BK_SP_RESTIC_EXIST:-@FREE@ liberi · i giri dopo occupano solo le novità}" "FREE=$(quelo_bk_human "${free}" 2)")"
        elif (( free > $(quelo_bk_need_with_margin "${need}") )); then
          quelo_put_line_raw "${r}" "${C_MENU_SEL}" \
            "$(quelo_fmt "${T_BK_SP_RESTIC_FIRST:-Spazio OK · @FREE@ liberi · primo giro fino a ~@NEED@}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "$(quelo_bk_need_with_margin "${need}")" 2)")"
        else
          quelo_put_line_raw "${r}" "${C_ALARM}" \
            "$(quelo_fmt "${T_BK_SP_RESTIC_KO:-Spazio INSUFFICIENTE · @FREE@ / ~@NEED@ (sorgente + 15%)}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "$(quelo_bk_need_with_margin "${need}")" 2)")"
        fi
      elif [[ "${QUELO_BK_TIPO}" == "incrementale" ]]; then
        # Qui il verdetto non si puo' ancora dare: aggiornare costa le novita',
        # una copia nuova costa tutto, e cosa si fa lo si scegle dopo. Gridare
        # INSUFFICIENTE guardando tutta la sorgente fermerebbe per spavento un
        # aggiornamento che ci sta benissimo. Il verdetto e' nel riassunto.
        quelo_put_line_raw "${r}" "${C_HINT}" \
          "$(quelo_fmt "${T_BK_SP_INC_HINT:-@FREE@ liberi · sorgente ~@NEED@}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "${need}" 2)")"
      elif (( free > $(quelo_bk_need_with_margin "${need}") )); then
        quelo_put_line_raw "${r}" "${C_MENU_SEL}" "$(quelo_fmt "${T_BK_SP_OK:-Spazio OK · @FREE@ liberi · ~@NEED@}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "$(quelo_bk_need_with_margin "${need}")" 2)")"
      else
        quelo_put_line_raw "${r}" "${C_ALARM}" "$(quelo_fmt "${T_BK_SP_KO:-Spazio INSUFFICIENTE · @FREE@ / ~@NEED@}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "$(quelo_bk_need_with_margin "${need}")" 2)")"
      fi
      r=$((r + 1))
      if ! quelo_bk_is_restic; then
        if avviso="$(quelo_bk_dst_links_avviso || true)"; [[ -n "${avviso}" ]]; then
          quelo_put_line_raw "${r}" "${C_ALARM}" "${avviso}"
          r=$((r + 1))
        fi
      fi
    fi

    # Zona expand / progresso / nome — stessa pagina
    if [[ "${QUELO_BK_MODE}" != "idle" ]]; then
      r=$((r + 1))
      case "${QUELO_BK_MODE}" in
        opt_modello) exp_title="${T_BK_E_ENGINE:-— MOTORE —}" ;;
        opt_ctrl) exp_title="${T_BK_E_CHECK:-— CONTROLLO —}" ;;
        kind) exp_title="${T_BK_E_KIND:-— Locale / rete —}" ;;
        disk) exp_title="${T_BK_E_DISK:-— dischi (scan) —}" ;;
        part) exp_title="$(quelo_fmt "${T_BK_E_PART:-— partizioni @DISK@ —}" "DISK=${QUELO_BK_DISK}")" ;;
        dir) exp_title="${T_BK_E_DIR:-— cartelle —}" ;;
        name) exp_title="${T_BK_E_NAME:-— nome backup —}" ;;
        mail) exp_title="${T_BK_E_MAIL:-— AVVISO MAIL (vuoto=nessuna) —}" ;;
        umount_dst) exp_title="${T_BK_E_UMNT_DST:-— smonta DESTINAZIONE? —}" ;;
        umount_src) exp_title="${T_BK_E_UMNT_SRC:-— smonta SORGENTE? —}" ;;
        opt_copy) exp_title="${T_BK_E_COPIES:-— copie in questa cartella —}" ;;
        opt_dst_list) exp_title="${T_BK_E_COPIES:-— copie in questa cartella —}" ;;
        opt_restic_repo) exp_title="${T_BK_E_REPO:-— repo restic —}" ;;
        restic_name) exp_title="${T_BK_E_REPO_NAME:-— nome del repo nuovo —}" ;;
        pass) exp_title="${T_BK_E_PASS:-— password del repo —}" ;;
        pass2) exp_title="${T_BK_E_PASS2:-— conferma password —}" ;;
        sim|run) exp_title="$(quelo_fmt "${T_BK_E_JOB:-— @OP@ @DIRNAME@ —}" "OP=${QUELO_BK_LAST_OP}" "DIRNAME=${QUELO_BK_JOB_DIRNAME}")" ;;
        *) exp_title="${T_BK_E_NONE:-—}" ;;
      esac

      # Le voci si caricano prima del titolo: il contatore sta sulla riga del
      # titolo, non su una riga sua, che a 800x600 sarebbe una riga di elenco in
      # meno (li' ce ne sono quattro in tutto).
      case "${QUELO_BK_MODE}" in
        name|mail|sim|run|restic_name|pass|pass2) ;;
        *)
          # Su ↑/↓ la lista è già quella appena disegnata: il find NON si rifà
          # (era quello a far "scorrere" l'elenco per secondi a ogni freccia).
          if (( ${QUELO_BK_NO_RELOAD:-0} == 0 )); then
            quelo_bk_expand_load || true
          fi
          QUELO_BK_NO_RELOAD=0
          n_exp="${#expand_items[@]}"
          # Righe libere da qui in giu', dentro la zona nera. Erano 8 fisse:
          # sforavano sulla legenda a 800x600 (4 righe) e ne sprecavano 17 a
          # 1920x1080 (25 righe). Due righe riservate al messaggio, che viene
          # stampato sotto l'elenco.
          avail=$(($(quelo_content_last_row) - r))
          [[ -n "${QUELO_BK_MSG}" ]] && avail=$((avail - 2))
          quelo_bk_list_window "${QUELO_BK_SUB}" "${n_exp}" "${avail}"
          # Geometria per il ridisegno mirato: titolo SENZA i contatori
          # (li aggiunge chi disegna), riga del titolo, prima riga della lista,
          # righe disponibili e finestra corrente.
          QUELO_BK_EXP_TITLE_BASE="${exp_title}"
          QUELO_BK_EXP_TITLE_ROW="${r}"
          QUELO_BK_EXP_FIRST_ROW=$((r + 1))
          QUELO_BK_EXP_AVAIL="${avail}"
          QUELO_BK_EXP_OFF="${QUELO_BK_LIST_OFF}"
          if ((n_exp > QUELO_BK_LIST_MAX)); then
            exp_title+="   $((QUELO_BK_SUB + 1))/${n_exp}"
            ((QUELO_BK_LIST_OFF > 0)) && exp_title+=" ^${QUELO_BK_LIST_OFF}"
            hid_below=$((n_exp - QUELO_BK_LIST_OFF - QUELO_BK_LIST_MAX))
            ((hid_below > 0)) && exp_title+=" v${hid_below}"
          fi
          ;;
      esac
      quelo_put_line_raw "${r}" "${C_TITLE}" "${exp_title}"
      r=$((r + 1))
      # Riga dove va il VALORE del campo (nome/password): sotto il suggerimento,
      # dentro il corpo della pagina — non sulla riga di stato.
      QUELO_BK_VAL_ROW=$((r + 1))

      if [[ "${QUELO_BK_MODE}" == "name" || "${QUELO_BK_MODE}" == "restic_name" ]]; then
        stamp="$(quelo_bk_timestamp_suffix)"
        if [[ "${QUELO_BK_MODE}" == "restic_name" ]]; then
          quelo_put_line_raw "${r}" "${C_HINT}" "${T_BK_H_REPO_NAME:-Nome del repo (es. prova). Niente data: restic tiene gli snapshot dentro.}"
        else
          quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_BK_H_NAME_ONLY:-Solo il nome → aggiungo @STAMP@}" "STAMP=${stamp}")"
        fi
        r=$((r + 1))
        quelo_put_line_raw "${r}" "${C_MENU_SEL}" "$(quelo_fmt "${T_BK_H_NAME_LINE:-Nome: @NAME@_}" "NAME=${QUELO_BK_NAME_DRAFT}")"
        r=$((r + 1))
      elif [[ "${QUELO_BK_MODE}" == "mail" ]]; then
        quelo_put_line_raw "${r}" "${C_HINT}" "${T_BK_H_MAIL:-Destinatario avviso (vuoto = non inviare)}"
        r=$((r + 1))
      elif [[ "${QUELO_BK_MODE}" == "pass" ]]; then
        quelo_put_line_raw "${r}" "${C_HINT}" "${T_BK_H_PASS:-Password del repo (si salva sulla chiavetta accanto ai dati)}"
        r=$((r + 1))
      elif [[ "${QUELO_BK_MODE}" == "pass2" ]]; then
        quelo_put_line_raw "${r}" "${C_HINT}" "${T_BK_H_PASS2:-Riscrivi la stessa password}"
        r=$((r + 1))
      elif [[ "${QUELO_BK_MODE}" == "sim" || "${QUELO_BK_MODE}" == "run" ]]; then
        :
      else
        for ((i = QUELO_BK_LIST_OFF; i < n_exp && i < QUELO_BK_LIST_OFF + QUELO_BK_LIST_MAX; i++)); do
          if ((i == QUELO_BK_SUB)); then
            quelo_put_line_raw "${r}" "${C_MENU_SEL}" " > ${expand_items[i]}"
          else
            quelo_put_line_raw "${r}" "${C_MENU}" "   ${expand_items[i]}"
          fi
          r=$((r + 1))
        done
      fi
    fi

    QUELO_BK_MSG_ROW=$((r + 1))
    if [[ -n "${QUELO_BK_MSG}" ]]; then
      r=$((r + 1))
      if [[ "${QUELO_BK_MSG_OK}" -eq 1 ]]; then col="${C_MENU_SEL}"; else col="${C_ALARM}"; fi
      quelo_put_line_raw "${r}" "${col}" "${QUELO_BK_MSG:0:${MENU_WIDTH}}"
      r=$((r + 1))
    fi

    quelo_status_set_after_content "${r}"
    # Regola fissa, sotto lo status e in giallo: la scelta non e' nel form, la
    # decide la destinazione. Vale per la copia a cartella (per restic e per gli
    # archivi la regola e' un'altra e la dice il messaggio del campo).
    if [[ "${QUELO_BK_CONTENITORE}" == "cartella" ]] && ! quelo_bk_is_restic; then
      local _srow _lrow
      _srow="$(quelo_status_row 2>/dev/null || true)"
      _lrow="$(quelo_legend_row 2>/dev/null || true)"
      if [[ "${_srow}" =~ ^[0-9]+$ && "${_lrow}" =~ ^[0-9]+$ ]] && (( _srow + 2 < _lrow )); then
        quelo_put_line_raw "$((_srow + 1))" "${C_YELLOW}" "${T_BK_RULE_NEW:-nuova destinazione = copia completa}"
        quelo_put_line_raw "$((_srow + 2))" "${C_YELLOW}" "${T_BK_RULE_UPD:-copia nostra già esistente = solo le novità}"
      fi
    fi
    quelo_bk_legend_paint
    quelo_busy_stop
  }

  quelo_bk_start_path() {
    QUELO_BK_ROLE="$1"
    QUELO_BK_MODE="kind"
    QUELO_BK_SUB=0
    QUELO_BK_MSG=""
  }

  quelo_bk_commit_path() {
    local full="$1" owned="${2:-0}"
    if [[ "${QUELO_BK_ROLE}" == "dst" ]]; then
      QUELO_BK_DST_KIND="locale"
      QUELO_BK_NAME_SET=0          # nuova destinazione scelta: il vecchio nome non vale
      QUELO_BK_DST_PATH="${full}"
      QUELO_BK_DST_SUMMARY="$(quelo_fmt "${T_BK_DST_SUM:-LOCALE / @DISK@ / @PART@ / @PATH@}" "DISK=${QUELO_BK_DISK}" "PART=${QUELO_BK_PART}" "PATH=${full}")"
      QUELO_BK_DST_MOUNTROOT="${QUELO_BK_MOUNT}"
      QUELO_BK_DST_OWNED="${owned}"
      if [[ -n "${QUELO_BK_SRC_PATH}" && "${QUELO_BK_DST_PATH}" == "${QUELO_BK_SRC_PATH}" ]]; then
        QUELO_BK_MSG="${T_BK_MSG_DST_EQ_SRC:-Destinazione = sorgente.}"
        QUELO_BK_MSG_OK=0
        QUELO_BK_DST_PATH=""
        QUELO_BK_DST_SUMMARY=""
        QUELO_BK_DST_FS=""
        QUELO_BK_INC_COPY=""
      elif [[ -n "${QUELO_BK_SRC_PATH}" ]] && quelo_bk_path_inside "${QUELO_BK_DST_PATH}" "${QUELO_BK_SRC_PATH}"; then
        QUELO_BK_MSG="${T_BK_MSG_DST_LOOP:-Destinazione dentro la sorgente: si creerebbe un loop.}"
        QUELO_BK_MSG_OK=0
        QUELO_BK_DST_PATH=""
        QUELO_BK_DST_SUMMARY=""
        QUELO_BK_DST_FS=""
        QUELO_BK_INC_COPY=""
      elif quelo_bk_is_restic; then
        QUELO_BK_DST_FS="$(quelo_bk_path_fstype "${full}")"
        if quelo_bk_restic_is_repo "${full}"; then
          QUELO_BK_RESTIC_KIND="esistente"
          QUELO_BK_DST_SUMMARY="$(quelo_fmt "${T_BK_DST_REPO:-repo @NAME@ · @N@ snapshot}" "NAME=$(basename "${full}")" "N=$(quelo_bk_restic_snap_n "${full}")")"
          QUELO_BK_MSG="${T_BK_MSG_REPO_EXIST:-Repo esistente: i giri dopo sono incrementali.}"
          QUELO_BK_MSG_OK=1
          quelo_bk_mode_idle
          return 0
        fi
        if quelo_bk_restic_dir_empty "${full}"; then
          # Cartella vuota: il repo nasce in una SOTTOCARTELLA col nome scelto,
          # come per rsync/tar.gz/zip. Prima il repo nasceva nella cartella stessa
          # e il nome non veniva chiesto.
          quelo_bk_read_restic_name_inline
          return $?
        fi
        QUELO_BK_RESTIC_KIND=""
        QUELO_BK_DST_SUMMARY="$(quelo_fmt "${T_BK_DST_SEARCH:-cerco in @PATH@}" "PATH=${full}")"
        QUELO_BK_MSG="${T_BK_MSG_PICK_REPO:-Scegli un repo, o creane uno nuovo.}"
        QUELO_BK_MSG_OK=1
        QUELO_BK_MODE="opt_restic_repo"
        QUELO_BK_SUB=0
        return 0
      elif [[ "${QUELO_BK_CONTENITORE}" == "cartella" ]] && ! quelo_bk_tipo_from_dest "${full}"; then
        # Destinazione esistente e non copia di questa sorgente: elenco delle
        # copie nostre trovate dentro (aggiornabili) + «Copia nuova qui dentro…».
        quelo_bk_dst_list_open
        return 0
      elif [[ -n "${QUELO_BK_SRC_PATH}" ]] && ! quelo_bk_space_ok_for_job; then
        QUELO_BK_DST_FS="$(quelo_bk_path_fstype "${full}")"
        QUELO_BK_MSG="${T_BK_MSG_DST_NOSPACE:-INSUFFICIENTE — altra destinazione.}"
        QUELO_BK_MSG_OK=0
      else
        QUELO_BK_DST_FS="$(quelo_bk_path_fstype "${full}")"
        if [[ "${QUELO_BK_TIPO}" == "incrementale" ]]; then
          QUELO_BK_MSG="${T_BK_MSG_DST_UPD:-Aggiorno la copia già esistente: solo le novità.}"
        else
          QUELO_BK_MSG="${T_BK_MSG_DST_OK:-Destinazione OK.}"
        fi
        QUELO_BK_MSG_OK=1
        quelo_bk_dst_apply_links_avviso || true
      fi
    else
      QUELO_BK_SRC_KIND="locale"
      QUELO_BK_SRC_PATH="${full}"
      QUELO_BK_SRC_SUMMARY="$(quelo_fmt "${T_BK_SRC_SUM:-LOCALE / @DISK@ / @PART@ / @PATH@}" "DISK=${QUELO_BK_DISK}" "PART=${QUELO_BK_PART}" "PATH=${full}")"
      QUELO_BK_SRC_MOUNTROOT="${QUELO_BK_MOUNT}"
      QUELO_BK_SRC_OWNED="${owned}"
      QUELO_BK_SRC_BYTES=$(quelo_bk_path_bytes "${full}")
      # La destinazione puo' essere già stata scelta: se la nuova sorgente la
      # contiene, il conflitto nasce adesso e va sciolto qui.
      if [[ -n "${QUELO_BK_DST_PATH}" ]] && quelo_bk_path_inside "${QUELO_BK_DST_PATH}" "${full}"; then
        QUELO_BK_MSG="${T_BK_SRC_HAS_DST:-Sorgente contiene la destinazione: riscegli DESTINAZIONE.}"
        QUELO_BK_MSG_OK=0
        QUELO_BK_DST_PATH=""
        QUELO_BK_DST_SUMMARY=""
        QUELO_BK_DST_FS=""
        QUELO_BK_INC_COPY=""
      else
        QUELO_BK_MSG="${T_BK_SRC_OK:-Sorgente OK.}"
        QUELO_BK_MSG_OK=1
        if [[ -n "${QUELO_BK_INC_COPY}" ]]; then
          if ! quelo_bk_copy_src_match "$(quelo_bk_copy_field "${QUELO_BK_INC_COPY}" sorgente 2>/dev/null || true)"; then
            QUELO_BK_MSG="${T_BK_SRC_COPY_OTHER:-La copia scelta appartiene a una sorgente diversa: riscegli DESTINAZIONE.}"
            QUELO_BK_MSG_OK=0
            QUELO_BK_INC_COPY=""
          elif quelo_bk_path_inside "${QUELO_BK_INC_COPY}" "${full}"; then
            QUELO_BK_MSG="${T_BK_SRC_COPY_INSIDE:-La copia sta dentro la nuova sorgente: riscegli DESTINAZIONE.}"
            QUELO_BK_MSG_OK=0
            QUELO_BK_INC_COPY=""
          fi
        fi
      fi
    fi
    quelo_bk_mode_idle
  }

  quelo_bk_expand_enter() {
    local val want_rw=0 owned=0 mp opts line part fstype rest
    [[ "${QUELO_BK_ROLE}" == "dst" ]] && want_rw=1
    case "${QUELO_BK_MODE}" in
      opt_modello)
        val="${expand_vals[QUELO_BK_SUB]}"
        QUELO_BK_MOTORE="${val}"
        case "${val}" in
          restic)
            QUELO_BK_MODELLO="restic"
            QUELO_BK_CONTENITORE="cartella"
            QUELO_BK_TIPO="totale"
            QUELO_BK_INC_ACTION=""
            QUELO_BK_INC_COPY=""
            QUELO_BK_RESTIC_KIND=""
            QUELO_BK_DST_PATH=""
            QUELO_BK_DST_SUMMARY=""
            if [[ "${QUELO_BK_CTRL_LVL}" == "medio" ]]; then
              QUELO_BK_CTRL_LVL="veloce"
            fi
            QUELO_BK_MSG="${T_BK_M_RESTIC_ONE:-restic: un repo alla volta. ESC torna a rsync.}"
            QUELO_BK_MSG_OK=1
            sel=0
            ;;
          rsync)  QUELO_BK_MODELLO="rsync"; QUELO_BK_CONTENITORE="cartella" ;;
          tar.gz) QUELO_BK_MODELLO="rsync"; QUELO_BK_CONTENITORE="tar.gz"; QUELO_BK_TIPO="totale"; QUELO_BK_INC_ACTION=""; QUELO_BK_INC_COPY="" ;;
          zip)    QUELO_BK_MODELLO="rsync"; QUELO_BK_CONTENITORE="zip"; QUELO_BK_TIPO="totale"; QUELO_BK_INC_ACTION=""; QUELO_BK_INC_COPY="" ;;
        esac
        QUELO_BK_MSG=""
        quelo_bk_mode_idle
        ;;
      opt_ctrl)
        val="${expand_vals[QUELO_BK_SUB]}"
        if [[ "${val}" == "senza" ]]; then
          QUELO_BK_CTRL="senza"
          QUELO_BK_CTRL_LVL="veloce"
        else
          QUELO_BK_CTRL="con"
          QUELO_BK_CTRL_LVL="${val}"
        fi
        QUELO_BK_MSG=""
        quelo_bk_mode_idle
        ;;
      kind)
        val="${expand_vals[QUELO_BK_SUB]}"
        if [[ "${val}" != "locale" ]]; then
          QUELO_BK_MSG="${T_BK_SRC_NET_MSG:-In rete (future).}"
          QUELO_BK_MSG_OK=0
          quelo_bk_mode_idle
          return 0
        fi
        quelo_bk_busy "${T_BK_SRC_BUSY_DISK:-Scansione dischi}"
        QUELO_BK_MODE="disk"
        QUELO_BK_SUB=0
        quelo_busy_stop
        if ! quelo_bk_expand_load; then
          QUELO_BK_MSG="${T_BK_SRC_NODISK:-Nessun disco.}"
          QUELO_BK_MSG_OK=0
          quelo_bk_mode_idle
        fi
        ;;
      disk)
        QUELO_BK_DISK="${expand_vals[QUELO_BK_SUB]}"
        quelo_bk_busy "${T_BK_SRC_BUSY_PART:-Scansione partizioni}"
        QUELO_BK_MODE="part"
        QUELO_BK_SUB=0
        quelo_busy_stop
        if ! quelo_bk_expand_load; then
          QUELO_BK_MSG="${T_BK_SRC_NOPART:-Nessuna partizione.}"
          QUELO_BK_MSG_OK=0
          quelo_bk_mode_idle
        fi
        ;;
      part)
        line="${expand_vals[QUELO_BK_SUB]}"
        part="${line%%|*}"
        rest="${line#*|}"
        fstype="${rest%%|*}"
        QUELO_BK_PART="${part}"
        QUELO_BK_FSTYPE="${fstype}"
        quelo_bk_busy "$(quelo_fmt "${T_BK_SRC_BUSY_MOUNT:-Mount @PART@}" "PART=${part}")"
        mp="$(quelo_bk_mount_part "${part}" "${fstype}" "${want_rw}")" || {
          quelo_busy_stop
          if [[ "${want_rw}" -eq 1 ]]; then
            QUELO_BK_MSG="$(quelo_fmt "${T_BK_SRC_MOUNT_RO:-Mount fallito o sola lettura: @PART@}" "PART=${part}")"
          else
            QUELO_BK_MSG="$(quelo_fmt "${T_BK_SRC_MOUNT_KO:-Mount fallito: @PART@}" "PART=${part}")"
          fi
          QUELO_BK_MSG_OK=0
          quelo_bk_mode_idle
          return 0
        }
        quelo_busy_stop
        QUELO_BK_MOUNT="${mp}"
        QUELO_BK_CUR="${mp}"
        QUELO_BK_MODE="dir"
        QUELO_BK_SUB=0
        ;;
      dir)
        val="${expand_vals[QUELO_BK_SUB]}"
        if [[ "${val}" == "." ]]; then
          if quelo_bk_path_forbidden "${QUELO_BK_CUR}"; then
            QUELO_BK_MSG="${T_BK_SRC_PATH_EXCL:-Path escluso.}"
            QUELO_BK_MSG_OK=0
            return 0
          fi
          owned=0
          [[ "${QUELO_BK_MOUNT}" == "${QUELO_BK_MNT_ROOT}/"* ]] && owned=1
          quelo_bk_commit_path "${QUELO_BK_CUR}" "${owned}"
        elif [[ "${val}" == ".." ]]; then
          [[ "${QUELO_BK_CUR}" == "${QUELO_BK_MOUNT}" ]] && return 0
          QUELO_BK_CUR="$(dirname "${QUELO_BK_CUR}")"
          QUELO_BK_SUB=0
        else
          QUELO_BK_CUR="${QUELO_BK_CUR%/}/${val}"
          QUELO_BK_SUB=0
        fi
        ;;
      umount_dst)
        val="${expand_vals[QUELO_BK_SUB]}"
        if [[ "${val}" == "yes" ]]; then
          if quelo_bk_mount_is_protected "${QUELO_BK_DST_MOUNTROOT}"; then
            QUELO_BK_MSG="${T_BK_UMNT_DST_NOPROT:-DEST non smontabile (live/QUELO-DATA).}"
            QUELO_BK_MSG_OK=0
          elif umount "${QUELO_BK_DST_MOUNTROOT}" 2>/dev/null; then
            rmdir "${QUELO_BK_DST_MOUNTROOT}" 2>/dev/null || true
            QUELO_BK_DST_MOUNTROOT=""
            QUELO_BK_DST_OWNED=0
            QUELO_BK_MSG="${T_BK_UMNT_DST_OK:-DEST smontata.}"
            QUELO_BK_MSG_OK=1
          else
            QUELO_BK_MSG="${T_BK_UMNT_DST_KO:-DEST: umount fallito.}"
            QUELO_BK_MSG_OK=0
          fi
        fi
        if [[ -n "${QUELO_BK_SRC_MOUNTROOT}" ]] && mountpoint -q "${QUELO_BK_SRC_MOUNTROOT}" 2>/dev/null; then
          if quelo_bk_mount_is_protected "${QUELO_BK_SRC_MOUNTROOT}"; then
            QUELO_BK_MSG="${QUELO_BK_MSG:+${QUELO_BK_MSG} · }${T_BK_UMNT_SRC_PROT:-SRC protetta (no umount).}"
            quelo_bk_mode_idle
          else
            QUELO_BK_MODE="umount_src"
            QUELO_BK_SUB=0
          fi
        else
          quelo_bk_mode_idle
        fi
        ;;
      opt_dst_list)
        val="${expand_vals[QUELO_BK_SUB]}"
        if [[ "${val}" == "__nuova__" ]]; then
          # Nome subito (come per il repo restic) e NESSUN job avviato:
          # il nome si registra e basta, AVVIA esegue.
          QUELO_BK_TIPO="totale"
          QUELO_BK_INC_COPY=""
          QUELO_BK_INC_ACTION=""
          QUELO_BK_NAME_ONLY=1
          quelo_bk_read_name_inline
          return $?
        fi
        QUELO_BK_TIPO="incrementale"
        QUELO_BK_INC_ACTION="aggiorna"
        QUELO_BK_INC_COPY="${val}"
        QUELO_BK_NAME_SET=0
        QUELO_BK_DST_SUMMARY="$(quelo_fmt "${T_BK_DST_COPY:-COPIA @NAME@}" "NAME=$(basename "${val}")")"
        QUELO_BK_MSG="${T_BK_MSG_COPY_UPD:-Aggiorno la copia scelta: solo le novità.}"
        QUELO_BK_MSG_OK=1
        quelo_bk_mode_idle
        ;;
      opt_copy)
        val="${expand_vals[QUELO_BK_SUB]}"
        case "${val}" in
          __nessuna__)
            QUELO_BK_INC_COPY=""
            QUELO_BK_MSG="${T_BK_MSG_NO_COPY:-Non ci sono copie da aggiornare. Scegli Crea nuova destinazione.}"
            QUELO_BK_MSG_OK=0
            QUELO_BK_MODE="opt_inc_act"
            QUELO_BK_SUB=1
            ;;
          __altra__)
            QUELO_BK_INC_COPY=""
            quelo_bk_inc_role_dst
            QUELO_BK_MODE="dir"
            QUELO_BK_SUB=0
            QUELO_BK_MSG="${T_BK_MSG_OTHER_DIR:-Scegli una cartella diversa.}"
            QUELO_BK_MSG_OK=1
            ;;
          *)
            QUELO_BK_INC_COPY="${val}"
            QUELO_BK_DST_SUMMARY="$(quelo_fmt "${T_BK_DST_COPY:-COPIA @NAME@}" "NAME=$(basename "${val}")")"
            QUELO_BK_MSG=""
            quelo_bk_mode_idle
            ;;
        esac
        ;;
      opt_restic_repo)
        val="${expand_vals[QUELO_BK_SUB]}"
        if [[ "${val}" == "__nuovo__" ]]; then
          quelo_bk_read_restic_name_inline
          return $?
        fi
        QUELO_BK_DST_PATH="${val}"
        QUELO_BK_RESTIC_KIND="esistente"
        QUELO_BK_DST_SUMMARY="$(quelo_fmt "${T_BK_DST_REPO:-repo @NAME@ · @N@ snapshot}" "NAME=$(basename "${val}")" "N=$(quelo_bk_restic_snap_n "${val}")")"
        QUELO_BK_MSG="${T_BK_MSG_REPO_EXIST:-Repo esistente: i giri dopo sono incrementali.}"
        QUELO_BK_MSG_OK=1
        quelo_bk_mode_idle
        ;;
      opt_inc_act)
        QUELO_BK_INC_ACTION="${expand_vals[QUELO_BK_SUB]}"
        quelo_bk_inc_after_ab
        ;;
      opt_inc_ctrl)
        QUELO_BK_CTRL="con"
        QUELO_BK_CTRL_LVL="${expand_vals[QUELO_BK_SUB]}"
        QUELO_BK_MODE="opt_inc_ok"
        QUELO_BK_SUB=1
        QUELO_BK_MSG=""
        ;;
      opt_inc_ok)
        val="${expand_vals[QUELO_BK_SUB]}"
        if [[ "${val}" == "si" ]]; then
          if [[ "${QUELO_BK_INC_ACTION}" == "nuova" ]] && ! quelo_bk_space_ok; then
            QUELO_BK_MSG="${T_BK_INC_MSG_NOSPACE:-INSUFFICIENTE: non parto.}"
            QUELO_BK_MSG_OK=0
            return 0
          fi
          QUELO_BK_JOB_NAME="$(quelo_bk_inc_name_prefix)"
          QUELO_BK_JOB_DIRNAME="${QUELO_BK_JOB_NAME}$(quelo_bk_timestamp_suffix "${QUELO_BK_JOB_NAME}")"
          QUELO_BK_MSG=""
          if [[ "${QUELO_BK_ROLE}" == "sim" ]]; then
            quelo_bk_run_job sim
          else
            quelo_bk_run_job avvia
          fi
          return $?
        else
          QUELO_BK_MSG="${T_BK_INC_MSG_EXIT:-Uscito senza partire.}"
          QUELO_BK_MSG_OK=0
          quelo_bk_mode_idle
        fi
        ;;
      umount_src)
        val="${expand_vals[QUELO_BK_SUB]}"
        if [[ "${val}" == "yes" ]]; then
          if quelo_bk_mount_is_protected "${QUELO_BK_SRC_MOUNTROOT}"; then
            QUELO_BK_MSG="${T_BK_UMNT_SRC_NOPROT:-SRC non smontabile (live/QUELO-DATA).}"
            QUELO_BK_MSG_OK=0
          elif umount "${QUELO_BK_SRC_MOUNTROOT}" 2>/dev/null; then
            rmdir "${QUELO_BK_SRC_MOUNTROOT}" 2>/dev/null || true
            QUELO_BK_SRC_MOUNTROOT=""
            QUELO_BK_SRC_OWNED=0
            QUELO_BK_MSG="${QUELO_BK_MSG:+${QUELO_BK_MSG} · }${T_BK_UMNT_SRC_OK:-SRC smontata.}"
            QUELO_BK_MSG_OK=1
          else
            QUELO_BK_MSG="${T_BK_UMNT_SRC_KO:-SRC: umount fallito.}"
            QUELO_BK_MSG_OK=0
          fi
        fi
        quelo_bk_mode_idle
        ;;
    esac
  }

  quelo_bk_expand_esc() {
    case "${QUELO_BK_MODE}" in
      opt_modello|opt_ctrl|kind|name|mail|restic_name|pass|pass2|umount_dst|umount_src) quelo_bk_mode_idle ;;
      disk) QUELO_BK_MODE="kind"; QUELO_BK_SUB=0 ;;
      part) QUELO_BK_MODE="disk"; QUELO_BK_SUB=0 ;;
      dir) QUELO_BK_MODE="part"; QUELO_BK_SUB=0 ;;
      opt_copy|opt_dst_list)
        QUELO_BK_INC_COPY=""
        quelo_bk_inc_role_dst
        QUELO_BK_MODE="dir"
        QUELO_BK_SUB=0
        ;;
      opt_restic_repo)
        QUELO_BK_RESTIC_KIND=""
        QUELO_BK_DST_PATH=""
        QUELO_BK_DST_SUMMARY=""
        QUELO_BK_MODE="dir"
        QUELO_BK_SUB=0
        ;;
      opt_inc_ok)
        quelo_bk_mode_idle
        ;;
      opt_inc_ctrl)
        quelo_bk_inc_page_open
        ;;
      opt_inc_act)
        QUELO_BK_INC_ACTION=""
        quelo_bk_mode_idle
        ;;
      sim|run) quelo_bk_mode_idle ;;
      *) quelo_bk_mode_idle ;;
    esac
  }

  quelo_bk_begin_umounts() {
    if [[ -n "${QUELO_BK_DST_MOUNTROOT}" ]] && mountpoint -q "${QUELO_BK_DST_MOUNTROOT}" 2>/dev/null; then
      if quelo_bk_mount_is_protected "${QUELO_BK_DST_MOUNTROOT}"; then
        QUELO_BK_MSG="${T_BK_UMNT_DST_PROT:-DEST protetta (live/QUELO-DATA) — non smonto.}"
        QUELO_BK_MSG_OK=0
        if [[ -n "${QUELO_BK_SRC_MOUNTROOT}" ]] && mountpoint -q "${QUELO_BK_SRC_MOUNTROOT}" 2>/dev/null \
          && ! quelo_bk_mount_is_protected "${QUELO_BK_SRC_MOUNTROOT}"; then
          QUELO_BK_MODE="umount_src"
          QUELO_BK_SUB=0
          return 0
        fi
        quelo_bk_mode_idle
        return 0
      fi
      QUELO_BK_MODE="umount_dst"
      QUELO_BK_SUB=0
      return 0
    fi
    if [[ -n "${QUELO_BK_SRC_MOUNTROOT}" ]] && mountpoint -q "${QUELO_BK_SRC_MOUNTROOT}" 2>/dev/null \
      && ! quelo_bk_mount_is_protected "${QUELO_BK_SRC_MOUNTROOT}"; then
      QUELO_BK_MODE="umount_src"
      QUELO_BK_SUB=0
      return 0
    fi
    quelo_bk_mode_idle
  }

  # Flush onesto della destinazione: rsync/tar/zip hanno consegnato i byte alla
  # cache RAM, non al supporto. du li conta gia' scritti e la barra Scrittura
  # dice 100% mentre la chiavetta scrive ancora; il controllo parte a leggere
  # mentre il supporto scrive, con I/O wait massiccio e TUI che sembra
  # congelata (controllo "completo" piantato al file 6).
  # Qui si aspetta il writeback reale misurando i byte ancora in cache
  # (/proc/meminfo Dirty+Writeback, che sul live coincidono con quelli della
  # destinazione: e' l'unico supporto su cui si scrive) e si passa oltre solo
  # a flush finito. La barra resta "scrivo su disco... restano X" con numeri
  # veri finche' sync non esce, poi chi chiama la chiude a 100% e controlla.
  # $1=riga barra  $2=etichetta  $3=destinazione (file o cartella)  $4=dettaglio
  # Ritorna 0 = flush completato · 130 = ESC · 3 = M (decide chi chiama).
  quelo_bk_flush_dest() {
    local row="$1" label="${2:-Scrittura}" dest="$3" det="${4:-}"
    local spid nav_key dirty0=0 dirty=0 remain=0 pct=0
    dirty0=$(awk '/^(Dirty|Writeback):/{s+=$2} END{print s*1024}' /proc/meminfo 2>/dev/null || true)
    [[ "${dirty0}" =~ ^[0-9]+$ ]] || dirty0=0
    ((dirty0 < 1)) && dirty0=1
    sync -f "${dest}" 2>/dev/null || sync 2>/dev/null || true &
    spid=$!
    while kill -0 "${spid}" 2>/dev/null; do
      nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav_key}" in
        esc)
          quelo_bk_stop_job_pid "${spid}"
          wait "${spid}" 2>/dev/null || true
          return 130
          ;;
        m|M)
          quelo_bk_stop_job_pid "${spid}"
          wait "${spid}" 2>/dev/null || true
          return 3
          ;;
      esac
      dirty=$(awk '/^(Dirty|Writeback):/{s+=$2} END{print s*1024}' /proc/meminfo 2>/dev/null || true)
      [[ "${dirty}" =~ ^[0-9]+$ ]] || dirty=0
      remain="${dirty}"
      ((remain < 0)) && remain=0
      pct=$(((dirty0 - dirty) * 10000 / dirty0))
      ((pct < 0)) && pct=0
      ((pct > 9999)) && pct=9999
      quelo_bk_draw_bar "${row}" "${label}" "${pct}" "${det}" \
        "$(quelo_fmt "${T_BK_ST_WRITING2:-scrivo su disco... restano @REM@}" "REM=$(quelo_bk_human "${remain}" 2)")" 0 >/dev/null
      sleep 0.25
    done
    wait "${spid}" 2>/dev/null || true
    return 0
  }

  # op=sim|avvia — cartella / tar.gz / zip (file unico). Mail a fine (anche errore).
  # Barre: Lettura=sorgente · Compressione=tar/zip · Scrittura=destinazione · Controllo.
  quelo_bk_run_job() {
    local op="$1"
    local dest_out need free pct done rc=0 rpid d1 row
    local -a rsync_ex=() tar_ex=() zip_ex=() rs_args=()
    local n_seen=0 n_upd=0 n_del=0 counts
    local label_hint has_comp=0
    local row_l row_c=0 row_p=0 row_s row_k=0
    local nfiles=1 n_done=0 pct_l=0 pct_c=0 pct_s=0 det_l det_c det_s rb=0
    local wrote="" wshow=0 pct_s_max=0
    local pct_w=0 det_w="" st_w="" pct_w_max=0 sp='|/-\' frame=0 now
    local idx_out abort_reason="" abort_nav=0 nav_key
    local t0 t_ctrl=0 t_ctrl0
    local inc_final="" inc_parent="" job_kind
    local dst_fs="" flush_rc=0

    t0=$(quelo_date +%s)
    [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
    QUELO_BK_T0="${t0}"
    if quelo_bk_is_restic; then
      quelo_bk_run_restic_job "${op}"
      return $?
    fi
    QUELO_BK_LAST_OP="$([[ "${op}" == "sim" ]] && echo "${T_BK_OP_SIM:-SIMULAZIONE}" || echo "${T_BK_F_START:-AVVIA}")"
    QUELO_BK_LAST_ESITO=""
    QUELO_BK_LAST_DETAIL=""
    QUELO_BK_ABORT_LOG=""
    QUELO_BK_LINKS_NOTE=""
    QUELO_BK_MAIL_SENT=0
    # Stato del job precedente azzerato: il riepilogo di questo non deve poter
    # mostrare barre, durate o errori di quello di prima.
    QUELO_BK_BAR_TXT=()
    QUELO_BK_BAR_ROWS=()
    QUELO_BK_REPORT=""
    QUELO_BK_JOB_LOG=""
    QUELO_BK_LAST_HINT=""
    QUELO_BK_CTRL_ERR=0
    dest_out="$(quelo_bk_job_out_path "${op}")"
    QUELO_BK_LAST_OUT="${dest_out}"

    # Incrementale: non si scrive dove dice il nome finale, si scrive in una
    # cartella che dichiara di essere a meta'. Il nome buono arriva solo a
    # lavoro finito e controllato — vedi la rinomina in fondo. Cosi' una copia
    # interrotta si riconosce a occhio invece di spacciarsi per quella della
    # settimana scorsa.
    if [[ "${QUELO_BK_TIPO}" == "incrementale" && "${op}" != "sim" ]]; then
      [[ -n "${QUELO_BK_INC_ACTION}" ]] || {
        quelo_bk_job_fail_early "${T_BK_M_BLOCKED_INC:-BLOCCATO: manca Aggiorna o Crea nuova destinazione.}"
        quelo_bk_mode_idle
        return 1
      }
      inc_parent="$(quelo_bk_inc_job_parent)" || {
        quelo_bk_job_fail_early "$(quelo_fmt "${T_BK_M_BLOCKED_PARENT:-BLOCCATO: @R@}" "R=${inc_parent}")"
        quelo_bk_mode_idle
        return 1
      }
      inc_final="${inc_parent}/${QUELO_BK_JOB_DIRNAME}"
      dest_out="${inc_final}_IN_CORSO"
      QUELO_BK_LAST_OUT="${dest_out}"
    fi

    # Ultimo cancello prima di toccare il disco: qui il nome del job e' noto,
    # quindi si conosce il percorso vero dell'uscita. Il ramo cartella comincia
    # con "rm -rf ${dest_out}": un conflitto scoperto dopo sarebbe irreparabile.
    if [[ "${op}" != "sim" ]]; then
      d1="$(quelo_bk_out_conflict "${dest_out}" "${QUELO_BK_SRC_PATH}")" || {
        QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_BLOCKED:-BLOCCATO: @R@}" "R=${d1}")"
        QUELO_BK_MSG_OK=0
        QUELO_BK_LAST_ESITO="ERRORE"
        QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG} (uscita ${dest_out})"
        quelo_bk_send_notify_mail || true
        quelo_bk_mode_idle
        return 1
      }
    fi

    case "${QUELO_BK_CONTENITORE}" in
      tar.gz|zip) has_comp=1 ;;
    esac

    # Stima iniziale (selezione); l'indice reale aggiorna need prima del trasferimento.
    need="${QUELO_BK_SRC_BYTES}"
    ((need > 0)) || need=$(quelo_bk_path_bytes "${QUELO_BK_SRC_PATH}")
    QUELO_BK_SRC_BYTES="${need}"

    if [[ "${op}" == "sim" ]]; then
      free=$(quelo_bk_fs_free "${QUELO_BK_SIM_ROOT}")
      if ((free <= need)); then
        QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_NORAM:-INSUFFICIENTE RAM sim (@FREE@) — serve ~@NEED@.}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "${need}" 2)")"
        QUELO_BK_MSG_OK=0
        QUELO_BK_LAST_ESITO="ERRORE"
        QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
        quelo_bk_send_notify_mail || true
        quelo_bk_mode_idle
        return 1
      fi
      mkdir -p "${QUELO_BK_SIM_ROOT}" 2>/dev/null || true
      label_hint="${T_BK_HINT_RAM:-Lettura sorgente · scrittura su RAM}"
      QUELO_BK_LAST_HINT="${label_hint}"
    else
      if ! quelo_bk_space_ok_for_job; then
        QUELO_BK_MSG="${T_BK_M_DST_SPACE:-INSUFFICIENTE su destinazione — AVVIA bloccato.}"
        QUELO_BK_MSG_OK=0
        QUELO_BK_LAST_ESITO="ERRORE"
        QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
        quelo_bk_send_notify_mail || true
        quelo_bk_mode_idle
        return 1
      fi
      if [[ -n "${inc_final}" ]]; then
        if [[ "${QUELO_BK_INC_ACTION}" == "aggiorna" ]]; then
          label_hint="${T_BK_HINT_INC_UPD:-Confronto con la copia · scrittura delle novita}"
        else
          label_hint="${T_BK_HINT_INC_NEW:-Copia nuova · la vecchia resta}"
        fi
      else
        label_hint="${T_BK_HINT_DEST:-Lettura sorgente · scrittura su DEST}"
      fi
      QUELO_BK_LAST_HINT="${label_hint}"
    fi

    case "${QUELO_BK_CONTENITORE}" in
      cartella)
        if [[ -n "${inc_final}" ]]; then
          # Niente rm -rf qui: e' esattamente cio' che l'incrementale non deve
          # fare. I dati gia' copiati sono il suo punto di partenza.
          if [[ -e "${dest_out}" ]]; then
            quelo_bk_job_fail_early "$(quelo_fmt "${T_BK_M_BLOCKED_EXISTS:-BLOCCATO: @NAME@ esiste gia}" "NAME=$(basename "${dest_out}")")" \
              "Esiste gia' ${dest_out}: lavoro precedente rimasto a meta'?"
            quelo_bk_mode_idle
            return 1
          fi
          if [[ "${QUELO_BK_INC_ACTION}" == "aggiorna" ]]; then
            # -T: senza, se dest_out esistesse la copia finirebbe DENTRO di lui
            # invece di prenderne il nome.
            mv -T "${QUELO_BK_INC_COPY}" "${dest_out}" 2>/dev/null || {
              quelo_bk_job_fail_early "${T_BK_M_RENAME_KO:-ERRORE: non riesco a rinominare la copia}" \
                "mv ${QUELO_BK_INC_COPY} -> ${dest_out} fallito"
              quelo_bk_mode_idle
              return 1
            }
          else
            mkdir -p "${dest_out}" || {
              quelo_bk_job_fail_early "$(quelo_fmt "${T_BK_M_ERR_CREATE:-ERRORE: crea @PATH@}" "PATH=${dest_out}")"
              quelo_bk_mode_idle
              return 1
            }
          fi
        else
          # Cintura di sicurezza: con questa
          # regola la copia COMPLETA si fa solo su una destinazione che NON
          # esiste. Se nel frattempo e' comparsa (creata a mano, o scelta e poi
          # riempita), non la si cancella: ci si ferma e lo si dice. Cosi' il
          # rm -rf qui sotto non puo' togliere dati che non sono una nostra copia.
          if [[ "${op}" != "sim" && -e "${dest_out}" ]]; then
            quelo_bk_job_fail_early \
              "BLOCCATO: $(basename "${dest_out}") esiste gia'" \
              "${T_BK_M_DST_EXISTS_HINT:-Non cancello una cartella esistente: scegli un nome nuovo o aggiorna una copia nostra.}"
            quelo_bk_mode_idle
            return 1
          fi
          rm -rf "${dest_out}" 2>/dev/null || true
          mkdir -p "${dest_out}" || {
            QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_ERR_CREATE:-ERRORE: crea @PATH@}" "PATH=${dest_out}")"
            QUELO_BK_MSG_OK=0
            QUELO_BK_LAST_ESITO="ERRORE"
            QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
            quelo_bk_send_notify_mail || true
            quelo_bk_mode_idle
            return 1
          }
        fi
        ;;
      tar.gz|zip)
        rm -f "${dest_out}" 2>/dev/null || true
        mkdir -p "$(dirname "${dest_out}")" 2>/dev/null || true
        ;;
    esac

    QUELO_BK_MODE="run"
    quelo_submenu_frame
    r="$(quelo_draw_header_block "BACKUP")"
    r="${r//[^0-9]/}"
    job_kind="${QUELO_BK_CONTENITORE}"
    [[ "${job_kind}" == "cartella" ]] && job_kind="${T_BK_KIND_FOLDER:-cartella}"
    [[ -n "${inc_final}" ]] && job_kind="${T_BK_JOBKIND_UPD:-aggiorna la copia (solo novita)}"
    quelo_put_line_raw "${r}" "${C_MENU_SEL}" "${QUELO_BK_LAST_OP} · ${job_kind} · ${QUELO_BK_JOB_DIRNAME}"
    r=$((r + 2))
    quelo_put_line_raw "${r}" "${C_TEXT}" "← ${QUELO_BK_SRC_PATH}"
    r=$((r + 1))
    quelo_put_line_raw "${r}" "${C_TEXT}" "→ ${dest_out}"
    r=$((r + 2))

    # Come restic: una riga vuota fra un blocco barra e il successivo.
    # Non dentro $(): la sotto-shell si porterebbe via lo stato registrato, e
    # una barra che resta "in attesa" (uscita anticipata) mancherebbe dalla mail.
    row_l="${r}"
    quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" 0 "${T_BK_D_SRC:-sorgente}" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    if [[ "${has_comp}" -eq 1 ]]; then
      row_c=$((QUELO_BK_BAR_ROW_LAST + 1))
      quelo_bk_draw_bar "${row_c}" "${T_BK_LBL_COMPRESS:-Compressione}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    else
      # Cartella/rsync: la copia in cache e la posa fisica su disco sono due
      # fasi diverse. Preparazione = trasferimento (rchar, veloce); Scrittura
      # = flush reale su supporto (Dirty+Writeback, con spinner+restano+tempo).
      row_p=$((QUELO_BK_BAR_ROW_LAST + 1))
      quelo_bk_draw_bar "${row_p}" "${T_BK_LBL_PREP:-Preparazione}" 0 "${T_BK_D_DST:-destinazione}" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    fi
    row_s=$((QUELO_BK_BAR_ROW_LAST + 1))
    quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 0 "${T_BK_D_DST:-destinazione}" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    row_k=$((QUELO_BK_BAR_ROW_LAST + 1))
    if [[ "${QUELO_BK_CTRL}" == "con" ]]; then
      quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    else
      quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "—" "${T_BK_ST_SKIP:-saltato}" 1 >/dev/null
    fi
    row="${QUELO_BK_BAR_ROW_LAST}"
    quelo_status_set_after_content "$((row + 1))"
    quelo_put_legend "${T_BK_LEG_CANCEL:-[ESC] Annulla  ·  [M] Menu principale}"
    quelo_busy_stop

    # --- Indice sorgente (tocca il disco: preparazione %, non ancora trasferimento) ---
    quelo_bk_busy "${T_BK_B_READ:-LETTURA}"
    quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" 0 "${T_BK_ST_INDEX:-indice file…}" "${T_BK_ST_PREP:-preparazione…}" 0 >/dev/null
    idx_out="$(quelo_bk_src_index "${QUELO_BK_SRC_PATH}")"
    nfiles="${idx_out%% *}"
    need="${idx_out#* }"
    [[ "${nfiles}" =~ ^[0-9]+$ ]] || nfiles=1
    [[ "${need}" =~ ^[0-9]+$ ]] || need=0
    ((nfiles < 1)) && nfiles=1
    QUELO_BK_SRC_BYTES="${need}"
    # Cosa tolgono le esclusioni: si misura qui, dove il disco e' gia' sotto le
    # mani, e finisce nel log del job.
    quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" 0 "${T_BK_ST_MEASURE:-misura esclusi…}" "${T_BK_ST_PREP:-preparazione…}" 0 >/dev/null
    quelo_bk_excl_measure "${QUELO_BK_SRC_PATH}"

    if [[ "${op}" == "sim" ]]; then
      free=$(quelo_bk_fs_free "${QUELO_BK_SIM_ROOT}")
      if ((free <= need)); then
        quelo_busy_stop
        quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" 0 "$(quelo_bk_human "${need}" 2)" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
        QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_NORAM:-INSUFFICIENTE RAM sim (@FREE@) — serve ~@NEED@.}" "FREE=$(quelo_bk_human "${free}" 2)" "NEED=$(quelo_bk_human "${need}" 2)")"
        QUELO_BK_MSG_OK=0
        QUELO_BK_LAST_ESITO="ERRORE"
        QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
        quelo_bk_send_notify_mail || true
        quelo_put_legend "${T_BK_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
        while true; do
          key="$(quelo_read_key 2>/dev/null || true)"
          case "${key}" in enter|""|esc) break ;; m|M) return 3 ;; esac
        done
        quelo_bk_begin_umounts
        return 1
      fi
    elif ! quelo_bk_space_ok_for_job; then
      quelo_busy_stop
      quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" 0 "$(quelo_bk_human "${need}" 2)" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      QUELO_BK_MSG="${T_BK_M_DST_SPACE:-INSUFFICIENTE su destinazione — AVVIA bloccato.}"
      QUELO_BK_MSG_OK=0
      QUELO_BK_LAST_ESITO="ERRORE"
      QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
      quelo_bk_send_notify_mail || true
      quelo_put_legend "${T_BK_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in enter|""|esc) break ;; m|M) return 3 ;; esac
      done
      quelo_bk_begin_umounts
      return 1
    fi

    : >/tmp/quelo-bk-job.out
    if [[ "${has_comp}" -eq 1 ]]; then
      quelo_bk_busy "${T_BK_B_READ_COMP_WRITE:-LETTURA / COMPRESSIONE / SCRITTURA}"
    else
      quelo_bk_busy "${T_BK_B_READ_PREP_WRITE:-LETTURA / PREPARAZIONE / SCRITTURA}"
    fi
    quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" 0 "$(quelo_bk_det_lettura 0 "${nfiles}" "${need}")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
    if [[ "${has_comp}" -eq 1 ]]; then
      quelo_bk_draw_bar "${row_c}" "${T_BK_LBL_COMPRESS:-Compressione}" 0 "$(quelo_fmt "${T_BK_DET_ITEMS:-0 / @N@ voci}" "N=${nfiles}")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
    else
      quelo_bk_draw_bar "${row_p}" "${T_BK_LBL_PREP:-Preparazione}" 0 "$(quelo_fmt "${T_BK_DET_ZERO_OF:-0  di  @TOT@}" "TOT=$(quelo_bk_human "${need}" 2)")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
    fi
    if [[ "${has_comp}" -eq 1 ]]; then
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 0 "${T_BK_DET_ZERO_DST:-0B su DEST}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
    else
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 0 "${T_BK_D_DST:-destinazione}" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    fi

    case "${QUELO_BK_CONTENITORE}" in
      cartella)
        mapfile -t rsync_ex < <(quelo_bk_rsync_exclude_args)
        rs_args=(-a -x)
        dst_fs="$(quelo_bk_path_fstype "${dest_out}")"
        [[ -n "${dst_fs}" ]] || dst_fs="${QUELO_BK_DST_FS}"
        # exFAT/FAT non tengono i collegamenti: se rsync li prova, esce 23
        # e il job diventava ERRORE con i file gia' copiati. Li saltiamo.
        if quelo_bk_fs_no_links "${dst_fs}"; then
          rs_args+=(--no-links --no-specials --no-devices)
        fi
        if [[ -n "${inc_final}" ]]; then
          # Doppio itemize: rsync scrive una riga per OGNI voce guardata, anche
          # per le identiche. Senza, aggiornando parlerebbe solo dei pochi file
          # che cambia e la barra non avrebbe niente da contare. E i byte a
          # destinazione qui non servono: ci sono gia' quasi tutti dal giro
          # prima, quindi partirebbero da 100% mentre il lavoro e' appena
          # cominciato.
          rs_args+=(-ii --out-format='%i %n')
        else
          rs_args+=(--out-format='%n')
        fi
        if [[ "${op}" != "sim" && -z "${inc_final}" ]]; then
          quelo_bk_written_start "${dest_out}"
        fi
        if [[ -d "${QUELO_BK_SRC_PATH}" ]]; then
          rsync "${rs_args[@]}" --delete "${rsync_ex[@]}" \
            "${QUELO_BK_SRC_PATH}/" "${dest_out}/" >/tmp/quelo-bk-job.out 2>&1 &
        else
          rsync "${rs_args[@]}" "${rsync_ex[@]}" \
            "${QUELO_BK_SRC_PATH}" "${dest_out}/" >/tmp/quelo-bk-job.out 2>&1 &
        fi
        rpid=$!
        while kill -0 "${rpid}" 2>/dev/null; do
          if [[ -n "${inc_final}" ]]; then
            counts="$(quelo_bk_rsync_job_counts /tmp/quelo-bk-job.out)"
            n_seen="${counts%% *}"
            n_upd="$(printf '%s' "${counts}" | cut -d' ' -f2)"
            n_del="${counts##* }"
            # Niente du nel ciclo: misurare una copia da gigabyte tre volte al
            # secondo costerebbe piu' del lavoro, e direbbe solo che la copia
            # c'era gia'. Il peso finale si misura una volta, alla fine.
            pct_l=$(quelo_bk_pct_bytes 0 0 "${n_seen}" "${nfiles}")
            pct_s="${pct_l}"
            det_l="$(quelo_bk_det_lettura "${n_seen}" "${nfiles}" "${need}")"
            det_s="${n_upd} aggiornate · ${n_del} levate"
          else
            n_done=$(quelo_bk_job_log_files_done /tmp/quelo-bk-job.out rsync)
            rb=$(quelo_bk_read_bytes "${rpid}")
            # Lettura e Preparazione condividono lo stesso metro logico (rchar =
            # byte macinati da rsync): avanza byte-per-byte. Niente du sulla
            # destinazione nel ciclo: su exFAT su loop USB lento du resta
            # bloccato in exfat_iterate per minuti e congela l'intero loop
            # (barre e numeri fermi). La Scrittura usa invece i settori REALI
            # posati dal supporto (quelo_bk_written_now), non la cache: si muove
            # solo quando la chiavetta scrive davvero, anche nei minuti in cui
            # rchar resta fermo in writeback.
            pct_l=$(quelo_bk_pct_bytes "${rb}" "${need}" "${n_done}" "${nfiles}")
            det_l="$(quelo_bk_det_lettura "${n_done}" "${nfiles}" "${need}")"
            pct_s="${pct_l}"
            ((pct_s > pct_s_max)) && pct_s_max="${pct_s}"
            pct_s="${pct_s_max}"
            det_s="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${rb}" "${need}")"
            now=$(quelo_date +%s)
            if [[ "${op}" != "sim" ]]; then
              wrote="$(quelo_bk_written_now 2>/dev/null || true)"
              if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
                ((wrote > need)) && wrote="${need}"
                ((wrote < 0)) && wrote=0
                pct_w=$((wrote * 10000 / need))
                ((pct_w < 0)) && pct_w=0
                ((pct_w > 10000)) && pct_w=10000
                ((pct_w > pct_w_max)) && pct_w_max="${pct_w}"
                pct_w="${pct_w_max}"
                det_w="$(quelo_fmt "${T_BK_D_ON_DST:-@SIZE@ su DEST}" "SIZE=$(quelo_bk_human "${wrote}" 2)")"
                st_w="$(quelo_fmt "${T_BK_ST_WRITING:-scrivo su disco... @SP@ restano @REM@ · da @T@}" "SP=${sp:frame:1}" "REM=$(quelo_bk_human $((need - wrote)) 2)" "T=$(quelo_bk_dur $((now - t0)))")"
              else
                pct_w="${pct_s}"
                det_w="$(quelo_bk_human "${rb}" 2)"
                st_w="${T_BK_ST_RUN3:-in corso...}"
              fi
            else
              pct_w="${pct_s}"
              det_w="simulazione"
              st_w="${T_BK_ST_RUN3:-in corso...}"
            fi
          fi
          quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" "${pct_l}" "${det_l}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
          quelo_bk_draw_bar "${row_p}" "${T_BK_LBL_PREP:-Preparazione}" "${pct_s}" "${det_s}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
          if [[ -z "${inc_final}" ]]; then
            quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_w}" "${det_w}" "${st_w}" 0 >/dev/null
            frame=$(((frame + 1) % 4))
          fi

          nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
          case "${nav_key}" in
            esc)
              quelo_bk_stop_job_pid "${rpid}"
              wait "${rpid}" 2>/dev/null || true
              abort_reason="ESC (annullato dall'utente)"
              abort_nav=1
              rc=130
              break
              ;;
            m|M)
              quelo_bk_stop_job_pid "${rpid}"
              wait "${rpid}" 2>/dev/null || true
              abort_reason="${T_BK_ABORT_MENU:-M (menu principale — job interrotto)}"
              abort_nav=3
              rc=130
              break
              ;;
          esac
        done
        if [[ -z "${abort_reason}" ]]; then
          wait "${rpid}"
          rc=$?
        fi
        # rc 23 su FS senza link: OK solo se nel log non c'e' altro che
        # collegamenti/attributi. I/O, spazio, chiavetta staccata restano ERRORE.
        if [[ -z "${abort_reason}" && "${rc}" -eq 23 ]]; then
          [[ -n "${dst_fs}" ]] || dst_fs="$(quelo_bk_path_fstype "${dest_out}")"
          if quelo_bk_fs_no_links "${dst_fs}" \
            && quelo_bk_rsync_only_nolink_errs /tmp/quelo-bk-job.out; then
            rc=0
            QUELO_BK_LINKS_NOTE="$(quelo_fmt "${T_BK_M_LINKS_NOTE:-collegamenti non copiati (@FS@ non li tiene)}" "FS=$(quelo_bk_fs_label "${dst_fs}")")"
          fi
        fi
        if [[ -n "${inc_final}" ]]; then
          counts="$(quelo_bk_rsync_job_counts /tmp/quelo-bk-job.out)"
          n_seen="${counts%% *}"
          n_upd="$(printf '%s' "${counts}" | cut -d' ' -f2)"
          n_del="${counts##* }"
          # Nel log e nella mail "voci fatte" sono quelle guardate: il giro e'
          # completo. Quante se ne sono mosse lo dice la riga della Scrittura.
          n_done="${n_seen}"
          det_l="$(quelo_bk_det_lettura "${n_seen}" "${nfiles}" "${need}")"
          det_s="${n_upd} aggiornate · ${n_del} levate"
        else
          n_done=$(quelo_bk_job_log_files_done /tmp/quelo-bk-job.out rsync)
        fi
        done=$(quelo_bk_dest_bytes "${dest_out}" cartella)
        ;;
      tar.gz)
        mapfile -t tar_ex < <(quelo_bk_tar_exclude_args)
        if [[ "${op}" != "sim" ]]; then
          quelo_bk_written_start "$(dirname "${dest_out}")"
        fi
        if [[ -d "${QUELO_BK_SRC_PATH}" ]]; then
          tar -C "${QUELO_BK_SRC_PATH}" --one-file-system "${tar_ex[@]}" -cvzf "${dest_out}" . >/tmp/quelo-bk-job.out 2>&1 &
        else
          tar -C "$(dirname "${QUELO_BK_SRC_PATH}")" --one-file-system "${tar_ex[@]}" -cvzf "${dest_out}" \
            "$(basename "${QUELO_BK_SRC_PATH}")" >/tmp/quelo-bk-job.out 2>&1 &
        fi
        rpid=$!
        while kill -0 "${rpid}" 2>/dev/null; do
          n_done=$(quelo_bk_job_log_files_done /tmp/quelo-bk-job.out tar)
          done=$(quelo_bk_dest_bytes "${dest_out}" tar.gz)
          rb=$(quelo_bk_read_bytes "${rpid}")
          pct_l=$(quelo_bk_pct_bytes "${rb}" "${need}" "${n_done}" "${nfiles}")
          # Compressione e scrittura vanno dietro alla lettura: quanto pesera'
          # l'archivio finito non si sa prima di averlo chiuso, quindi l'unica
          # misura disponibile e' quanta sorgente e' stata macinata.
          pct_c="${pct_l}"
          det_l="$(quelo_bk_det_lettura "${n_done}" "${nfiles}" "${need}")"
          det_c="$(quelo_fmt "${T_BK_DET_ITEMS2:-@DONE@ / @N@ voci . @SIZE@}" "DONE=${n_done}" "N=${nfiles}" "SIZE=$(quelo_bk_human "${done}" 2)")"
          # Scrittura = settori reali posati dal supporto, non la cache: la
          # barra e il numero salgono solo quando il disco scrive davvero, mai
          # a chiavetta/disco fermi. min() col pct_l impedisce di sforare la
          # Lettura; il 100% arriva solo al flush finale.
          if [[ "${op}" != "sim" ]]; then
            wrote="$(quelo_bk_written_now 2>/dev/null || true)"
            wshow="${done}"
            if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
              wshow="${wrote}"
              ((wshow > need)) && wshow="${need}"
            fi
            pct_s="$(quelo_bk_write_pct "${pct_l}" "${wshow}" "${need}")"
            ((pct_s < 0)) && pct_s=0
            ((pct_s > 10000)) && pct_s=10000
            ((pct_s > pct_s_max)) && pct_s_max="${pct_s}"
            pct_s="${pct_s_max}"
            det_s="$(quelo_fmt "${T_BK_D_ON_DST:-@SIZE@ su DEST}" "SIZE=$(quelo_bk_human "${wshow}" 2)")"
          else
            pct_s="${pct_l}"
            det_s="$(quelo_fmt "${T_BK_D_ON_DST:-@SIZE@ su DEST}" "SIZE=$(quelo_bk_human "${done}" 2)")"
          fi
          quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" "${pct_l}" "${det_l}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
          quelo_bk_draw_bar "${row_c}" "${T_BK_LBL_COMPRESS:-Compressione}" "${pct_c}" "${det_c}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
          quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null

          nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
          case "${nav_key}" in
            esc)
              quelo_bk_stop_job_pid "${rpid}"
              wait "${rpid}" 2>/dev/null || true
              abort_reason="ESC (annullato dall'utente)"
              abort_nav=1
              rc=130
              break
              ;;
            m|M)
              quelo_bk_stop_job_pid "${rpid}"
              wait "${rpid}" 2>/dev/null || true
              abort_reason="${T_BK_ABORT_MENU:-M (menu principale — job interrotto)}"
              abort_nav=3
              rc=130
              break
              ;;
          esac
        done
        if [[ -z "${abort_reason}" ]]; then
          wait "${rpid}"
          rc=$?
        fi
        n_done=$(quelo_bk_job_log_files_done /tmp/quelo-bk-job.out tar)
        done=$(quelo_bk_dest_bytes "${dest_out}" tar.gz)
        ;;
      zip)
        if ! command -v zip >/dev/null 2>&1; then
          quelo_busy_stop
          QUELO_BK_MSG="${T_BK_MSG_ZIP_MISS:-ERRORE: zip non installato.}"
          QUELO_BK_MSG_OK=0
          QUELO_BK_LAST_ESITO="ERRORE"
          QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
          quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" 0 "—" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
          quelo_bk_draw_bar "${row_c}" "${T_BK_LBL_COMPRESS:-Compressione}" 0 "—" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
          quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 0 "—" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
          quelo_bk_send_notify_mail || true
          quelo_put_legend "${T_BK_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
          while true; do
            key="$(quelo_read_key 2>/dev/null || true)"
            case "${key}" in enter|""|esc) break ;; m|M) return 3 ;; esac
          done
          quelo_bk_begin_umounts
          return 1
        fi
        mapfile -t zip_ex < <(quelo_bk_zip_exclude_args)
        if [[ "${op}" != "sim" ]]; then
          quelo_bk_written_start "$(dirname "${dest_out}")"
        fi
        (
          # Cap memoria virtuale del solo job zip (KB): TUI resta viva se zip esplode.
          mem_k=$(awk '/MemTotal/{m=int($2/2); if(m<524288)m=524288; if(m>2097152)m=2097152; print m; exit}' /proc/meminfo 2>/dev/null || echo 1572864)
          ulimit -v "${mem_k}" 2>/dev/null || true
          cd "${QUELO_BK_SRC_PATH}" 2>/dev/null || cd "$(dirname "${QUELO_BK_SRC_PATH}")" || exit 1
          # -y: memorizza symlink (non seguirli fuori dal FS → evita OOM sul live)
          if [[ -d "${QUELO_BK_SRC_PATH}" ]]; then
            zip -ry "${dest_out}" . "${zip_ex[@]}"
          else
            zip -y "${dest_out}" "$(basename "${QUELO_BK_SRC_PATH}")" "${zip_ex[@]}"
          fi
        ) >/tmp/quelo-bk-job.out 2>&1 &
        rpid=$!
        while kill -0 "${rpid}" 2>/dev/null; do
          n_done=$(quelo_bk_job_log_files_done /tmp/quelo-bk-job.out zip)
          done=$(quelo_bk_dest_bytes "${dest_out}" zip)
          rb=$(quelo_bk_read_bytes "${rpid}")
          pct_l=$(quelo_bk_pct_bytes "${rb}" "${need}" "${n_done}" "${nfiles}")
          pct_c="${pct_l}"
          det_l="$(quelo_bk_det_lettura "${n_done}" "${nfiles}" "${need}")"
          det_c="$(quelo_fmt "${T_BK_DET_ITEMS2:-@DONE@ / @N@ voci . @SIZE@}" "DONE=${n_done}" "N=${nfiles}" "SIZE=$(quelo_bk_human "${done}" 2)")"
          # Scrittura = settori reali posati dal supporto, non la cache (stesso
          # metro di tar.gz e cartella): mai a chiavetta/disco fermi.
          if [[ "${op}" != "sim" ]]; then
            wrote="$(quelo_bk_written_now 2>/dev/null || true)"
            wshow="${done}"
            if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
              wshow="${wrote}"
              ((wshow > need)) && wshow="${need}"
            fi
            pct_s="$(quelo_bk_write_pct "${pct_l}" "${wshow}" "${need}")"
            ((pct_s < 0)) && pct_s=0
            ((pct_s > 10000)) && pct_s=10000
            ((pct_s > pct_s_max)) && pct_s_max="${pct_s}"
            pct_s="${pct_s_max}"
            det_s="$(quelo_fmt "${T_BK_D_ON_DST:-@SIZE@ su DEST}" "SIZE=$(quelo_bk_human "${wshow}" 2)")"
          else
            pct_s="${pct_l}"
            det_s="$(quelo_fmt "${T_BK_D_ON_DST:-@SIZE@ su DEST}" "SIZE=$(quelo_bk_human "${done}" 2)")"
          fi
          quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" "${pct_l}" "${det_l}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
          quelo_bk_draw_bar "${row_c}" "${T_BK_LBL_COMPRESS:-Compressione}" "${pct_c}" "${det_c}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
          quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null

          nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
          case "${nav_key}" in
            esc)
              quelo_bk_stop_job_pid "${rpid}"
              wait "${rpid}" 2>/dev/null || true
              abort_reason="ESC (annullato dall'utente)"
              abort_nav=1
              rc=130
              break
              ;;
            m|M)
              quelo_bk_stop_job_pid "${rpid}"
              wait "${rpid}" 2>/dev/null || true
              abort_reason="${T_BK_ABORT_MENU:-M (menu principale — job interrotto)}"
              abort_nav=3
              rc=130
              break
              ;;
          esac
        done
        if [[ -z "${abort_reason}" ]]; then
          wait "${rpid}"
          rc=$?
        fi
        n_done=$(quelo_bk_job_log_files_done /tmp/quelo-bk-job.out zip)
        done=$(quelo_bk_dest_bytes "${dest_out}" zip)
        ;;
    esac
    quelo_busy_stop
    [[ "${done}" =~ ^[0-9]+$ ]] || done=0
    [[ "${n_done}" =~ ^[0-9]+$ ]] || n_done=0
    det_l="$(quelo_bk_det_lettura "${n_done}" "${nfiles}" "${need}")"
    det_c="$(quelo_fmt "${T_BK_DET_ITEMS2:-@DONE@ / @N@ voci . @SIZE@}" "DONE=${n_done}" "N=${nfiles}" "SIZE=$(quelo_bk_human "${done}" 2)")"
    if [[ -n "${inc_final}" ]]; then
      # Aggiornando, la Scrittura non ha un totale contro cui misurarsi: i byte
      # a destinazione sono quasi tutti del giro prima. Dice quante voci si sono
      # mosse, e la percentuale resta quella delle voci guardate — anche su un
      # annullamento, dove ricalcolarla a byte scriverebbe nel log un 100% che
      # l'utente non ha mai visto.
      det_s="${n_upd} aggiornate · ${n_del} levate"
      pct_s="${pct_l}"
    elif [[ "${has_comp}" -eq 1 ]]; then
      det_s="$(quelo_fmt "${T_BK_D_ON_DST:-@SIZE@ su DEST}" "SIZE=$(quelo_bk_human "${done}" 2)")"
    else
      # Cartella: la Scrittura ha seguito la Lettura (stesso metro logico rchar).
      # Il processo e' gia' finito: la percentuale resta l'ultima mostrata e il
      # flush finale la portera' a 100 con i byte davvero posati dal disco.
      pct_s="${pct_l}"
      ((pct_s > pct_s_max)) && pct_s_max="${pct_s}"
      pct_s="${pct_s_max}"
      det_s="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${rb}" "${need}")"
    fi
    # Le percentuali restano quelle dell'ultimo giro del ciclo, misurate a byte.
    # Il processo non c'e' piu' e /proc/<pid>/io non si puo' rileggere:
    # ricalcolarle sulle voci qui riporterebbe la barra al conteggio che abbiamo
    # appena smesso di usare, e su un annullamento scriverebbe nel log una
    # percentuale diversa da quella che l'utente aveva davanti agli occhi.
    [[ "${pct_l}" =~ ^[0-9]+$ ]] || pct_l=0
    ((pct_l > 10000)) && pct_l=10000
    pct_c="${pct_l}"
    [[ "${pct_s}" =~ ^[0-9]+$ ]] || pct_s="${pct_l}"
    ((pct_s > 10000)) && pct_s=10000

    # Flush onesto prima di dichiarare la scrittura conclusa: senza, la barra
    # Scrittura dice 100% (du conta la cache) e il controllo parte a leggere
    # mentre la chiavetta scrive ancora. Se l'utente annulla qui, il job e'
    # come annullato durante la scrittura: si passa dal ramo ABORT qui sotto.
    if [[ -z "${abort_reason}" && "${rc}" -eq 0 && "${op}" != "sim" ]]; then
      if [[ "${QUELO_BK_CONTENITORE}" == "cartella" && -z "${inc_final}" ]]; then
        # Trasferimento concluso: Preparazione chiude a 100. Sotto, la barra
        # Scrittura continua sul metro dei settori reali (written_now) con
        # spinner+restano+tempo, fino a sync globale concluso.
        quelo_bk_draw_bar "${row_p}" "${T_BK_LBL_PREP:-Preparazione}" 10000 "${det_s}" "OK" 1 >/dev/null
        quelo_bk_flush_dir "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${need}" "${t0}" "${det_s}"
      else
        quelo_bk_flush_dest "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${dest_out}" "${det_s}"
      fi
      flush_rc=$?
      if [[ "${flush_rc}" -eq 130 ]]; then
        abort_reason="${T_BK_ABORT_ESC:-ESC (annullato durante la scrittura su disco)}"
        abort_nav=1
        rc=130
      elif [[ "${flush_rc}" -eq 3 ]]; then
        abort_reason="${T_BK_ABORT_MENU:-M (menu principale — job interrotto)}"
        abort_nav=3
        rc=130
      elif [[ "${QUELO_BK_CONTENITORE}" == "cartella" && -z "${inc_final}" ]]; then
        # Flush concluso: i byte sono davvero sul supporto. La barra chiude a 100.
        pct_s=10000
        det_s="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${need}" "${need}")"
      fi
    fi

    if [[ -n "${abort_reason}" ]]; then
      quelo_bk_write_abort_log "${abort_reason}" "${det_l}" "${det_c}" "${det_s}" \
        "${pct_l}" "${pct_c}" "${pct_s}" "${nfiles}" "${n_done}" "${need}" "${done}" "${rpid}" >/dev/null
      quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" "${pct_l}" "${det_l}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      if [[ "${has_comp}" -eq 1 ]]; then
        quelo_bk_draw_bar "${row_c}" "${T_BK_LBL_COMPRESS:-Compressione}" "${pct_c:-${pct_l}}" "${det_c}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      else
        quelo_bk_draw_bar "${row_p}" "${T_BK_LBL_PREP:-Preparazione}" "${pct_s}" "${det_s}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      fi
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_CANCEL_PRE:-ANNULLATO: @R@}" "R=${abort_reason}")"
      QUELO_BK_MSG_OK=0
      QUELO_BK_LAST_ESITO="ANNULLATO"
      QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG} · log: ${QUELO_BK_ABORT_LOG}"
      # Log prima della mail, altrimenti l'avviso annuncia un allegato che non
      # esiste ancora. Durata a 0 = la ricava da QUELO_BK_T0.
      quelo_bk_write_job_log 0 "${t_ctrl}" "${nfiles}" "${n_done}" "${need}" "${done}" || true
      # Mail subito (prima della pausa): se la TUI muore dopo, l'avviso è già partito.
      quelo_bk_send_notify_mail || true
    elif [[ "${rc}" -ne 0 ]]; then
      # OOM/kill: rc tipico 137/143 — includi coda job.out in mail
      if [[ "${rc}" -eq 137 || "${rc}" -eq 143 || "${rc}" -eq 9 ]]; then
        QUELO_BK_MSG="$(quelo_fmt "${T_BK_MSG_OP_ERR_OOM:-ERRORE @OP@ (rc=@RC@ — processo interrotto/OOM).}" "OP=${QUELO_BK_LAST_OP}" "RC=${rc}")"
      else
        QUELO_BK_MSG="$(quelo_fmt "${T_BK_MSG_OP_ERR:-ERRORE @OP@ (rc=@RC@).}" "OP=${QUELO_BK_LAST_OP}" "RC=${rc}")"
      fi
      quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" "${pct_l}" "${det_l}" "$(quelo_fmt "${T_BK_ST_ERROR_RC:-ERRORE: rc=@RC@}" "RC=${rc}")" 0 >/dev/null
      if [[ "${has_comp}" -eq 1 ]]; then
        quelo_bk_draw_bar "${row_c}" "${T_BK_LBL_COMPRESS:-Compressione}" "${pct_l}" "${det_c}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      else
        quelo_bk_draw_bar "${row_p}" "${T_BK_LBL_PREP:-Preparazione}" "${pct_s}" "${det_s}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      fi
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      QUELO_BK_MSG_OK=0
      QUELO_BK_LAST_ESITO="ERRORE"
      QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
      quelo_bk_write_job_log 0 "${t_ctrl}" "${nfiles}" "${n_done}" "${need}" "${done}" || true
      quelo_bk_send_notify_mail || true
    else
      quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_READ:-Lettura}" 10000 "${det_l}" "OK" 1 >/dev/null
      if [[ "${has_comp}" -eq 1 ]]; then
        quelo_bk_draw_bar "${row_c}" "${T_BK_LBL_COMPRESS:-Compressione}" 10000 "${det_c}" "OK" 1 >/dev/null
      else
        quelo_bk_draw_bar "${row_p}" "${T_BK_LBL_PREP:-Preparazione}" 10000 "${det_s}" "OK" 1 >/dev/null
      fi
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 10000 "${det_s}" "OK" 1 >/dev/null
      if [[ "${QUELO_BK_CTRL}" == "con" ]]; then
        local ctrl_ok=1 ctrl_msg="OK" n_chk=0
        quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "$(quelo_fmt "${T_BK_DET_ITEMS:-0 / @N@ voci}" "N=${nfiles}")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
        quelo_bk_busy "${T_BK_B_CHECK:-CONTROLLO}"
        t_ctrl0=$(quelo_date +%s)
        quelo_bk_run_ctrl "${row_k}" "${nfiles}" "${dest_out}" "${QUELO_BK_CTRL_LVL}"
        ctrl_ok=$?
        t_ctrl=$(($(quelo_date +%s) - t_ctrl0))
        ((t_ctrl < 0)) && t_ctrl=0
        ctrl_msg="${QUELO_BK_CTRL_MSG}"
        n_chk="${QUELO_BK_CTRL_N}"
        quelo_busy_stop
        # Convenzione unica per tutti i contenitori: 0 = OK, come il rc degli
        # strumenti. Prima cartella usava 1=OK e il ramo la impostava sempre a 1.
        if ((ctrl_ok == 3)); then
          quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${ctrl_msg}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
          abort_nav=3
        elif ((ctrl_ok == 130)); then
          quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${ctrl_msg}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
        elif ((ctrl_ok == 0)); then
          quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${ctrl_msg}" "OK" 1 >/dev/null
        else
          quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${ctrl_msg}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
          QUELO_BK_MSG="${T_BK_MSG_CTRL_ERR:-ERRORE controllo.}"
          QUELO_BK_MSG_OK=0
          QUELO_BK_LAST_ESITO="ERRORE"
          QUELO_BK_LAST_DETAIL="Controllo fallito: ${ctrl_msg}"
        fi
      fi
      # Il nome definitivo arriva qui e non prima: lavoro finito, controllo
      # passato. Se qualcosa era andato storto, QUELO_BK_LAST_ESITO e' gia'
      # pieno e la cartella resta _IN_CORSO, che e' la verita'.
      if [[ -z "${QUELO_BK_LAST_ESITO}" && -n "${inc_final}" ]]; then
        if mv -T "${dest_out}" "${inc_final}" 2>/dev/null; then
          dest_out="${inc_final}"
          QUELO_BK_LAST_OUT="${dest_out}"
        else
          QUELO_BK_MSG="$(quelo_fmt "${T_BK_MSG_COPY_STAYS:-ERRORE: la copia resta @NAME@}" "NAME=$(basename "${dest_out}")")"
          QUELO_BK_MSG_OK=0
          QUELO_BK_LAST_ESITO="ERRORE"
          QUELO_BK_LAST_DETAIL="Dati salvi, ma rinomina finale fallita: ${dest_out} -> ${inc_final}"
        fi
      fi
      if [[ -z "${QUELO_BK_LAST_ESITO}" ]]; then
        if [[ "${op}" == "sim" ]]; then
          QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_SIM_OK:-SIM OK · @PATH@}" "PATH=${dest_out}")"
        else
          QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_RUN_OK:-AVVIA OK · @PATH@}" "PATH=${dest_out}")"
        fi
        if [[ -n "${QUELO_BK_LINKS_NOTE}" ]]; then
          QUELO_BK_MSG="${QUELO_BK_MSG} · ${QUELO_BK_LINKS_NOTE}"
        fi
        QUELO_BK_MSG_OK=1
        QUELO_BK_LAST_ESITO="OK"
        QUELO_BK_LAST_DETAIL="${QUELO_BK_MSG}"
        # Il riconoscimento si scrive solo su una copia arrivata in fondo e col
        # controllo superato: una copia che non ha passato il controllo non deve
        # comparire tra quelle che l'incrementale propone di aggiornare, perche'
        # aggiornarla vorrebbe dire fidarsi di cio' che non ha convinto.
        if [[ "${QUELO_BK_CONTENITORE}" == "cartella" && "${op}" != "sim" ]]; then
          quelo_bk_copy_mark_write "${dest_out}" "${nfiles}" "${done}" \
            "${QUELO_BK_CTRL_MSG}" || true
        fi
      fi
    fi

    local t_tot job_errs=0 srow
    t_tot=$(($(quelo_date +%s) - t0))
    ((t_tot < 0)) && t_tot=0

    # Log del job prima della pausa: se la TUI muore qui, la traccia c'e' già.
    quelo_bk_write_job_log "${t_tot}" "${t_ctrl}" \
      "${nfiles}" "${n_done}" "${need}" "${done}" || true

    # Conteggio dai globali, lo stesso che usano mail e log: un numero solo,
    # calcolato in un posto solo.
    job_errs="$(quelo_bk_errs_now)"

    # Il verdetto e' contenuto: la riga di stato va rimessa sotto, altrimenti
    # "Screenshot..." e i messaggi finirebbero sopra di esso.
    if quelo_bk_draw_verdict "$((row_k + 3))" "${job_errs}"; then
      quelo_status_set_after_content "$((QUELO_BK_VERDICT_ROW + 1))" || true
    else
      # Nessuna riga libera sotto le barre: il verdetto prende la riga di stato.
      srow="$(quelo_status_row 2>/dev/null || true)"
      if [[ "${srow}" =~ ^[0-9]+$ ]]; then
        quelo_put_line_raw "${srow}" "${QUELO_BK_VERDICT_COLOR}" "${QUELO_BK_VERDICT_LINE}"
      fi
    fi

    quelo_bk_send_notify_mail || true

    if [[ "${abort_nav}" -ne 3 ]]; then
      quelo_put_legend "${T_BK_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in
          enter|""|esc) break ;;
          m|M) abort_nav=3; break ;;
        esac
      done
    fi
    quelo_bk_begin_umounts
    if [[ "${abort_nav}" -eq 3 ]]; then
      return 3
    fi
    return 0
  }

  quelo_bk_read_mail_inline() {
    QUELO_BK_MODE="mail"
    quelo_bk_draw
    # La mail si scrive sulla SUA riga (AVVISO MAIL), con lo stesso editor
    # della digitazione diretta: non sulla riga di stato.
    quelo_bk_mail_edit ""
    if [[ -n "${QUELO_BK_MAIL_TO}" ]]; then
      QUELO_BK_MSG="$(quelo_fmt "${T_BK_MAIL_SET:-AVVISO MAIL: @TO@}" "TO=${QUELO_BK_MAIL_TO}")"
      QUELO_BK_MSG_OK=1
    else
      QUELO_BK_MSG="${T_BK_MAIL_OFF:-AVVISO MAIL disattivato.}"
      QUELO_BK_MSG_OK=1
    fi
    quelo_bk_mode_idle
    return 0
  }

  # Nome: input cooked sulla stessa pagina BACKUP (niente sottopagina).
  quelo_bk_read_name_inline() {
    local stamp pr label col input
    stamp="$(quelo_bk_timestamp_suffix)"
    QUELO_BK_MODE="name"
    quelo_bk_draw
    # Il nome si scrive nella SUA riga, dentro il corpo (QUELO_BK_VAL_ROW).
    pr="${QUELO_BK_VAL_ROW:-0}"
    (( pr > 0 )) || pr="$(quelo_status_row)"
    label="${T_BK_L_NAME:-Nome: }"
    quelo_put_line_raw "${pr}" "${C_MENU_SEL}" "${label}"
    quelo_put_legend "${T_BK_LEG_OKCANCEL:-Invio conferma  ·  vuoto=annulla}"
    quelo_busy_stop
    col=$((MENU_COL + ${#label}))
    quelo_cup "${pr}" "${col}"
    quelo_puts "${C_TEXT}"
    # Footer fermo mentre si digita: è lui che sposta il cursore e faceva
    # finire l'eco in un'altra riga.
    quelo_footer_stop
    quelo_tty_cooked
    IFS= read -r input || input=""
    quelo_tty_raw
    quelo_footer_start
    quelo_puts "${C_RESET}"
    quelo_nav_busy
    QUELO_BK_NAME_DRAFT="${input}"
    quelo_bk_name_finish
    return $?
  }

  quelo_bk_name_finish() {
    raw="${QUELO_BK_NAME_DRAFT}"
    raw="${raw#"${raw%%[![:space:]]*}"}"
    raw="${raw%"${raw##*[![:space:]]}"}"
    if [[ -z "${raw}" ]]; then
      QUELO_BK_MSG="${T_BK_M_NAME_CANCEL:-Nome annullato.}"
      QUELO_BK_MSG_OK=0
      quelo_bk_mode_idle
      return 1
    fi
    san="$(quelo_bk_sanitize_basename "${raw}")" || {
      QUELO_BK_MSG="${T_BK_M_NAME_BAD:-Nome non valido.}"
      QUELO_BK_MSG_OK=0
      quelo_bk_mode_idle
      return 1
    }
    QUELO_BK_JOB_NAME="${san}"
    QUELO_BK_JOB_DIRNAME="${san}$(quelo_bk_timestamp_suffix "${san}")"
    # Nome dato dalla lista della destinazione («Copia nuova qui dentro…»):
    # si registra e basta, nessun job parte adesso. AVVIA esegue.
    if [[ "${QUELO_BK_NAME_ONLY:-0}" == "1" ]]; then
      QUELO_BK_NAME_ONLY=0
      QUELO_BK_NAME_SET=1
      QUELO_BK_DST_SUMMARY="nuova copia ${QUELO_BK_JOB_DIRNAME}"
      QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_NEW_COPY:-Copia nuova: @NAME@ — AVVIA per partire.}" "NAME=${QUELO_BK_JOB_DIRNAME}")"
      QUELO_BK_MSG_OK=1
      quelo_bk_mode_idle
      return 0
    fi
    if [[ "${QUELO_BK_ROLE}" == "avvia" ]]; then
      quelo_bk_run_job avvia
      return $?
    fi
    quelo_bk_run_job sim
    return $?
  }

  quelo_bk_read_restic_name_inline() {
    local pr label col input parent san dest
    QUELO_BK_MODE="restic_name"
    QUELO_BK_NAME_DRAFT=""
    quelo_bk_draw
    # Il nome del repo si scrive nella SUA riga, dentro il corpo.
    pr="${QUELO_BK_VAL_ROW:-0}"
    (( pr > 0 )) || pr="$(quelo_status_row)"
    label="${T_BK_L_NAME:-Nome: }"
    quelo_put_line_raw "${pr}" "${C_MENU_SEL}" "${label}"
    quelo_put_legend "${T_BK_LEG_OKCANCEL:-Invio conferma  ·  vuoto=annulla}"
    quelo_busy_stop
    col=$((MENU_COL + ${#label}))
    quelo_cup "${pr}" "${col}"
    quelo_puts "${C_TEXT}"
    quelo_footer_stop
    quelo_tty_cooked
    IFS= read -r input || input=""
    quelo_tty_raw
    quelo_footer_start
    quelo_puts "${C_RESET}"
    quelo_nav_busy
    input="${input#"${input%%[![:space:]]*}"}"
    input="${input%"${input##*[![:space:]]}"}"
    if [[ -z "${input}" ]]; then
      QUELO_BK_MSG="${T_BK_M_REPO_CANCEL:-Nome repo annullato.}"
      QUELO_BK_MSG_OK=0
      QUELO_BK_MODE="opt_restic_repo"
      QUELO_BK_SUB=0
      return 0
    fi
    san="$(quelo_bk_sanitize_basename "${input}")" || {
      QUELO_BK_MSG="${T_BK_M_NAME_BAD:-Nome non valido.}"
      QUELO_BK_MSG_OK=0
      QUELO_BK_MODE="opt_restic_repo"
      QUELO_BK_SUB=0
      return 0
    }
    parent="${QUELO_BK_DST_PATH}"
    # Suffisso _restic sul nome del repo:
    # navigando le cartelle si capisce subito che e' un repo restic.
    # Se l'utente scrive gia' _restic, non lo si raddoppia.
    case "${san}" in
      *_restic) ;;
      *) san="${san}_restic" ;;
    esac
    dest="${parent}/${san}"
    if [[ -e "${dest}" ]]; then
      if quelo_bk_restic_is_repo "${dest}"; then
        QUELO_BK_DST_PATH="${dest}"
        QUELO_BK_RESTIC_KIND="esistente"
        QUELO_BK_DST_SUMMARY="repo ${san} · $(quelo_bk_restic_snap_n "${dest}") snapshot"
        QUELO_BK_MSG="${T_BK_M_REPO_EXISTS:-Quel nome e gia un repo: lo uso.}"
        QUELO_BK_MSG_OK=1
        quelo_bk_mode_idle
        return 0
      fi
      QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_EXISTS:-Esiste gia @NAME@ e non e un repo restic.}" "NAME=${san}")"
      QUELO_BK_MSG_OK=0
      QUELO_BK_MODE="opt_restic_repo"
      QUELO_BK_SUB=0
      return 0
    fi
    mkdir -p "${dest}" || {
      QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_CREATE_KO:-Non riesco a creare @PATH@}" "PATH=${dest}")"
      QUELO_BK_MSG_OK=0
      QUELO_BK_MODE="opt_restic_repo"
      QUELO_BK_SUB=0
      return 0
    }
    QUELO_BK_DST_PATH="${dest}"
    QUELO_BK_RESTIC_KIND="nuovo"
    QUELO_BK_DST_SUMMARY="nuovo repo ${san}"
    QUELO_BK_MSG="$(quelo_fmt "${T_BK_M_NEW_REPO:-Repo nuovo: @NAME@}" "NAME=${san}")"
    QUELO_BK_MSG_OK=1
    quelo_bk_mode_idle
    return 0
  }

  quelo_bk_restic_start_after_pass() {
    if [[ "${QUELO_BK_ROLE}" == "avvia" ]]; then
      quelo_bk_run_job avvia
      return $?
    fi
    quelo_bk_run_job sim
    return $?
  }

  quelo_bk_restic_write_pass() {
    local f="${QUELO_BK_RESTIC_PASS_FILE}" repo oldmask
    repo="$(dirname "${f}")"
    mkdir -p "${repo}" || return 1
    oldmask="$(umask)"
    umask 077
    printf '%s\n' "${QUELO_BK_RESTIC_PASS}" >"${f}" || {
      umask "${oldmask}"
      return 1
    }
    umask "${oldmask}"
    chmod 600 "${f}" 2>/dev/null || true
    QUELO_BK_RESTIC_PASS=""
    return 0
  }

  quelo_bk_read_pass_stars() {
    local pr label col pwd="" key rest mask=0
    pr="${QUELO_BK_VAL_ROW:-0}"
    (( pr > 0 )) || pr="$(quelo_status_row)"
    label="Password: "
    quelo_put_line_raw "${pr}" "${C_MENU_SEL}" "${label}"
    quelo_put_legend "${T_BK_LEG_OKBACK:-Invio conferma  ·  [ESC] Indietro}"
    quelo_busy_stop
    col=$((MENU_COL + ${#label}))
    quelo_cup "${pr}" "${col}"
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
        printf ''
        return 1
      fi
      # Ctrl+V: mostra/nascondi (byte 0x16, uguale con shift e Caps Lock).
      if [[ "${key}" == $'\026' ]]; then
        if [[ "${mask}" == "1" ]]; then mask=0; else mask=1; fi
        quelo_cup "${pr}" "${col}"
        if [[ "${mask}" == "1" ]]; then
          quelo_puts "${C_TEXT}$(quelo_mask_stars "${pwd}")"
        else
          quelo_puts "${C_TEXT}${pwd}"
        fi
        quelo_cup "${pr}" "$((col + ${#pwd}))"
        continue
      fi
      if [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
        if [[ -n "${pwd}" ]]; then
          pwd="${pwd%?}"
          # Footer attivo: riposiziona al campo prima di cancellare.
          quelo_cup "${pr}" "$((col + ${#pwd}))"
          quelo_puts ' '
          quelo_cup "${pr}" "$((col + ${#pwd}))"
        fi
        continue
      fi
      if [[ "${key}" == $'\n' || "${key}" == $'\r' ]]; then
        break
      fi
      if [[ "${#key}" -eq 1 && "${key}" =~ ^[[:print:]]$ ]]; then
        pwd+="${key}"
        # In chiaro di default; con Ctrl+V gli asterischi.
        quelo_cup "${pr}" "$((col + ${#pwd} - 1))"
        if [[ "${mask}" == "1" ]]; then
          quelo_puts '*'
        else
          quelo_puts "${key}"
        fi
      fi
    done
    quelo_puts "${C_RESET}"
    quelo_nav_busy
    printf '%s' "${pwd}"
    return 0
  }

  quelo_bk_restic_prepare_pass() {
    local f pwd
    f="$(quelo_bk_restic_pass_path "${QUELO_BK_DST_PATH}")"
    QUELO_BK_RESTIC_PASS_FILE="${f}"
    if [[ -s "${f}" ]]; then
      quelo_bk_restic_start_after_pass
      return $?
    fi
    QUELO_BK_MODE="pass"
    QUELO_BK_RESTIC_PASS=""
    quelo_bk_draw
    pwd="$(quelo_bk_read_pass_stars)" || {
      QUELO_BK_MSG="${T_BK_M_PASS_CANCEL:-Password annullata.}"
      QUELO_BK_MSG_OK=0
      quelo_bk_mode_idle
      return 0
    }
    if [[ -z "${pwd}" ]]; then
      QUELO_BK_MSG="${T_BK_M_PASS_EMPTY:-Password vuota: restic la rifiuta.}"
      QUELO_BK_MSG_OK=0
      quelo_bk_mode_idle
      return 0
    fi
    QUELO_BK_RESTIC_PASS="${pwd}"
    if [[ "${QUELO_BK_RESTIC_KIND}" == "nuovo" ]]; then
      QUELO_BK_MODE="pass2"
      quelo_bk_draw
      pwd="$(quelo_bk_read_pass_stars)" || {
        QUELO_BK_RESTIC_PASS=""
        QUELO_BK_MSG="${T_BK_M_PASS_CANCEL:-Password annullata.}"
        QUELO_BK_MSG_OK=0
        quelo_bk_mode_idle
        return 0
      }
      if [[ "${pwd}" != "${QUELO_BK_RESTIC_PASS}" ]]; then
        QUELO_BK_RESTIC_PASS=""
        QUELO_BK_MSG="${T_BK_M_PASS_MISMATCH:-Le due password non coincidono.}"
        QUELO_BK_MSG_OK=0
        quelo_bk_mode_idle
        return 0
      fi
    fi
    quelo_bk_restic_write_pass || {
      QUELO_BK_RESTIC_PASS=""
      QUELO_BK_MSG="${T_BK_M_PASS_SAVE:-Non riesco a salvare la password sul disco.}"
      QUELO_BK_MSG_OK=0
      quelo_bk_mode_idle
      return 0
    }
    quelo_bk_restic_start_after_pass
    return $?
  }

  quelo_bk_activate_idle() {
    fi="${fields[sel]}"
    case "${fi}" in
      MODELLO)
        QUELO_BK_MODE="opt_modello"
        QUELO_BK_SUB=0
        # Posiziona il cursore sul motore attuale.
        case "${QUELO_BK_MOTORE}" in
          restic) QUELO_BK_SUB=0 ;;
          rsync)  QUELO_BK_SUB=1 ;;
          tar.gz) QUELO_BK_SUB=2 ;;
          zip)    QUELO_BK_SUB=3 ;;
        esac
        QUELO_BK_MSG=""
        ;;
      SORGENTE) quelo_bk_start_path src ;;
      DESTINAZIONE)
        quelo_bk_start_path dst
        if quelo_bk_is_restic; then
          QUELO_BK_MSG="${T_BK_M_EMPTY_NEWREPO:-Cartella vuota = repo nuovo. Repo restic = si usa quello.}"
          QUELO_BK_MSG_OK=1
        elif [[ "${QUELO_BK_TIPO}" == "incrementale" ]]; then
          if [[ "${QUELO_BK_INC_ACTION}" == "nuova" ]]; then
            QUELO_BK_MSG="${T_BK_M_INC_NEW:-Incrementale: dove creare la copia nuova.}"
          else
            QUELO_BK_MSG="${T_BK_M_INC_UPD:-Incrementale: dove stanno le copie da aggiornare.}"
          fi
          QUELO_BK_MSG_OK=1
        fi
        ;;
      CONTROLLO)
        QUELO_BK_MODE="opt_ctrl"
        QUELO_BK_SUB=0
        if [[ "${QUELO_BK_CTRL}" == "con" ]]; then
          if quelo_bk_is_restic; then
            case "${QUELO_BK_CTRL_LVL}" in
              veloce) QUELO_BK_SUB=1 ;;
              *) QUELO_BK_SUB=2 ;;
            esac
          else
            case "${QUELO_BK_CTRL_LVL}" in
              veloce) QUELO_BK_SUB=1 ;;
              medio) QUELO_BK_SUB=2 ;;
              completo) QUELO_BK_SUB=3 ;;
            esac
          fi
        fi
        QUELO_BK_MSG=""
        ;;
      AVVISO_MAIL)
        quelo_bk_read_mail_inline
        return $?
        ;;
      AVVIA)
        if [[ -z "${QUELO_BK_SRC_PATH}" || -z "${QUELO_BK_DST_PATH}" ]]; then
          QUELO_BK_MSG="${T_BK_M_SET_SRC_DST:-Imposta SORGENTE e DESTINAZIONE.}"
          QUELO_BK_MSG_OK=0
          return 0
        fi
        if [[ "${QUELO_BK_TIPO}" == "incrementale" && -z "${QUELO_BK_INC_ACTION}" ]]; then
          quelo_bk_inc_page_open
          return 0
        fi
        if [[ "${QUELO_BK_TIPO}" == "incrementale" && "${QUELO_BK_INC_ACTION}" == "aggiorna" && -z "${QUELO_BK_INC_COPY}" ]]; then
          QUELO_BK_MSG="${T_BK_M_PICK_COPY:-Scegli quale copia in DESTINAZIONE.}"
          QUELO_BK_MSG_OK=0
          if [[ -n "${QUELO_BK_DST_PATH}" ]]; then
            quelo_bk_inc_role_dst
            QUELO_BK_MODE="opt_copy"
            QUELO_BK_SUB=0
          fi
          return 0
        fi
        if [[ "${QUELO_BK_TIPO}" == "incrementale" ]]; then
          QUELO_BK_ROLE="avvia"
          QUELO_BK_MODE="opt_inc_ok"
          QUELO_BK_SUB=1
          QUELO_BK_MSG=""
          return 0
        fi
        if [[ "${QUELO_BK_MODELLO}" != "rsync" && "${QUELO_BK_MODELLO}" != "restic" ]]; then
          QUELO_BK_MSG="${T_BK_M_ONLY_RS:-Solo rsync o restic in questa fase.}"
          QUELO_BK_MSG_OK=0
          return 0
        fi
        QUELO_BK_ROLE="avvia"
        if quelo_bk_is_restic; then
          if [[ "${QUELO_BK_RESTIC_KIND}" != "nuovo" && "${QUELO_BK_RESTIC_KIND}" != "esistente" ]]; then
            QUELO_BK_MSG="${T_BK_M_PICK_REPO:-Scegli un repo in DESTINAZIONE (nuovo o esistente).}"
            QUELO_BK_MSG_OK=0
            return 0
          fi
          quelo_bk_restic_prepare_pass
          return $?
        fi
        # Nome già dato dalla lista della destinazione: si parte senza chiederlo.
        if [[ "${QUELO_BK_NAME_SET:-0}" == "1" ]]; then
          quelo_bk_run_job avvia
          return $?
        fi
        quelo_bk_read_name_inline
        return $?
        ;;
    esac
    return 0
  }

  while true; do
    if (( QUELO_BK_REPAINT == 2 )) && (( QUELO_BK_EXP_FIRST_ROW > 0 )); then
      # Frecce dentro una lista: solo titolo + voci. Se la geometria non c'è
      # (disegno non riuscito, pagina cambiata), si torna al disegno pieno.
      QUELO_BK_REPAINT=0
      QUELO_BK_NO_RELOAD=0
      quelo_bk_list_paint || quelo_bk_draw
    elif (( QUELO_BK_REPAINT )) && (( field_row0 > 0 )); then
      QUELO_BK_REPAINT=0
      quelo_bk_field_paint "${QUELO_BK_PREV_SEL}"
      quelo_bk_field_paint "${sel}"
      quelo_bk_legend_paint
      quelo_bk_msg_paint
    else
      quelo_bk_draw
    fi
    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -n "${key}" ]] || continue

    # Sotto-scelte: SOLO frecce + Invio (+ ESC/M). Niente lettere.
    if [[ "${QUELO_BK_MODE}" != "idle" && "${QUELO_BK_MODE}" != "sim" && "${QUELO_BK_MODE}" != "run" && "${QUELO_BK_MODE}" != "name" && "${QUELO_BK_MODE}" != "mail" && "${QUELO_BK_MODE}" != "restic_name" && "${QUELO_BK_MODE}" != "pass" && "${QUELO_BK_MODE}" != "pass2" ]]; then
      # Su ↑/↓ la lista non si ricostruisce: è già quella disegnata. Il find
      # resta solo per i tasti che possono cambiarne il contenuto (Invio, ESC…).
      case "${key}" in
        up|down) ;;
        *) quelo_bk_expand_load || true ;;
      esac
      case "${key}" in
        up)
          ((${#expand_items[@]} > 0)) || continue
          # Niente QUELO_BK_NO_RELOAD qui: il ridisegno mirato non ricarica, e
          # un flag lasciato a 1 farebbe saltare il caricamento al PROSSIMO
          # disegno pieno (lista vecchia con percorso nuovo: si apriva una
          # cartella sbagliata).
          QUELO_BK_PREV_SUB="${QUELO_BK_SUB}"
          QUELO_BK_REPAINT=2
          QUELO_BK_SUB=$((QUELO_BK_SUB - 1))
          ((QUELO_BK_SUB < 0)) && QUELO_BK_SUB=$((${#expand_items[@]} - 1))
          ;;
        down)
          ((${#expand_items[@]} > 0)) || continue
          QUELO_BK_PREV_SUB="${QUELO_BK_SUB}"
          QUELO_BK_REPAINT=2
          QUELO_BK_SUB=$((QUELO_BK_SUB + 1))
          ((QUELO_BK_SUB >= ${#expand_items[@]})) && QUELO_BK_SUB=0
          ;;
        enter)
          # Il rc non si butta: da qui parte anche il lavoro incrementale, e
          # se dentro il job si preme M il 3 deve arrivare fino al menu.
          quelo_bk_expand_enter
          prc=$?
          [[ "${prc}" -eq 3 ]] && { echo menu; return 0; }
          ;;
        esc) quelo_bk_expand_esc ;;
        m|M) quelo_nav_busy; echo menu; return 0 ;;
        *) ;; # ignora lettere / scorciatoie
      esac
      continue
    fi

    # AVVISO MAIL: si digita direttamente in riga (si ridisegna solo quella).
    if [[ "${fields[sel]:-}" == "AVVISO_MAIL" ]] && quelo_bk_is_text_key "${key}"; then
      quelo_bk_mail_edit "${key}"
      key="${mail_exit}"
    fi

    case "${key}" in
      up|down)
        prev="${sel}"
        hpend=0
        [[ -n "${pend_fi}" ]] && hpend=1
        # Il valore scelto con ←/→ si applica spostandosi su un altro campo.
        if [[ -n "${pend_fi}" ]]; then
          if [[ "${key}" == "up" ]]; then
            i=$((sel - 1))
            ((i < 0)) && i=$((nsel - 1))
          else
            i=$((sel + 1))
            ((i >= nsel)) && i=0
          fi
          tgt="${fields[i]}"
          # 1 = si è aperta una sottopagina (es. INCREMENTALE): non ci si muove.
          nsel_pre="${nsel}"
          quelo_bk_choice_accept || continue
          if ((nsel != nsel_pre)); then
            # Il motore è cambiato: la forma del menu è un'altra e "tgt" non
            # esiste più. Il cursore è già sul primo campo utile (restic →
            # SORGENTE), quindi non si sposta di un'altra riga.
            ((sel >= nsel)) && sel=$((nsel - 1))
            ((sel < 0)) && sel=0
          else
            i=-1
            for ((fi = 0; fi < nsel; fi++)); do
              [[ "${fields[fi]}" == "${tgt}" ]] && { i="${fi}"; break; }
            done
            if ((i >= 0)); then
              sel="${i}"
            elif [[ "${key}" == "up" ]]; then
              sel=$((sel - 1))
              ((sel < 0)) && sel=$((nsel - 1))
            else
              sel=$((sel + 1))
              ((sel >= nsel)) && sel=0
            fi
          fi
        elif [[ "${key}" == "up" ]]; then
          sel=$((sel - 1))
          ((sel < 0)) && { quelo_bk_fields_build; sel=$((nsel - 1)); }
        else
          quelo_bk_fields_build
          sel=$((sel + 1))
          ((sel >= nsel)) && sel=0
        fi
        # Con un valore appena applicato la pagina può cambiare forma: disegno
        # completo. Altrimenti solo le due righe che cambiano.
        if ((hpend)); then
          QUELO_BK_REPAINT=0
        else
          QUELO_BK_PREV_SEL="${prev}"
          QUELO_BK_REPAINT=1
        fi
        ;;
      left|right)
        prev="${sel}"
        quelo_bk_fields_build
        case "${fields[sel]:-}" in
          TIPO|MODELLO|CONTROLLO) quelo_bk_choice_cycle "${key}" ;;
        esac
        QUELO_BK_PREV_SEL="${prev}"
        QUELO_BK_REPAINT=1
        ;;
      enter)
        quelo_bk_fields_build
        case "${fields[sel]:-}" in
          TIPO|MODELLO|CONTROLLO|AVVISO_MAIL)
            : # Invio non serve più: si sceglie con ←/→ e si accetta con ↑/↓
            ;;
          *)
            quelo_bk_activate_idle
            prc=$?
            [[ "${prc}" -eq 3 ]] && { echo menu; return 0; }
            ;;
        esac
        ;;
      esc)
        pend_fi=""
        pend_val=""
        pend_idx=0
        if quelo_bk_is_restic; then
          QUELO_BK_MODELLO="rsync"
          QUELO_BK_MOTORE="rsync"
          QUELO_BK_CONTENITORE="cartella"
          QUELO_BK_RESTIC_KIND=""
          QUELO_BK_RESTIC_PASS=""
          QUELO_BK_RESTIC_PASS_FILE=""
          QUELO_BK_DST_PATH=""
          QUELO_BK_DST_SUMMARY=""
          QUELO_BK_DST_FS=""
          QUELO_BK_MSG="${T_BK_M_BACK_RSYNC:-Tornato a rsync.}"
          QUELO_BK_MSG_OK=1
          continue
        fi
        quelo_nav_busy
        echo back
        return 0
        ;;
      m|M)
        pend_fi=""
        pend_val=""
        pend_idx=0
        quelo_nav_busy
        echo menu
        return 0
        ;;
      i|I) quelo_nav_busy; echo intro; return 0 ;;
      h|H)
        # Help dal form BACKUP; al ritorno si ridisegna la pagina.
        pend_fi=""
        pend_val=""
        pend_idx=0
        hdest="$(quelo_nav_help_page)"
        case "${hdest}" in
          menu) quelo_nav_busy; echo menu; return 0 ;;
          intro) quelo_nav_busy; echo intro; return 0 ;;
        esac
        QUELO_BK_REPAINT=0
        ;;
      *) ;; # ignora lettere sui campi form
    esac
  done
}

# Quelo Disk Utility — TUI RESTORE. Prima fetta: solo repo restic, ultimo snapshot.
# shellcheck shell=bash

QUELO_RS_REPO=""
QUELO_RS_REPO_SUMMARY=""
QUELO_RS_DST=""
QUELO_RS_DST_SUMMARY=""
QUELO_RS_DST_RESPONSE=""   # risposta dialogo dst_exists (aggiorna|sovrascrivi|annulla)
QUELO_RS_PASS_FILE=""
QUELO_RS_SNAP_PATH=""     # path assoluto nello snapshot (restic)
QUELO_RS_ORIG_NAME=""     # basename: nome cartella originale
QUELO_RS_CTRL="senza"       # senza | con
QUELO_RS_CTRL_LVL="veloce"  # veloce | completo
QUELO_RS_MAIL_TO=""
QUELO_RS_MSG=""
QUELO_RS_MSG_OK=0
QUELO_RS_MODE="idle"
QUELO_RS_ROLE="src"         # src=BACKUP DA USARE  dst=DESTINAZIONE RESTORE
QUELO_RS_SUB=0
QUELO_RS_DISK=""
QUELO_RS_PART=""
QUELO_RS_FSTYPE=""
QUELO_RS_MOUNT=""
QUELO_RS_CUR=""
QUELO_RS_REPO_MOUNT=""
QUELO_RS_DST_MOUNT=""
QUELO_RS_REPO_OWNED=0
QUELO_RS_DST_OWNED=0
QUELO_RS_LAST_OP=""
QUELO_RS_LAST_ESITO=""
QUELO_RS_LAST_DETAIL=""
QUELO_RS_LAST_OUT=""
QUELO_RS_LAST_HINT=""
QUELO_RS_JOB_DIRNAME=""
QUELO_RS_JOB_LOG=""
QUELO_RS_ABORT_LOG=""
QUELO_RS_REPORT=""
QUELO_RS_MAIL_SENT=0
QUELO_RS_CTRL_ERR=0
QUELO_RS_CTRL_MSG=""
QUELO_RS_CTRL_LOG="/tmp/quelo-rs-ctrl.out"
# Campioni del controllo (tar.gz/zip/rsync): ultime righe misurate da
# quelo_rs_ctrl_watch_dual, così il log del job dice DAVVERO quali numeri si
# muovevano (o restavano a zero). Legati al job da QUELO_RS_CTRL_SAMPLES_T0:
# se non coincide con QUELO_RS_T0 sono di un altro job e non si stampano.
QUELO_RS_CTRL_SAMPLES=()
QUELO_RS_CTRL_SAMPLES_T0=""
QUELO_RS_CTRL_DISK_SRC=""
QUELO_RS_CTRL_SECT0_SRC=0
QUELO_RS_CTRL_DISK_DST=""
QUELO_RS_CTRL_SECT0_DST=0
QUELO_RS_CTRL_DONE=0
QUELO_RS_CTRL_PCT=0
QUELO_RS_CTRL_RCHAR=0
# Massimo raggiunto dalla barra del controllo (W): quando il processo
# di verifica esce, rchar torna 0 e la barra tornerebbe indietro di colpo.
QUELO_RS_CTRL_FRAC_MAX=0
# X: 1 = questo job ha FATTO un controllo. Serve al log per non
# scrivere "non eseguito" quando il controllo c'e' stato ma non ha campioni
# (zip veloce e restic veloce non passano dal campionamento).
QUELO_RS_CTRL_RAN=0
# Y: righe dell'avviso in rosa. Si azzerano quando appare il verdetto,
# altrimenti la seconda riga restava a schermo sotto «---> TUTTO OK».
QUELO_RS_NOTE_ROWS=()
QUELO_RS_ERR_HINT=""          # frase breve in verdetto (tipo di errore)
QUELO_RS_T0=0
QUELO_RS_VERDICT_LINE=""
QUELO_RS_VERDICT_COLOR=""
QUELO_RS_VERDICT_ROW=""

# --- ramo non-restic: stato del restore (rsync / tar.gz / zip) ---
# rsync = cartella -> cartella. tar.gz = archivio -> cartella (attivo).
# zip = archivio -> cartella (attivo).
QUELO_RS_MODELLO="restic"   # restic | rsync | tar.gz | zip (motore del restore)
QUELO_RS_MOTORE="restic"    # restic|rsync|tar.gz|zip — la voce unica del menu
QUELO_RS_RS_COSA=""         # cartella (rsync) | tar.gz (attivo) | zip (attivo)
QUELO_RS_RS_SRC=""          # sorgente scelta (cartella o file archivio)
QUELO_RS_RS_SRC_SUMMARY=""  # etichetta breve
QUELO_RS_RS_LABEL="Restore rsync"
QUELO_RS_ARCH_SIZE=""       # byte dell'archivio compresso (tar.gz/zip), per il log

# --- ripristino in place (rsync): conferma quando sorgente = destinazione ---
QUELO_RS_INPLACE_ROLE=""    # src|dst: lato che ha scatenato la conferma
QUELO_RS_INPLACE_PATH=""    # percorso da confermare
QUELO_RS_INPLACE_MOUNT=""   # mount della dest (solo role=dst)
QUELO_RS_INPLACE_OWNED=0    # owned della dest (solo role=dst)

# restic vuole una cache: senza HOME ne' XDG_CACHE_HOME si lamenta a ogni job
# ("neither $XDG_CACHE_HOME nor $HOME are defined") e la tiene in /tmp, che
# nella live e' effimera. Si punta a QUELO-DATA, cosi' sopravvive al riavvio.
# Se QUELO-DATA non e' montata si ripiega su /tmp: meglio la cache persa che
# un job che non parte.
quelo_rs_restic_home() {
  local base="/media/quelo-du-data"
  if mountpoint -q "${base}" 2>/dev/null && [[ -w "${base}" ]]; then
    printf '%s' "${base}/cache-restic"
    return 0
  fi
  printf '%s' "/tmp/quelo-rs-cache"
}

quelo_rs_restic_cmd() {
  local cache
  cache="$(quelo_rs_restic_home)"
  mkdir -p "${cache}" 2>/dev/null || cache="/tmp/quelo-rs-cache"
  mkdir -p "${cache}" 2>/dev/null || true
  HOME="$(dirname "${cache}")" XDG_CACHE_HOME="${cache}" \
    command restic --repo "${QUELO_RS_REPO}" \
    --password-file "${QUELO_RS_PASS_FILE}" \
    "$@"
}

quelo_rs_label_ctrl() {
  if [[ "${QUELO_RS_CTRL}" == "senza" ]]; then
    printf '%s' "${T_RS_CTRL_NONE:-Senza controllo}"
  else
    case "${QUELO_RS_CTRL_LVL}" in
      completo) printf '%s' "${T_RS_CTRL_FULL:-Controllo · Completo}" ;;
      *) printf '%s' "${T_RS_CTRL_FAST:-Controllo · Veloce}" ;;
    esac
  fi
}

# Primo path dello snapshot piu' recente (JSON di restic snapshots --latest 1).
# python3 -c: lo stdin resta la pipe di restic. Un heredoc sul comando python
# mangia quello stdin e lo snapshot risulta sempre vuoto → «Non leggo il path».
quelo_rs_snap_first_path() {
  python3 -c 'import json,sys
raw=sys.stdin.read().strip()
if not raw: raise SystemExit(1)
try:
    o=json.loads(raw)
except Exception:
    raise SystemExit(1)
if isinstance(o,list):
    o=o[0] if o else {}
if not isinstance(o,dict):
    raise SystemExit(1)
paths=o.get("paths") or []
if not paths:
    raise SystemExit(1)
print(paths[0])
'
}

# Rilegge path e nome originale dall'ultimo snapshot. Serve la password.
quelo_rs_load_snap_meta() {
  local json p
  QUELO_RS_SNAP_PATH=""
  QUELO_RS_ORIG_NAME=""
  [[ -n "${QUELO_RS_REPO}" && -s "${QUELO_RS_PASS_FILE}" ]] || return 1
  json="$(quelo_rs_restic_cmd snapshots --latest 1 --json 2>/tmp/quelo-rs-snap.err || true)"
  p="$(printf '%s\n' "${json}" | quelo_rs_snap_first_path)" || return 1
  [[ -n "${p}" ]] || return 1
  QUELO_RS_SNAP_PATH="${p}"
  QUELO_RS_ORIG_NAME="$(basename "${p}")"
  case "${QUELO_RS_ORIG_NAME}" in
    ""|"/"|"."|"..") return 1 ;;
  esac
  return 0
}

# Cartella nuova sotto DEST, col nome della sorgente nello snapshot.
# Se coinciderebbe col repo, usa nome-restore.
quelo_rs_out_path() {
  local parent="${1:-${QUELO_RS_DST}}"
  local name out
  parent="${parent%/}"
  name="${QUELO_RS_ORIG_NAME}"
  [[ -n "${name}" ]] || name="$(basename "${QUELO_RS_REPO}")"
  [[ -n "${parent}" && -n "${name}" ]] || return 1
  out="${parent}/${name}"
  if [[ -n "${QUELO_RS_REPO}" ]] && {
       quelo_bk_path_inside "${out}" "${QUELO_RS_REPO}" \
         || quelo_bk_path_inside "${QUELO_RS_REPO}" "${out}"
     }; then
    out="${parent}/${name}-restore"
  fi
  printf '%s' "${out}"
}

# Nome della cartella originale letto dal marker del backup (ramo rsync).
# Il backup rsync salva il CONTENUTO senza la radice: il nome vero sta nel
# marker (riga «sorgente: ...»). Senza marker (cartella non Quelo) resta vuoto
# e il restore prosegue piatto com'e' oggi. Fallisce "morbido": mai bloccare
# un restore per un marker assente o illeggibile.
quelo_rs_load_orig_name() {
  local src
  QUELO_RS_ORIG_NAME=""
  [[ -n "${QUELO_RS_RS_SRC}" && -d "${QUELO_RS_RS_SRC}" ]] || return 0
  src="$(quelo_bk_copy_field "${QUELO_RS_RS_SRC}" sorgente 2>/dev/null || true)"
  [[ -n "${src}" ]] || return 0
  QUELO_RS_ORIG_NAME="$(basename "${src}")"
  case "${QUELO_RS_ORIG_NAME}" in
    ""|"/"|"."|"..") QUELO_RS_ORIG_NAME="" ;;
  esac
  return 0
}

# Restic ripristina col path assoluto del live. Dopo AVVIA si solleva
# l'albero: DEST/nome-originale/ con i file in faccia, senza mnt/quelo-bk/...
quelo_rs_flatten_restore() {
  local dest="${1%/}" snap="$2" inner tmp parent
  [[ -n "${dest}" && -d "${dest}" && -n "${snap}" ]] || return 1
  [[ "${dest}" != "/" ]] || return 1
  snap="/${snap#/}"
  inner="${dest}${snap}"
  [[ "${inner}" == "${dest}" ]] && return 0
  [[ -d "${inner}" ]] || return 1
  parent="$(dirname "${dest}")"
  tmp="${parent}/.quelo-rs-flat-$$"
  [[ -e "${tmp}" ]] && return 1
  mv "${inner}" "${tmp}" || return 1
  rm -rf "${dest}" || {
    mkdir -p "$(dirname "${inner}")" 2>/dev/null || true
    mv "${tmp}" "${inner}" 2>/dev/null || true
    return 1
  }
  mv "${tmp}" "${dest}" || return 1
  return 0
}

# Frase breve per schermo. Dettaglio nomi = solo log.
# dest_st: ok | dest | snap | stop
quelo_rs_ctrl_phrase() {
  local dest_st="${1:-ok}" miss="${2:-0}" extra="${3:-0}" sz="${4:-0}" cont="${5:-0}"
  local kinds=0 main=""
  [[ "${miss}" =~ ^[0-9]+$ ]] || miss=0
  [[ "${extra}" =~ ^[0-9]+$ ]] || extra=0
  [[ "${sz}" =~ ^[0-9]+$ ]] || sz=0
  [[ "${cont}" =~ ^[0-9]+$ ]] || cont=0
  case "${dest_st}" in
    dest) printf '%s' "${T_RS_CP_DEST:-non leggo la destinazione}"; return 0 ;;
    snap) printf '%s' "${T_RS_CP_SNAP:-non confronto lo snapshot}"; return 0 ;;
    stop) printf '%s' "${T_RS_CP_STOP:-controllo interrotto}"; return 0 ;;
  esac
  ((miss > 0)) && kinds=$((kinds + 1))
  ((cont > 0)) && kinds=$((kinds + 1))
  ((sz > 0)) && kinds=$((kinds + 1))
  ((extra > 0)) && kinds=$((kinds + 1))
  if ((miss > 0)); then
    if ((miss == 1)); then main="${T_RS_CP_MISS1:-manca 1 file}"; else main="$(quelo_fmt "${T_RS_CP_MISSN:-mancano @N@ file}" "N=${miss}")"; fi
  elif ((cont > 0)); then
    if ((cont == 1)); then main="${T_RS_CP_CONT1:-1 file con contenuto diverso}"
    else main="$(quelo_fmt "${T_RS_CP_CONTN:-@N@ file con contenuto diverso}" "N=${cont}")"; fi
  elif ((sz > 0)); then
    if ((sz == 1)); then main="${T_RS_CP_SZ1:-1 file con peso diverso}"
    else main="$(quelo_fmt "${T_RS_CP_SZN:-@N@ file con peso diverso}" "N=${sz}")"; fi
  elif ((extra > 0)); then
    if ((extra == 1)); then main="${T_RS_CP_EXTRA1:-1 file di troppo}"; else main="$(quelo_fmt "${T_RS_CP_EXTRAN:-@N@ file di troppo}" "N=${extra}")"; fi
  else
    if [[ "${QUELO_RS_CTRL_LVL}" == "completo" ]]; then
      printf '%s' "${T_RS_CP_ALIGNED:-contenuto allineato}"
    else
      printf '%s' "${T_RS_CP_SAMEW:-stessi file e stesso peso}"
    fi
    return 0
  fi
  ((kinds > 1)) && main="$(quelo_fmt "${T_RS_CP_ANDMORE:-@MAIN@ · e altro}" "MAIN=${main}")"
  printf '%s' "${main}"
}

# $1=dest flatten  $2=path snapshot  $3=log  $4=progress  $5=file restic ls --json
quelo_rs_dest_align() {
  python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import json, os, stat, sys, time

dest = os.path.abspath(sys.argv[1].rstrip("/") or "/")
snap = sys.argv[2].strip() or ""
if snap:
    snap = "/" + snap.lstrip("/")
    snap = snap.rstrip("/") or "/"
logp = sys.argv[3]
progp = sys.argv[4]
lsfile = sys.argv[5]
try:
    raw = open(lsfile, "r", errors="replace").read()
except OSError:
    raw = ""

def fail(code, why):
    try:
        open(logp, "a", errors="replace").write(why + "\n")
    except OSError:
        pass
    print("RS_CMP 0 0 0 0 0")
    raise SystemExit(code)

if not dest or dest == "/" or not os.path.isdir(dest):
    fail(2, "destinazione assente o illeggibile: " + dest)
if not snap or snap == "/":
    fail(3, "path snapshot vuoto")

items = []
s = raw.strip()
if not s:
    fail(3, "restic ls: output vuoto")
try:
    if s[0] == "[":
        o = json.loads(s)
        if isinstance(o, list):
            items = o
        elif isinstance(o, dict):
            items = [o]
    else:
        for line in s.splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                items.append(json.loads(line))
            except Exception:
                continue
except Exception:
    fail(3, "restic ls: JSON illeggibile")

prefix = snap + "/"
expect = {}
for o in items:
    if not isinstance(o, dict):
        continue
    st = o.get("struct_type") or o.get("message_type") or ""
    if st in ("snapshot", "tree"):
        continue
    p = o.get("path") or ""
    if not p:
        continue
    p = "/" + str(p).lstrip("/")
    p = p.rstrip("/") or "/"
    if p == snap:
        continue
    if not p.startswith(prefix):
        continue
    rel = p[len(prefix):]
    if not rel or rel in (".", ".."):
        continue
    typ = (o.get("type") or "file").lower()
    sz = o.get("size")
    try:
        sz = int(sz) if sz is not None else None
    except (TypeError, ValueError):
        sz = None
    expect[rel.replace("\\", "/")] = (typ, sz)

if not expect:
    fail(3, "restic ls: nessuna voce sotto " + snap)

miss, extra, sized = [], [], []
n_expect = len(expect)
done = 0
# Byte delle voci regolari: con pochi file enormi il conteggio delle voci non
# dice niente (12 voci = 12 gradini), i byte invece scorrono.
b_total = 0
for _typ, _sz in expect.values():
    if _typ == "file" and isinstance(_sz, int) and _sz > 0:
        b_total += _sz
b_done = 0
last_prog = 0.0

def prog():
    try:
        open(progp, "w").write("%s %s %s %s\n" % (done, n_expect, b_done, b_total))
    except OSError:
        pass

prog()
for rel, (typ, sz) in expect.items():
    done += 1
    if typ == "file" and isinstance(sz, int) and sz > 0:
        b_done += sz
    # Avanzamento almeno una volta al secondo: con poche voci il vecchio
    # "ogni 20 voci" scriveva solo l'1 e poi il totale, e la barra sembrava
    # ferma per minuti.
    now = time.time()
    if done == 1 or done % 20 == 0 or done == n_expect or now - last_prog >= 1.0:
        last_prog = now
        prog()
    fp = os.path.join(dest, rel)
    try:
        st = os.lstat(fp)
    except OSError:
        miss.append(rel)
        continue
    if typ == "dir":
        if not stat.S_ISDIR(st.st_mode):
            miss.append(rel)
        continue
    if typ == "symlink":
        if not stat.S_ISLNK(st.st_mode):
            miss.append(rel)
        continue
    if not stat.S_ISREG(st.st_mode):
        miss.append(rel)
        continue
    if sz is not None and st.st_size != sz:
        sized.append("%s  snapshot=%s dest=%s" % (rel, sz, st.st_size))

found = set()
for root, dirs, files in os.walk(dest, followlinks=False):
    for name in dirs + files:
        fp = os.path.join(root, name)
        rel = os.path.relpath(fp, dest)
        if rel in (".", os.curdir):
            continue
        rel = rel.replace("\\", "/")
        if rel.startswith("./"):
            rel = rel[2:]
        found.add(rel)
for rel in sorted(found):
    if rel not in expect:
        extra.append(rel)

prog()
try:
    with open(logp, "a", errors="replace") as fh:
        fh.write("Controllo destinazione vs snapshot\n")
        fh.write("dest: %s\n" % dest)
        fh.write("snapshot path: %s\n" % snap)
        fh.write("voci snapshot: %s\n" % n_expect)
        fh.write("mancano: %s  di troppo: %s  peso diverso: %s\n" % (
            len(miss), len(extra), len(sized)))
        fh.write("\n== mancano ==\n")
        fh.write("\n".join(miss) if miss else "(nessuno)")
        fh.write("\n\n== di troppo ==\n")
        fh.write("\n".join(extra) if extra else "(nessuno)")
        fh.write("\n\n== peso diverso ==\n")
        fh.write("\n".join(sized) if sized else "(nessuno)")
        fh.write("\n")
except OSError:
    pass
print("RS_CMP %s %s %s %s %s" % (
    len(miss), len(extra), len(sized), n_expect, done))
if miss or extra or sized:
    raise SystemExit(1)
raise SystemExit(0)
PY
}

# Quanti file «updated» nel JSON di restic restore --dry-run -vv (contenuto diverso).
quelo_rs_verify_updated() {
  python3 - "$1" "$2" <<'PY'
import json, sys
src, logp = sys.argv[1], sys.argv[2]
n = 0
names = []
try:
    raw = open(src, "r", errors="replace").read().replace("\r", "\n")
except OSError:
    print("0")
    raise SystemExit
for line in raw.splitlines():
    line = line.strip()
    if not line or line[0] != "{":
        continue
    try:
        o = json.loads(line)
    except Exception:
        continue
    if not isinstance(o, dict):
        continue
    if (o.get("message_type") or "") != "verbose_status":
        continue
    if (o.get("action") or "") != "updated":
        continue
    n += 1
    item = o.get("item") or o.get("path") or ""
    if item:
        names.append(str(item))
try:
    with open(logp, "a", errors="replace") as fh:
        fh.write("\n== contenuto diverso (restic) ==\n")
        if names:
            fh.write("\n".join(names))
            fh.write("\n")
        else:
            fh.write("(nessuno)\n" if n == 0 else "updated=%s (senza nomi)\n" % n)
except OSError:
    pass
print(n)
PY
}

# Traduce l'esito del sync in una frase leggibile. sync non dice il motivo:
# si deduce dallo stato della destinazione (spazio, sola lettura, sparita).
quelo_rs_sync_hint() {
  local rc="${1:-0}" dst="${2:-}" free
  [[ "${rc}" =~ ^[0-9]+$ ]] || rc=1
  ((rc == 0)) && return 0
  if [[ -n "${dst}" ]]; then
    if ! mountpoint -q "${dst}" 2>/dev/null; then
      printf '%s' "${T_RS_SYNC_NOMOUNT:-la destinazione non e piu montata (cavo o disco staccato)}"
      return 0
    fi
    if [[ -r /proc/mounts ]]; then
      if awk -v m="${dst}" '$2 == m && $4 ~ /(^|,)ro(,|$)/ { found=1 } END { exit !found }' \
        /proc/mounts 2>/dev/null; then
        printf '%s' "${T_RS_SYNC_RO:-la destinazione e in sola lettura: il disco non accetta scritture}"
        return 0
      fi
    fi
    free="$(quelo_bk_fs_free "${dst}" 2>/dev/null || true)"
    if [[ "${free}" =~ ^[0-9]+$ ]] && ((free == 0)); then
      printf '%s' "${T_RS_SYNC_FULL:-lo spazio sulla destinazione e finito}"
      return 0
    fi
  fi
  printf '%s' "${T_RS_SYNC_KO:-il disco ha rifiutato la scrittura: puo essere guasto o scollegato}"
}

quelo_rs_errs_now() {
  local n=0
  [[ "${QUELO_RS_CTRL}" == "con" ]] && n="${QUELO_RS_CTRL_ERR:-0}"
  [[ "${n}" =~ ^[0-9]+$ ]] || n=0
  [[ "${QUELO_RS_LAST_ESITO}" == "ERRORE" ]] && ((n == 0)) && n=1
  printf '%s' "${n}"
}

# Etichetta AVVIA/SIMULAZIONE per i titoli (il token interno resta invariato).
quelo_rs_op_label() {
  case "${QUELO_RS_LAST_OP}" in
    SIMULAZIONE) printf '%s' "${T_RS_OP_SIM:-SIMULAZIONE}" ;;
    *) printf '%s' "${T_RS_OP_RUN:-AVVIA}" ;;
  esac
}

# Etichetta dell'esito per la mail/oggetto: il token interno resta
# OK/ERRORE/ANNULLATO, a video e in mail va nella lingua scelta.
quelo_rs_esito_label() {
  case "${QUELO_RS_LAST_ESITO:-}" in
    OK) printf '%s' "${T_RS_ESITO_OK:-OK}" ;;
    ANNULLATO) printf '%s' "${T_RS_ESITO_CANCEL:-ANNULLATO}" ;;
    *) printf '%s' "${T_RS_ESITO_ERR:-ERRORE}" ;;
  esac
}

quelo_rs_verdict_text() {
  local errs="${1:-0}"
  case "${QUELO_RS_LAST_ESITO}" in
    OK) printf '%s' "${T_RS_V_OK:---> TUTTO OK}" ;;
    ANNULLATO) printf '%s' "${T_RS_V_CANCEL:---> ANNULLATO}" ;;
    *)
      if ((errs == 1)); then
        printf '%s' "${T_RS_V_ERR1:---> RISCONTRATO 1 ERRORE}"
      else
        printf '%s' "$(quelo_fmt "${T_RS_V_ERRN:---> RISCONTRATI @N@ ERRORI}" "N=${errs}")"
      fi
      ;;
  esac
}

quelo_rs_draw_verdict() {
  local row0="$1" errs="${2:-0}"
  local last row logname
  # Y: quando appare il verdetto l'avviso in rosa va via tutto.
  # Il verdetto si disegna a row+4 e ne coprirebbe solo la prima riga.
  quelo_rs_ctrl_note_clear 2>/dev/null || true
  QUELO_RS_VERDICT_ROW=""
  logname="-"
  [[ -n "${QUELO_RS_JOB_LOG}" ]] && logname="${QUELO_RS_JOB_LOG##*/}"
  QUELO_RS_VERDICT_LINE="$(quelo_rs_verdict_text "${errs}")"
  case "${QUELO_RS_LAST_ESITO}" in
    OK) QUELO_RS_VERDICT_COLOR="${C_MENU_SEL}" ;;
    ANNULLATO)
      QUELO_RS_VERDICT_COLOR="${C_YELLOW}"
      QUELO_RS_VERDICT_LINE+="$(quelo_fmt "${T_RS_V_LOG:- · log: @L@}" "L=${logname}")"
      ;;
    *)
      QUELO_RS_VERDICT_COLOR="${C_ALARM}"
      if [[ -n "${QUELO_RS_ERR_HINT}" ]]; then
        QUELO_RS_VERDICT_LINE+=" · ${QUELO_RS_ERR_HINT}"
      fi
      QUELO_RS_VERDICT_LINE+="$(quelo_fmt "${T_RS_V_LOG:- · log: @L@}" "L=${logname}")"
      ;;
  esac
  [[ "${row0}" =~ ^[0-9]+$ ]] || return 1
  last="$(quelo_content_last_row 2>/dev/null || true)"
  [[ "${last}" =~ ^[0-9]+$ ]] || return 1
  ((row0 > last)) && return 1
  row=$((row0 + 1))
  ((row > last)) && row="${row0}"
  quelo_put_line_raw "${row}" "${QUELO_RS_VERDICT_COLOR}" "${QUELO_RS_VERDICT_LINE}"
  QUELO_RS_VERDICT_ROW="${row}"
  return 0
}

# Avviso in rosa sotto la barra del controllo: quando il numero del
# controllo SOMMA due letture (sorgente/archivio + destinazione) non è la dimensione
# del backup/restore, e senza una riga che lo dica il totale sembra sbagliato.
# Va disegnato PRIMA di quelo_bk_busy: l'animazione dei puntini fissa la sua riga
# all'avvio, quindi spostare lo stato dopo la lascerebbe sopra l'avviso.
# Layout: barra row..row+2 · row+3 vuota · avviso row+4 · row+5 vuota · ESEGUI a row+6.
# $1 = riga della barra · $2 = prima riga (cos'e' il numero) · $3 = seconda riga
# (cosa NON e' — la parte che tranquillizza). Due righe servono a stare dentro anche
# i layout stretti: in una riga sola da 90 caratteri, con MENU_WIDTH piccolo, si
# perdeva proprio la coda «non è la dimensione del restore».
# Layout: barra row..row+2 · row+3 vuota · avviso row+4 e row+5 · row+6 vuota · ESEGUI a row+7.
quelo_rs_ctrl_note() {
  local row="$1" riga1="$2" riga2="$3"
  ((row > 0)) || return 0
  quelo_put_line_raw "$((row + 4))" "${C_ROSA}" "${riga1}"
  quelo_put_line_raw "$((row + 5))" "${C_ROSA}" "${riga2}"
  QUELO_RS_NOTE_ROWS=("$((row + 4))" "$((row + 5))")
  quelo_status_set_after_content "$((row + 6))"
}

# Y: a controllo finito l'avviso sparisce. Chiamata da
# quelo_rs_draw_verdict, così vale per tutti i percorsi (OK, errore, annullato).
quelo_rs_ctrl_note_clear() {
  local r
  for r in "${QUELO_RS_NOTE_ROWS[@]}"; do
    ((r > 0)) && quelo_put_line_raw "${r}" "${C_RESET}" ""
  done
  QUELO_RS_NOTE_ROWS=()
}

quelo_rs_compose_report() {
  local t_tot="${1:-0}" t_ctrl="${2:-0}" nfiles="${3:-0}" n_done="${4:-0}"
  local need="${5:-0}" wrote="${6:-0}"
  local r lbl pct det st line now errs
  local eng="restic" eng_desc="${T_RS_REP_ENG_RESTIC:-restic · ultimo snapshot}" need_label="${T_RS_REP_NEED_SNAP:-snapshot}"
  local -a rows=() out=()

  case "${QUELO_RS_MOTORE}" in
    rsync)  eng="rsync";  eng_desc="${T_RS_REP_ENG_RSYNC:-rsync · cartella}"; need_label="${T_RS_REP_NEED_SRC:-sorgente}" ;;
    tar.gz) eng="tar.gz"; eng_desc="${T_RS_REP_ENG_TAR:-tar.gz · archivio}"; need_label="${T_RS_REP_NEED_ARCH:-archivio}" ;;
    zip)    eng="zip";    eng_desc="${T_RS_REP_ENG_ZIP:-zip · archivio}";   need_label="${T_RS_REP_NEED_ARCH:-archivio}" ;;
  esac

  [[ "${t_tot}" =~ ^[0-9]+$ ]] || t_tot=0
  if ((t_tot == 0)) && ((QUELO_RS_T0 > 0)); then
    now="$(quelo_date +%s)"
    [[ "${now}" =~ ^[0-9]+$ ]] && ((now > QUELO_RS_T0)) && t_tot=$((now - QUELO_RS_T0))
  fi
  errs="$(quelo_rs_errs_now)"

  out+=("Quelo Disk Utility — RESTORE")
  out+=("===========================")
  out+=("")
  out+=("$(quelo_rs_op_label) · ${eng} · ${QUELO_RS_JOB_DIRNAME}")
  [[ -n "${QUELO_RS_LAST_HINT}" ]] && out+=("${QUELO_RS_LAST_HINT}")
  out+=("→ ${QUELO_RS_LAST_OUT}")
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
    out+=("${T_RS_REP_NOSTEPS:-(il job si e fermato prima di partire: nessun passo eseguito)}")
  fi

  out+=("")
  out+=("$(quelo_rs_verdict_text "${errs}")")
  out+=("")
  out+=("${T_RS_REP_JOB_HDR:--- Il job --}")
  out+=("$(quelo_fmt "${T_RS_REP_SETTINGS:-Impostazioni:  @A@ · @B@}" "A=${eng_desc}" "B=$(quelo_rs_label_ctrl)")")
  if [[ "${QUELO_RS_MODELLO}" != "restic" ]]; then
    out+=("$(quelo_fmt "${T_RS_REP_SRC:-Sorgente:      @A@}" "A=${QUELO_RS_RS_SRC}")")
  else
    out+=("$(quelo_fmt "${T_RS_REP_REPO:-Repo:          @A@}" "A=${QUELO_RS_REPO}")")
  fi
  out+=("$(quelo_fmt "${T_RS_REP_DST:-Destinazione:  @A@}" "A=${QUELO_RS_LAST_OUT}")")
  out+=("$(quelo_fmt "${T_RS_REP_ITEMS:-Voci:          @A@ / @B@}" "A=${n_done}" "B=${nfiles}")")
  if [[ "${QUELO_RS_MOTORE}" == "tar.gz" || "${QUELO_RS_MOTORE}" == "zip" ]]; then
    out+=("$(quelo_fmt "${T_RS_REP_WROTE_UNC:-Scritti:       @A@  (dati non compressi)}" "A=$(quelo_bk_human "${wrote}")")")
    out+=("$(quelo_fmt "${T_RS_REP_ARCHIVE:-Archivio:      @A@  (compresso)}" "A=$(quelo_bk_human "${QUELO_RS_ARCH_SIZE:-0}")")")
  else
    out+=("$(quelo_fmt "${T_RS_REP_WROTE_EST:-Scritti:       @A@  (stima @L@ @S@)}" "A=$(quelo_bk_human "${wrote}")" "L=${need_label}" "S=$(quelo_bk_human "${need}")")")
  fi
  if ((t_ctrl > 0)); then
    out+=("$(quelo_fmt "${T_RS_REP_DURATION_CTRL:-Durata:        @A@  (di cui controllo @C@)}" "A=$(quelo_bk_dur "${t_tot}")" "C=$(quelo_bk_dur "${t_ctrl}")")")
  else
    out+=("$(quelo_fmt "${T_RS_REP_DURATION:-Durata:        @A@}" "A=$(quelo_bk_dur "${t_tot}")")")
  fi
  out+=("$(quelo_fmt "${T_RS_REP_HOSTDATE:-Host e data:   @A@ · @B@}" "A=$(hostname 2>/dev/null || echo n/d)" "B=$(quelo_date '+%Y-%m-%d %H:%M:%S')")")

  QUELO_RS_REPORT="$(printf '%s\n' "${out[@]}")"
}

quelo_rs_write_job_log() {
  local t_tot="${1:-0}" t_ctrl="${2:-0}" nfiles="${3:-0}" n_done="${4:-0}"
  local need="${5:-0}" wrote="${6:-0}" now
  local dir="" logf="" esito job ctrl_live=0
  local eng="restic" need_label="snapshot" src_label="Repo" src_val="${QUELO_RS_REPO}"
  case "${QUELO_RS_MOTORE}" in
    rsync)
      eng="rsync"; need_label="sorgente"; src_label="Sorgente"; src_val="${QUELO_RS_RS_SRC}"
      ;;
    tar.gz|zip)
      eng="${QUELO_RS_MOTORE}"; need_label="dati non compressi"; src_label="Archivio"; src_val="${QUELO_RS_RS_SRC}"
      ;;
  esac
  [[ "${t_tot}" =~ ^[0-9]+$ ]] || t_tot=0
  if ((t_tot == 0)) && ((QUELO_RS_T0 > 0)); then
    now="$(quelo_date +%s)"
    [[ "${now}" =~ ^[0-9]+$ ]] && ((now > QUELO_RS_T0)) && t_tot=$((now - QUELO_RS_T0))
  fi
  QUELO_RS_JOB_LOG=""
  esito="${QUELO_RS_LAST_ESITO:-IGNOTO}"
  # Nome unico del log: basename della SORGENTE + timestamp, per TUTTI i motori
  # Prima per tar.gz/zip si dava per scontato il _BAK_<ts>
  # dell'archivio: due restore dello STESSO archivio finivano sullo stesso file
  # e il secondo cancellava il primo (si e' persa la storia del run tar.gz con
  # Controllo). Per rsync/restic il timestamp c'era già.
  case "${QUELO_RS_MOTORE}" in
    tar.gz|zip)
      job="$(basename "${QUELO_RS_RS_SRC}")"
      job="${job%.tar.gz}"; job="${job%.tgz}"; job="${job%.zip}"
      job="${job}_$(quelo_date +%Y%m%d-%H%M%S 2>/dev/null || date +%Y%m%d-%H%M%S)"
      ;;
    rsync)
      job="$(basename "${QUELO_RS_RS_SRC}")"
      job="${job}_$(quelo_date +%Y%m%d-%H%M%S 2>/dev/null || date +%Y%m%d-%H%M%S)"
      ;;
    *)
      job="$(basename "${QUELO_RS_REPO}")"
      job="${job}_$(quelo_date +%Y%m%d-%H%M%S 2>/dev/null || date +%Y%m%d-%H%M%S)"
      ;;
  esac
  job="$(printf '%s' "${job}" | tr -cd 'A-Za-z0-9._-')"
  job="${job:0:64}"
  [[ -n "${job}" ]] || job="job"
  if command -v quelo_log_session_category_dir >/dev/null 2>&1; then
    dir="$(quelo_log_session_category_dir restore 2>/dev/null || true)"
  fi
  [[ -n "${dir}" ]] || dir="/tmp/quelo-du-logs/restore"
  mkdir -p "${dir}" 2>/dev/null || return 1
  logf="${dir}/RS_${job}_${esito}.log"
  quelo_rs_compose_report "${t_tot}" "${t_ctrl}" "${nfiles}" "${n_done}" "${need}" "${wrote}"
  {
    printf '%s\n' "${QUELO_RS_REPORT}"
    printf '\n-- Dettaglio --\n'
    printf 'Esito: %s\n' "${esito}"
    printf 'Messaggio: %s\n' "${QUELO_RS_MSG:-}"
    printf 'Dettaglio: %s\n' "${QUELO_RS_LAST_DETAIL:-}"
    printf 'Output: %s\n' "${QUELO_RS_LAST_OUT}"
    printf '%s: %s\n' "${src_label}" "${src_val}"
    printf 'Byte scritti: %s\n' "${wrote}"
    printf 'Byte stimati %s: %s\n' "${need_label}" "${need}"
    if [[ "${QUELO_RS_MOTORE}" == "tar.gz" || "${QUELO_RS_MOTORE}" == "zip" ]]; then
      printf 'Archivio (compresso): %s\n' "${QUELO_RS_ARCH_SIZE:-0}"
    fi
    # Barra Scrittura a settori reali del disco per TUTTI i motori (restic,
    # rsync, tar.gz, zip): quelo_rs_written_start li popola tutti all'inizio del
    # job. La riga e' uniforme e i valori sono del job in corso, non residui.
    printf 'Barra scrittura: disco=%s sect0=%s kib0=%s path=%s wrote=%s\n' \
      "${QUELO_RS_W_DISK:-}" "${QUELO_RS_W_SECT0:-}" "${QUELO_RS_W_KIB0:-}" "${QUELO_RS_W_PATH:-}" "${wrote}"
    # Barra controllo: ogni motore ha le SUE misure. tar.gz/zip/rsync passano da
    # quelo_rs_ctrl_watch_dual (QUELO_RS_CTRL_*), restic dalle sue baseline.
    # Prima si stampavano solo le variabili restic: per gli altri uscivano zeri
    # che non volevano dire niente.
    if ((${#QUELO_RS_CTRL_SAMPLES[@]} > 0)) \
      && [[ "${QUELO_RS_CTRL_SAMPLES_T0}" == "${QUELO_RS_T0:-}" ]]; then
      ctrl_live=1
    fi
    if ((ctrl_live)); then
      printf 'Barra controllo: src=%s sect0=%s dest=%s sect0=%s letti=%s pct=%s rchar=%s\n' \
        "${QUELO_RS_CTRL_DISK_SRC:-}" "${QUELO_RS_CTRL_SECT0_SRC:-0}" \
        "${QUELO_RS_CTRL_DISK_DST:-}" "${QUELO_RS_CTRL_SECT0_DST:-0}" \
        "${QUELO_RS_CTRL_DONE:-0}" "${QUELO_RS_CTRL_PCT:-0}" "${QUELO_RS_CTRL_RCHAR:-0}"
    elif [[ -n "${QUELO_RS_R_DISK:-}" || -n "${QUELO_RS_RD_DISK:-}" ]]; then
      printf 'Barra controllo: repo=%s sect0=%s dest=%s sect0=%s letti=%s\n' \
        "${QUELO_RS_R_DISK:-}" "${QUELO_RS_R_SECT0:-0}" "${QUELO_RS_RD_DISK:-}" "${QUELO_RS_RD_SECT0:-0}" \
        "$(quelo_rs_reads_now 2>/dev/null || echo 0)"
    else
      if (( QUELO_RS_CTRL_RAN )); then
        # X: il controllo c'e' stato ma non ha campioni
        # (zip veloce, restic veloce): dire "non eseguito" era falso.
        printf 'Barra controllo: eseguito · %s (misure non campionate)\n' "${QUELO_RS_CTRL_MSG:-ok}"
      else
        printf 'Barra controllo: non eseguito (nessun controllo in questo job)\n'
      fi
    fi
    if [[ "${QUELO_RS_DST_PREEXISTED:-0}" -eq 1 ]]; then
      if [[ "${QUELO_RS_DST_OVERWRITE:-0}" -eq 1 ]]; then
        printf 'Destinazione: ESISTEVA GIA - scelta SOVRASCRIVI (svuotata).\n'
      else
        printf 'Destinazione: ESISTEVA GIA - scelta AGGIORNA (contenuto mantenuto).\n'
      fi
    else
      printf 'Destinazione: creata da questo job (non esisteva).\n'
    fi
    if [[ "${QUELO_RS_SKIPPED_ALL:-0}" -eq 1 ]]; then
      printf 'File saltati perche gia presenti e identici: %s (%s byte)\n' \
        "${n_skipped:-0}" "${b_skipped:-0}"
    fi
    printf 'Durata totale: %ss · controllo %ss\n' "${t_tot}" "${t_ctrl}"
    if [[ -s "${QUELO_RS_MOUNT_LOG:-/tmp/quelo-rs-mount.log}" ]]; then
      printf '\n--- mount/umount ---\n'
      cat "${QUELO_RS_MOUNT_LOG}" 2>/dev/null || true
    fi
    if [[ -f /tmp/quelo-rs-job.out ]]; then
      printf '\n--- %s restore ---\n' "${eng}"
      tail -n 80 /tmp/quelo-rs-job.out 2>/dev/null || true
    fi
    if [[ -s /tmp/quelo-rs-snap.err ]]; then
      printf '\n--- restic snapshots ---\n'
      cat /tmp/quelo-rs-snap.err 2>/dev/null || true
    fi
    if [[ -f "${QUELO_RS_CTRL_LOG}" ]]; then
      printf '\n--- Controllo destinazione ---\n'
      cat "${QUELO_RS_CTRL_LOG}" 2>/dev/null || true
    fi
    if ((ctrl_live)); then
      printf '\n--- Controllo: campioni (%s) ---\n' "${#QUELO_RS_CTRL_SAMPLES[@]}"
      printf '%s\n' "${QUELO_RS_CTRL_SAMPLES[@]}"
    fi
  } >"${logf}" 2>/dev/null || return 1
  QUELO_RS_JOB_LOG="${logf}"
}

quelo_rs_send_notify_mail() {
  local to="${QUELO_RS_MAIL_TO}" subject body html msgfile rc errs
  local can_attach=0
  local -a att=()
  if [[ -z "${to}" ]]; then
    quelo_job_log_mail_note "${QUELO_RS_JOB_LOG}" "non richiesta (nessun destinatario)"
    return 0
  fi
  [[ "${QUELO_RS_MAIL_SENT:-0}" -eq 1 ]] && return 0
  if ! command -v msmtp >/dev/null 2>&1; then
    QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }${T_BK_MAIL_NO_MSMTP:-Mail: msmtp assente}"
    quelo_job_log_mail_note "${QUELO_RS_JOB_LOG}" "FALLITA: msmtp assente"
    return 1
  fi
  if ! command -v quelo_email_load >/dev/null 2>&1; then
    QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }${T_BK_MAIL_NO_LIB:-Mail: lib email assente}"
    quelo_job_log_mail_note "${QUELO_RS_JOB_LOG}" "FALLITA: lib email assente"
    return 1
  fi
  quelo_email_load 2>/dev/null || true
  if ! quelo_email_is_configured 2>/dev/null; then
    QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }${T_BK_MAIL_NO_CFG:-Mail: configura email in RETE}"
    quelo_job_log_mail_note "${QUELO_RS_JOB_LOG}" "FALLITA: email non configurata in RETE"
    return 1
  fi
  quelo_email_write_msmtprc "$(quelo_profile_session_get 2>/dev/null || true)" 2>/dev/null || true
  if [[ -z "${QUELO_RS_JOB_LOG}" ]]; then
    quelo_rs_write_job_log 0 0 0 0 0 0 || true
  fi
  [[ -n "${QUELO_RS_REPORT}" ]] || quelo_rs_compose_report 0 0 0 0 0 0
  [[ -n "${QUELO_RS_JOB_LOG}" && -f "${QUELO_RS_JOB_LOG}" ]] && att+=("${QUELO_RS_JOB_LOG}")
  if [[ -n "${QUELO_RS_ABORT_LOG}" && -f "${QUELO_RS_ABORT_LOG}" ]]; then
    att+=("${QUELO_RS_ABORT_LOG}")
  fi
  command -v base64 >/dev/null 2>&1 && ((${#att[@]} > 0)) && can_attach=1
  errs="$(quelo_rs_errs_now)"
  subject="$(quelo_fmt "${T_RS_MAIL_SUBJ:-Quelo RESTORE @E@: @D@}" "E=$(quelo_rs_esito_label)" "D=${QUELO_RS_JOB_DIRNAME}")"
  if [[ "${QUELO_RS_LAST_ESITO}" == "ERRORE" ]]; then
    if [[ "${errs}" == "1" ]]; then
      subject+="${T_RS_MAIL_ERR1:- · 1 errore}"
    else
      subject+="$(quelo_fmt "${T_RS_MAIL_ERRN:- · @N@ errori}" "N=${errs}")"
    fi
  fi
  body="${QUELO_RS_REPORT}
"
  if ((can_attach == 1)); then
    body+="
$(quelo_fmt "${T_RS_MAIL_ATT:----> vedi log allegato (@L@)}" "L=${att[0]##*/}")"
    ((${#att[@]} > 1)) && body+="
$(quelo_fmt "${T_RS_MAIL_ATT2:-     in allegato anche @L@}" "L=${att[1]##*/}")"
  elif [[ -n "${QUELO_RS_JOB_LOG}" ]]; then
    body+="
$(quelo_fmt "${T_RS_MAIL_NOATT:----> log non allegabile su questo sistema: @L@}" "L=${QUELO_RS_JOB_LOG}")"
  else
    body+="
${T_RS_MAIL_NOLOG:----> nessun log scritto (destinazione non scrivibile?)}"
  fi
  body+="
"
  msgfile="$(mktemp /tmp/quelo-rs-mail.XXXXXX)" || return 1
  html="$(quelo_email_report_html "RESTORE" "${QUELO_RS_JOB_DIRNAME}" \
    "${QUELO_RS_LAST_ESITO}" "${body}" 2>/dev/null || true)"
  if ((can_attach == 1)); then
    quelo_email_compose "${msgfile}" "${to}" "${subject}" "${body}" "${html}" "${att[@]}"
  else
    quelo_email_compose "${msgfile}" "${to}" "${subject}" "${body}" "${html}"
  fi || {
    rm -f "${msgfile}"
    QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }${T_BK_MAIL_COMP_FAIL:-Mail: composizione fallita}"
    quelo_job_log_mail_note "${QUELO_RS_JOB_LOG}" "FALLITA: composizione del messaggio"
    return 1
  }
  msmtp --read-envelope-from -t <"${msgfile}"
  rc=$?
  rm -f "${msgfile}"
  if [[ "${rc}" -eq 0 ]]; then
    QUELO_RS_MAIL_SENT=1
    QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }$(quelo_fmt "${T_BK_MAIL_SENT:-Mail inviata a @TO@}" "TO=${to}")"
    quelo_job_log_mail_note "${QUELO_RS_JOB_LOG}" "inviata a ${to}"
  else
    QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }$(quelo_fmt "${T_BK_MAIL_FAIL:-Mail FALLITA (rc=@RC@)}" "RC=${rc}")"
    quelo_job_log_mail_note "${QUELO_RS_JOB_LOG}" "FALLITA (rc=${rc}) · a ${to}"
  fi
  return "${rc}"
}

quelo_rs_job_fail_early() {
  QUELO_RS_MSG="$1"
  QUELO_RS_MSG_OK=0
  QUELO_RS_LAST_ESITO="ERRORE"
  QUELO_RS_LAST_DETAIL="${2:-$1}"
  QUELO_RS_ERR_HINT="${1}"
  quelo_rs_send_notify_mail || true
}

# Stima peso dello snapshot latest (restore-size). 0 se restic non risponde.
quelo_rs_snap_bytes() {
  python3 -c 'import json,sys
raw=sys.stdin.read().strip()
size=0

def take(o):
    global size
    if not isinstance(o, dict):
        return
    v=o.get("total_size")
    if v is None:
        return
    try:
        size=int(v)
    except Exception:
        try:
            size=int(float(v))
        except Exception:
            pass

try:
    take(json.loads(raw))
except Exception:
    for line in raw.splitlines():
        line=line.strip()
        if not line:
            continue
        try:
            take(json.loads(line))
        except Exception:
            pass
print(size)
'
}

# --- progresso di scrittura REALE ------------------------------------------
# restic dichiara scritto un byte appena il kernel lo accetta, cioe' quando e'
# ancora in RAM: la sua percentuale arriva al 100% in tre secondi anche con
# gigabyte da posare. Quello che il disco ha davvero accettato lo conta il
# kernel in /sys/block/<disco>/stat (campo 7, settori scritti da 512 byte).

# Disco fisico sotto la cartella di destinazione, o niente se non c'e' un
# device a blocchi (rete, mapper): in quel caso si misura col filesystem.
quelo_rs_dest_disk() {
  local path="$1" src name
  src="$(findmnt -n -o SOURCE --target "${path}" 2>/dev/null | head -1)"
  [[ -n "${src}" ]] || return 1
  src="${src%%\[*}"
  [[ -b "${src}" ]] || return 1
  name="$(lsblk -ndno PKNAME "${src}" 2>/dev/null | head -1)"
  # Senza PKNAME il nome stesso puo' essere il disco: ripiega su NAME.
  [[ -n "${name}" ]] || name="$(lsblk -ndno NAME "${src}" 2>/dev/null | head -1)"
  # Ultimo ripiego: risali l'albero dei device e prendi la radice.
  [[ -n "${name}" ]] || name="$(lsblk -sndo NAME "${src}" 2>/dev/null | tail -1)"
  [[ -n "${name}" ]] || return 1
  [[ -r "/sys/block/${name}/stat" ]] || return 1
  printf '%s' "${name}"
}

quelo_rs_disk_wsect() {
  local disk="$1" v
  v="$(awk '{print $7}' "/sys/block/${disk}/stat" 2>/dev/null)"
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  printf '%s' "${v}"
}

# Occupato del filesystem di destinazione (KiB): ripiego quando manca il disco.
quelo_rs_fs_used_kib() {
  local path="$1" v
  v="$(df -Pk "${path}" 2>/dev/null | awk 'NR==2{print $3}')"
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  printf '%s' "${v}"
}

QUELO_RS_W_DISK=""
QUELO_RS_W_SECT0=0
QUELO_RS_W_KIB0=0
QUELO_RS_W_PATH=""

quelo_rs_written_start() {
  local path="$1" v
  QUELO_RS_W_PATH="${path}"
  QUELO_RS_W_DISK=""
  QUELO_RS_W_SECT0=0
  QUELO_RS_W_KIB0=0
  if QUELO_RS_W_DISK="$(quelo_rs_dest_disk "${path}")" && [[ -n "${QUELO_RS_W_DISK}" ]]; then
    v="$(quelo_rs_disk_wsect "${QUELO_RS_W_DISK}")" && QUELO_RS_W_SECT0="${v}"
    return 0
  fi
  QUELO_RS_W_DISK=""
  v="$(quelo_rs_fs_used_kib "${path}")" && QUELO_RS_W_KIB0="${v}"
  return 0
}

# Byte davvero posati sulla destinazione da quando e' partito il job.
# Vuoto se non si riesce a misurare: chi chiama tiene il dato di restic.
quelo_rs_written_now() {
  local v
  if [[ -n "${QUELO_RS_W_DISK}" ]]; then
    v="$(quelo_rs_disk_wsect "${QUELO_RS_W_DISK}")" || return 1
    ((v < QUELO_RS_W_SECT0)) && return 1
    printf '%s' $(((v - QUELO_RS_W_SECT0) * 512))
    return 0
  fi
  [[ -n "${QUELO_RS_W_PATH}" ]] || return 1
  v="$(quelo_rs_fs_used_kib "${QUELO_RS_W_PATH}")" || return 1
  ((v < QUELO_RS_W_KIB0)) && return 1
  printf '%s' $(((v - QUELO_RS_W_KIB0) * 1024))
}

# --- letture dal disco (fase Controllo: verifica del contenuto) --------------
# restic con --dry-run NON dichiara i byte: nel log sono arrivate 27
# righe "status" in 1041 s con solo percent_done=0 e total_files=6, e le righe
# verbose (con size) tutte alla fine. Il lavoro vero lo conta il kernel: settori
# LETTI (campo 3 di /sys/block/<disco>/stat).
quelo_rs_disk_rsect() {
  local disk="$1" v
  v="$(awk '{print $3}' "/sys/block/${disk}/stat" 2>/dev/null)"
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  printf '%s' "${v}"
}

QUELO_RS_R_DISK=""       # disco del repo
QUELO_RS_R_SECT0=0
QUELO_RS_RD_DISK=""      # disco della destinazione
QUELO_RS_RD_SECT0=0
QUELO_RS_R_T0=0

quelo_rs_reads_start() {
  local repo="$1" dest="$2" v
  QUELO_RS_R_DISK=""
  QUELO_RS_R_SECT0=0
  QUELO_RS_RD_DISK=""
  QUELO_RS_RD_SECT0=0
  QUELO_RS_R_T0="$(quelo_date +%s 2>/dev/null || date +%s)"
  [[ "${QUELO_RS_R_T0}" =~ ^[0-9]+$ ]] || QUELO_RS_R_T0=0
  if QUELO_RS_R_DISK="$(quelo_rs_dest_disk "${repo}" 2>/dev/null)" && [[ -n "${QUELO_RS_R_DISK}" ]]; then
    v="$(quelo_rs_disk_rsect "${QUELO_RS_R_DISK}" 2>/dev/null)" && QUELO_RS_R_SECT0="${v}"
  else
    QUELO_RS_R_DISK=""
  fi
  if QUELO_RS_RD_DISK="$(quelo_rs_dest_disk "${dest}" 2>/dev/null)" && [[ -n "${QUELO_RS_RD_DISK}" ]]; then
    v="$(quelo_rs_disk_rsect "${QUELO_RS_RD_DISK}" 2>/dev/null)" && QUELO_RS_RD_SECT0="${v}"
  else
    QUELO_RS_RD_DISK=""
  fi
  return 0
}

# Byte letti dai due dischi da quando e' partita la fase: il MASSIMO dei due,
# perche' non sappiamo a priori da quale restic legge.
quelo_rs_reads_now() {
  local v best=0 d
  if [[ -n "${QUELO_RS_R_DISK}" ]]; then
    v="$(quelo_rs_disk_rsect "${QUELO_RS_R_DISK}" 2>/dev/null)" || v=""
    if [[ "${v}" =~ ^[0-9]+$ ]] && ((v >= QUELO_RS_R_SECT0)); then
      d=$(((v - QUELO_RS_R_SECT0) * 512))
      ((d > best)) && best="${d}"
    fi
  fi
  if [[ -n "${QUELO_RS_RD_DISK}" && "${QUELO_RS_RD_DISK}" != "${QUELO_RS_R_DISK}" ]]; then
    v="$(quelo_rs_disk_rsect "${QUELO_RS_RD_DISK}" 2>/dev/null)" || v=""
    if [[ "${v}" =~ ^[0-9]+$ ]] && ((v >= QUELO_RS_RD_SECT0)); then
      d=$(((v - QUELO_RS_RD_SECT0) * 512))
      ((d > best)) && best="${d}"
    fi
  fi
  printf '%s' "${best}"
}

# Percentuale (0..10000) della barra "${T_BK_LBL_WRITE:-Scrittura}": SOLO dai BYTE.
# La percentuale di restic NON si usa: nel restore è calcolata sui FILE, e
# sull'ultimo file grande arriva a 100% mentre i byte sono ancora all'80%
# (la barra correva avanti e il blocco "non arretra" la teneva lì).
# $1 = byte posati sul disco (vuoto = non misurabile)
# $2 = byte dichiarati da restic (vuoto = non disponibile)
# $3 = totale del disco (src_tot)   $4 = totale di restic (tb)
# Stampa vuoto se mancano entrambi: il chiamante tiene la barra ferma.
quelo_rs_write_bar_pct() {
  local wrote="${1:-}" bd="${2:-}" tot="${3:-0}" tb="${4:-0}"
  local dp_w="" dp_r=""
  if [[ "${wrote}" =~ ^[0-9]+$ ]] && (( tot > 0 )); then
    dp_w=$(( wrote * 10000 / tot ))
    (( dp_w > 10000 )) && dp_w=10000
  fi
  if [[ "${bd}" =~ ^[0-9]+$ ]] && (( tb > 0 )); then
    dp_r=$(( bd * 10000 / tb ))
    (( dp_r > 10000 )) && dp_r=10000
  fi
  if [[ -n "${dp_w}" && -n "${dp_r}" ]]; then
    if (( dp_r < dp_w )); then printf '%s' "${dp_r}"; else printf '%s' "${dp_w}"; fi
  elif [[ -n "${dp_w}" ]]; then
    printf '%s' "${dp_w}"
  elif [[ -n "${dp_r}" ]]; then
    printf '%s' "${dp_r}"
  fi
  return 0
}

# Il minore fra quello che dice restic e quello che il disco ha accettato:
# il disco impedisce alla barra di correre avanti, restic le impedisce di
# sballare oltre il totale quando il filesystem scrive anche i suoi metadati.
# $1=pct restic 0-10000  $2=byte sul disco (vuoto = non misurato)  $3=totale
quelo_rs_write_pct() {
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

# Controllo del contenuto: voci viste sul totale dello snapshot. In dry-run
# "files_restored" sono le cartelle che restic rifarebbe, non file scritti:
# come percentuale di un controllo non vogliono dire niente da sole.

# Annota nel log del job un evento di mount/umount: cosi' se l'umount
# fallisce di nuovo la causa e' scritta li', senza doverla cercare nel
# journal o nei log di sistema.
# Uso: quelo_rs_log_mount_event <azione> <ruolo> <mountpoint> <rc> <errore>
quelo_rs_log_mount_event() {
  local azione="$1" ruolo="$2" mp="$3" rc="$4" err="$5"
  local line dev fstype
  dev="$(findmnt -no SOURCE "${mp}" 2>/dev/null || true)"
  fstype="$(findmnt -no FSTYPE "${mp}" 2>/dev/null || true)"
  line="[mount-log] ${azione} ${ruolo} ${mp}"
  [[ -n "${dev}" ]] && line="${line} dev=${dev}"
  [[ -n "${fstype}" ]] && line="${line} fs=${fstype}"
  if [[ "${rc}" -eq 0 ]]; then
    line="${line} esito=OK"
  else
    line="${line} esito=FALLITO motivo=${err:-ignoto}"
  fi
  printf '%s\n' "${line}" >>"${QUELO_RS_MOUNT_LOG:-/tmp/quelo-rs-mount.log}" 2>/dev/null || true
}

# Cosa ha visto DAVVERO la pagina quando elenca una cartella.
# Prima non restava traccia: un elenco vuoto non si poteva distinguere da una
# cartella non ancora montata, e dopo non c'era niente da leggere. Scrive nel
# journal (finisce in journal-full.txt del bundle QUELO-DATA) e, quando c'e',
# anche nel log del job. Non tocca la schermata.
# Uso: quelo_rs_log_listing <modo> <cartella> <esiste 0|1> <voci> <avail> <off> <max>
quelo_rs_log_listing() {
  local modo="$1" dir="$2" esiste="$3" voci="$4" avail="$5" off="$6" max="$7"
  local line
  line="[lista] modo=${modo} cartella=${dir:-<vuota>} esiste=${esiste} voci=${voci} righe_libere=${avail} finestra=${max} off=${off}"
  logger -t quelo-restore "${line}" 2>/dev/null || true
  # set -u: QUELO_RS_MOUNT_LOG esiste solo quando il job e' partito. Senza il
  # :- questa riga UCCIDEVA la TUI (tornava al menu) appena si apriva una lista.
  [[ -n "${QUELO_RS_MOUNT_LOG:-}" ]] && printf '%s\n' "${line}" >>"${QUELO_RS_MOUNT_LOG}" 2>/dev/null
  return 0
}

# Quanti file e quanti byte restic ha SALTATO perche' gia' presenti e identici.
# Dal summary JSON del job finito. Stampa: "<file_skip> <byte_skip>".
quelo_rs_skip_summary() {
  python3 -c 'import json,sys
p=sys.argv[1]
fs=bs=0
try:
    for line in open(p,"r",errors="replace"):
        line=line.strip()
        if not line or line[0]!="{":
            continue
        try:
            o=json.loads(line)
        except Exception:
            continue
        if o.get("message_type")!="summary":
            continue
        try:
            fs=int(o.get("files_skipped") or 0)
        except Exception:
            fs=0
        try:
            bs=int(o.get("bytes_skipped") or 0)
        except Exception:
            bs=0
except OSError:
    pass
print(fs,bs)
' "$1"
}

# Restore verso FAT/exFAT: il filesystem non ha il concetto di proprietario.
# restic gira come root, tenta lchown su ogni voce, incassa EPERM e chiude con
# rc=1 anche quando i byte sono stati scritti tutti. Questo test riconosce
# ESATTAMENTE quel caso e nient'altro: almeno un errore, TUTTI gli errori sono
# lchown "... operation not permitted", il numero dichiarato da restic
# ("There were N errors") coincide con le righe d'errore viste, e il summary
# dice byte ripristinati = byte totali. Se manca una sola condizione resta un
# errore vero.
# Uso: quelo_rs_only_owner_errors <file-json-del-job>   (rc=0 = solo proprieta')
quelo_rs_only_owner_errors() {  python3 -c 'import json,sys,re
p=sys.argv[1]
nerr=0
nbad=0
declared=None
summary=None
try:
    f=open(p,"r",errors="replace")
except OSError:
    raise SystemExit(1)
with f:
    for line in f:
        line=line.strip()
        if not line or line[0]!="{":
            continue
        try:
            o=json.loads(line)
        except Exception:
            continue
        mt=o.get("message_type")
        if mt=="error":
            nerr+=1
            msg=str((o.get("error") or {}).get("message") or "")
            if not (msg.startswith("lchown ") and msg.endswith(": operation not permitted")):
                nbad+=1
        elif mt=="exit_error":
            mm=re.search(r"There were ([0-9]+) errors",str(o.get("message") or ""))
            if mm:
                declared=int(mm.group(1))
        elif mt=="summary":
            if "bytes_restored" in o and "total_bytes" in o:
                summary=o
if nerr<1 or nbad!=0:
    raise SystemExit(1)
if declared is None or declared!=nerr:
    raise SystemExit(1)
if summary is None:
    raise SystemExit(1)
try:
    br=int(summary.get("bytes_restored") or 0)
    tb=int(summary.get("total_bytes") or 0)
    fr=int(summary.get("files_restored") or 0)
except Exception:
    raise SystemExit(1)
if tb<1 or br!=tb or fr<1:
    raise SystemExit(1)
raise SystemExit(0)
' "$1"
}

# Conta le voci reali di "restic ls --json latest". E' il totale dello snapshot
# intero, noto subito e non stimato: e' quello che serve alla barra Controllo
# per non riempirsi a vuoto e poi tornare indietro.
quelo_rs_ls_count() {  python3 -c 'import json,sys
n=0
try:
    with open(sys.argv[1],"r",errors="replace") as f:
        for line in f:
            line=line.strip()
            if not line or line[0]!="{":
                continue
            try:
                o=json.loads(line)
            except Exception:
                continue
            if not isinstance(o,dict):
                continue
            if o.get("struct_type")=="node" and o.get("type")=="file":
                n+=1
except OSError:
    pass
print(n)
' "$1"
}

quelo_rs_ctrl_progress_line() {  python3 -c 'import json,sys,os
path=sys.argv[1]
last={}
nv=0
try:
    with open(path,"r",errors="replace") as f:
        for line in f:
            line=line.strip()
            if not line or line[0]!="{":
                continue
            try:
                o=json.loads(line)
            except Exception:
                continue
            mt=o.get("message_type")
            if mt in ("status","summary"):
                last=o
            elif mt=="verbose_status":
                # Il dry-run emette una riga per voce confrontata: e" il metro
                # reale e cresce, al contrario di percent_done che e" una stima.
                nv+=1
except OSError:
    pass

def n(*keys):
    for k in keys:
        v=last.get(k)
        if v is None:
            continue
        try:
            return int(v)
        except Exception:
            try:
                return int(float(v))
            except Exception:
                pass
    return 0

tf=n("total_files")
tb=n("total_bytes")
fd=n("files_restored","files_done")+n("files_skipped")
bd=n("bytes_restored","bytes_done")+n("bytes_skipped")
if nv > fd:
    fd = nv

def leggi_max():
    try:
        v=open(path+".prog","r").read().split()
        return int(v[0]), int(v[1]), int(v[2])
    except Exception:
        return 0, 0, 0
def scrivi_max(a, b, c):
    try:
        with open(path+".prog","w") as fh:
            fh.write("%d %d %d\n" % (a, b, c))
    except OSError:
        pass

pct_max, fd_max, bd_max = leggi_max()
if fd > fd_max:
    fd_max = fd
if bd > bd_max:
    bd_max = bd

pct=0
if tb > 0 and bd_max > 0:
    pct = bd_max * 10000 // tb
elif tf > 0:
    pct = fd_max * 10000 // tf
elif nv > 0:
    pct = 0
pct = min(10000, pct)
if pct < pct_max:
    pct = pct_max
scrivi_max(pct, fd_max, bd_max)
print(pct, fd_max, tf if tf > fd_max else fd_max, bd_max, tb)
' "$1"
}

# Le due fasi del Controllo usano la stessa riga e devono salire una volta
# sola. L.ordine reale e.: prima "contenuto" (dry-run), poi "nomi e pesi"
# (restic ls): la prima occupa 0-7000, la seconda 7000-10000 ripartendo da dove
# e. arrivata la prima, cosi. la barra non torna mai a zero.
# Col livello "veloce" la fase contenuto non esiste: nomi e pesi va da sola
# a 100.
quelo_rs_ctrl_weighted_pct() {
  local fase="$1" pct="$2" base="${3:-}" quota=7000
  [[ "${pct}" =~ ^[0-9]+$ ]] || pct=0
  ((pct > 10000)) && pct=10000
  [[ "${QUELO_RS_CTRL_LVL}" == "completo" ]] || quota=10000
  case "${fase}" in
    contenuto) printf '%s' "$((pct * quota / 10000))" ;;
    nomi)
      # Non riparte da zero: parte da dove e' arrivata la fase contenuto.
      [[ "${base}" =~ ^[0-9]+$ ]] || base=7000
      printf '%s' "$((base + pct * (10000 - base) / 10000))"
      ;;
    *) printf '%s' "${pct}" ;;
  esac
}

screen_restore() {
  local sel=0 nsel=0 key r col mark i line fi prc out free need pct_b
  local rb pct_r ctrl_tot nowt el
  local n_ctrl_tot=0 ctrl_base_k=0
  local pend_fi="" pend_idx=0 pend_val="" field_row0=0 mail_exit="" mail_old="" tgt="" prev="" hpend=0 hdest field_step=1
  local QUELO_RS_REPAINT=0 QUELO_RS_PREV_SEL="" QUELO_RS_MSG_ROW=0
  # Geometria della lista: la registra quelo_rs_draw, la usa il ridisegno
  # mirato delle frecce (quelo_rs_list_paint).
  local QUELO_RS_EXP_TITLE_BASE="" QUELO_RS_EXP_TITLE_ROW=0 QUELO_RS_EXP_FIRST_ROW=0
  local QUELO_RS_EXP_AVAIL=0 QUELO_RS_EXP_OFF=0 QUELO_RS_PREV_SUB=0
  # Riga della didascalia sotto il titolo (per ridipingerla quando cambia il motore).
  local cap_row=0
  local -a fields=() expand_items=() expand_vals=()

  # MODELLO in testa, poi la lista si adatta al motore scelto, come la BACKUP.
  # restic = flusso storico, invariato. rsync/tar.gz/zip = attivi.
  quelo_rs_fields_build() {
    if [[ "${QUELO_RS_MODELLO}" != "restic" ]]; then
      fields=(
        "MODELLO"
        "SORGENTE"
        "DESTINAZIONE RESTORE"
        "CONTROLLO"
        "AVVISO_MAIL"
        "AVVIA"
      )
    else
      # restic: MODELLO in testa, come nella BACKUP. L'handler e il render
      # usano il NOME della voce (fields[sel]), non l'indice: l'ordine
      # storico non e' piu' un vincolo.
      fields=(
        "MODELLO"
        "BACKUP DA USARE"
        "DESTINAZIONE RESTORE"
        "CONTROLLO"
        "AVVISO_MAIL"
        "AVVIA"
      )
    fi
    nsel=${#fields[@]}
  }

  QUELO_RS_MODELLO="restic"
  quelo_rs_fields_build
  QUELO_RS_MODE="idle"
  QUELO_RS_SUB=0

  quelo_rs_mode_idle() {
    QUELO_RS_MODE="idle"
    QUELO_RS_SUB=0
    expand_items=()
    expand_vals=()
  }

  # --- Scelte con ←/→: valore "pendente", applicato spostandosi con ↑/↓ ---
  quelo_rs_choice_mode() {
    case "$1" in
      MODELLO) printf 'opt_modello' ;;
      CONTROLLO) printf 'opt_ctrl' ;;
      *) return 1 ;;
    esac
  }

  quelo_rs_choice_cur() {
    case "$1" in
      MODELLO) printf '%s' "${QUELO_RS_MOTORE}" ;;
      CONTROLLO)
        if [[ "${QUELO_RS_CTRL}" == "senza" ]]; then
          printf 'senza'
        else
          printf '%s' "${QUELO_RS_CTRL_LVL:-veloce}"
        fi
        ;;
    esac
  }

  quelo_rs_choice_label() {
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
          senza) printf '%s' "${T_RS_CTRL_NONE:-Senza controllo}" ;;
          veloce) printf '%s' "${T_RS_CTRL_FAST:-Controllo · Veloce}" ;;
          completo) printf '%s' "${T_RS_CTRL_FULL:-Controllo · Completo}" ;;
          *) printf 'Con controllo' ;;
        esac
        ;;
    esac
  }

  # Testo da mostrare: pendente se c'è, con « » sulla riga selezionata.
  quelo_rs_choice_disp() {
    local fi="$1" lbl="$2" v
    if [[ "${pend_fi}" == "${fi}" && -n "${pend_val}" ]]; then
      v="$(quelo_rs_choice_label "${fi}" "${pend_val}")"
    else
      v="${lbl}"
    fi
    if [[ "${QUELO_RS_MODE}" == "idle" && -n "${fields[sel]:-}" && "${fields[sel]}" == "${fi}" ]]; then
      v="« ${v} »"
    fi
    printf '%s' "${v}"
  }

  # Carica le opzioni del campo senza toccare lo stato della pagina.
  quelo_rs_choice_load() {
    local m sm sv
    m="$(quelo_rs_choice_mode "$1")" || return 1
    sm="${QUELO_RS_MODE}"
    sv="${QUELO_RS_SUB}"
    QUELO_RS_MODE="${m}"
    if ! quelo_rs_expand_load; then
      QUELO_RS_MODE="${sm}"
      QUELO_RS_SUB="${sv}"
      return 1
    fi
    QUELO_RS_MODE="${sm}"
    QUELO_RS_SUB="${sv}"
    return 0
  }

  quelo_rs_choice_cycle() {
    local dir="$1" fi cur i n idx=-1
    fi="${fields[sel]}"
    quelo_rs_choice_load "${fi}" || return 0
    n=${#expand_vals[@]}
    ((n > 0)) || return 0
    if [[ "${pend_fi}" == "${fi}" && -n "${pend_val}" ]]; then
      cur="${pend_val}"
    else
      cur="$(quelo_rs_choice_cur "${fi}")"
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
    if [[ "${expand_vals[idx]}" == "$(quelo_rs_choice_cur "${fi}")" ]]; then
      # Tornato al valore già attivo: niente pendente (evita reset inutili).
      pend_fi=""
      pend_idx=0
      pend_val=""
      QUELO_RS_MSG=""
      return 0
    fi
    pend_fi="${fi}"
    pend_idx="${idx}"
    pend_val="${expand_vals[idx]}"
    QUELO_RS_MSG=""
  }

  # Applica il pendente con la STESSA funzione che usa Invio da sempre.
  # 0 = applicato e si resta in pagina; 1 = si è aperta una sottopagina.
  quelo_rs_choice_accept() {
    local m
    [[ -n "${pend_fi}" ]] || return 0
    m="$(quelo_rs_choice_mode "${pend_fi}")" || { pend_fi=""; pend_val=""; return 0; }
    QUELO_RS_MODE="${m}"
    if quelo_rs_expand_load; then
      QUELO_RS_SUB="${pend_idx}"
      ((QUELO_RS_SUB >= ${#expand_items[@]})) && QUELO_RS_SUB=$((${#expand_items[@]} - 1))
      ((QUELO_RS_SUB < 0)) && QUELO_RS_SUB=0
      quelo_rs_expand_enter
    else
      QUELO_RS_MODE="idle"
    fi
    pend_fi=""
    pend_idx=0
    pend_val=""
    quelo_rs_fields_build
    ((sel >= nsel)) && sel=$((nsel - 1))
    ((sel < 0)) && sel=0
    [[ "${QUELO_RS_MODE}" == "idle" ]] && return 0
    return 1
  }

  # --- AVVISO MAIL: digitazione direttamente in riga ---
  quelo_rs_is_text_key() {
    [[ "$1" == $'\177' || "$1" == $'\b' ]] && return 0
    [[ "${#1}" -eq 1 && "$1" =~ ^[[:print:]]$ ]] && return 0
    return 1
  }

  quelo_rs_mail_apply_key() {
    local k="$1"
    if [[ "${k}" == $'\177' || "${k}" == $'\b' ]]; then
      QUELO_RS_MAIL_TO="${QUELO_RS_MAIL_TO%?}"
      return 0
    fi
    if [[ "${#k}" -eq 1 && "${k}" =~ ^[[:print:]]$ ]]; then
      ((${#QUELO_RS_MAIL_TO} < 64)) || return 1
      QUELO_RS_MAIL_TO+="${k}"
      return 0
    fi
    return 1
  }

  quelo_rs_mail_commit() {
    local v="${QUELO_RS_MAIL_TO}"
    v="${v#"${v%%[![:space:]]*}"}"
    v="${v%"${v##*[![:space:]]}"}"
    QUELO_RS_MAIL_TO="${v}"
    # Se un indirizzo c e, la @ e obbligatoria (come in CLONE e PARTIZIONA).
    [[ -z "${v}" || "${v}" == *@* ]] && return 0
    return 1
  }

  # Ridisegna SOLO la riga AVVISO MAIL (niente refresh della pagina).
  quelo_rs_mail_paint() {
    local row line col maxcol
    row=$((field_row0 + sel * field_step))
    ((row > 0)) || return 0
    line=$(printf ' >    %s          %s_' "${T_RS_F_MAIL:-AVVISO MAIL}" "${QUELO_RS_MAIL_TO}")
    quelo_put_line_raw "${row}" "${C_MENU_SEL}" "${line:0:${MENU_WIDTH}}"
    col=$((MENU_COL + ${#line} - 1))
    maxcol=$((MENU_COL + $(quelo_menu_line_width) - 1))
    ((col > maxcol)) && col="${maxcol}"
    quelo_cup "${row}" "${col}"
  }

  # Loop di digitazione: ↑/↓ applica e torna al loop principale; ESC/M scarta.
  quelo_rs_mail_edit() {
    local k
    mail_old="${QUELO_RS_MAIL_TO}"
    quelo_rs_mail_apply_key "$1" || true
    quelo_rs_mail_paint
    while true; do
      k="$(quelo_read_key 2>/dev/null || true)"
      [[ -n "${k}" ]] || continue
      case "${k}" in
        up|down)
          if ! quelo_rs_mail_commit; then
            quelo_put_line_raw "$(quelo_status_row)" "${C_ALARM}" "${T_RS_MAIL_BAD:-Indirizzo non valido: serve la @.}"
            quelo_rs_mail_paint
            continue
          fi
          mail_exit="${k}"
          return 0
          ;;
        esc)
          QUELO_RS_MAIL_TO="${mail_old}"
          quelo_rs_mail_paint
          mail_exit="esc"
          return 0
          ;;
        enter)
          if ! quelo_rs_mail_commit; then
            quelo_put_line_raw "$(quelo_status_row)" "${C_ALARM}" "${T_RS_MAIL_BAD:-Indirizzo non valido: serve la @.}"
            quelo_rs_mail_paint
            continue
          fi
          mail_exit="enter"
          return 0
          ;;
        *) quelo_rs_mail_apply_key "${k}" && quelo_rs_mail_paint ;;
      esac
    done
  }

  quelo_rs_start_path() {
    QUELO_RS_ROLE="$1"
    QUELO_RS_MODE="kind"
    QUELO_RS_SUB=0
    QUELO_RS_MSG=""
  }

  # Svuota i tasti rimasti nel buffer della TTY. Dopo la navigazione nei
  # sottomenu (e dopo l'Invio che conferma AVVIA) restano byte non letti:
  # il polling del job li leggerebbe come ESC/M e annullerebbe il restore.
  quelo_rs_drain_keys() {
    local k
    while IFS= read -r -n1 -s -t 0.05 k 2>/dev/null; do : ; done
    return 0
  }

  quelo_rs_commit_repo() {
    local full="$1" owned="${2:-0}" n
    if ! quelo_bk_restic_is_repo "${full}"; then
      QUELO_RS_MSG="${T_RS_M_NOTREPO:-Non e un repo restic.}"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    QUELO_RS_REPO="${full}"
    QUELO_RS_REPO_MOUNT="${QUELO_RS_MOUNT}"
    QUELO_RS_REPO_OWNED="${owned}"
    QUELO_RS_PASS_FILE="$(quelo_bk_restic_pass_path "${full}")"
    n="$(quelo_bk_restic_snap_n "${full}")"
    QUELO_RS_REPO_SUMMARY="$(quelo_bk_restic_repo_label "${full}")"
    QUELO_RS_SNAP_PATH=""
    QUELO_RS_ORIG_NAME=""
    if [[ ! -s "${QUELO_RS_PASS_FILE}" ]]; then
      QUELO_RS_MSG="${T_RS_M_NOPASS:-Repo OK, ma manca QUELO-RESTIC.pass.}"
      QUELO_RS_MSG_OK=0
    elif [[ "${n}" == "0" ]]; then
      QUELO_RS_MSG="${T_RS_M_NOSNAP:-Repo senza snapshot.}"
      QUELO_RS_MSG_OK=0
    else
      quelo_rs_load_snap_meta || true
      QUELO_RS_MSG="${T_RS_M_LASTSNAP:-Backup da usare: ultimo snapshot.}"
      QUELO_RS_MSG_OK=1
    fi
    if [[ -n "${QUELO_RS_DST}" ]]; then
      if quelo_bk_path_inside "${QUELO_RS_DST}" "${QUELO_RS_REPO}"; then
        QUELO_RS_MSG="${T_RS_M_DST_IN_REPO:-DESTINAZIONE sta nel repo: riscegli DESTINAZIONE.}"
        QUELO_RS_MSG_OK=0
        QUELO_RS_DST=""
        QUELO_RS_DST_SUMMARY=""
      fi
    fi
    quelo_rs_mode_idle
    return 0
  }

  # «+ Crea cartella qui…» (solo DESTINAZIONE): crea la cartella nella posizione
  # corrente e ci entra, così poi la si sceglie con «(questa cartella)».
  # Serve a ripristinare in una cartella nuova quando due backup hanno lo stesso
  # nome originale, senza dover passare dal «Sovrascrivi».
  # Nome sanificato; se esiste già → rifiutato; non tocca niente altro.
  quelo_rs_newdir_make() {
    local raw="$1" san dest
    QUELO_RS_NEWDIR=""
    raw="${raw#"${raw%%[![:space:]]*}"}"
    raw="${raw%"${raw##*[![:space:]]}"}"
    if [[ -z "${raw}" ]]; then
      QUELO_RS_MSG="${T_RS_M_NEWCANCEL:-Creazione annullata.}"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    san="$(quelo_bk_sanitize_basename "${raw}")" || {
      QUELO_RS_MSG="${T_RS_M_NAMEBAD:-Nome non valido.}"
      QUELO_RS_MSG_OK=0
      return 1
    }
    dest="${QUELO_RS_CUR%/}/${san}"
    if [[ -e "${dest}" ]]; then
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_NAME_EXISTS:-Esiste gia @NAME@: scegli un altro nome.}" "NAME=${san}")"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    if ! mkdir -p "${dest}" 2>/dev/null; then
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_MKDIR_KO:-Non riesco a creare @NAME@ qui.}" "NAME=${san}")"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    QUELO_RS_NEWDIR="${dest}"
    QUELO_RS_CUR="${dest}"
    QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_MKDIR_OK:-Cartella @NAME@ creata: premi . per usarla.}" "NAME=${san}")"
    QUELO_RS_MSG_OK=1
    return 0
  }

  # Input del nome sulla stessa pagina (niente sottopagina), come nel BACKUP.
  quelo_rs_newdir_prompt() {
    local pr label col input
    quelo_rs_draw 2>/dev/null || true
    pr="$(quelo_status_row 2>/dev/null || true)"
    [[ "${pr}" =~ ^[0-9]+$ ]] || pr=0
    label="${T_RS_L_NEWDIR:-Scrivi nome cartella: }"
    if (( pr > 0 )); then
      quelo_put_line_raw "${pr}" "${C_YELLOW}" "${label}"
    fi
    quelo_put_legend "${T_RS_L_INPUT:-Invio conferma  ·  vuoto=annulla}"
    quelo_busy_stop
    if (( pr > 0 )); then
      col=$((MENU_COL + ${#label}))
      quelo_cup "${pr}" "${col}"
      quelo_puts "${C_TEXT}"
    fi
    quelo_footer_stop
    # Cursore visibile e lampeggiante mentre si scrive:
    # attira l'attenzione sul campo; sparisce appena confermato.
    [[ -w /sys/class/graphics/fbcon/cursor_blink ]] \
      && printf '1' >/sys/class/graphics/fbcon/cursor_blink 2>/dev/null || true
    printf '\033[?25h' >"${OUT:-/dev/tty1}" 2>/dev/null || true
    quelo_tty_cooked
    IFS= read -r input || input=""
    quelo_tty_raw
    printf '\033[?25l' >"${OUT:-/dev/tty1}" 2>/dev/null || true
    quelo_footer_start
    quelo_puts "${C_RESET}"
    quelo_nav_busy
    quelo_rs_newdir_make "${input}" || true
    QUELO_RS_MODE="dir"
    QUELO_RS_SUB=0
    # Ricarica SUBITO la lista: senza questa, il ridisegno mostrerebbe ancora il
    # contenuto del genitore con CUR già dentro la cartella nuova, e un Su/Giù +
    # Invio confermerebbe una riga stantia (il loop ricarica solo al tasto dopo,
    # e solo se non è Su/Giù). Stesso idioma dei rami `disk`/`part`.
    quelo_rs_expand_load || true
    return 0
  }

  quelo_rs_commit_dst() {
    local full="$1" owned="${2:-0}" out a k
    if quelo_bk_path_forbidden "${full}"; then
      QUELO_RS_MSG="${T_RS_M_PATH_EXCL:-Path escluso.}"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    if [[ -n "${QUELO_RS_REPO}" ]] && quelo_bk_path_inside "${full}" "${QUELO_RS_REPO}"; then
      QUELO_RS_MSG="${T_RS_M_NOTINREPO:-Non si scrive dentro il repo. Scegli unaltra cartella.}"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    if [[ "${QUELO_RS_MODELLO}" == "rsync" && -n "${QUELO_RS_RS_SRC}" ]]; then
      if [[ "${full}" == "${QUELO_RS_RS_SRC}" ]]; then
        QUELO_RS_INPLACE_ROLE="dst"
        QUELO_RS_INPLACE_PATH="${full}"
        QUELO_RS_INPLACE_MOUNT="${QUELO_RS_MOUNT}"
        QUELO_RS_INPLACE_OWNED="${owned}"
        QUELO_RS_MODE="inplace"
        QUELO_RS_SUB=0
        QUELO_RS_MSG=""
        return 0
      fi
      if quelo_bk_path_inside "${full}" "${QUELO_RS_RS_SRC}"; then
        QUELO_RS_MSG="${T_RS_M_DST_IN_SRC:-Destinazione dentro la sorgente: si creerebbe un loop.}"
        QUELO_RS_MSG_OK=0
        return 1
      fi
      if quelo_bk_path_inside "${QUELO_RS_RS_SRC}" "${full}"; then
        QUELO_RS_MSG="${T_RS_M_SRC_IN_DST:-La sorgente sta dentro la destinazione: si creerebbe un loop.}"
        QUELO_RS_MSG_OK=0
        return 1
      fi
    fi
    QUELO_RS_DST="${full}"
    QUELO_RS_DST_MOUNT="${QUELO_RS_MOUNT}"
    QUELO_RS_DST_OWNED="${owned}"
    if [[ -n "${QUELO_RS_REPO}" ]]; then
      out="$(quelo_rs_out_path "${full}")"
      QUELO_RS_DST_SUMMARY="nuova $(basename "${out}") in ${full}"
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_NEWFOLDER:-Restore in cartella nuova: @NAME@}" "NAME=$(basename "${out}")")"
      QUELO_RS_MSG_OK=1
    else
      QUELO_RS_DST_SUMMARY="LOCALE / ${QUELO_RS_DISK} / ${QUELO_RS_PART} / ${full}"
      if [[ "${QUELO_RS_MODELLO}" == "rsync" ]]; then
        a="$(quelo_rs_fs_pair_avviso || true)"
        if [[ -n "${a}" ]]; then
          QUELO_RS_MSG="${a}"
          quelo_rs_fs_pair_kind; k=$?
          [[ "${k}" -eq 0 ]] && QUELO_RS_MSG_OK=0 || QUELO_RS_MSG_OK=1
        else
          QUELO_RS_MSG="${T_RS_M_DST_OK_PICK_SRC:-Destinazione OK. Scegli la sorgente.}"
          QUELO_RS_MSG_OK=1
        fi
      else
        if [[ "${QUELO_RS_MODELLO}" == "tar.gz" || "${QUELO_RS_MODELLO}" == "zip" ]]; then
          QUELO_RS_MSG="${T_RS_M_DST_OK_PICK_ARCH:-Destinazione OK. Poi scegli il file archivio.}"
        else
          QUELO_RS_MSG="${T_RS_M_DST_OK_PICK_BK:-Destinazione OK. Poi scegli il backup.}"
        fi
        QUELO_RS_MSG_OK=1
      fi
    fi
    quelo_rs_mode_idle
    return 0
  }

  quelo_rs_commit_src_rsync() {
    local full="$1" owned="${2:-0}" a k
    if quelo_bk_path_forbidden "${full}"; then
      QUELO_RS_MSG="${T_RS_M_PATH_EXCL:-Path escluso.}"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    if [[ -n "${QUELO_RS_DST}" ]]; then
      if [[ "${full}" == "${QUELO_RS_DST}" ]]; then
        QUELO_RS_INPLACE_ROLE="src"
        QUELO_RS_INPLACE_PATH="${full}"
        QUELO_RS_INPLACE_MOUNT=""
        QUELO_RS_INPLACE_OWNED=0
        QUELO_RS_MODE="inplace"
        QUELO_RS_SUB=0
        QUELO_RS_MSG=""
        return 0
      fi
      if quelo_bk_path_inside "${full}" "${QUELO_RS_DST}"; then
        QUELO_RS_MSG="${T_RS_M_SRC_LOOP:-Sorgente dentro la destinazione: si creerebbe un loop.}"
        QUELO_RS_MSG_OK=0
        return 1
      fi
      if quelo_bk_path_inside "${QUELO_RS_DST}" "${full}"; then
        QUELO_RS_MSG="${T_RS_M_DST_LOOP:-La destinazione sta dentro la sorgente: si creerebbe un loop.}"
        QUELO_RS_MSG_OK=0
        return 1
      fi
    fi
    QUELO_RS_RS_SRC="${full}"
    QUELO_RS_RS_SRC_SUMMARY="LOCALE / ${QUELO_RS_DISK} / ${QUELO_RS_PART} / ${full}"
    # La sorgente rsync e' il "backup": si riusa il mount del repo per lo
    # smontaggio a fine job (etichetta BACKUP gia' corretta).
    QUELO_RS_REPO_MOUNT="${QUELO_RS_MOUNT}"
    QUELO_RS_REPO_OWNED="${owned}"
    a="$(quelo_rs_fs_pair_avviso || true)"
    if [[ -n "${a}" ]]; then
      QUELO_RS_MSG="${a}"
      quelo_rs_fs_pair_kind; k=$?
      [[ "${k}" -eq 0 ]] && QUELO_RS_MSG_OK=0 || QUELO_RS_MSG_OK=1
    else
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_SRC_RSYNC:-Sorgente rsync: @NAME@}" "NAME=$(basename "${full}")")"
      QUELO_RS_MSG_OK=1
    fi
    quelo_rs_mode_idle
    return 0
  }

  # Sorgente = FILE archivio (tar.gz/zip). Il restore non legge una cartella
  # ma un singolo file compresso: valida che esista, sia un file regolare e
  # leggibile, e registra la coppia mount/owned per lo smontaggio a fine job.
  # L'estensione e' gia' filtrata dal selettore; qui si fa solo il controllo
  # minimo per non far partire un AVVIA su una sorgente inconsistente.
  quelo_rs_commit_src_file() {
    local full="$1" owned="${2:-0}" a k
    if [[ ! -f "${full}" ]]; then
      QUELO_RS_MSG="${T_RS_M_NOTREADABLE:-Non e un file leggibile.}"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    if [[ ! -r "${full}" ]]; then
      QUELO_RS_MSG="${T_RS_M_FILENOTREADABLE:-File non leggibile.}"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    if [[ -n "${QUELO_RS_DST}" ]] && quelo_bk_path_inside "${QUELO_RS_DST}" "$(dirname "${full}")"; then
      QUELO_RS_MSG="${T_RS_M_ARCH_DIR:-Destinazione dentro la cartella dell archivio: scegline una diversa.}"
      QUELO_RS_MSG_OK=0
      return 1
    fi
    QUELO_RS_RS_SRC="${full}"
    QUELO_RS_RS_SRC_SUMMARY="LOCALE / ${QUELO_RS_DISK} / ${QUELO_RS_PART} / ${full}"
    QUELO_RS_REPO_MOUNT="${QUELO_RS_MOUNT}"
    QUELO_RS_REPO_OWNED="${owned}"
    QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_SRC_ARCH:-Archivio sorgente: @NAME@}" "NAME=$(basename "${full}")")"
    QUELO_RS_MSG_OK=1
    quelo_rs_mode_idle
    return 0
  }

  # Fasce per l'avviso filesystem: linux (fedele), noperm (perde permessi e
  # link), altro (non verificato — include NTFS e fs ignoti). La fascia noperm
  # riusa la classificazione gia' provata della BACKUP.
  quelo_rs_fs_band() {
    local f
    f="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
    case "${f}" in
      ext2|ext3|ext4|btrfs|xfs|f2fs|zfs|jfs|reiserfs|reiser4|nilfs2|minix)
        printf 'linux'; return 0 ;;
    esac
    if quelo_bk_fs_no_links "${f}"; then
      printf 'noperm'; return 0
    fi
    printf 'altro'
  }

  # Riga unica sulla coppia sorgente/destinazione. Vuota se la coppia non e'
  # completa. Decide la DESTINAZIONE (dove si scrive); la sorgente conta solo
  # per il caso "non c'era nulla da preservare".
  quelo_rs_fs_pair_avviso() {
    local src_fs dst_fs s d out=""
    [[ -n "${QUELO_RS_RS_SRC}" && -n "${QUELO_RS_DST}" ]] || return 1
    src_fs="$(quelo_bk_path_fstype "${QUELO_RS_RS_SRC}")"
    dst_fs="$(quelo_bk_path_fstype "${QUELO_RS_DST}")"
    s="$(quelo_rs_fs_band "${src_fs}")"
    d="$(quelo_rs_fs_band "${dst_fs}")"
    case "${d}" in
      noperm)
        out="$(quelo_fmt "${T_RS_FS_NOPERM:-ATTENZIONE: @FS@ non tiene permessi/proprietari - il restore li perdera.}" "FS=$(quelo_bk_fs_label "${dst_fs}")")"
        ;;
      altro)
        out="$(quelo_fmt "${T_RS_FS_ALTRO:-Destinazione su @FS@: preservazione di permessi/proprietari non verificata.}" "FS=$(quelo_bk_fs_label "${dst_fs}")")"
        ;;
      linux)
        out="$(quelo_fmt "${T_RS_FS_LINUX:-Destinazione su @FS@ (Linux): restore fedele - permessi e proprietario preservati.}" "FS=$(quelo_bk_fs_label "${dst_fs}")")"
        if [[ "${s}" == "noperm" ]]; then
          out+="$(quelo_fmt "${T_RS_FS_SRC_NOPERM:- La sorgente e su @FS@ (senza permessi): i file avranno permessi di default.}" "FS=$(quelo_bk_fs_label "${src_fs}")")"
        fi
        ;;
    esac
    printf '%s' "${out}"
    return 0
  }

  # 0 = allarme (rosso), 1 = positivo, 2 = neutro, 3 = coppia incompleta.
  quelo_rs_fs_pair_kind() {
    local d
    [[ -n "${QUELO_RS_RS_SRC}" && -n "${QUELO_RS_DST}" ]] || return 3
    d="$(quelo_rs_fs_band "$(quelo_bk_path_fstype "${QUELO_RS_DST}")")"
    case "${d}" in
      noperm) return 0 ;;
      linux) return 1 ;;
      *) return 2 ;;
    esac
  }

  quelo_rs_expand_load() {
    expand_items=()
    expand_vals=()
    local line name size model part fstype psz mp lab rest d f full
    case "${QUELO_RS_MODE}" in
      opt_modello)
        expand_items=("restic" "rsync" "tar.gz" "zip")
        expand_vals=("restic" "rsync" "tar.gz" "zip")
        ;;
      opt_ctrl)
        # Le etichette dicono la VERITA' di ogni motore: tar -d confronta il
        # contenuto (non solo nomi/dimensioni), zip veloce confronta solo i
        # nomi. Le dicitura generica «nomi e dimensioni» mentiva per entrambi.
        case "${QUELO_RS_MODELLO}" in
          tar.gz)
            expand_items=("${T_RS_CTRL_NONE:-Senza controllo}" \
              "${T_RS_CTRL_I_RESTIC_FAST:-Controllo · Veloce (confronto del contenuto)}" \
              "${T_RS_CTRL_I_RESTIC_FULL:-Controllo · Completo (CRC archivio + contenuto)}")
            ;;
          zip)
            expand_items=("${T_RS_CTRL_NONE:-Senza controllo}" \
              "${T_RS_CTRL_I_RSYNC_FAST:-Controllo · Veloce (solo nomi)}" \
              "${T_RS_CTRL_I_RSYNC_FULL:-Controllo · Completo (CRC archivio + nomi)}")
            ;;
          *)
            expand_items=("${T_RS_CTRL_NONE:-Senza controllo}" "${T_RS_CTRL_I_TAR_FAST:-Controllo · Veloce (nomi e dimensioni)}" \
              "${T_RS_CTRL_I_TAR_FULL:-Controllo · Completo (rilegge la destinazione)}")
            ;;
        esac
        expand_vals=("senza" "veloce" "completo")
        ;;
      kind)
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
        done < <(quelo_bk_scan_parts "${QUELO_RS_DISK}")
        ;;
      dir)
        while IFS= read -r d; do
          [[ -n "${d}" ]] || continue
          if [[ "${d}" == "." ]]; then
            expand_items+=("$(quelo_fmt "${T_RS_N_HERE:-(questa cartella)  @PATH@}" "PATH=${QUELO_RS_CUR}")")
            expand_vals+=(".")
          elif [[ "${d}" == ".." ]]; then
            expand_items+=("${T_RS_N_UP:-..  (su)}")
            expand_vals+=("..")
          else
            full="${QUELO_RS_CUR%/}/${d}"
            if [[ "${QUELO_RS_ROLE}" == "src" && "${QUELO_RS_MODELLO}" == "restic" ]] && quelo_bk_restic_is_repo "${full}"; then
              expand_items+=("$(quelo_bk_restic_repo_label "${full}")")
              expand_vals+=("repo:${full}")
            else
              expand_items+=("${d}/")
              expand_vals+=("${d}")
            fi
          fi
        done < <(quelo_bk_list_dirs "${QUELO_RS_CUR}")
        # «+ Crea cartella qui…» SOLO quando si sceglie la DESTINAZIONE (in
        # sorgente sarebbe inutile): posizione fissa, terza riga dopo `.` e `..`.
        if [[ "${QUELO_RS_ROLE}" == "dst" ]]; then
          local ni nv
          ni=("${expand_items[@]:0:2}" "${T_RS_N_MKDIR:-+ Crea cartella qui…}" "${expand_items[@]:2}")
          nv=("${expand_vals[@]:0:2}" "__nuova_dir__" "${expand_vals[@]:2}")
          expand_items=("${ni[@]}")
          expand_vals=("${nv[@]}")
        fi
        # Restore da archivio: la sorgente e' un FILE. Dopo le cartelle si
        # elencano i file con l'estensione giusta, cosi' l'utente puo' scegliere
        # il .tar.gz (o .zip) accanto alle cartelle.
        if [[ "${QUELO_RS_ROLE}" == "src" ]]; then
          case "${QUELO_RS_MOTORE}" in
            tar.gz)
              while IFS= read -r f; do
                [[ -n "${f}" ]] || continue
                expand_items+=("${f}${T_RS_N_ARCH_TAIL:-  (archivio)}")
                expand_vals+=("file:${QUELO_RS_CUR%/}/${f}")
              done < <(quelo_bk_list_files "${QUELO_RS_CUR}" ".tar.gz")
              ;;
            zip)
              while IFS= read -r f; do
                [[ -n "${f}" ]] || continue
                expand_items+=("${f}${T_RS_N_ARCH_TAIL:-  (archivio)}")
                expand_vals+=("file:${QUELO_RS_CUR%/}/${f}")
              done < <(quelo_bk_list_files "${QUELO_RS_CUR}" ".zip")
              ;;
          esac
        fi
        ;;
      opt_repo)
        while IFS= read -r d; do
          [[ -n "${d}" ]] || continue
          expand_items+=("$(quelo_bk_restic_repo_label "${d}")")
          expand_vals+=("${d}")
        done < <(quelo_bk_restic_scan "${QUELO_RS_CUR}")
        if ((${#expand_items[@]} == 0)); then
          expand_items+=("${T_RS_N_NOREPO:-Nessun repo restic qui}")
          expand_vals+=("__nessuno__")
        fi
        ;;
      umount_dst)
        expand_items=("$(quelo_fmt "${T_RS_N_UMNT_DST:-Si — smonta DEST @MP@}" "MP=${QUELO_RS_DST_MOUNT}")" "${T_BK_UMNT_NO:-No — lascia montata}")
        expand_vals=("yes" "no")
        ;;
      umount_src)
        expand_items=("$(quelo_fmt "${T_RS_N_UMNT_BK:-Si — smonta BACKUP @MP@}" "MP=${QUELO_RS_REPO_MOUNT}")" "${T_BK_UMNT_NO:-No — lascia montata}")
        expand_vals=("yes" "no")
        ;;
      dst_exists)
        expand_items=(
          "${T_RS_N_DST_UPD:-Aggiorna - tieni quello che c e e copia solo cio che manca o cambia}"
          "${T_RS_N_DST_OVR:-Sovrascrivi - cancella la cartella e riscrive tutto daccapo}"
          "${T_RS_N_DST_CANCEL:-Annulla - non fare niente}"
        )
        expand_vals=("aggiorna" "sovrascrivi" "annulla")
        ;;
      inplace)
        expand_items=(
          "$(quelo_fmt "${T_RS_N_INPLACE:-Si — ripristina in place: @PATH@}" "PATH=${QUELO_RS_INPLACE_PATH}")"
          "${T_RS_N_INPLACE_NO:-No - scegli unaltra cartella}"
        )
        expand_vals=("si" "no")
        ;;
    esac
    ((${#expand_items[@]} == 0)) && return 1
    ((QUELO_RS_SUB >= ${#expand_items[@]})) && QUELO_RS_SUB=$((${#expand_items[@]} - 1))
    ((QUELO_RS_SUB < 0)) && QUELO_RS_SUB=0
    return 0
  }

  quelo_rs_expand_enter() {
    local val want_rw=0 owned=0 mp line part fstype rest dst_probe
    [[ "${QUELO_RS_ROLE}" == "dst" ]] && want_rw=1
    case "${QUELO_RS_MODE}" in
      opt_modello)
        val="${expand_vals[QUELO_RS_SUB]}"
        QUELO_RS_MOTORE="${val}"
        case "${val}" in
          restic)
            QUELO_RS_MODELLO="restic"
            QUELO_RS_RS_COSA=""
            QUELO_RS_MSG="${T_RS_M_MODE_RESTIC:-restic: flusso invariato.}"
            QUELO_RS_MSG_OK=1
            ;;
          rsync)
            QUELO_RS_MODELLO="rsync"
            QUELO_RS_RS_COSA="cartella"
            QUELO_RS_MSG="${T_RS_M_MODE_RSYNC:-rsync: attivo per cartella.}"
            QUELO_RS_MSG_OK=1
            ;;
          tar.gz)
            QUELO_RS_MODELLO="tar.gz"
            QUELO_RS_RS_COSA="tar.gz"
            QUELO_RS_MSG="${T_RS_M_MODE_TAR:-tar.gz: scegli il file archivio come sorgente.}"
            QUELO_RS_MSG_OK=1
            ;;
          zip)
            QUELO_RS_MODELLO="zip"
            QUELO_RS_RS_COSA="zip"
            QUELO_RS_MSG="${T_RS_M_MODE_ZIP:-zip: scegli il file archivio come sorgente.}"
            QUELO_RS_MSG_OK=1
            ;;
        esac
        sel=0
        quelo_rs_fields_build
        quelo_rs_mode_idle
        ;;
      opt_ctrl)
        val="${expand_vals[QUELO_RS_SUB]}"
        if [[ "${val}" == "senza" ]]; then
          QUELO_RS_CTRL="senza"
          QUELO_RS_CTRL_LVL="veloce"
        else
          QUELO_RS_CTRL="con"
          QUELO_RS_CTRL_LVL="${val}"
        fi
        QUELO_RS_MSG=""
        quelo_rs_mode_idle
        ;;
      dst_exists)
        QUELO_RS_DST_RESPONSE="${expand_vals[QUELO_RS_SUB]}"
        quelo_rs_mode_idle
        if [[ "${QUELO_RS_DST_RESPONSE}" == "annulla" ]]; then
          QUELO_RS_DST_RESPONSE=""
          QUELO_RS_MSG="${T_RS_M_RESTORE_CANCEL:-Restore annullato.}"
          QUELO_RS_MSG_OK=1
          return 0
        fi
        quelo_rs_run avvia
        return $?
        ;;
      inplace)
        val="${expand_vals[QUELO_RS_SUB]}"
        if [[ "${val}" == "si" ]]; then
          if [[ "${QUELO_RS_INPLACE_ROLE}" == "dst" ]]; then
            QUELO_RS_DST="${QUELO_RS_INPLACE_PATH}"
            QUELO_RS_DST_MOUNT="${QUELO_RS_INPLACE_MOUNT}"
            QUELO_RS_DST_OWNED="${QUELO_RS_INPLACE_OWNED}"
            QUELO_RS_DST_SUMMARY="IN PLACE / ${QUELO_RS_DISK} / ${QUELO_RS_PART} / ${QUELO_RS_INPLACE_PATH}"
          else
            QUELO_RS_RS_SRC="${QUELO_RS_INPLACE_PATH}"
            QUELO_RS_RS_SRC_SUMMARY="IN PLACE / ${QUELO_RS_DISK} / ${QUELO_RS_PART} / ${QUELO_RS_INPLACE_PATH}"
          fi
          QUELO_RS_MSG="${T_RS_M_INPLACE_OK:-Ripristino in place confermato: sorgente = destinazione.}"
          QUELO_RS_MSG_OK=1
        else
          QUELO_RS_MSG="${T_RS_M_INPLACE_NO:-Ripristino in place annullato.}"
          QUELO_RS_MSG_OK=1
        fi
        QUELO_RS_INPLACE_PATH=""
        QUELO_RS_INPLACE_ROLE=""
        quelo_rs_mode_idle
        ;;
      kind)
        val="${expand_vals[QUELO_RS_SUB]}"
        if [[ "${val}" != "locale" ]]; then
          QUELO_RS_MSG="${T_RS_M_NET:-In rete (future).}"
          QUELO_RS_MSG_OK=0
          quelo_rs_mode_idle
          return 0
        fi
        quelo_bk_busy "${T_RS_BUSY_SCAN_DISKS:-Scansione dischi}"
        QUELO_RS_MODE="disk"
        QUELO_RS_SUB=0
        quelo_busy_stop
        if ! quelo_rs_expand_load; then
          QUELO_RS_MSG="${T_BK_SRC_NODISK:-Nessun disco.}"
          QUELO_RS_MSG_OK=0
          quelo_rs_mode_idle
        fi
        ;;
      disk)
        QUELO_RS_DISK="${expand_vals[QUELO_RS_SUB]}"
        quelo_bk_busy "${T_RS_BUSY_SCAN_PARTS:-Scansione partizioni}"
        QUELO_RS_MODE="part"
        QUELO_RS_SUB=0
        quelo_busy_stop
        if ! quelo_rs_expand_load; then
          QUELO_RS_MSG="${T_BK_SRC_NOPART:-Nessuna partizione.}"
          QUELO_RS_MSG_OK=0
          quelo_rs_mode_idle
        fi
        ;;
      part)
        line="${expand_vals[QUELO_RS_SUB]}"
        part="${line%%|*}"
        rest="${line#*|}"
        fstype="${rest%%|*}"
        QUELO_RS_PART="${part}"
        QUELO_RS_FSTYPE="${fstype}"
        quelo_bk_busy "$(quelo_fmt "${T_RS_BUSY_MOUNT:-Mount @P@}" "P=${part}")"
        mp="$(quelo_bk_mount_part "${part}" "${fstype}" "${want_rw}")" || {
          quelo_busy_stop
          if [[ "${want_rw}" -eq 1 ]]; then
            QUELO_RS_MSG="$(quelo_fmt "${T_BK_SRC_MOUNT_RO:-Mount fallito o sola lettura: @PART@}" "PART=${part}")"
          else
            QUELO_RS_MSG="$(quelo_fmt "${T_BK_SRC_MOUNT_KO:-Mount fallito: @PART@}" "PART=${part}")"
          fi
          QUELO_RS_MSG_OK=0
          quelo_rs_mode_idle
          return 0
        }
        quelo_busy_stop
        QUELO_RS_MOUNT="${mp}"
        QUELO_RS_CUR="${mp}"
        quelo_rs_log_mount_event "mount" \
          "$([[ "${QUELO_RS_ROLE}" == "src" ]] && echo BACKUP || echo DEST)" \
          "${mp}" 0 ""
        QUELO_RS_MODE="dir"
        QUELO_RS_SUB=0
        ;;
      dir)
        val="${expand_vals[QUELO_RS_SUB]}"
        if [[ "${val}" == "." ]]; then
          if quelo_bk_path_forbidden "${QUELO_RS_CUR}"; then
            QUELO_RS_MSG="${T_RS_M_PATH_EXCL:-Path escluso.}"
            QUELO_RS_MSG_OK=0
            return 0
          fi
          owned=0
          [[ "${QUELO_RS_MOUNT}" == "${QUELO_BK_MNT_ROOT}/"* ]] && owned=1
          if [[ "${QUELO_RS_ROLE}" == "src" ]]; then
            if [[ "${QUELO_RS_MODELLO}" == "rsync" ]]; then
              quelo_rs_commit_src_rsync "${QUELO_RS_CUR}" "${owned}"
            elif [[ "${QUELO_RS_MODELLO}" == "tar.gz" || "${QUELO_RS_MODELLO}" == "zip" ]]; then
              QUELO_RS_MSG="${T_RS_M_PICK_ARCH_FILE:-Seleziona un file archivio dall elenco, non una cartella.}"
              QUELO_RS_MSG_OK=0
            elif quelo_bk_restic_is_repo "${QUELO_RS_CUR}"; then
              quelo_rs_commit_repo "${QUELO_RS_CUR}" "${owned}"
            else
              QUELO_RS_MODE="opt_repo"
              QUELO_RS_SUB=0
              QUELO_RS_MSG="${T_RS_M_PICK_REPO_HERE:-Scegli un repo restic in questa cartella.}"
              QUELO_RS_MSG_OK=1
            fi
          else
            quelo_rs_commit_dst "${QUELO_RS_CUR}" "${owned}"
          fi
        elif [[ "${val}" == ".." ]]; then
          [[ "${QUELO_RS_CUR}" == "${QUELO_RS_MOUNT}" ]] && return 0
          QUELO_RS_CUR="$(dirname "${QUELO_RS_CUR}")"
          QUELO_RS_SUB=0
        elif [[ "${val}" == repo:* ]]; then
          owned=0
          [[ "${QUELO_RS_MOUNT}" == "${QUELO_BK_MNT_ROOT}/"* ]] && owned=1
          quelo_rs_commit_repo "${val#repo:}" "${owned}"
        elif [[ "${val}" == file:* ]]; then
          owned=0
          [[ "${QUELO_RS_MOUNT}" == "${QUELO_BK_MNT_ROOT}/"* ]] && owned=1
          quelo_rs_commit_src_file "${val#file:}" "${owned}"
        elif [[ "${val}" == "__nuova_dir__" ]]; then
          quelo_rs_newdir_prompt
        else
          QUELO_RS_CUR="${QUELO_RS_CUR%/}/${val}"
          QUELO_RS_SUB=0
        fi
        ;;
      opt_repo)
        val="${expand_vals[QUELO_RS_SUB]}"
        if [[ "${val}" == "__nessuno__" ]]; then
          QUELO_RS_MSG="${T_RS_M_NO_REPO_HERE:-Nessun repo restic in questa cartella.}"
          QUELO_RS_MSG_OK=0
          QUELO_RS_MODE="dir"
          QUELO_RS_SUB=0
          return 0
        fi
        owned=0
        [[ "${QUELO_RS_MOUNT}" == "${QUELO_BK_MNT_ROOT}/"* ]] && owned=1
        quelo_rs_commit_repo "${val}" "${owned}"
        ;;
      umount_dst)
        val="${expand_vals[QUELO_RS_SUB]}"
        if [[ "${val}" == "yes" ]]; then
          if quelo_bk_mount_is_protected "${QUELO_RS_DST_MOUNT}"; then
            QUELO_RS_MSG="${T_RS_M_DEST_NOPROT:-DEST non smontabile (live/QUELO-DATA).}"
            QUELO_RS_MSG_OK=0
          elif umount "${QUELO_RS_DST_MOUNT}" 2>"${QUELO_RS_MOUNT_ERR}"; then
            rmdir "${QUELO_RS_DST_MOUNT}" 2>/dev/null || true
            quelo_rs_log_mount_event "umount" "DEST" "${QUELO_RS_DST_MOUNT}" 0 ""
            QUELO_RS_DST_MOUNT=""
            QUELO_RS_DST_OWNED=0
            QUELO_RS_MSG="${T_RS_M_DEST_UMOUNTED:-DEST smontata.}"
            QUELO_RS_MSG_OK=1
          else
            umount_err="$(head -1 "${QUELO_RS_MOUNT_ERR}" 2>/dev/null || true)"
            [[ -n "${umount_err}" ]] || umount_err="errore non leggibile"
            quelo_rs_log_mount_event "umount" "DEST" "${QUELO_RS_DST_MOUNT}" 1 "${umount_err}"
            QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_DEST_UMOUNT_KO:-DEST: umount fallito - @ERR@}" "ERR=${umount_err}")"
            QUELO_RS_MSG_OK=0
          fi
        fi
        if [[ -n "${QUELO_RS_REPO_MOUNT}" && "${QUELO_RS_REPO_MOUNT}" != "${QUELO_RS_DST_MOUNT}" ]] \
          && mountpoint -q "${QUELO_RS_REPO_MOUNT}" 2>/dev/null; then
          if quelo_bk_mount_is_protected "${QUELO_RS_REPO_MOUNT}"; then
            QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }${T_RS_M_BK_PROT:-BACKUP protetto (no umount).}"
            quelo_rs_mode_idle
          else
            QUELO_RS_MODE="umount_src"
            QUELO_RS_SUB=0
          fi
        else
          quelo_rs_mode_idle
        fi
        ;;
      umount_src)
        val="${expand_vals[QUELO_RS_SUB]}"
        if [[ "${val}" == "yes" ]]; then
          if quelo_bk_mount_is_protected "${QUELO_RS_REPO_MOUNT}"; then
            QUELO_RS_MSG="${T_RS_M_BK_NOPROT:-BACKUP non smontabile (live/QUELO-DATA).}"
            QUELO_RS_MSG_OK=0
          elif umount "${QUELO_RS_REPO_MOUNT}" 2>"${QUELO_RS_MOUNT_ERR}"; then
            rmdir "${QUELO_RS_REPO_MOUNT}" 2>/dev/null || true
            quelo_rs_log_mount_event "umount" "BACKUP" "${QUELO_RS_REPO_MOUNT}" 0 ""
            QUELO_RS_REPO_MOUNT=""
            QUELO_RS_REPO_OWNED=0
            QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }${T_RS_M_BK_UMOUNTED:-BACKUP smontato.}"
            QUELO_RS_MSG_OK=1
          else
            umount_err="$(head -1 "${QUELO_RS_MOUNT_ERR}" 2>/dev/null || true)"
            [[ -n "${umount_err}" ]] || umount_err="errore non leggibile"
            quelo_rs_log_mount_event "umount" "BACKUP" "${QUELO_RS_REPO_MOUNT}" 1 "${umount_err}"
            QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_BK_UMOUNT_KO:-BACKUP: umount fallito - @ERR@}" "ERR=${umount_err}")"
            QUELO_RS_MSG_OK=0
          fi
        fi
        quelo_rs_mode_idle
        ;;
    esac
  }

  quelo_rs_expand_esc() {
    case "${QUELO_RS_MODE}" in
      opt_ctrl|kind|mail|umount_dst|umount_src) quelo_rs_mode_idle ;;
      disk) QUELO_RS_MODE="kind"; QUELO_RS_SUB=0 ;;
      part) QUELO_RS_MODE="disk"; QUELO_RS_SUB=0 ;;
      dir) QUELO_RS_MODE="part"; QUELO_RS_SUB=0 ;;
      opt_repo)
        QUELO_RS_MODE="dir"
        QUELO_RS_SUB=0
        ;;
      inplace)
        QUELO_RS_INPLACE_PATH=""
        QUELO_RS_INPLACE_ROLE=""
        quelo_rs_mode_idle
        ;;
      *) quelo_rs_mode_idle ;;
    esac
  }

  quelo_rs_begin_umounts() {
    if [[ -n "${QUELO_RS_DST_MOUNT}" ]] && mountpoint -q "${QUELO_RS_DST_MOUNT}" 2>/dev/null; then
      if quelo_bk_mount_is_protected "${QUELO_RS_DST_MOUNT}"; then
        QUELO_RS_MSG="${T_RS_M_DEST_PROT_NO:-DEST protetta (live/QUELO-DATA) - non smonto.}"
        QUELO_RS_MSG_OK=0
        if [[ -n "${QUELO_RS_REPO_MOUNT}" && "${QUELO_RS_REPO_MOUNT}" != "${QUELO_RS_DST_MOUNT}" ]] \
          && mountpoint -q "${QUELO_RS_REPO_MOUNT}" 2>/dev/null \
          && ! quelo_bk_mount_is_protected "${QUELO_RS_REPO_MOUNT}"; then
          QUELO_RS_MODE="umount_src"
          QUELO_RS_SUB=0
          return 0
        fi
        quelo_rs_mode_idle
        return 0
      fi
      QUELO_RS_MODE="umount_dst"
      QUELO_RS_SUB=0
      return 0
    fi
    if [[ -n "${QUELO_RS_REPO_MOUNT}" ]] && mountpoint -q "${QUELO_RS_REPO_MOUNT}" 2>/dev/null; then
      if quelo_bk_mount_is_protected "${QUELO_RS_REPO_MOUNT}"; then
        QUELO_RS_MSG="${QUELO_RS_MSG:+${QUELO_RS_MSG} · }${T_RS_M_BK_PROT_NO:-BACKUP protetto - non smonto.}"
        quelo_rs_mode_idle
        return 0
      fi
      QUELO_RS_MODE="umount_src"
      QUELO_RS_SUB=0
      return 0
    fi
    quelo_rs_mode_idle
  }

  quelo_rs_read_mail_inline() {
    QUELO_RS_MODE="mail"
    quelo_rs_draw
    # La mail si scrive sulla SUA riga (AVVISO MAIL), con lo stesso editor
    # della digitazione diretta: non sulla riga di stato.
    quelo_rs_mail_edit ""
    if [[ -n "${QUELO_RS_MAIL_TO}" ]]; then
      QUELO_RS_MSG="$(quelo_fmt "${T_BK_MAIL_SET:-AVVISO MAIL: @TO@}" "TO=${QUELO_RS_MAIL_TO}")"
      QUELO_RS_MSG_OK=1
    else
      QUELO_RS_MSG="${T_BK_MAIL_OFF:-AVVISO MAIL disattivato.}"
      QUELO_RS_MSG_OK=1
    fi
    quelo_rs_mode_idle
    return 0
  }

  quelo_rs_caption() {
    local eng="${1:-${QUELO_RS_MOTORE}}"
    case "${eng}" in
      rsync)  printf '%s' "${T_RS_CAP_RSYNC:-rsync · cartella → cartella}" ;;
      tar.gz) printf '%s' "${T_RS_CAP_TAR:-tar.gz · archivio → cartella}" ;;
      zip)    printf '%s' "${T_RS_CAP_ZIP:-zip · archivio → cartella}" ;;
      *)      printf '%s' "${T_RS_CAP_RESTIC:-restic · ultimo snapshot · cartella nuova}" ;;
    esac
  }

  quelo_rs_label_modello() {
    case "${QUELO_RS_MOTORE}" in
      restic) printf 'restic' ;;
      rsync)  printf 'rsync' ;;
      tar.gz) printf 'tar.gz' ;;
      zip)    printf 'zip' ;;
      *)      printf 'restic' ;;
    esac
  }

  # Dipinge UNA riga del form RESTORE. Testo identico a quelo_rs_draw: serve
  # alle frecce per riscrivere solo le righe che cambiano davvero.
  quelo_rs_field_paint() {
    local i="$1" fi mark col line
    [[ "${i}" =~ ^[0-9]+$ ]] || return 0
    (( i >= 0 && i < nsel )) || return 0
    fi="${fields[i]}"
    if [[ "${QUELO_RS_MODE}" == "idle" && "${i}" -eq "${sel}" ]]; then
      mark=">"
      col="${C_MENU_SEL}"
    else
      mark=" "
      col="${C_MENU}"
    fi
    case "${fi}" in
      MODELLO)
        line=$(printf " %s    ${T_RS_F_ENGINE:-MOTORE}             %s" "${mark}" "$(quelo_rs_choice_disp "${fi}" "$(quelo_rs_label_modello)")")
        ;;
      SORGENTE)
        if [[ -n "${QUELO_RS_RS_SRC_SUMMARY}" ]]; then
          line=$(printf " %s    ${T_RS_F_SRC:-SORGENTE}           %s" "${mark}" "${QUELO_RS_RS_SRC_SUMMARY}")
        else
          line=$(printf " %s    ${T_RS_F_SRC:-SORGENTE}           ${T_RS_PICK_SRC:-(scegli la cartella del backup…)}" "${mark}")
        fi
        ;;
      "BACKUP DA USARE")
        if [[ -n "${QUELO_RS_REPO_SUMMARY}" ]]; then
          line=$(printf " %s    ${T_RS_F_REPO:-BACKUP DA USARE}     %s" "${mark}" "${QUELO_RS_REPO_SUMMARY}")
        else
          line=$(printf " %s    ${T_RS_F_REPO:-BACKUP DA USARE}     ${T_RS_PICK_REPO:-(scegli un repo restic…)}" "${mark}")
        fi
        ;;
      "DESTINAZIONE RESTORE")
        if [[ -n "${QUELO_RS_DST_SUMMARY}" ]]; then
          line=$(printf " %s    ${T_RS_F_DST:-DESTINAZIONE RESTORE} %s" "${mark}" "${QUELO_RS_DST_SUMMARY}")
        else
          line=$(printf " %s    ${T_RS_F_DST:-DESTINAZIONE RESTORE} ${T_RS_PICK_DST:-(cartella nuova…)}" "${mark}")
        fi
        ;;
      CONTROLLO)
        line=$(printf " %s    ${T_RS_F_CHECK:-CONTROLLO}            %s" "${mark}" "$(quelo_rs_choice_disp "${fi}" "$(quelo_rs_label_ctrl)")")
        ;;
      AVVISO_MAIL)
        if [[ "${i}" -eq "${sel}" && "${QUELO_RS_MODE}" == "idle" ]]; then
          line=$(printf " %s    ${T_RS_F_MAIL:-AVVISO MAIL}          %s_" "${mark}" "${QUELO_RS_MAIL_TO}")
        elif [[ -n "${QUELO_RS_MAIL_TO}" ]]; then
          line=$(printf " %s    ${T_RS_F_MAIL:-AVVISO MAIL}          %s" "${mark}" "${QUELO_RS_MAIL_TO}")
        else
          line=$(printf " %s    ${T_RS_F_MAIL:-AVVISO MAIL}          ${T_RS_OPTIONAL:-(facoltativo)}" "${mark}")
        fi
        ;;
      AVVIA) line=$(printf " %s    ${T_RS_F_START:-AVVIA}" "${mark}") ;;
    esac
    quelo_put_line_raw "$((field_row0 + i * field_step))" "${col}" "${line:0:${MENU_WIDTH}}"
  }

  # Legenda della pagina RESTORE: stessa catena di prima, in una funzione per
  # poterla ridisegnare da sola quando cambia il campo selezionato.
  quelo_rs_legend_paint() {
    if [[ "${QUELO_RS_MODE}" != "idle" ]]; then
      quelo_put_legend "${T_RS_LEG_ARROWS:-↑↓ + Invio  ·  [ESC] Indietro  ·  [M] Menu}"
    elif [[ "${fields[sel]:-}" == "AVVISO_MAIL" ]]; then
      quelo_put_legend "${T_RS_LEG_MAIL:-Digita la mail  ·  ↑↓ accetta  ·  [ESC] Indietro  ·  [M] Menu}"
    else
      quelo_put_legend "${T_RS_LEG_NAV:-↑↓ naviga  ·  ←→ cambia  ·  [ESC] Indietro  ·  [M] Menu}"
    fi
  }

  # Riga del messaggio: quella salvata dal disegno (sotto i campi possono
  # esserci anche le righe di spazio/avviso), altrimenti il calcolo diretto.
  quelo_rs_msg_paint() {
    local row="${QUELO_RS_MSG_ROW:-0}" col
    (( row > 0 )) || row=$((field_row0 + (nsel - 1) * field_step + 2))
    if [[ -n "${QUELO_RS_MSG}" ]]; then
      if [[ "${QUELO_RS_MSG_OK}" -eq 1 ]]; then col="${C_MENU_SEL}"; else col="${C_ALARM}"; fi
      quelo_put_line_raw "${row}" "${col}" "${QUELO_RS_MSG:0:${MENU_WIDTH}}"
    else
      quelo_put_line_raw "${row}" "${C_RESET}" ""
    fi
  }

  # Ridipinge SOLO la didascalia sotto il titolo (cambia col motore).
  # Se c'è un motore scelto con ←/→ e non ancora applicato, mostra QUELLO:
  # così la riga segue subito la scelta.
  quelo_rs_caption_paint() {
    local eng="${QUELO_RS_MOTORE}"
    [[ "${pend_fi}" == "MODELLO" && -n "${pend_val}" ]] && eng="${pend_val}"
    (( cap_row > 0 )) || return 0
    quelo_put_line_raw "${cap_row}" "${C_HINT}" "$(quelo_rs_caption "${eng}")"
  }

  # Ridisegna SOLO il blocco lista (riga del titolo + voci visibili). Serve alle
  # frecce dentro le liste: prima ogni tasto passava dal disegno pieno, che
  # cancella tutta la zona menu e la riscrive (il "refresh totale" a ogni
  # freccia). Usa la geometria registrata da quelo_rs_draw.
  # rc=1 = geometria assente: non scrive niente e il chiamante fa il pieno.
  quelo_rs_list_paint() {
    local n_exp title off hid_below i row
    (( QUELO_RS_EXP_TITLE_ROW > 0 && QUELO_RS_EXP_FIRST_ROW > 0 )) || return 1
    (( QUELO_RS_EXP_AVAIL > 0 )) || return 1
    n_exp="${#expand_items[@]}"
    ((n_exp > 0)) || return 1
    quelo_bk_list_window "${QUELO_RS_SUB}" "${n_exp}" "${QUELO_RS_EXP_AVAIL}"
    off="${QUELO_BK_LIST_OFF}"
    title="${QUELO_RS_EXP_TITLE_BASE}"
    if ((n_exp > QUELO_BK_LIST_MAX)); then
      title+="   $((QUELO_RS_SUB + 1))/${n_exp}"
      ((off > 0)) && title+=" ^${off}"
      hid_below=$((n_exp - off - QUELO_BK_LIST_MAX))
      ((hid_below > 0)) && title+=" v${hid_below}"
    fi
    quelo_put_line_raw "${QUELO_RS_EXP_TITLE_ROW}" "${C_TITLE}" "${title}"
    if (( off == QUELO_RS_EXP_OFF )); then
      # Finestra ferma: basta la voce che perde il '>' e quella che lo prende.
      for i in "${QUELO_RS_PREV_SUB}" "${QUELO_RS_SUB}"; do
        [[ "${i}" =~ ^[0-9]+$ ]] || continue
        (( i >= off && i < off + QUELO_BK_LIST_MAX && i < n_exp )) || continue
        row=$((QUELO_RS_EXP_FIRST_ROW + i - off))
        if (( i == QUELO_RS_SUB )); then
          quelo_put_line_raw "${row}" "${C_MENU_SEL}" " > ${expand_items[i]}"
        else
          quelo_put_line_raw "${row}" "${C_MENU}" "   ${expand_items[i]}"
        fi
      done
    else
      # Finestra spostata (scorrimento): si riscrive quello che si vede.
      for ((i = off; i < n_exp && i < off + QUELO_BK_LIST_MAX; i++)); do
        row=$((QUELO_RS_EXP_FIRST_ROW + i - off))
        if ((i == QUELO_RS_SUB)); then
          quelo_put_line_raw "${row}" "${C_MENU_SEL}" " > ${expand_items[i]}"
        else
          quelo_put_line_raw "${row}" "${C_MENU}" "   ${expand_items[i]}"
        fi
      done
    fi
    # L'offset appena disegnato è quello del prossimo confronto.
    QUELO_RS_EXP_OFF="${off}"
    return 0
  }

  quelo_rs_draw() {
  local exp_title="" n_exp=0 avail=0 hid_below=0 last_row=0
  local out="" free=0 need=0 avviso="" avv_k=0
    # Geometria della lista: la registra questo disegno, la usa il ridisegno
    # mirato delle frecce. Azzerata qui, così una pagina senza lista non
    # lascia in giro una geometria vecchia (si torna al disegno pieno).
    QUELO_RS_EXP_TITLE_BASE=""
    QUELO_RS_EXP_TITLE_ROW=0
    QUELO_RS_EXP_FIRST_ROW=0
    QUELO_RS_EXP_AVAIL=0
    QUELO_RS_EXP_OFF=0
    quelo_submenu_frame
    r="$(quelo_draw_header_block "RESTORE")"
    r="${r//[^0-9]/}"
    [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
    cap_row="${r}"
    quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_rs_caption)"
    r=$((r + 1))
    # Riga vuota fra la didascalia e MOTORE. Misurato: costa 1 riga delle 7
    # disponibili per la lista, lo
    # scroll resta completo; non tocca la logica.
    quelo_put_line_raw "${r}" "${C_RESET}" ""
    r=$((r + 1))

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
      quelo_rs_field_paint "$i"
      r=$((r + 1))
      if (( i < nsel - 1 && field_step > 1 )); then
        r=$((r + 1))
      fi
    done

    if [[ -n "${QUELO_RS_REPO}" && -n "${QUELO_RS_DST}" && "${QUELO_RS_MODE}" == "idle" ]]; then
      out="$(quelo_rs_out_path "${QUELO_RS_DST}" 2>/dev/null || true)"
      free="$(quelo_bk_fs_free "${QUELO_RS_DST}")"
      need="$(quelo_rs_restic_cmd stats latest --mode restore-size --json \
        2>/dev/null | quelo_rs_snap_bytes)"
      [[ "${need}" =~ ^[0-9]+$ ]] || need=0
      if ((need > 0 && free <= need)); then
        quelo_put_line_raw "${r}" "${C_ALARM}" \
          "$(quelo_fmt "${T_RS_M_NOSPACE_OUT:-SPAZIO INSUFFICIENTE in @OUT@: liberi @FREE@}" "OUT=${out}" "FREE=$(quelo_bk_human "${free}")")"
        quelo_put_line_raw "$((r + 1))" "${C_ALARM}" \
          "$(quelo_fmt "${T_RS_M_NOSPACE_DET:-servono ~@NEED@. Scegli unaltra destinazione.}" "NEED=$(quelo_bk_human "${need}")")"
        r=$((r + 2))
      else
        quelo_put_line_raw "${r}" "${C_MENU_SEL}" \
          "$(quelo_fmt "${T_RS_M_SPACE_OK:-Spazio OK · scrive in @OUT@ · @FREE@ liberi}" "OUT=${out}" "FREE=$(quelo_bk_human "${free}")")"
        r=$((r + 1))
      fi
    fi

    if [[ "${QUELO_RS_MODELLO}" == "rsync" && -n "${QUELO_RS_RS_SRC}" && -n "${QUELO_RS_DST}" && "${QUELO_RS_MODE}" == "idle" ]]; then
      avviso="$(quelo_rs_fs_pair_avviso || true)"
      # Se e gia il messaggio della pagina non si scrive due volte.
      if [[ -n "${avviso}" && "${avviso}" != "${QUELO_RS_MSG}" ]]; then
        quelo_rs_fs_pair_kind; avv_k=$?
        case "${avv_k}" in
          0) col="${C_ALARM}" ;;
          2) col="${C_HINT}" ;;
          *) col="${C_MENU_SEL}" ;;
        esac
        quelo_put_line_raw "${r}" "${col}" "${avviso:0:${MENU_WIDTH}}"
        r=$((r + 1))
      fi
    fi

    if [[ "${QUELO_RS_MODE}" != "idle" ]]; then
      r=$((r + 1))
      case "${QUELO_RS_MODE}" in
        opt_modello) exp_title="${T_RS_T_ENGINE:-—- MOTORE —}" ;;
        opt_ctrl) exp_title="${T_RS_T_CTRL:-—- CONTROLLO —}" ;;
        kind) exp_title="${T_RS_T_KIND:-—- Locale / rete —}" ;;
        disk) exp_title="${T_RS_T_DISK:-—- dischi (scan) —}" ;;
        part) exp_title="$(quelo_fmt "${T_RS_T_PART:-—- partizioni @DISK@ —}" "DISK=${QUELO_RS_DISK}")" ;;
        dir)
          if [[ "${QUELO_RS_ROLE}" == "src" ]]; then
            case "${QUELO_RS_MOTORE}" in
              rsync)  exp_title="${T_RS_T_DIR_RSYNC:-—- cartella del backup (rsync) —}" ;;
              tar.gz) exp_title="${T_RS_T_DIR_TAR:-—- file archivio .tar.gz (backup) —}" ;;
              zip)    exp_title="${T_RS_T_DIR_ZIP:-—- file archivio .zip (backup) —}" ;;
              *)      exp_title="${T_RS_T_DIR_REPO:-—- cerca repo restic —}" ;;
            esac
          else
            exp_title="${T_RS_T_DIR_DST:-—- cartella madre del restore —}"
          fi
          ;;
        opt_repo) exp_title="${T_RS_T_REPO:-—- repo restic —}" ;;
        mail) exp_title="${T_RS_T_MAIL:-—- AVVISO MAIL (vuoto=nessuna) —}" ;;
        umount_dst) exp_title="${T_RS_T_UMNT_DST:-—- smonta DESTINAZIONE? —}" ;;
        umount_src) exp_title="${T_RS_T_UMNT_BK:-—- smonta BACKUP? —}" ;;
        inplace) exp_title="${T_RS_T_INPLACE:-—- ripristino in place —}" ;;
        *) exp_title="—" ;;
      esac
      case "${QUELO_RS_MODE}" in
        mail) ;;
        *)
          # Su ↑/↓ la lista è già quella appena disegnata: il find NON si rifà
          # (era quello a far "scorrere" l'elenco per secondi a ogni freccia).
          if (( ${QUELO_RS_NO_RELOAD:-0} == 0 )); then
            quelo_rs_expand_load || true
          fi
          QUELO_RS_NO_RELOAD=0
          n_exp="${#expand_items[@]}"
          # Una riga in più per la lista: la riga vuota in fondo (dopo i
          # messaggi) non serve, e cosi' la navigazione mostra una voce in piu'
          # Resta comunque una riga libera prima della
          # legenda: lo stato va a content_last+2, la legenda a +4.
          avail=$(($(quelo_content_last_row) - r + 1))
          [[ -n "${QUELO_RS_MSG}" ]] && avail=$((avail - 2))
          quelo_bk_list_window "${QUELO_RS_SUB}" "${n_exp}" "${avail}"
          # Diagnostica: cosa la pagina ha davvero visto in questo elenco.
          local dir_ok=0
          [[ -n "${QUELO_RS_CUR:-}" && -d "${QUELO_RS_CUR}" ]] && dir_ok=1
          quelo_rs_log_listing "${QUELO_RS_MODE:-}" "${QUELO_RS_CUR:-}" "${dir_ok}" \
            "${n_exp}" "${avail}" "${QUELO_BK_LIST_OFF:-0}" "${QUELO_BK_LIST_MAX:-0}" || true
          # Geometria per il ridisegno mirato: titolo SENZA i contatori
          # (li aggiunge chi disegna), riga del titolo, prima riga della lista,
          # righe disponibili e finestra corrente.
          QUELO_RS_EXP_TITLE_BASE="${exp_title}"
          QUELO_RS_EXP_TITLE_ROW="${r}"
          QUELO_RS_EXP_FIRST_ROW=$((r + 1))
          QUELO_RS_EXP_AVAIL="${avail}"
          QUELO_RS_EXP_OFF="${QUELO_BK_LIST_OFF}"
          if ((n_exp > QUELO_BK_LIST_MAX)); then
            exp_title+="   $((QUELO_RS_SUB + 1))/${n_exp}"
            ((QUELO_BK_LIST_OFF > 0)) && exp_title+=" ^${QUELO_BK_LIST_OFF}"
            hid_below=$((n_exp - QUELO_BK_LIST_OFF - QUELO_BK_LIST_MAX))
            ((hid_below > 0)) && exp_title+=" v${hid_below}"
          fi
          ;;
      esac
      quelo_put_line_raw "${r}" "${C_TITLE}" "${exp_title}"
      r=$((r + 1))
      if [[ "${QUELO_RS_MODE}" == "mail" ]]; then
        quelo_put_line_raw "${r}" "${C_HINT}" "${T_BK_H_MAIL:-Destinatario avviso (vuoto = non inviare)}"
        r=$((r + 1))
      else
        for ((i = QUELO_BK_LIST_OFF; i < n_exp && i < QUELO_BK_LIST_OFF + QUELO_BK_LIST_MAX; i++)); do
          if ((i == QUELO_RS_SUB)); then
            quelo_put_line_raw "${r}" "${C_MENU_SEL}" " > ${expand_items[i]}"
          else
            quelo_put_line_raw "${r}" "${C_MENU}" "   ${expand_items[i]}"
          fi
          r=$((r + 1))
        done
      fi
    fi

    QUELO_RS_MSG_ROW=$((r + 1))
    if [[ -n "${QUELO_RS_MSG}" ]]; then
      r=$((r + 1))
      if [[ "${QUELO_RS_MSG_OK}" -eq 1 ]]; then col="${C_MENU_SEL}"; else col="${C_ALARM}"; fi
      quelo_put_line_raw "${r}" "${col}" "${QUELO_RS_MSG:0:${MENU_WIDTH}}"
      r=$((r + 1))
    fi

    quelo_status_set_after_content "${r}"
    quelo_rs_legend_paint
    quelo_busy_stop
  }

  # op=sim|avvia — Scrittura + Controllo, riga vuota come il backup restic.
  quelo_rs_run_job() {
    local op="$1"
    local dest_out need=0 free pct_l=0 det_l rc=0 rpid
    local nfiles=1 n_done=0 done=0 row row_l row_k=0
    local wrote="" wshow=0 spid bar_pct=""
    local bar_av="${T_BK_LBL_WRITE:-Scrittura}"
    local abort_reason="" abort_nav=0 nav_key
    local t0 t_ctrl=0 t_ctrl0=0 prog fd tf bd tb ad ndirs nnew src_tot
    local drop_cache_rc=0 pct_k=0 npack=0 mpack=0 det_k
    local srow job_errs=0 ctrl_ok=1 nsnap=0 stats_json
    local n_miss=0 n_extra=0 n_size=0 n_cont=0 dest_st=ok ctrl_abort=0
    local cmp_rc=0 phrase errn=0 cmp_line rs_owner_warn=0
    local sync_rc=0 sync_why=""
    local umount_err=""
    local last_wrote=""
    n_skipped=0
    b_skipped=0
    t0=$(quelo_date +%s)
    [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
    QUELO_RS_T0="${t0}"

    # I tasti usati per navigare possono essere ancora nel buffer: il polling
    # del job li scambierebbe per un ESC/M volontario e annullerebbe subito
    # il restore, tornando al menu senza scrivere niente.
    quelo_rs_drain_keys

    QUELO_RS_LAST_OP="$([[ "${op}" == "sim" ]] && echo SIMULAZIONE || echo AVVIA)"
    QUELO_RS_LAST_ESITO=""
    QUELO_RS_LAST_DETAIL=""
    QUELO_RS_ABORT_LOG=""
    QUELO_RS_MAIL_SENT=0
    QUELO_BK_BAR_TXT=()
    QUELO_BK_BAR_ROWS=()
    QUELO_RS_REPORT=""
    QUELO_RS_JOB_LOG=""
    QUELO_RS_LAST_HINT=""
    QUELO_RS_MOUNT_LOG="/tmp/quelo-rs-mount.log"
    QUELO_RS_MOUNT_ERR="/tmp/quelo-rs-mount.err"
    : >"${QUELO_RS_MOUNT_LOG}" 2>/dev/null || true
    : >"${QUELO_RS_MOUNT_ERR}" 2>/dev/null || true
    QUELO_RS_CTRL_ERR=0
    QUELO_RS_CTRL_MSG=""
    QUELO_RS_ERR_HINT=""
    QUELO_RS_SKIPPED_ALL=0

    dest_out=""
    QUELO_RS_LAST_OUT=""
    QUELO_RS_JOB_DIRNAME=""
    QUELO_RS_DST_PREEXISTED=0
    QUELO_RS_DST_OVERWRITE=0

    if ! command -v restic >/dev/null 2>&1; then
      quelo_rs_job_fail_early "${T_RS_JF_NORESTIC:-restic non e in questa ISO.}" \
        "${T_RS_JF_NORESTIC_H:-Manca il comando restic}"
      return 1
    fi
    if [[ -z "${QUELO_RS_REPO}" || -z "${QUELO_RS_DST}" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_SET_BK_DST:-Imposta BACKUP DA USARE e DESTINAZIONE.}"
      return 1
    fi
    if ! quelo_bk_restic_is_repo "${QUELO_RS_REPO}"; then
      quelo_rs_job_fail_early "${T_RS_JF_NOTREPO:-BACKUP DA USARE non e un repo restic.}"
      return 1
    fi
    if [[ -z "${QUELO_RS_PASS_FILE}" || ! -s "${QUELO_RS_PASS_FILE}" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_NOPASS:-Manca QUELO-RESTIC.pass nel repo.}"
      return 1
    fi
    nsnap="$(quelo_bk_restic_snap_n "${QUELO_RS_REPO}")"
    if [[ "${nsnap}" == "0" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_NOSNAP:-Nessuno snapshot in questo repo.}"
      return 1
    fi
    if ! quelo_rs_load_snap_meta; then
      quelo_rs_job_fail_early "${T_RS_JF_NOPATH:-Non leggo il path dello snapshot.}"
      return 1
    fi
    dest_out="$(quelo_rs_out_path "${QUELO_RS_DST}")"
    QUELO_RS_LAST_OUT="${dest_out}"
    QUELO_RS_JOB_DIRNAME="$(basename "${dest_out}")"
    if quelo_bk_path_inside "${dest_out}" "${QUELO_RS_REPO}" \
      || quelo_bk_path_inside "${QUELO_RS_REPO}" "${dest_out}"; then
      quelo_rs_job_fail_early "${T_RS_JF_SAMEREPO:-La cartella nuova coinciderebbe col repo.}" \
        "${T_RS_JF_CHOOSE_DST:-Scegli un altra DESTINAZIONE.}"
      return 1
    fi
    if [[ -n "${QUELO_RS_SNAP_PATH}" ]] && {
         quelo_bk_path_inside "${dest_out}" "${QUELO_RS_SNAP_PATH}" \
           || quelo_bk_path_inside "${QUELO_RS_SNAP_PATH}" "${dest_out}"
       }; then
      quelo_rs_job_fail_early "${T_RS_JF_SAMESRC:-La cartella nuova e la sorgente del backup.}" \
        "${T_RS_JF_CHOOSE_DST:-Scegli un altra DESTINAZIONE.}"
      return 1
    fi
    if [[ "${op}" != "sim" && -e "${dest_out}" ]]; then
      case "${QUELO_RS_DST_RESPONSE:-}" in
        aggiorna)
          QUELO_RS_DST_PREEXISTED=1
          QUELO_RS_DST_OVERWRITE=0
          ;;
        sovrascrivi)
          QUELO_RS_DST_PREEXISTED=1
          QUELO_RS_DST_OVERWRITE=1
          rm -rf "${dest_out}" 2>/dev/null || {
            quelo_rs_job_fail_early "$(quelo_fmt "${T_RS_JF_RM_KO:-Non riesco a svuotare @NAME@.}" "NAME=$(basename "${dest_out}")")" \
              "${T_RS_JF_RM_NO:-Sovrascrittura non eseguita.}"
            return 1
          }
          ;;
        *)
          quelo_rs_job_fail_early "$(quelo_fmt "${T_RS_JF_EXISTS:-C e gia @NAME@.}" "NAME=$(basename "${dest_out}")")" \
            "${T_RS_JF_ASK:-Scegli: Aggiorna, Sovrascrivi, o un altra DESTINAZIONE.}"
          return 1
          ;;
      esac
    else
      QUELO_RS_DST_PREEXISTED=0
      QUELO_RS_DST_OVERWRITE=0
    fi

    if [[ "${op}" == "sim" ]]; then
      QUELO_RS_LAST_HINT="${T_RS_HINT_SIM:-Simulazione · non scrive sul disco}"
    else
      QUELO_RS_LAST_HINT="${T_RS_CAP_RESTIC:-restic · ultimo snapshot · cartella nuova}"
    fi
    QUELO_RS_MODE="run"
    quelo_submenu_frame
    row="$(quelo_draw_header_block "RESTORE")"
    row="${row//[^0-9]/}"
    [[ -n "${row}" ]] || row=$((MENU_ROW + 2))
    quelo_put_line_raw "${row}" "${C_MENU_SEL}" \
      "$(quelo_rs_op_label) · restic · ${QUELO_RS_JOB_DIRNAME}"
    row=$((row + 2))
    quelo_put_line_raw "${row}" "${C_HINT}" "${QUELO_RS_LAST_HINT}"
    row=$((row + 2))
    quelo_put_line_raw "${row}" "${C_TEXT}" "← ${QUELO_RS_REPO}"
    row=$((row + 1))
    quelo_put_line_raw "${row}" "${C_TEXT}" "→ ${dest_out}"
    row=$((row + 2))
    row_l="${row}"
    quelo_bk_draw_bar "${row_l}" "${bar_av}" 0 "${T_RS_D_SNAP:-snapshot}" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    row_k=$((QUELO_BK_BAR_ROW_LAST + 1))
    # Senza controllo: la barra «Controllo» NON si disegna.
    if [[ "${QUELO_RS_CTRL}" == "con" ]]; then
      quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    fi
    quelo_status_set_after_content "$((QUELO_BK_BAR_ROW_LAST + 1))"
    quelo_put_legend "${T_RS_LEG_CANCEL:-[ESC] Annulla  ·  [M] Menu principale}"
    quelo_busy_stop

    quelo_bk_busy "${T_RS_BUSY_ESTIMATE:-STIMA}"
    quelo_bk_draw_bar "${row_l}" "${bar_av}" 0 "${T_RS_D_SNAP_W:-peso snapshot…}" "${T_BK_ST_PREP:-preparazione…}" 0 >/dev/null
    stats_json="$(quelo_rs_restic_cmd stats latest --mode restore-size --json \
      2>/tmp/quelo-rs-stats.err || true)"
    need="$(printf '%s\n' "${stats_json}" | quelo_rs_snap_bytes)"
    [[ "${need}" =~ ^[0-9]+$ ]] || need=0
    nfiles="${nsnap}"
    ((nfiles < 1)) && nfiles=1
    free="$(quelo_bk_fs_free "${QUELO_RS_DST}")"

    if [[ "${op}" != "sim" && "${need}" -gt 0 && "${free}" -le "${need}" ]]; then
      quelo_busy_stop
      quelo_bk_draw_bar "${row_l}" "${bar_av}" 0 "$(quelo_bk_human "${need}")" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_NOSPACE_NAME:-SPAZIO INSUFFICIENTE su @NAME@: servono ~@NEED@, liberi @FREE@. Scegli una destinazione diversa.}" "NAME=$(basename "${QUELO_RS_DST}")" "NEED=$(quelo_bk_human "${need}")" "FREE=$(quelo_bk_human "${free}")")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ERRORE"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      QUELO_RS_ERR_HINT="spazio insufficiente"
      quelo_rs_write_job_log 0 0 "${nfiles}" 0 "${need}" 0 || true
      quelo_rs_send_notify_mail || true
      quelo_put_legend "${T_RS_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in enter|""|esc) break ;; m|M) return 3 ;; esac
      done
      quelo_rs_begin_umounts
      return 1
    fi

    if [[ "${op}" != "sim" ]]; then
      mkdir -p "${dest_out}" || {
        quelo_busy_stop
        quelo_rs_mode_idle
        quelo_rs_job_fail_early "$(quelo_fmt "${T_RS_JF_MKDIR_KO:-ERRORE: crea @P@}" "P=${dest_out}")"
        return 1
      }
    fi

    : >/tmp/quelo-rs-job.out
    quelo_bk_busy "RESTORE"
    quelo_bk_draw_bar "${row_l}" "${bar_av}" 0 \
      "$(quelo_bk_det_lettura_di 0 "${nfiles}" 0 "${need}")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null

    # La simulazione non scrive niente: li' il disco non ha nulla da dire e la
    # barra resta quella di restic.
    pct_l_max=0
    if [[ "${op}" != "sim" ]]; then
      quelo_rs_written_start "${dest_out}"
    fi

    if [[ "${op}" == "sim" ]]; then
      RESTIC_PROGRESS_FPS=4 quelo_rs_restic_cmd restore latest \
        --target "${dest_out}" --json --dry-run \
        >/tmp/quelo-rs-job.out 2>&1 &
    else
      RESTIC_PROGRESS_FPS=4 quelo_rs_restic_cmd restore latest \
        --target "${dest_out}" --json \
        >/tmp/quelo-rs-job.out 2>&1 &
    fi
    rpid=$!
    while kill -0 "${rpid}" 2>/dev/null; do
      prog="$(quelo_bk_restic_progress_line /tmp/quelo-rs-job.out)"
      read -r pct_l fd tf bd tb ad ndirs nnew _ <<< "${prog}"
      [[ "${pct_l}" =~ ^[0-9]+$ ]] || pct_l=0
      [[ "${fd}" =~ ^[0-9]+$ ]] || fd=0
      [[ "${tf}" =~ ^[0-9]+$ ]] || tf="${nfiles}"
      [[ "${bd}" =~ ^[0-9]+$ ]] || bd=0
      [[ "${tb}" =~ ^[0-9]+$ ]] || tb="${need}"
      ((tf < 1)) && tf="${nfiles}"
      src_tot="${tb}"
      ((src_tot > 0)) || src_tot="${need}"
      n_done="${fd}"
      done="${bd}"
      wrote=""
      wshow="${bd}"
      if [[ "${op}" != "sim" ]]; then
        wrote="$(quelo_rs_written_now 2>/dev/null || true)"
        if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
          wshow="${wrote}"
          ((wshow > src_tot)) && wshow="${src_tot}"
        fi
      fi
      # Barra "${T_BK_LBL_WRITE:-Scrittura}": solo byte (disco e restic), mai la percentuale sui
      # file. Se nessuna delle due misure c'è, la barra resta ferma: meglio
      # ferma che bugiarda. Vedi quelo_rs_write_bar_pct.
      bar_pct="$(quelo_rs_write_bar_pct "${wrote}" "${bd}" "${src_tot}" "${tb}")"
      if [[ "${bar_pct}" =~ ^[0-9]+$ ]]; then
        pct_l="${bar_pct}"
      else
        pct_l="${pct_l_max}"
      fi
      # La barra Scrittura non deve mai arretrare: si tiene il massimo.
      ((pct_l < 0)) && pct_l=0
      ((pct_l > 10000)) && pct_l=10000
      ((pct_l > pct_l_max)) && pct_l_max="${pct_l}"
      pct_l="${pct_l_max}"
      det_l="$(quelo_bk_det_lettura_di "${fd}" "${tf}" "${wshow}" "${src_tot}")"
      quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav_key}" in
        esc)
          quelo_bk_stop_job_pid "${rpid}"
          wait "${rpid}" 2>/dev/null || true
          abort_reason="${T_RS_ABORT_ESC_JOB:-ESC (annullato dall’utente)}"
          abort_nav=1
          rc=130
          break
          ;;
        m|M)
          quelo_bk_stop_job_pid "${rpid}"
          wait "${rpid}" 2>/dev/null || true
          abort_reason="${T_RS_ABORT_MENU:-M (menu principale - job interrotto)}"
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

    # FAT/exFAT non hanno proprietario: restic (root) tenta lchown su ogni voce,
    # incassa EPERM e chiude con rc=1 anche con tutti i byte scritti. Se il log
    # dice esattamente questo, il ripristino e' riuscito: si prosegue col ramo
    # OK (sync + controllo) e il messaggio finale porta l'avviso. Qualunque altro
    # errore, o byte incompleti, lasciano rc com'e' e resta ERRORE.
    if [[ "${op}" != "sim" && -z "${abort_reason}" && "${rc}" -ne 0 ]] \
      && quelo_rs_only_owner_errors /tmp/quelo-rs-job.out; then
      rs_owner_warn=1
      rc=0
    fi
    quelo_busy_stop
    prog="$(quelo_bk_restic_progress_line /tmp/quelo-rs-job.out)"
    read -r pct_l fd tf bd tb ad ndirs nnew _ <<< "${prog}"
    [[ "${fd}" =~ ^[0-9]+$ ]] || fd=0
    [[ "${tf}" =~ ^[0-9]+$ ]] || tf="${nfiles}"
    [[ "${bd}" =~ ^[0-9]+$ ]] || bd=0
    [[ "${tb}" =~ ^[0-9]+$ ]] || tb="${need}"
    src_tot="${tb}"
    ((src_tot > 0)) || src_tot="${need}"
    n_done="${fd}"
    done="${bd}"
    ((tf < 1)) && tf="${nfiles}"
    nfiles="${tf}"
    wshow="${bd}"
    if [[ "${op}" != "sim" && "${rc}" -eq 0 && -z "${abort_reason}" ]]; then
      read -r n_skipped b_skipped <<< "$(quelo_rs_skip_summary /tmp/quelo-rs-job.out)"
      [[ "${n_skipped}" =~ ^[0-9]+$ ]] || n_skipped=0
      [[ "${b_skipped}" =~ ^[0-9]+$ ]] || b_skipped=0
      if ((n_skipped > 0)) && ((b_skipped >= src_tot)) && ((src_tot > 0)); then
        QUELO_RS_SKIPPED_ALL=1
      fi
    fi
    if [[ "${op}" != "sim" ]]; then
      wrote="$(quelo_rs_written_now 2>/dev/null || true)"
      if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
        wshow="${wrote}"
        ((wshow > src_tot)) && wshow="${src_tot}"
      fi
      pct_l="$(quelo_rs_write_pct "${pct_l}" "${wrote}" "${src_tot}")"
    fi
    det_l="$(quelo_bk_det_lettura_di "${fd}" "${tf}" "${wshow}" "${src_tot}")"

    # restic consegna i byte al filesystem e li considera presi, ma il disco
    # puo' avere ancora coda. Se restic dichiara 100 mentre i byte posati
    # crescono ancora, la % non e' informativa: si tiene la barra "in corso"
    # e si mostra quanto e' davvero atterrato sul disco.
    if [[ "${op}" != "sim" && -z "${abort_reason}" && "${rc}" -eq 0 ]]; then
      quelo_bk_busy "RESTORE"
      sync -f "${dest_out}" 2>/dev/null &
      spid=$!
      last_wrote=""
      while kill -0 "${spid}" 2>/dev/null; do
        wrote="$(quelo_rs_written_now 2>/dev/null || true)"
        if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
          wshow="${wrote}"
          ((wshow > src_tot)) && wshow="${src_tot}"
          last_wrote="${wrote}"
        fi
        if ((wshow < src_tot)); then
          pct_l="$(quelo_rs_write_pct 10000 "${last_wrote}" "${src_tot}")"
          det_l="$(quelo_bk_det_lettura_di "${fd}" "${tf}" "${wshow}" "${src_tot}")"
          quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" \
            "${T_RS_ST_WRITING:-scrivo su disco...}" 0 >/dev/null
        else
          quelo_bk_draw_bar "${row_l}" "${bar_av}" 10000 "${det_l}" \
            "${T_RS_ST_ON_DISK:-sul disco}" 0 >/dev/null
        fi
        sleep 0.25
      done
      wait "${spid}"
      sync_rc=$?
      quelo_busy_stop
      wshow="${src_tot}"
      det_l="$(quelo_bk_det_lettura_di "${fd}" "${tf}" "${wshow}" "${src_tot}")"
      if ((sync_rc != 0)); then
        sync_why="$(quelo_rs_sync_hint "${sync_rc}" "${QUELO_RS_DST}")"
        quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" \
          "$(quelo_fmt "${T_RS_D_ERR:-ERRORE: @WHY@}" "WHY=${sync_why}")" 0 >/dev/null
      else
        quelo_bk_draw_bar "${row_l}" "${bar_av}" 10000 "${det_l}" \
          "${T_RS_ST_ON_DISK:-sul disco}" 1 >/dev/null
      fi
    fi

    if [[ -n "${abort_reason}" ]]; then
      QUELO_RS_ABORT_LOG="/tmp/quelo-rs-abort.log"
      {
        printf 'Quelo Disk Utility — LOG ABORT RESTORE\n'
        printf 'Motivo: %s\n' "${abort_reason}"
        printf 'Repo: %s\n' "${QUELO_RS_REPO}"
        printf 'Output: %s\n' "${dest_out}"
        printf '\n--- restic ---\n'
        tail -n 80 /tmp/quelo-rs-job.out 2>/dev/null || true
      } >"${QUELO_RS_ABORT_LOG}"
      quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_CANCEL_PRE:-ANNULLATO: @R@}" "R=${abort_reason}")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ANNULLATO"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      quelo_rs_write_job_log 0 0 "${nfiles}" "${n_done}" "${need}" "${done}" || true
      quelo_rs_send_notify_mail || true
    elif [[ "${rc}" -ne 0 ]]; then
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_ERR_RESTIC:-ERRORE restic restore (rc=@RC@).}" "RC=${rc}")"
      quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" "$(quelo_fmt "${T_BK_ST_ERROR_RC:-ERRORE: rc=@RC@}" "RC=${rc}")" 0 >/dev/null
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ERRORE"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      QUELO_RS_ERR_HINT="restic restore (rc=${rc})"
      quelo_rs_write_job_log 0 0 "${nfiles}" "${n_done}" "${need}" "${done}" || true
      quelo_rs_send_notify_mail || true
    else
      n_miss=0 n_extra=0 n_size=0 n_cont=0
      dest_st=ok
      ctrl_abort=0
      : >"${QUELO_RS_CTRL_LOG}"
      : >/tmp/quelo-rs-verify.out

      if [[ "${QUELO_RS_CTRL}" == "con" && "${op}" != "sim" \
        && "${QUELO_RS_CTRL_LVL}" == "completo" ]]; then
        quelo_bk_busy "${T_RS_BUSY_CHECK:-CONTROLLO}"
        quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 \
          "${T_RS_D_CMP_SNAP:-confronto il contenuto con lo snapshot}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
        quelo_bk_restic_drop_pagecache
        drop_cache_rc=$?
        t_ctrl0=$(quelo_date +%s)
        # Da dove leggera' restic: repo e destinazione. Serve per misurare il
        # lavoro della verifica (restic in dry-run non manda byte).
        quelo_rs_reads_start "${QUELO_RS_REPO}" "${dest_out}"
        ctrl_tot="${src_tot}"
        ((ctrl_tot > 0)) || ctrl_tot="${need}"
        # Totale voci noto PRIMA: senza questo il dry-run stima il totale mentre
        # procede e il rapporto schizza a 100% per poi tornare indietro.
        n_ctrl_tot=0
        if quelo_rs_restic_cmd ls --json latest >/tmp/quelo-rs-ctrl-ls.json 2>/dev/null; then
          n_ctrl_tot="$(quelo_rs_ls_count /tmp/quelo-rs-ctrl-ls.json)"
          [[ "${n_ctrl_tot}" =~ ^[0-9]+$ ]] || n_ctrl_tot=0
        fi
        : >/tmp/quelo-rs-verify.out
        : >/tmp/quelo-rs-verify.out.prog
        # Campioni del controllo legati a questo job: il log dirà
        # quali misure si muovevano (byte del repo, voci, pct) e a che punto.
        QUELO_RS_CTRL_SAMPLES_T0="${QUELO_RS_T0:-}"
        QUELO_RS_CTRL_SAMPLES=()
        RESTIC_PROGRESS_FPS=4 quelo_rs_restic_cmd -vv restore latest \
          --target "${dest_out}" --dry-run --json \
          >/tmp/quelo-rs-verify.out 2>&1 &
        rpid=$!
        while kill -0 "${rpid}" 2>/dev/null; do
          prog="$(quelo_rs_ctrl_progress_line /tmp/quelo-rs-verify.out)"
          read -r _pct_dryrun fd tf ctrl_bd ctrl_bt _ <<< "${prog}"
          [[ "${fd}" =~ ^[0-9]+$ ]] || fd=0
          [[ "${tf}" =~ ^[0-9]+$ ]] || tf=0
          [[ "${ctrl_bd}" =~ ^[0-9]+$ ]] || ctrl_bd=0
          [[ "${ctrl_bt}" =~ ^[0-9]+$ ]] || ctrl_bt=0
          ((tf > n_ctrl_tot)) && n_ctrl_tot="${tf}"
          rb="$(quelo_rs_reads_now 2>/dev/null || echo 0)"
          [[ "${rb}" =~ ^[0-9]+$ ]] || rb=0
          # I BYTE prima di tutto: restic pianifica tutte le voci
          # all'inizio, quindi `fd/tot` satura subito e col `max` la barra
          # restava inchiodata al 70% mentre i byte avanzavano (log:
          # 0 → 2.461.211.888 letti, barra ferma). Voci e % dry-run sono il ripiego.
          if ((rb > 0 && ctrl_tot > 0)); then
            pct_k=$((rb * 10000 / ctrl_tot))
            ((pct_k > 10000)) && pct_k=10000
          else
            if ((n_ctrl_tot > 0)); then
              pct_k=$((fd * 10000 / n_ctrl_tot))
              ((pct_k > 10000)) && pct_k=10000
            else
              pct_k=0
            fi
            [[ "${_pct_dryrun}" =~ ^[0-9]+$ ]] || _pct_dryrun=0
            ((_pct_dryrun > pct_k)) && pct_k="${_pct_dryrun}"
          fi
          if ((rb > 0)); then
            det_k="$(quelo_fmt "${T_RS_D_CONTENT:-contenuto · @A@ di @B@ · @D@/@T@ voci}" "A=$(quelo_bk_human "${rb}" 2)" "B=$(quelo_bk_human "${ctrl_tot}" 2)" "D=${fd}" "T=${n_ctrl_tot}")"
          elif ((ctrl_bt > 0)); then
            det_k="$(quelo_fmt "${T_RS_D_CONTENT2:-contenuto · @A@ di @B@ (@D@ / @T@ voci)}" "A=$(quelo_bk_human "${ctrl_bd}" 2)" "B=$(quelo_bk_human "${ctrl_bt}" 2)" "D=${fd}" "T=${n_ctrl_tot}")"
          elif ((n_ctrl_tot > 0)); then
            det_k="$(quelo_fmt "${T_RS_D_CONTENT3:-contenuto · @D@ / @T@ voci}" "D=${fd}" "T=${n_ctrl_tot}")"
          else
            # Nessuna misura disponibile: si dice da quanto sta lavorando,
            # invece di mostrare uno 0% che non vuol dire niente.
            nowt="$(quelo_date +%s 2>/dev/null || date +%s)"
            el=0
            ((QUELO_RS_R_T0 > 0 && nowt > QUELO_RS_R_T0)) && el=$((nowt - QUELO_RS_R_T0))
            det_k="$(quelo_fmt "${T_RS_D_VERIFY:-verifica contenuto · @S@s}" "S=${el}")"
          fi
          quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" \
            "$(quelo_rs_ctrl_weighted_pct contenuto "${pct_k}" "${ctrl_base_k:-0}")" \
            "${det_k}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
          # CAMPIONE: numeri grezzi di questa fase, legati al job.
          if [[ "${QUELO_RS_CTRL_SAMPLES_T0}" == "${QUELO_RS_T0:-}" ]]; then
            QUELO_RS_CTRL_SAMPLES+=("$(printf '%(%H:%M:%S)T' -1) motore=restic fase=contenuto fd=${fd:-0}/${n_ctrl_tot:-0} rb=${rb:-0} ctrl_tot=${ctrl_tot:-0} pct_k=${pct_k:-0} pct=$(quelo_rs_ctrl_weighted_pct contenuto "${pct_k}" "${ctrl_base_k:-0}")")
            ((${#QUELO_RS_CTRL_SAMPLES[@]} > 24)) && QUELO_RS_CTRL_SAMPLES=("${QUELO_RS_CTRL_SAMPLES[@]:1}")
            QUELO_RS_CTRL_DISK_SRC="${QUELO_RS_R_DISK:-}"
            QUELO_RS_CTRL_SECT0_SRC="${QUELO_RS_R_SECT0:-0}"
            QUELO_RS_CTRL_DISK_DST="${QUELO_RS_RD_DISK:-}"
            QUELO_RS_CTRL_SECT0_DST="${QUELO_RS_RD_SECT0:-0}"
            QUELO_RS_CTRL_DONE="${fd:-0}"
            QUELO_RS_CTRL_PCT="${pct_k:-0}"
            QUELO_RS_CTRL_RCHAR="${rb:-0}"
          fi
          nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
          case "${nav_key}" in
            esc|m|M)
              quelo_bk_stop_job_pid "${rpid}"
              wait "${rpid}" 2>/dev/null || true
              ctrl_abort=1
              break
              ;;
          esac
          # restic scrive 4 volte al secondo: senza pausa si rilegge il file
          # piu' volte di quanto venga aggiornato e i numeri restano indietro.
          sleep 0.25
        done
        if [[ "${ctrl_abort}" -eq 0 ]]; then
          wait "${rpid}"
          ctrl_ok=$?
          n_cont="$(quelo_rs_verify_updated /tmp/quelo-rs-verify.out /dev/null)"
          [[ "${n_cont}" =~ ^[0-9]+$ ]] || n_cont=0
          if ((ctrl_ok != 0 && n_cont == 0)); then
            dest_st=snap
          fi
        fi
        {
          printf '\n--- restic restore --dry-run (contenuto) rc=%s ---\n' "${ctrl_ok:-0}"
          tail -n 40 /tmp/quelo-rs-verify.out 2>/dev/null || true
        } >>"${QUELO_RS_CTRL_LOG}" 2>/dev/null || true
        if ((drop_cache_rc != 0)); then
          printf '%s\n' "ATTENZIONE: drop_caches non disponibile, puo' leggere dalla cache." \
            >>"${QUELO_RS_CTRL_LOG}"
        fi
        quelo_busy_stop
      fi

      if [[ "${op}" != "sim" ]]; then
        # Spostamento dentro la stessa partizione, non una seconda copia: senza
        # dirlo sembra che il restore riparta da capo.
        quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" \
          "${T_RS_D_FIXNAME:-sistemo il nome della cartella}" 0 >/dev/null
        if ! quelo_rs_flatten_restore "${dest_out}" "${QUELO_RS_SNAP_PATH}"; then
          QUELO_RS_MSG="${T_RS_M_ERR_LIVE:-ERRORE: i file restano sotto il path del live.}"
          quelo_bk_draw_bar "${row_l}" "${bar_av}" "${pct_l}" "${det_l}" "${T_RS_ST_ERR_FOLDER:-ERRORE: cartella}" 0 >/dev/null
          QUELO_RS_MSG_OK=0
          QUELO_RS_LAST_ESITO="ERRORE"
          QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
          QUELO_RS_ERR_HINT="${T_RS_H_LIVE:-i file restano sotto il path del live}"
        fi
      fi
      if [[ "${QUELO_RS_LAST_ESITO}" != "ERRORE" ]]; then
      if ((sync_rc == 0)); then
        quelo_bk_draw_bar "${row_l}" "${bar_av}" 10000 "${det_l}" "OK" 1 >/dev/null
      fi
      if [[ "${QUELO_RS_CTRL}" == "con" && "${op}" != "sim" ]]; then
        QUELO_RS_CTRL_RAN=1
        if [[ "${ctrl_abort}" -ne 0 ]]; then
          quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" "${pct_k:-0}" "—" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
          QUELO_RS_MSG="${T_RS_M_CTRL_ABORTED:-ANNULLATO: controllo interrotto}"
          QUELO_RS_MSG_OK=0
          QUELO_RS_LAST_ESITO="ANNULLATO"
          QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
        else
        quelo_bk_busy "${T_RS_BUSY_CHECK:-CONTROLLO}"
        [[ "${t_ctrl0}" =~ ^[0-9]+$ && "${t_ctrl0}" -gt 0 ]] || t_ctrl0=$(quelo_date +%s)
        quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" \
          "$(quelo_rs_ctrl_weighted_pct nomi 0)" "${T_RS_D_NAMES:-nomi e pesi…}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
        : >/tmp/quelo-rs-ls.json
        quelo_rs_restic_cmd ls --json latest >/tmp/quelo-rs-ls.json 2>/tmp/quelo-rs-ls.err
        ctrl_ok=$?
        # Totale voci dallo snapshot intero: e' il numero vero, non la stima del
        # dry-run. Serve a far partire la fase "nomi e pesi" con un denominatore
        # noto, altrimenti la barra la finisce subito e sembra piena a vuoto.
        n_ctrl_tot=0
        if ((ctrl_ok == 0)) && [[ -s /tmp/quelo-rs-ls.json ]]; then
          n_ctrl_tot="$(quelo_rs_ls_count /tmp/quelo-rs-ls.json)"
          [[ "${n_ctrl_tot}" =~ ^[0-9]+$ ]] || n_ctrl_tot=0
        fi
        if ((ctrl_ok != 0)) || [[ ! -s /tmp/quelo-rs-ls.json ]]; then
          dest_st=snap
          {
            printf '\n--- restic ls FALLITO rc=%s ---\n' "${ctrl_ok}"
            cat /tmp/quelo-rs-ls.err 2>/dev/null || true
          } >>"${QUELO_RS_CTRL_LOG}" 2>/dev/null || true
        else
          : >/tmp/quelo-rs-ctrl.prog
          : >/tmp/quelo-rs-cmp.out
          quelo_rs_dest_align "${dest_out}" "${QUELO_RS_SNAP_PATH}" \
            "${QUELO_RS_CTRL_LOG}" /tmp/quelo-rs-ctrl.prog /tmp/quelo-rs-ls.json \
            >/tmp/quelo-rs-cmp.out 2>/tmp/quelo-rs-cmp.err &
          rpid=$!
          while kill -0 "${rpid}" 2>/dev/null; do
            read -r fd tf bdone btot _ </tmp/quelo-rs-ctrl.prog 2>/dev/null || true
            [[ "${fd}" =~ ^[0-9]+$ ]] || fd=0
            [[ "${tf}" =~ ^[0-9]+$ ]] || tf=0
            [[ "${bdone}" =~ ^[0-9]+$ ]] || bdone=0
            [[ "${btot}" =~ ^[0-9]+$ ]] || btot=0
            # Se il conteggio preventivo e' riuscito, quello e' il totale vero.
            ((n_ctrl_tot > 0)) && tf="${n_ctrl_tot}"
            if ((tf > 0)); then
              pct_k=$((fd * 10000 / tf))
              ((pct_k > 10000)) && pct_k=10000
            else
              pct_k=0
            fi
            # Poche voci enormi = pochi gradini: si guarda anche ai byte, cosi'
            # la barra scorre anche con 12 file da 3 GB ciascuno.
            if ((btot > 0)); then
              pct_b=$((bdone * 10000 / btot))
              ((pct_b > 10000)) && pct_b=10000
              ((pct_b > pct_k)) && pct_k="${pct_b}"
              det_k="$(quelo_fmt "${T_RS_D_NAMES_W:-nomi e pesi · @A@ di @B@ (@D@/@T@ voci)}" "A=$(quelo_bk_human "${bdone}" 2)" "B=$(quelo_bk_human "${btot}" 2)" "D=${fd}" "T=${tf}")"
            elif ((tf > 0)); then
              det_k="$(quelo_fmt "${T_RS_D_NAMES_W2:-nomi e pesi · @D@ / @T@ voci}" "D=${fd}" "T=${tf}")"
            else
              det_k="${T_RS_D_NAMES:-nomi e pesi…}"
            fi
            # Il valore raggiunto qui e' la base da cui riparte la fase
            # contenuto: senza, la barra tornerebbe indietro.
            ctrl_base_k="$(quelo_rs_ctrl_weighted_pct nomi "${pct_k}")"
            quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" \
              "${ctrl_base_k}" "${det_k}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
            nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
            case "${nav_key}" in
              esc|m|M)
                quelo_bk_stop_job_pid "${rpid}"
                wait "${rpid}" 2>/dev/null || true
                ctrl_abort=1
                break
                ;;
            esac
            sleep 0.25
          done
          if [[ "${ctrl_abort}" -eq 0 ]]; then
            wait "${rpid}"
            cmp_rc=$?
            cmp_line="$(tail -n 1 /tmp/quelo-rs-cmp.out 2>/dev/null || true)"
            if [[ "${cmp_line}" == RS_CMP* ]]; then
              read -r _ n_miss n_extra n_size _ _ <<< "${cmp_line}"
            elif [[ "${dest_st}" == "ok" ]]; then
              dest_st=snap
            fi
            [[ "${n_miss}" =~ ^[0-9]+$ ]] || n_miss=0
            [[ "${n_extra}" =~ ^[0-9]+$ ]] || n_extra=0
            [[ "${n_size}" =~ ^[0-9]+$ ]] || n_size=0
            if [[ "${dest_st}" == "ok" ]]; then
              if ((cmp_rc == 2)); then dest_st=dest
              elif ((cmp_rc == 3)); then dest_st=snap
              fi
            fi
            if [[ -s /tmp/quelo-rs-verify.out ]]; then
              n_cont="$(quelo_rs_verify_updated /tmp/quelo-rs-verify.out "${QUELO_RS_CTRL_LOG}")"
              [[ "${n_cont}" =~ ^[0-9]+$ ]] || n_cont=0
            fi
          fi
        fi
        t_ctrl=$(($(quelo_date +%s) - t_ctrl0))
        ((t_ctrl < 0)) && t_ctrl=0
        quelo_busy_stop
        if [[ "${ctrl_abort}" -ne 0 ]]; then
          quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" "${pct_k:-0}" "—" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
          QUELO_RS_MSG="${T_RS_M_CTRL_ABORTED:-ANNULLATO: controllo interrotto}"
          QUELO_RS_MSG_OK=0
          QUELO_RS_LAST_ESITO="ANNULLATO"
          QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
        else
          phrase="$(quelo_rs_ctrl_phrase "${dest_st}" "${n_miss}" "${n_extra}" \
            "${n_size}" "${n_cont}")"
          errn=$((n_miss + n_extra + n_size + n_cont))
          [[ "${errn}" =~ ^[0-9]+$ ]] || errn=0
          QUELO_RS_CTRL_MSG="${phrase}"
          if [[ "${dest_st}" != "ok" ]] || ((errn > 0)); then
            ((errn < 1)) && errn=1
            QUELO_RS_CTRL_ERR="${errn}"
            quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${phrase}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
            QUELO_RS_MSG="${phrase}"
            QUELO_RS_MSG_OK=0
            QUELO_RS_LAST_ESITO="ERRORE"
            QUELO_RS_LAST_DETAIL="Controllo: ${phrase}"
            QUELO_RS_ERR_HINT="${phrase}"
          else
            QUELO_RS_CTRL_ERR=0
            quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${phrase}" "OK" 1 >/dev/null
          fi
        fi
        fi
      fi
      if ((sync_rc != 0)) && [[ "${QUELO_RS_LAST_ESITO}" != "ANNULLATO" ]]; then
        sync_why="$(quelo_rs_sync_hint "${sync_rc}" "${QUELO_RS_DST}")"
        QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_ERR_SYNC:-ERRORE: scrittura non completata - @WHY@.}" "WHY=${sync_why}")"
        QUELO_RS_MSG_OK=0
        QUELO_RS_LAST_ESITO="ERRORE"
        QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG} (sync rc=${sync_rc})"
        QUELO_RS_ERR_HINT="${sync_why}"
      fi
      if [[ -z "${QUELO_RS_LAST_ESITO}" ]]; then
        if [[ "${op}" == "sim" ]]; then
          QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_SIM_OK:-SIM OK · @PATH@}" "PATH=${dest_out}")"
        elif [[ "${rs_owner_warn}" -eq 1 ]]; then
          # Dati tutti sul disco; solo la proprieta' non e' applicabile.
          QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_RUN_WARN:-AVVIA OK · @PATH@ · avviso: dati ripristinati, proprieta non applicabili (FAT/exFAT)}" "PATH=$(basename "${dest_out}")")"
        elif [[ "${QUELO_RS_SKIPPED_ALL}" -eq 1 ]]; then
          QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_RUN_NOTHING:-AVVIA OK (nessun file copiato: gia presenti e identici) · @PATH@}" "PATH=${dest_out}")"
        else
          QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_RUN_OK:-AVVIA OK · @PATH@}" "PATH=${dest_out}")"
        fi
        QUELO_RS_MSG_OK=1
        QUELO_RS_LAST_ESITO="OK"
        QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      fi
      fi
    fi

    local t_tot
    t_tot=$(($(quelo_date +%s) - t0))
    ((t_tot < 0)) && t_tot=0
    quelo_rs_write_job_log "${t_tot}" "${t_ctrl}" \
      "${nfiles}" "${n_done}" "${need}" "${done}" || true
    job_errs="$(quelo_rs_errs_now)"
    if quelo_rs_draw_verdict "${QUELO_BK_BAR_ROW_LAST}" "${job_errs}"; then
      quelo_status_set_after_content "$((QUELO_RS_VERDICT_ROW + 1))" || true
    else
      srow="$(quelo_status_row 2>/dev/null || true)"
      if [[ "${srow}" =~ ^[0-9]+$ ]]; then
        quelo_put_line_raw "${srow}" "${QUELO_RS_VERDICT_COLOR}" "${QUELO_RS_VERDICT_LINE}"
      fi
    fi
    quelo_rs_send_notify_mail || true
    quelo_put_legend "${T_RS_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
    while true; do
      key="$(quelo_read_key 2>/dev/null || true)"
      case "${key}" in
        enter|""|esc) break ;;
        m|M) abort_nav=3; break ;;
      esac
    done
    quelo_rs_begin_umounts
    if [[ "${abort_nav}" -eq 3 ]]; then
      return 3
    fi
    return 0
  }

  # Runner rsync (cartella -> cartella): scrive DENTRO la destinazione scelta,
  # come la BACKUP rsync. Specchio semplificato di quelo_rs_run_job con motore
  # rsync. Dopo la scrittura, se richiesto, esegue il CONTROLLO (confronto
  # backup <-> restore) riusando il motore della BACKUP.
  quelo_rs_run_job_rsync() {
    local op="$1"
    local dest_out="${QUELO_RS_DST}"
    local need=0 free=0 nfiles=1 n_done=0 done=0
    local pct_l=0 det_l="" row row_l row_k=0 wrote=0 pct_l_max=0
    local rc=0 rpid nav_key abort_reason="" abort_nav=0 ctrl_rc=0 flush_rc=0
    local t0 t_tot=0 t_ctrl=0 t_ctrl0=0
    local dst_fs="" rs_args=() idx_out=""
    local job_errs=0 srow key

    t0=$(quelo_date +%s)
    [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
    QUELO_RS_T0="${t0}"

    quelo_rs_drain_keys
    QUELO_RS_LAST_OP="$([[ "${op}" == "sim" ]] && echo SIMULAZIONE || echo AVVIA)"
    QUELO_RS_LAST_ESITO=""
    QUELO_RS_LAST_DETAIL=""
    QUELO_RS_ABORT_LOG=""
    QUELO_RS_MAIL_SENT=0
    QUELO_BK_BAR_TXT=()
    QUELO_BK_BAR_ROWS=()
    QUELO_RS_REPORT=""
    QUELO_RS_JOB_LOG=""
    QUELO_RS_LAST_HINT=""
    QUELO_RS_MOUNT_LOG="/tmp/quelo-rs-mount.log"
    QUELO_RS_MOUNT_ERR="/tmp/quelo-rs-mount.err"
    : >"${QUELO_RS_MOUNT_LOG}" 2>/dev/null || true
    : >"${QUELO_RS_MOUNT_ERR}" 2>/dev/null || true
    QUELO_RS_CTRL_ERR=0
    QUELO_RS_CTRL_MSG=""
    QUELO_RS_ERR_HINT=""
    QUELO_RS_SKIPPED_ALL=0
    QUELO_RS_LAST_OUT=""
    QUELO_RS_JOB_DIRNAME=""
    QUELO_RS_DST_PREEXISTED=0
    QUELO_RS_DST_OVERWRITE=0

    if [[ -z "${QUELO_RS_RS_SRC}" || -z "${QUELO_RS_DST}" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_SET_SRC_DST:-Imposta SORGENTE e DESTINAZIONE.}"
      return 1
    fi
    if [[ ! -d "${QUELO_RS_RS_SRC}" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_SRC_NOTDIR:-La sorgente non e una cartella.}"
      return 1
    fi

    # Il backup rsync salva il CONTENUTO senza la cartella radice: il nome
    # originale sta nel marker (riga «sorgente: ...»). Qui lo si recupera e il
    # restore ricrea DEST/nome/... come fa restic. In-place e cartelle senza
    # marker restano piatti.
    quelo_rs_load_orig_name
    dest_out="${QUELO_RS_DST}"
    if [[ -n "${QUELO_RS_ORIG_NAME}" && "${QUELO_RS_DST}" != "${QUELO_RS_RS_SRC}" ]]; then
      dest_out="$(quelo_rs_out_path "${QUELO_RS_DST}" 2>/dev/null || true)"
      [[ -n "${dest_out}" ]] || dest_out="${QUELO_RS_DST}"
    fi
    QUELO_RS_LAST_OUT="${dest_out}"
    QUELO_RS_JOB_DIRNAME="$(basename "${dest_out}")"

    # Aggiorna = tieni l'esistente (niente --delete). Sovrascrivi = specchio
    # (--delete). La scelta arriva gia' fatta dal menu dst_exists.
    if [[ "${QUELO_RS_DST_RESPONSE}" == "sovrascrivi" ]]; then
      QUELO_RS_DST_PREEXISTED=1
      QUELO_RS_DST_OVERWRITE=1
    elif [[ "${QUELO_RS_DST_RESPONSE}" == "aggiorna" ]]; then
      QUELO_RS_DST_PREEXISTED=1
      QUELO_RS_DST_OVERWRITE=0
    fi

    quelo_bk_busy "${T_RS_BUSY_ESTIMATE:-STIMA}"
    idx_out="$(quelo_bk_src_index "${QUELO_RS_RS_SRC}")"
    nfiles="${idx_out%% *}"
    need="${idx_out#* }"
    [[ "${nfiles}" =~ ^[0-9]+$ ]] || nfiles=1
    [[ "${need}" =~ ^[0-9]+$ ]] || need=0
    ((nfiles < 1)) && nfiles=1
    free="$(quelo_bk_fs_free "${dest_out}")"
    quelo_busy_stop

    if [[ "${op}" != "sim" && "${need}" -gt 0 && "${free}" -le "${need}" ]]; then
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_NOSPACE:-SPAZIO INSUFFICIENTE: servono ~@NEED@, liberi @FREE@.}" "NEED=$(quelo_bk_human "${need}")" "FREE=$(quelo_bk_human "${free}")")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ERRORE"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      QUELO_RS_ERR_HINT="spazio insufficiente"
      quelo_rs_write_job_log 0 0 "${nfiles}" 0 "${need}" 0 || true
      quelo_rs_send_notify_mail || true
      quelo_put_legend "${T_RS_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in enter|""|esc) break ;; m|M) return 3 ;; esac
      done
      quelo_rs_begin_umounts
      return 1
    fi

    if [[ "${op}" == "sim" ]]; then
      QUELO_RS_LAST_HINT="${T_RS_HINT_SIM:-Simulazione · non scrive sul disco}"
    else
      QUELO_RS_LAST_HINT="${T_RS_CAP_RSYNC:-rsync · cartella → cartella}"
    fi
    QUELO_RS_MODE="run"
    quelo_submenu_frame
    row="$(quelo_draw_header_block "RESTORE")"
    row="${row//[^0-9]/}"
    [[ -n "${row}" ]] || row=$((MENU_ROW + 2))
    quelo_put_line_raw "${row}" "${C_MENU_SEL}" \
      "$(quelo_rs_op_label) · rsync · ${QUELO_RS_JOB_DIRNAME}"
    row=$((row + 2))
    quelo_put_line_raw "${row}" "${C_HINT}" "${QUELO_RS_LAST_HINT}"
    row=$((row + 2))
    quelo_put_line_raw "${row}" "${C_TEXT}" "← ${QUELO_RS_RS_SRC}"
    row=$((row + 1))
    quelo_put_line_raw "${row}" "${C_TEXT}" "→ ${dest_out}"
    row=$((row + 2))
    row_l="${row}"
    quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_WRITE:-Scrittura}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    row_k=$((QUELO_BK_BAR_ROW_LAST + 1))
    # Senza controllo: la barra «Controllo» NON si disegna.
    if [[ "${QUELO_RS_CTRL}" == "con" ]]; then
      quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    fi
    quelo_status_set_after_content "$((QUELO_BK_BAR_ROW_LAST + 1))"
    quelo_put_legend "${T_RS_LEG_CANCEL:-[ESC] Annulla  ·  [M] Menu principale}"
    quelo_busy_stop

    : >/tmp/quelo-rs-job.out
    quelo_bk_busy "RESTORE"
    quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_WRITE:-Scrittura}" 0 \
      "$(quelo_bk_det_lettura_di 0 "${nfiles}" 0 "${need}")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null

    dst_fs="$(quelo_bk_path_fstype "${dest_out}")"
    rs_args=(-a -x --out-format='%n')
    if quelo_bk_fs_no_links "${dst_fs}"; then
      rs_args+=(--no-links --no-specials --no-devices)
    fi
    if [[ "${QUELO_RS_DST_OVERWRITE}" -eq 1 ]]; then
      rs_args+=(--delete)
    fi

    if [[ "${op}" == "sim" ]]; then
      rsync "${rs_args[@]}" --dry-run "${QUELO_RS_RS_SRC}/" "${dest_out}/" \
        >/tmp/quelo-rs-job.out 2>&1 &
    else
      mkdir -p "${dest_out}" || {
        quelo_busy_stop
        quelo_rs_mode_idle
        quelo_rs_job_fail_early "$(quelo_fmt "${T_RS_JF_MKDIR_KO:-ERRORE: crea @P@}" "P=${dest_out}")"
        return 1
      }
      rsync "${rs_args[@]}" "${QUELO_RS_RS_SRC}/" "${dest_out}/" \
        >/tmp/quelo-rs-job.out 2>&1 &
    fi
    rpid=$!
    if [[ "${op}" != "sim" ]]; then
      quelo_rs_written_start "${dest_out}"
    fi
    while kill -0 "${rpid}" 2>/dev/null; do
      n_done=$(quelo_bk_job_log_files_done /tmp/quelo-rs-job.out rsync)
      done=$(quelo_bk_dest_bytes "${dest_out}" cartella)
      if [[ "${op}" != "sim" ]]; then
        wrote="$(quelo_rs_written_now 2>/dev/null || true)"
        if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
          ((wrote > need)) && wrote="${need}"
        else
          wrote="${done}"
        fi
        if ((need > 0)); then
          pct_l="$(quelo_rs_write_pct 10000 "${wrote}" "${need}")"
        else
          pct_l=$(quelo_bk_pct_bytes "${done}" "${need}" "${n_done}" "${nfiles}")
        fi
        ((pct_l > pct_l_max)) && pct_l_max="${pct_l}"
        pct_l="${pct_l_max}"
        det_l="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${wrote}" "${need}")"
      else
        pct_l=$(quelo_bk_pct_bytes "${done}" "${need}" "${n_done}" "${nfiles}")
        det_l="$(quelo_bk_det_lettura "${n_done}" "${nfiles}" "${need}")"
      fi
      quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_l}" "${det_l}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav_key}" in
        esc)
          quelo_bk_stop_job_pid "${rpid}"
          wait "${rpid}" 2>/dev/null || true
          abort_reason="${T_RS_ABORT_ESC_JOB:-ESC (annullato dall’utente)}"
          abort_nav=1
          rc=130
          break
          ;;
        m|M)
          quelo_bk_stop_job_pid "${rpid}"
          wait "${rpid}" 2>/dev/null || true
          abort_reason="${T_RS_ABORT_MENU:-M (menu principale - job interrotto)}"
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
    n_done=$(quelo_bk_job_log_files_done /tmp/quelo-rs-job.out rsync)
    done=$(quelo_bk_dest_bytes "${dest_out}" cartella)

    # rc 23 su FS senza link: OK solo se nel log non c'e' altro che
    # collegamenti/attributi. Stessa logica della BACKUP rsync.
    if [[ -z "${abort_reason}" && "${rc}" -eq 23 ]]; then
      [[ -n "${dst_fs}" ]] || dst_fs="$(quelo_bk_path_fstype "${dest_out}")"
      if quelo_bk_fs_no_links "${dst_fs}" \
        && quelo_bk_rsync_only_nolink_errs /tmp/quelo-rs-job.out; then
        rc=0
      fi
    fi

    # Flush onesto prima di dichiarare la scrittura conclusa (senza,
    # il controllo legge mentre la chiavetta scrive ancora). Il flush continua
    # sullo stesso metro del loop (byte logici su disco), niente salti.
    # Annullamento qui = come durante la scrittura: ramo ABORT sotto.
    if [[ -z "${abort_reason}" && "${rc}" -eq 0 && "${op}" != "sim" ]]; then
      quelo_bk_flush_write "${row_l}" "${T_BK_LBL_WRITE:-Scrittura}" "${n_done}" "${nfiles}" "${need}"
      flush_rc=$?
      if [[ "${flush_rc}" -eq 130 ]]; then
        abort_reason="${T_RS_ABORT_ESC:-ESC (annullato durante la scrittura su disco)}"
        abort_nav=1
        rc=130
      elif [[ "${flush_rc}" -eq 3 ]]; then
        abort_reason="${T_RS_ABORT_MENU:-M (menu principale - job interrotto)}"
        abort_nav=3
        rc=130
      else
        pct_l=10000
        det_l="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${need}" "${need}")"
      fi
    fi

    if [[ -n "${abort_reason}" ]]; then
      QUELO_RS_ABORT_LOG="/tmp/quelo-rs-abort.log"
      {
        printf 'Quelo Disk Utility — LOG ABORT RESTORE (rsync)\n'
        printf 'Motivo: %s\n' "${abort_reason}"
        printf 'Sorgente: %s\n' "${QUELO_RS_RS_SRC}"
        printf 'Output: %s\n' "${dest_out}"
        printf '\n--- rsync ---\n'
        tail -n 80 /tmp/quelo-rs-job.out 2>/dev/null || true
      } >"${QUELO_RS_ABORT_LOG}"
      quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_l}" "${det_l}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_CANCEL_PRE:-ANNULLATO: @R@}" "R=${abort_reason}")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ANNULLATO"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
    elif [[ "${rc}" -ne 0 ]]; then
      quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_l}" "${det_l}" "$(quelo_fmt "${T_BK_ST_ERROR_RC:-ERRORE: rc=@RC@}" "RC=${rc}")" 0 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_ERR_RSYNC:-ERRORE rsync restore (rc=@RC@).}" "RC=${rc}")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ERRORE"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      QUELO_RS_ERR_HINT="rsync restore (rc=${rc})"
    else
      quelo_bk_draw_bar "${row_l}" "${T_BK_LBL_WRITE:-Scrittura}" 10000 "${det_l}" "OK" 1 >/dev/null
      if [[ "${op}" == "sim" ]]; then
        QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_SIM_OK:-SIM OK · @PATH@}" "PATH=${dest_out}")"
        QUELO_RS_MSG_OK=1
        QUELO_RS_LAST_ESITO="OK"
        QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      else
        QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_RUN_OK:-AVVIA OK · @PATH@}" "PATH=${dest_out}")"
        QUELO_RS_MSG_OK=1
        QUELO_RS_LAST_ESITO="OK"
        QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
        # CONTROLLO (solo AVVIA, non SIM): confronta backup <-> restore.
        if [[ "${QUELO_RS_CTRL}" == "con" ]]; then
          # Avviso in rosa: «letti» somma sorgente + destinazione. Solo nel
          # Completo (nel Veloce i numeri sono voci). PRIMA del busy.
          if [[ "${QUELO_RS_CTRL_LVL}" == "completo" ]]; then
            quelo_rs_ctrl_note "${row_k}" "${T_RS_NOTE_READS:-AVVISO · «letti» = sorgente + destinazione (due letture):}" "${T_RS_NOTE_READS2:-non e la dimensione del restore.}"
          fi
          quelo_bk_busy "${T_RS_BUSY_CHECK:-CONTROLLO}"
          t_ctrl0=$(quelo_date +%s)
          quelo_rs_run_ctrl_rsync "${row_k}" "${nfiles}" "${dest_out}" "${need}"
          ctrl_rc=$?
          if ((ctrl_rc == 3)); then
            abort_nav=3
          elif ((ctrl_rc == 130)); then
            :
          elif ((ctrl_rc != 0)); then
            QUELO_RS_MSG="${QUELO_RS_CTRL_MSG}"
            QUELO_RS_MSG_OK=0
            QUELO_RS_LAST_ESITO="ERRORE"
            QUELO_RS_LAST_DETAIL="Controllo: ${QUELO_RS_CTRL_MSG}"
            QUELO_RS_ERR_HINT="${QUELO_RS_CTRL_MSG}"
          fi
          t_ctrl=$(($(quelo_date +%s) - t_ctrl0))
          ((t_ctrl < 0)) && t_ctrl=0
          quelo_busy_stop
        fi
      fi
    fi

    t_tot=$(($(quelo_date +%s) - t0))
    ((t_tot < 0)) && t_tot=0
    quelo_rs_write_job_log "${t_tot}" "${t_ctrl}" "${nfiles}" "${n_done}" "${need}" "${done}" || true
    job_errs="$(quelo_rs_errs_now)"
    if quelo_rs_draw_verdict "${QUELO_BK_BAR_ROW_LAST}" "${job_errs}"; then
      quelo_status_set_after_content "$((QUELO_RS_VERDICT_ROW + 1))" || true
    else
      srow="$(quelo_status_row 2>/dev/null || true)"
      if [[ "${srow}" =~ ^[0-9]+$ ]]; then
        quelo_put_line_raw "${srow}" "${QUELO_RS_VERDICT_COLOR}" "${QUELO_RS_VERDICT_LINE}"
      fi
    fi
    quelo_rs_send_notify_mail || true
    if [[ "${abort_nav}" -ne 3 ]]; then
      quelo_put_legend "${T_RS_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in
          enter|""|esc) break ;;
          m|M) abort_nav=3; break ;;
        esac
      done
    fi
    quelo_rs_begin_umounts
    if [[ "${abort_nav}" -eq 3 ]]; then
      return 3
    fi
    return 0
  }

  # Nome della cartella radice per il restore da archivio, ricavato dal nome
  # del file. Il backup tar.gz salva il CONTENUTO senza la radice e il nome
  # vero non e' dentro l'archivio (nessun marker): l'unica traccia e' il nome
  # del file. «quelo-anti-bianco_BAK_2026_09_24_22_00.tar.gz» -> «quelo-anti-bianco».
  # Se il nome non segue il formato (nessun timbro _BAK_...) non si inventa
  # niente: resta vuoto e l'estrazione prosegue piatta in DEST.
  quelo_rs_targz_root_name() {
    local f="${1:-${QUELO_RS_RS_SRC}}" base name
    QUELO_RS_ORIG_NAME=""
    [[ -n "${f}" ]] || return 0
    base="$(basename "${f}")"
    base="${base%.tar.gz}"
    base="${base%.tgz}"
    name="${base%_BAK_[0-9][0-9][0-9][0-9]_[0-9][0-9]_[0-9][0-9]_[0-9][0-9]_[0-9][0-9]}"
    [[ -n "${name}" && "${name}" != "${base}" ]] || return 0
    case "${name}" in
      ""|"."|".."|"/") return 0 ;;
    esac
    QUELO_RS_ORIG_NAME="${name}"
    return 0
  }

  # RESTORE zip: ricava la cartella radice dal nome del file, come per tar.gz.
  # Il backup zip e' nominato nome_BAK_<ts>.zip (stesso suffisso _BAK_ del
  # tar.gz), quindi la radice si ricava allo stesso modo togliendo solo .zip.
  quelo_rs_zip_root_name() {
    local f="${1:-${QUELO_RS_RS_SRC}}" base name
    QUELO_RS_ORIG_NAME=""
    [[ -n "${f}" ]] || return 0
    base="$(basename "${f}")"
    base="${base%.zip}"
    name="${base%_BAK_[0-9][0-9][0-9][0-9]_[0-9][0-9]_[0-9][0-9]_[0-9][0-9]_[0-9][0-9]}"
    [[ -n "${name}" && "${name}" != "${base}" ]] || return 0
    case "${name}" in
      ""|"."|".."|"/") return 0 ;;
    esac
    QUELO_RS_ORIG_NAME="${name}"
    return 0
  }

  # RESTORE tar.gz: estrae un archivio .tar.gz in una cartella nuova.
  # Niente rsync: tar -xzf estrae gia' fedele, rsync sarebbe ridondante.
  # Barre: Estrazione (avanzamento nell'archivio compresso, a byte letti) e
  # Scrittura (byte davvero posati sul disco, stesso metro del restore rsync).
  quelo_rs_run_job_targz() {
    local op="$1"
    local dest_out="${QUELO_RS_DST}"
    local need=0 free=0 nfiles=1 n_done=0 done=0 arch_size=0
    local pct_e=0 pct_s=0 det_e="" det_s="" row row_e row_s row_k=0 wrote=0
    local pct_s_max=0
    local rc=0 rpid nav_key abort_reason="" abort_nav=0 ctrl_rc=0 flush_rc=0
    local t0 t_tot=0 t_ctrl=0 t_ctrl0=0
    local idx="" rb=0
    local job_errs=0 srow key

    t0=$(quelo_date +%s)
    [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
    QUELO_RS_T0="${t0}"

    quelo_rs_drain_keys
    QUELO_RS_LAST_OP="$([[ "${op}" == "sim" ]] && echo SIMULAZIONE || echo AVVIA)"
    QUELO_RS_LAST_ESITO=""
    QUELO_RS_LAST_DETAIL=""
    QUELO_RS_ABORT_LOG=""
    QUELO_RS_MAIL_SENT=0
    QUELO_BK_BAR_TXT=()
    QUELO_BK_BAR_ROWS=()
    QUELO_RS_REPORT=""
    QUELO_RS_JOB_LOG=""
    QUELO_RS_LAST_HINT=""
    QUELO_RS_MOUNT_LOG="/tmp/quelo-rs-mount.log"
    QUELO_RS_MOUNT_ERR="/tmp/quelo-rs-mount.err"
    : >"${QUELO_RS_MOUNT_LOG}" 2>/dev/null || true
    : >"${QUELO_RS_MOUNT_ERR}" 2>/dev/null || true
    QUELO_RS_CTRL_ERR=0
    QUELO_RS_CTRL_MSG=""
    QUELO_RS_ERR_HINT=""
    QUELO_RS_SKIPPED_ALL=0
    QUELO_RS_LAST_OUT=""
    QUELO_RS_JOB_DIRNAME=""
    QUELO_RS_DST_PREEXISTED=0
    QUELO_RS_DST_OVERWRITE=0

    if [[ -z "${QUELO_RS_RS_SRC}" || -z "${QUELO_RS_DST}" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_SET_SRC_DST:-Imposta SORGENTE e DESTINAZIONE.}"
      return 1
    fi
    if [[ ! -f "${QUELO_RS_RS_SRC}" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_SRC_NOTTAR:-La sorgente non e un file .tar.gz.}"
      return 1
    fi

    # Cartella radice dal nome del file (se riconoscibile), come da accordo.
    quelo_rs_targz_root_name
    dest_out="${QUELO_RS_DST}"
    if [[ -n "${QUELO_RS_ORIG_NAME}" ]]; then
      dest_out="$(quelo_rs_out_path "${QUELO_RS_DST}" 2>/dev/null || true)"
      [[ -n "${dest_out}" ]] || dest_out="${QUELO_RS_DST}"
    fi
    QUELO_RS_LAST_OUT="${dest_out}"
    QUELO_RS_JOB_DIRNAME="$(basename "${dest_out}")"

    if [[ "${QUELO_RS_DST_RESPONSE}" == "sovrascrivi" ]]; then
      QUELO_RS_DST_PREEXISTED=1
      QUELO_RS_DST_OVERWRITE=1
      # Sovrascrivi = cartella nuova da zero: tar sovrascrive i file che
      # riincontra ma non cancella quelli in piu'. Si svuota prima.
      rm -rf "${dest_out}" 2>/dev/null || true
    elif [[ "${QUELO_RS_DST_RESPONSE}" == "aggiorna" ]]; then
      QUELO_RS_DST_PREEXISTED=1
      QUELO_RS_DST_OVERWRITE=0
    fi

    # STIMA: un solo passaggio conta voci e byte dati (solo file regolari) che
    # verranno estratti. gzip -l non basta: oltre i 4GB il campo uncompressed
    # gira (mod 2^32) e la stima sarebbe falsa.
    quelo_bk_busy "${T_RS_BUSY_ESTIMATE:-STIMA}"
    # Salta la radice «./» come fa il contatore dell'estrazione (quelo_bk_job_
    # log_files_done), cosi' nfiles e n_done restano allineati a fine job.
    idx="$(tar -tvzf "${QUELO_RS_RS_SRC}" 2>/dev/null \
      | awk 'NF && $0 != "." && $0 != "./" { n++; if ($1 ~ /^-/) s += $3 } END { printf "%d %d", n + 0, s + 0 }')"
    nfiles="${idx%% *}"
    need="${idx#* }"
    [[ "${nfiles}" =~ ^[0-9]+$ ]] || nfiles=0
    [[ "${need}" =~ ^[0-9]+$ ]] || need=0
    arch_size=$(stat -c%s "${QUELO_RS_RS_SRC}" 2>/dev/null || echo 0)
    [[ "${arch_size}" =~ ^[0-9]+$ ]] || arch_size=0
    ((arch_size < 1)) && arch_size=1
    QUELO_RS_ARCH_SIZE="${arch_size}"
    free="$(quelo_bk_fs_free "${dest_out}")"
    quelo_busy_stop

    if [[ "${nfiles}" -eq 0 ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_ARCH_BAD:-Archivio vuoto o non valido.}" \
        "$(quelo_fmt "${T_RS_JF_ARCH_NOVOCI:-Non leggo le voci dall archivio @P@}" "P=${QUELO_RS_RS_SRC}")"
      return 1
    fi

    if [[ "${op}" != "sim" && "${need}" -gt 0 && "${free}" -le "${need}" ]]; then
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_NOSPACE:-SPAZIO INSUFFICIENTE: servono ~@NEED@, liberi @FREE@.}" "NEED=$(quelo_bk_human "${need}")" "FREE=$(quelo_bk_human "${free}")")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ERRORE"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      QUELO_RS_ERR_HINT="spazio insufficiente"
      quelo_rs_write_job_log 0 0 "${nfiles}" 0 "${need}" 0 || true
      quelo_rs_send_notify_mail || true
      quelo_put_legend "${T_RS_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in enter|""|esc) break ;; m|M) return 3 ;; esac
      done
      quelo_rs_begin_umounts
      return 1
    fi

    QUELO_RS_LAST_HINT="${T_RS_HINT_TAR_JOB:-tar.gz · estrazione + scrittura}"
    QUELO_RS_MODE="run"
    quelo_submenu_frame
    row="$(quelo_draw_header_block "RESTORE")"
    row="${row//[^0-9]/}"
    [[ -n "${row}" ]] || row=$((MENU_ROW + 2))
    quelo_put_line_raw "${row}" "${C_MENU_SEL}" \
      "$(quelo_rs_op_label) · tar.gz · ${QUELO_RS_JOB_DIRNAME}"
    row=$((row + 2))
    quelo_put_line_raw "${row}" "${C_HINT}" "${QUELO_RS_LAST_HINT}"
    row=$((row + 2))
    quelo_put_line_raw "${row}" "${C_TEXT}" "← ${QUELO_RS_RS_SRC}"
    row=$((row + 1))
    quelo_put_line_raw "${row}" "${C_TEXT}" "→ ${dest_out}"
    row=$((row + 2))
    row_e="${row}"
    quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    row_s=$((QUELO_BK_BAR_ROW_LAST + 1))
    quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    row_k=$((QUELO_BK_BAR_ROW_LAST + 1))
    # Senza controllo: la barra «Controllo» NON si disegna.
    if [[ "${QUELO_RS_CTRL}" == "con" ]]; then
      quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    fi
    quelo_status_set_after_content "$((QUELO_BK_BAR_ROW_LAST + 1))"
    quelo_put_legend "${T_RS_LEG_CANCEL:-[ESC] Annulla  ·  [M] Menu principale}"
    quelo_busy_stop

    : >/tmp/quelo-rs-job.out
    quelo_bk_busy "RESTORE"
    quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" 0 \
      "$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=0" "TOT=$(quelo_bk_human "${arch_size}")")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
    quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 0 \
      "$(quelo_bk_det_lettura_di 0 "${nfiles}" 0 "${need}")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null

    mkdir -p "${dest_out}" || {
      quelo_busy_stop
      quelo_rs_job_fail_early "$(quelo_fmt "${T_RS_JF_MKDIR_KO:-ERRORE: crea @P@}" "P=${dest_out}")"
      return 1
    }
    tar -xzvf "${QUELO_RS_RS_SRC}" -C "${dest_out}" >/tmp/quelo-rs-job.out 2>&1 &
    rpid=$!
    quelo_rs_written_start "${dest_out}"
    while kill -0 "${rpid}" 2>/dev/null; do
      n_done=$(quelo_bk_job_log_files_done /tmp/quelo-rs-job.out tar)
      done=$(quelo_bk_dest_bytes "${dest_out}" cartella)
      rb=$(quelo_bk_read_bytes "${rpid}")
      pct_e=$(quelo_bk_pct_bytes "${rb}" "${arch_size}" 0 1)
      det_e="$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${rb}")" "TOT=$(quelo_bk_human "${arch_size}")")"
      wrote="$(quelo_rs_written_now 2>/dev/null || true)"
      if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
        ((wrote > need)) && wrote="${need}"
      else
        wrote="${done}"
      fi
      if ((need > 0)); then
        pct_s="$(quelo_rs_write_pct 10000 "${wrote}" "${need}")"
      else
        pct_s=0
      fi
      ((pct_s > pct_s_max)) && pct_s_max="${pct_s}"
      pct_s="${pct_s_max}"
      det_s="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${wrote}" "${need}")"
      quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" "${pct_e}" "${det_e}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav_key}" in
        esc)
          quelo_bk_stop_job_pid "${rpid}"
          wait "${rpid}" 2>/dev/null || true
          abort_reason="${T_RS_ABORT_ESC_JOB:-ESC (annullato dall’utente)}"
          abort_nav=1
          rc=130
          break
          ;;
        m|M)
          quelo_bk_stop_job_pid "${rpid}"
          wait "${rpid}" 2>/dev/null || true
          abort_reason="${T_RS_ABORT_MENU:-M (menu principale - job interrotto)}"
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
    n_done=$(quelo_bk_job_log_files_done /tmp/quelo-rs-job.out tar)
    done=$(quelo_bk_dest_bytes "${dest_out}" cartella)

    # Flush onesto prima di dichiarare la scrittura conclusa (stesso metro del
    # restore rsync: niente 100% finche' la cache non e' vuota).
    if [[ -z "${abort_reason}" && "${rc}" -eq 0 ]]; then
      quelo_bk_flush_write "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${n_done}" "${nfiles}" "${need}"
      flush_rc=$?
      if [[ "${flush_rc}" -eq 130 ]]; then
        abort_reason="${T_RS_ABORT_ESC:-ESC (annullato durante la scrittura su disco)}"
        abort_nav=1
        rc=130
      elif [[ "${flush_rc}" -eq 3 ]]; then
        abort_reason="${T_RS_ABORT_MENU:-M (menu principale - job interrotto)}"
        abort_nav=3
        rc=130
      else
        pct_s=10000
        det_s="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${need}" "${need}")"
      fi
    fi

    if [[ -n "${abort_reason}" ]]; then
      QUELO_RS_ABORT_LOG="/tmp/quelo-rs-abort.log"
      {
        printf 'Quelo Disk Utility — LOG ABORT RESTORE (tar.gz)\n'
        printf 'Motivo: %s\n' "${abort_reason}"
        printf 'Archivio: %s\n' "${QUELO_RS_RS_SRC}"
        printf 'Output: %s\n' "${dest_out}"
        printf '\n--- tar ---\n'
        tail -n 80 /tmp/quelo-rs-job.out 2>/dev/null || true
      } >"${QUELO_RS_ABORT_LOG}"
      quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" "${pct_e}" "${det_e}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_CANCEL_PRE:-ANNULLATO: @R@}" "R=${abort_reason}")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ANNULLATO"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
    elif [[ "${rc}" -ne 0 ]]; then
      quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" "${pct_e}" "${det_e}" "$(quelo_fmt "${T_BK_ST_ERROR_RC:-ERRORE: rc=@RC@}" "RC=${rc}")" 0 >/dev/null
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "$(quelo_fmt "${T_BK_ST_ERROR_RC:-ERRORE: rc=@RC@}" "RC=${rc}")" 0 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_ERR_TAR:-ERRORE estrazione tar.gz (rc=@RC@).}" "RC=${rc}")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ERRORE"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      QUELO_RS_ERR_HINT="tar.gz estrazione (rc=${rc})"
    else
      quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" 10000 \
        "$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${arch_size}")" "TOT=$(quelo_bk_human "${arch_size}")")" "OK" 1 >/dev/null
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 10000 "${det_s}" "OK" 1 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_RUN_OK:-AVVIA OK · @PATH@}" "PATH=${dest_out}")"
      QUELO_RS_MSG_OK=1
      QUELO_RS_LAST_ESITO="OK"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      # CONTROLLO (solo AVVIA, non SIM): confronta archivio <-> estrazione.
      if [[ "${QUELO_RS_CTRL}" == "con" ]]; then
        # Avviso in rosa: «letti» somma archivio + destinazione (2,35 + 2,46).
        # Vale sia per Veloce sia per Completo. PRIMA del busy.
        quelo_rs_ctrl_note "${row_k}" "${T_RS_NOTE_READS_ARCH:-AVVISO · «letti» = archivio + destinazione (due letture):}" "${T_RS_NOTE_READS2:-non e la dimensione del restore.}"
        quelo_bk_busy "${T_RS_BUSY_CHECK:-CONTROLLO}"
        t_ctrl0=$(quelo_date +%s)
        quelo_rs_run_ctrl_targz "${row_k}" "${nfiles}" "${dest_out}" "${need}" "${arch_size}"
        ctrl_rc=$?
        if ((ctrl_rc == 3)); then
          abort_nav=3
        elif ((ctrl_rc == 130)); then
          :
        elif ((ctrl_rc != 0)); then
          QUELO_RS_MSG="${QUELO_RS_CTRL_MSG}"
          QUELO_RS_MSG_OK=0
          QUELO_RS_LAST_ESITO="ERRORE"
          QUELO_RS_LAST_DETAIL="Controllo: ${QUELO_RS_CTRL_MSG}"
          QUELO_RS_ERR_HINT="${QUELO_RS_CTRL_MSG}"
        fi
        t_ctrl=$(($(quelo_date +%s) - t_ctrl0))
        ((t_ctrl < 0)) && t_ctrl=0
        quelo_busy_stop
      fi
    fi

    t_tot=$(($(quelo_date +%s) - t0))
    ((t_tot < 0)) && t_tot=0
    quelo_rs_write_job_log "${t_tot}" "${t_ctrl}" "${nfiles}" "${n_done}" "${need}" "${done}" || true
    job_errs="$(quelo_rs_errs_now)"
    if quelo_rs_draw_verdict "${QUELO_BK_BAR_ROW_LAST}" "${job_errs}"; then
      quelo_status_set_after_content "$((QUELO_RS_VERDICT_ROW + 1))" || true
    else
      srow="$(quelo_status_row 2>/dev/null || true)"
      if [[ "${srow}" =~ ^[0-9]+$ ]]; then
        quelo_put_line_raw "${srow}" "${QUELO_RS_VERDICT_COLOR}" "${QUELO_RS_VERDICT_LINE}"
      fi
    fi
    quelo_rs_send_notify_mail || true
    if [[ "${abort_nav}" -ne 3 ]]; then
      quelo_put_legend "${T_RS_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in
          enter|""|esc) break ;;
          m|M) abort_nav=3; break ;;
        esac
      done
    fi
    quelo_rs_begin_umounts
    if [[ "${abort_nav}" -eq 3 ]]; then
      return 3
    fi
    return 0
  }

  # Conta le voci estratte dal log di unzip. Oltre a inflating:/extracting:/
  # creating: (file e cartelle), unzip estrae i SYMLINK in coda senza quelle
  # etichette: li registra come «finishing deferred symbolic links» con una riga
  # «  path -> target» ciascuno. Senza questo conteggio il numeratore resta piu'
  # basso del denominatore (unzip -l conta anche i symlink): 2219/2238. Si somma
  # il numero di righe « -> » dei symlink differiti, cosi' voci e denominatore
  # si allineano a fine job. Speculare a quelo_bk_job_log_files_done (che per zip
  # conta adding/updating, la fase di CREAZIONE del backup).
  quelo_rs_unzip_files_done() {
    local log="${1:-/tmp/quelo-rs-job.out}" n=0 ln=0
    [[ -f "${log}" ]] || { printf '0'; return 0; }
    n=$(grep -cE '(inflating|extracting|creating):' "${log}" 2>/dev/null || echo 0)
    [[ "${n}" =~ ^[0-9]+$ ]] || n=0
    ln=$(grep -cE ' -> ' "${log}" 2>/dev/null || echo 0)
    [[ "${ln}" =~ ^[0-9]+$ ]] || ln=0
    printf '%s' "$((n + ln))"
  }

  # RESTORE zip: estrae un archivio .zip in una cartella nuova.
  # Niente rsync: unzip -o estrae gia' fedele, rsync sarebbe ridondante.
  # Barre: Estrazione (avanzamento nell'archivio compresso, a byte letti) e
  # Scrittura (byte davvero posati sul disco, stesso metro del restore rsync).
  quelo_rs_run_job_zip() {
    local op="$1"
    local dest_out="${QUELO_RS_DST}"
    local need=0 free=0 nfiles=1 n_done=0 done=0 arch_size=0
    local pct_e=0 pct_s=0 det_e="" det_s="" row row_e row_s row_k=0 wrote=0
    local pct_s_max=0
    local rc=0 rpid nav_key abort_reason="" abort_nav=0 ctrl_rc=0 flush_rc=0
    local t0 t_tot=0 t_ctrl=0 t_ctrl0=0
    local idx="" rb=0
    local job_errs=0 srow key

    t0=$(quelo_date +%s)
    [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
    QUELO_RS_T0="${t0}"

    quelo_rs_drain_keys
    QUELO_RS_LAST_OP="$([[ "${op}" == "sim" ]] && echo SIMULAZIONE || echo AVVIA)"
    QUELO_RS_LAST_ESITO=""
    QUELO_RS_LAST_DETAIL=""
    QUELO_RS_ABORT_LOG=""
    QUELO_RS_MAIL_SENT=0
    QUELO_BK_BAR_TXT=()
    QUELO_BK_BAR_ROWS=()
    QUELO_RS_REPORT=""
    QUELO_RS_JOB_LOG=""
    QUELO_RS_LAST_HINT=""
    QUELO_RS_MOUNT_LOG="/tmp/quelo-rs-mount.log"
    QUELO_RS_MOUNT_ERR="/tmp/quelo-rs-mount.err"
    : >"${QUELO_RS_MOUNT_LOG}" 2>/dev/null || true
    : >"${QUELO_RS_MOUNT_ERR}" 2>/dev/null || true
    QUELO_RS_CTRL_ERR=0
    QUELO_RS_CTRL_MSG=""
    QUELO_RS_ERR_HINT=""
    QUELO_RS_SKIPPED_ALL=0
    QUELO_RS_LAST_OUT=""
    QUELO_RS_JOB_DIRNAME=""
    QUELO_RS_DST_PREEXISTED=0
    QUELO_RS_DST_OVERWRITE=0

    if [[ -z "${QUELO_RS_RS_SRC}" || -z "${QUELO_RS_DST}" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_SET_SRC_DST:-Imposta SORGENTE e DESTINAZIONE.}"
      return 1
    fi
    if [[ ! -f "${QUELO_RS_RS_SRC}" ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_SRC_NOTZIP:-La sorgente non e un file .zip.}"
      return 1
    fi

    # Cartella radice dal nome del file (se riconoscibile), come da accordo.
    quelo_rs_zip_root_name
    dest_out="${QUELO_RS_DST}"
    if [[ -n "${QUELO_RS_ORIG_NAME}" ]]; then
      dest_out="$(quelo_rs_out_path "${QUELO_RS_DST}" 2>/dev/null || true)"
      [[ -n "${dest_out}" ]] || dest_out="${QUELO_RS_DST}"
    fi
    QUELO_RS_LAST_OUT="${dest_out}"
    QUELO_RS_JOB_DIRNAME="$(basename "${dest_out}")"

    if [[ "${QUELO_RS_DST_RESPONSE}" == "sovrascrivi" ]]; then
      QUELO_RS_DST_PREEXISTED=1
      QUELO_RS_DST_OVERWRITE=1
      # Sovrascrivi = cartella nuova da zero: unzip -o sovrascrive i file che
      # riincontra ma non cancella quelli in piu'. Si svuota prima.
      rm -rf "${dest_out}" 2>/dev/null || true
    elif [[ "${QUELO_RS_DST_RESPONSE}" == "aggiorna" ]]; then
      QUELO_RS_DST_PREEXISTED=1
      QUELO_RS_DST_OVERWRITE=0
    fi

    # STIMA: unzip -l legge solo la central directory (niente decompressione).
    # nfiles = voci totali (file + cartelle), need = byte NON compressi (somma
    # delle lunghezze: le cartelle pesano 0, quindi need = peso dei soli file).
    # La riga del totale in coda ha solo 3 campi (niente Nome) -> esclusa dal
    # filtro NF>=4, cosi' il totale non viene sommato due volte.
    quelo_bk_busy "${T_RS_BUSY_ESTIMATE:-STIMA}"
    idx="$(unzip -l "${QUELO_RS_RS_SRC}" 2>/dev/null \
      | awk '$1 ~ /^[0-9]+$/ && NF >= 4 { n++; s += $1 } END { printf "%d %d", n + 0, s + 0 }')"
    nfiles="${idx%% *}"
    need="${idx#* }"
    [[ "${nfiles}" =~ ^[0-9]+$ ]] || nfiles=0
    [[ "${need}" =~ ^[0-9]+$ ]] || need=0
    arch_size=$(stat -c%s "${QUELO_RS_RS_SRC}" 2>/dev/null || echo 0)
    [[ "${arch_size}" =~ ^[0-9]+$ ]] || arch_size=0
    ((arch_size < 1)) && arch_size=1
    QUELO_RS_ARCH_SIZE="${arch_size}"
    free="$(quelo_bk_fs_free "${dest_out}")"
    quelo_busy_stop

    if [[ "${nfiles}" -eq 0 ]]; then
      quelo_rs_job_fail_early "${T_RS_JF_ARCH_BAD:-Archivio vuoto o non valido.}" \
        "$(quelo_fmt "${T_RS_JF_ARCH_NOVOCI:-Non leggo le voci dall archivio @P@}" "P=${QUELO_RS_RS_SRC}")"
      return 1
    fi

    if [[ "${op}" != "sim" && "${need}" -gt 0 && "${free}" -le "${need}" ]]; then
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_NOSPACE:-SPAZIO INSUFFICIENTE: servono ~@NEED@, liberi @FREE@.}" "NEED=$(quelo_bk_human "${need}")" "FREE=$(quelo_bk_human "${free}")")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ERRORE"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      QUELO_RS_ERR_HINT="spazio insufficiente"
      quelo_rs_write_job_log 0 0 "${nfiles}" 0 "${need}" 0 || true
      quelo_rs_send_notify_mail || true
      quelo_put_legend "${T_RS_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in enter|""|esc) break ;; m|M) return 3 ;; esac
      done
      quelo_rs_begin_umounts
      return 1
    fi

    QUELO_RS_LAST_HINT="${T_RS_HINT_ZIP_JOB:-zip · estrazione + scrittura}"
    QUELO_RS_MODE="run"
    quelo_submenu_frame
    row="$(quelo_draw_header_block "RESTORE")"
    row="${row//[^0-9]/}"
    [[ -n "${row}" ]] || row=$((MENU_ROW + 2))
    quelo_put_line_raw "${row}" "${C_MENU_SEL}" \
      "$(quelo_rs_op_label) · zip · ${QUELO_RS_JOB_DIRNAME}"
    row=$((row + 2))
    quelo_put_line_raw "${row}" "${C_HINT}" "${QUELO_RS_LAST_HINT}"
    row=$((row + 2))
    quelo_put_line_raw "${row}" "${C_TEXT}" "← ${QUELO_RS_RS_SRC}"
    row=$((row + 1))
    quelo_put_line_raw "${row}" "${C_TEXT}" "→ ${dest_out}"
    row=$((row + 2))
    row_e="${row}"
    quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    row_s=$((QUELO_BK_BAR_ROW_LAST + 1))
    quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    row_k=$((QUELO_BK_BAR_ROW_LAST + 1))
    # Senza controllo: la barra «Controllo» NON si disegna.
    if [[ "${QUELO_RS_CTRL}" == "con" ]]; then
      quelo_bk_draw_bar "${row_k}" "${T_BK_LBL_CHECK:-Controllo}" 0 "—" "${T_BK_ST_WAIT:-in attesa…}" 0 >/dev/null
    fi
    quelo_status_set_after_content "$((QUELO_BK_BAR_ROW_LAST + 1))"
    quelo_put_legend "${T_RS_LEG_CANCEL:-[ESC] Annulla  ·  [M] Menu principale}"
    quelo_busy_stop

    : >/tmp/quelo-rs-job.out
    quelo_bk_busy "RESTORE"
    quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" 0 \
      "$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=0" "TOT=$(quelo_bk_human "${arch_size}")")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
    quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 0 \
      "$(quelo_bk_det_lettura_di 0 "${nfiles}" 0 "${need}")" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null

    mkdir -p "${dest_out}" || {
      quelo_busy_stop
      quelo_rs_job_fail_early "$(quelo_fmt "${T_RS_JF_MKDIR_KO:-ERRORE: crea @P@}" "P=${dest_out}")"
      return 1
    }
    unzip -o "${QUELO_RS_RS_SRC}" -d "${dest_out}" >/tmp/quelo-rs-job.out 2>&1 &
    rpid=$!
    quelo_rs_written_start "${dest_out}"
    while kill -0 "${rpid}" 2>/dev/null; do
      n_done=$(quelo_rs_unzip_files_done /tmp/quelo-rs-job.out)
      done=$(quelo_bk_dest_bytes "${dest_out}" cartella)
      rb=$(quelo_bk_read_bytes "${rpid}")
      pct_e=$(quelo_bk_pct_bytes "${rb}" "${arch_size}" 0 1)
      det_e="$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${rb}")" "TOT=$(quelo_bk_human "${arch_size}")")"
      wrote="$(quelo_rs_written_now 2>/dev/null || true)"
      if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
        ((wrote > need)) && wrote="${need}"
      else
        wrote="${done}"
      fi
      if ((need > 0)); then
        pct_s="$(quelo_rs_write_pct 10000 "${wrote}" "${need}")"
      else
        pct_s=0
      fi
      ((pct_s > pct_s_max)) && pct_s_max="${pct_s}"
      pct_s="${pct_s_max}"
      det_s="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${wrote}" "${need}")"
      quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" "${pct_e}" "${det_e}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      nav_key="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav_key}" in
        esc)
          quelo_bk_stop_job_pid "${rpid}"
          wait "${rpid}" 2>/dev/null || true
          abort_reason="${T_RS_ABORT_ESC_JOB:-ESC (annullato dall’utente)}"
          abort_nav=1
          rc=130
          break
          ;;
        m|M)
          quelo_bk_stop_job_pid "${rpid}"
          wait "${rpid}" 2>/dev/null || true
          abort_reason="${T_RS_ABORT_MENU:-M (menu principale - job interrotto)}"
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
    n_done=$(quelo_rs_unzip_files_done /tmp/quelo-rs-job.out)
    done=$(quelo_bk_dest_bytes "${dest_out}" cartella)

    # Flush onesto prima di dichiarare la scrittura conclusa (stesso metro del
    # restore rsync/tar.gz: niente 100% finche' la cache non e' vuota).
    if [[ -z "${abort_reason}" && "${rc}" -eq 0 ]]; then
      quelo_bk_flush_write "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${n_done}" "${nfiles}" "${need}"
      flush_rc=$?
      if [[ "${flush_rc}" -eq 130 ]]; then
        abort_reason="${T_RS_ABORT_ESC:-ESC (annullato durante la scrittura su disco)}"
        abort_nav=1
        rc=130
      elif [[ "${flush_rc}" -eq 3 ]]; then
        abort_reason="${T_RS_ABORT_MENU:-M (menu principale - job interrotto)}"
        abort_nav=3
        rc=130
      else
        pct_s=10000
        det_s="$(quelo_bk_det_lettura_di "${n_done}" "${nfiles}" "${need}" "${need}")"
      fi
    fi

    if [[ -n "${abort_reason}" ]]; then
      QUELO_RS_ABORT_LOG="/tmp/quelo-rs-abort.log"
      {
        printf 'Quelo Disk Utility — LOG ABORT RESTORE (zip)\n'
        printf 'Motivo: %s\n' "${abort_reason}"
        printf 'Archivio: %s\n' "${QUELO_RS_RS_SRC}"
        printf 'Output: %s\n' "${dest_out}"
        printf '\n--- unzip ---\n'
        tail -n 80 /tmp/quelo-rs-job.out 2>/dev/null || true
      } >"${QUELO_RS_ABORT_LOG}"
      quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" "${pct_e}" "${det_e}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_CANCEL_PRE:-ANNULLATO: @R@}" "R=${abort_reason}")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ANNULLATO"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
    elif [[ "${rc}" -ne 0 ]]; then
      quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" "${pct_e}" "${det_e}" "$(quelo_fmt "${T_BK_ST_ERROR_RC:-ERRORE: rc=@RC@}" "RC=${rc}")" 0 >/dev/null
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" "${pct_s}" "${det_s}" "$(quelo_fmt "${T_BK_ST_ERROR_RC:-ERRORE: rc=@RC@}" "RC=${rc}")" 0 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_ERR_ZIP:-ERRORE estrazione zip (rc=@RC@).}" "RC=${rc}")"
      QUELO_RS_MSG_OK=0
      QUELO_RS_LAST_ESITO="ERRORE"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      QUELO_RS_ERR_HINT="zip estrazione (rc=${rc})"
    else
      quelo_bk_draw_bar "${row_e}" "${T_RS_LBL_EXTRACT:-Estrazione}" 10000 \
        "$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${arch_size}")" "TOT=$(quelo_bk_human "${arch_size}")")" "OK" 1 >/dev/null
      quelo_bk_draw_bar "${row_s}" "${T_BK_LBL_WRITE:-Scrittura}" 10000 "${det_s}" "OK" 1 >/dev/null
      QUELO_RS_MSG="$(quelo_fmt "${T_BK_M_RUN_OK:-AVVIA OK · @PATH@}" "PATH=${dest_out}")"
      QUELO_RS_MSG_OK=1
      QUELO_RS_LAST_ESITO="OK"
      QUELO_RS_LAST_DETAIL="${QUELO_RS_MSG}"
      # CONTROLLO (solo AVVIA, non SIM): confronta archivio <-> estrazione.
      if [[ "${QUELO_RS_CTRL}" == "con" ]]; then
        quelo_bk_busy "${T_RS_BUSY_CHECK:-CONTROLLO}"
        t_ctrl0=$(quelo_date +%s)
        quelo_rs_run_ctrl_zip "${row_k}" "${nfiles}" "${dest_out}" "${need}" "${arch_size}"
        ctrl_rc=$?
        if ((ctrl_rc == 3)); then
          abort_nav=3
        elif ((ctrl_rc == 130)); then
          :
        elif ((ctrl_rc != 0)); then
          QUELO_RS_MSG="${QUELO_RS_CTRL_MSG}"
          QUELO_RS_MSG_OK=0
          QUELO_RS_LAST_ESITO="ERRORE"
          QUELO_RS_LAST_DETAIL="Controllo: ${QUELO_RS_CTRL_MSG}"
          QUELO_RS_ERR_HINT="${QUELO_RS_CTRL_MSG}"
        fi
        t_ctrl=$(($(quelo_date +%s) - t_ctrl0))
        ((t_ctrl < 0)) && t_ctrl=0
        quelo_busy_stop
      fi
    fi

    t_tot=$(($(quelo_date +%s) - t0))
    ((t_tot < 0)) && t_tot=0
    quelo_rs_write_job_log "${t_tot}" "${t_ctrl}" "${nfiles}" "${n_done}" "${need}" "${done}" || true
    job_errs="$(quelo_rs_errs_now)"
    if quelo_rs_draw_verdict "${QUELO_BK_BAR_ROW_LAST}" "${job_errs}"; then
      quelo_status_set_after_content "$((QUELO_RS_VERDICT_ROW + 1))" || true
    else
      srow="$(quelo_status_row 2>/dev/null || true)"
      if [[ "${srow}" =~ ^[0-9]+$ ]]; then
        quelo_put_line_raw "${srow}" "${QUELO_RS_VERDICT_COLOR}" "${QUELO_RS_VERDICT_LINE}"
      fi
    fi
    quelo_rs_send_notify_mail || true
    if [[ "${abort_nav}" -ne 3 ]]; then
      quelo_put_legend "${T_RS_LEG_CONT:-[Invio] continua  ·  [M] Menu}"
      while true; do
        key="$(quelo_read_key 2>/dev/null || true)"
        case "${key}" in
          enter|""|esc) break ;;
          m|M) abort_nav=3; break ;;
        esac
      done
    fi
    quelo_rs_begin_umounts
    if [[ "${abort_nav}" -eq 3 ]]; then
      return 3
    fi
    return 0
  }

  # CONTROLLO rsync: confronta SORGENTE (backup) <-> DESTINAZIONE (restore).
  # Riusa quelo_bk_ctrl_watch e lo stesso grep delle differenze della BACKUP.
  #   veloce  = --size-only (nomi e dimensioni), btot=0
  #   completo= --checksum  (rilegge il contenuto), btot=2*need
  # --delete solo se Sovrascrivi (specchio): con Aggiorna i file extra in
  # destinazione sono attesi e non segnalati. Nessun exclude: il restore
  # copia tutto il backup. Imposta QUELO_RS_CTRL_MSG/_ERR; rc 0 = allineato.
  quelo_rs_run_ctrl_rsync() {
    local row="$1" ntot="${2:-1}" dest_out="$3" need="${4:-0}"
    local lvl="${QUELO_RS_CTRL_LVL}" cmp_flag hint btot=0
    local log="/tmp/quelo-rs-ctrl-rsync.out" dlog="/tmp/quelo-rs-ctrl-rsync.diff"
    local -a rs_ctrl=() rs_args=()
    local rc=0 diffs=0 fs_dst=""
    QUELO_BK_CTRL_ABORT=""
    # Campioni del controllo legati a QUESTO job: li riempie
    # quelo_bk_ctrl_watch, che e' condivisa con la BACKUP e scrive solo quando
    # questa variabile e' valorizzata. Cosi' il log del restore dice i numeri veri.
    QUELO_RS_CTRL_SAMPLES_T0="${QUELO_RS_T0:-}"
    QUELO_RS_CTRL_SAMPLES=()
    QUELO_RS_CTRL_FRAC_MAX=0
    QUELO_RS_CTRL_PCT=0
    QUELO_RS_CTRL_RAN=1
    # rsync non misura la destinazione: azzero quei campi, altrimenti nel log
    # comparirebbero i dischi di un job tar.gz/zip precedente.
    QUELO_RS_CTRL_DISK_DST=""
    QUELO_RS_CTRL_SECT0_DST=0
    ((ntot > 0)) || ntot=1

    if [[ "${lvl}" == "completo" ]]; then
      cmp_flag="--checksum"; hint="rsync -nc…"
      [[ "${need}" =~ ^[0-9]+$ ]] || need=0
      # --checksum rilegge ENTRAMBE le facciate (sorgente + destinazione): il
      # totale del lavoro e' 2*need, non need.
      btot=$((need * 2))
    else
      cmp_flag="--size-only"; hint="rsync -n…"
      btot=0
    fi

    rs_ctrl=(-r -x)
    fs_dst="$(quelo_bk_path_fstype "${dest_out}")"
    if ! quelo_bk_fs_no_links "${fs_dst}"; then
      rs_ctrl+=(-l)
    fi
    rs_args=("${rs_ctrl[@]}" --dry-run "${cmp_flag}" -ii)
    if [[ "${QUELO_RS_DST_OVERWRITE}" -eq 1 ]]; then
      rs_args+=(--delete)
    fi

    quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 0 \
      "$([[ "${lvl}" == "completo" ]] && echo "${T_RS_CTRL_CMP_CONTENT:-confronto il contenuto}" || echo "${T_RS_CTRL_CMP_NAME_SIZE:-confronto nomi e dimensioni}")" \
      "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null

    # Completo = veritiero: butta la page cache, altrimenti il checksum
    # rilegge la RAM e "0 differenze" non dimostra che il disco ha i dati.
    if [[ "${lvl}" == "completo" ]]; then
      quelo_bk_drop_pagecache || true
    fi
    : >"${QUELO_RS_CTRL_LOG}"
    # La barra "completo" si ancora ai byte letti da rsync stesso (rchar), non ai
    # settori dell'intero disco sorgente: quelli includevano qualunque altra
    # lettura e il totale era una faccia sola contro --checksum che ne legge due
    # (barra al 100% a meta' lavoro). Tipo "rsrc" = rsync del RESTORE: la BACKUP
    # usa ancora il suo "rsync" e non cambia niente per lei.
    QUELO_BK_CTRL_RDPATH=""
    quelo_bk_ctrl_watch "${row}" "${ntot}" rsrc "${hint}" "${log}" 0 10000 "${btot}" "" \
      rsync "${rs_args[@]}" "${QUELO_RS_RS_SRC}/" "${dest_out}/" >/dev/null
    rc=$?

    # Annullamento durante il controllo (ESC/M): i dati sono gia' scritti e
    # restano validi. 130 = ESC, 3 = menu principale.
    if [[ -n "${QUELO_BK_CTRL_ABORT}" ]]; then
      QUELO_RS_CTRL_MSG="${T_RS_CM_ABORT:-controllo annullato (verifica saltata)}"
      QUELO_RS_CTRL_ERR=0
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      [[ "${QUELO_BK_CTRL_ABORT}" == "menu" ]] && return 3
      return 130
    fi

    # Differenze vere: la cancellazione, o una riga con almeno un flag acceso.
    # Su FS senza link la L (symlink) non e' una differenza: non ci sta.
    if quelo_bk_fs_no_links "${fs_dst}"; then
      grep -E '^(\*deleting|[<>ch.*][fdDS][^ ])' "${log}" >"${dlog}" 2>/dev/null || true
    else
      grep -E '^(\*deleting|[<>ch.*][fdLDS][^ ])' "${log}" >"${dlog}" 2>/dev/null || true
    fi
    diffs=$(grep -cve '^[[:space:]]*$' "${dlog}" 2>/dev/null || true)
    [[ "${diffs}" =~ ^[0-9]+$ ]] || diffs=0

    {
      printf 'Strumento: rsync --dry-run %s\n' "${cmp_flag}"
      if ((rc == 0 && diffs == 0)); then
        printf 'Esito: %s: allineato . 0 differenze\n' "${lvl}"
        QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CTRL_ALIGNED:-@LVL@: allineato . 0 differenze}" "LVL=$(quelo_bk_lvl_label "${lvl}" 2>/dev/null || echo "${lvl}")")"
        QUELO_RS_CTRL_ERR=0
      else
        printf 'Esito: %s: differenze %s\n' "${lvl}" "${diffs}"
        QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CTRL_DIFFS:-@LVL@: differenze @D@}" "LVL=$(quelo_bk_lvl_label "${lvl}" 2>/dev/null || echo "${lvl}")" "D=${diffs}")"
        QUELO_RS_CTRL_ERR="${diffs}"
      fi
      if ((diffs > 0)); then
        printf 'Differenze: %s\n' "${diffs}"
        head -n 200 "${dlog}" 2>/dev/null || true
      elif ((rc != 0)); then
        printf '\nUltime righe dello strumento:\n'
        tail -n 20 "${log}" 2>/dev/null || true
      fi
    } >>"${QUELO_RS_CTRL_LOG}" 2>/dev/null || true

    if ((rc == 0 && diffs == 0)); then
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "OK" 1 >/dev/null
      return 0
    else
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      return 1
    fi
  }

  # CONTROLLO tar.gz: verifica che l'estrazione corrisponda all'archivio.
  #   veloce   = confronto del contenuto (tar -dzf: parla solo se trova differenze)
  #   completo = rilegge l'archivio (gzip -t, CRC su tutti i dati) e poi il
  #              confronto del contenuto (tar -dzf), dopo aver buttato la
  #              page cache: veritiero, non rilegge la RAM.
  # La barra avanza sui settori letti reali di archivio + destinazione, con due
  # numeri separati sotto (arch / dest). Imposta QUELO_RS_CTRL_MSG/_ERR; rc 0 = allineato.
  # Watch del controllo tar.gz/zip con DUE numeri separati (archivio /
  # destinazione) invece della somma. La somma nasceva da rchar del processo,
  # che per «tar -dzf» macina archivio + destinazione insieme e mostrava un
  # 6,6 GB fuorviante (3,3 + 3,3). Qui ogni lato si ancora ai SETTORI LETTI
  # reali del suo disco (campo 3 di /sys/block/<disk>/stat), non alla cache:
  # il numero sale solo quando quel supporto legge davvero. La barra avanza sul
  # lavoro totale reale (arch + dest) cosi' arriva a fondo scala solo alla fine.
  # Se archivio e destinazione stanno sullo STESSO disco i settori non si
  # separano: il numero mostrato e' la meta' del totale letto (arch ~= dest per
  # dati incomprimibili) e la barra avanza sul totale reale (arch+dest).
  # dst_path vuoto = solo archivio (gzip -t / unzip -t non toccano la
  # destinazione).
  # $1=riga  $2=hint  $3=log  $4=base  $5=span  $6=path archivio  $7=path dest
  # $8=byte archivio  $9=byte dest  ... = comando da eseguire. Ritorna il rc.
  quelo_rs_ctrl_watch_dual() {
    local row="$1" hint="$2" log="$3" base="$4" span="$5"
    local arch_path="$6" dst_path="$7" arch_size="$8" dst_size="$9"
    shift 9
    local pid nav_key rc=0 rb=0 a_bytes=0 d_bytes=0 done=0 total=0 frac=0 pct=0 det=""
    local a_disk="" d_disk="" a0=0 d0=0 a_now d_now arch_meas=0 dst_meas=0 same_disk=0
    QUELO_BK_CTRL_ABORT=""
    [[ "${arch_size}" =~ ^[0-9]+$ ]] || arch_size=0
    [[ "${dst_size}" =~ ^[0-9]+$ ]] || dst_size=0
    [[ "${base}" =~ ^[0-9]+$ ]] || base=0
    [[ "${span}" =~ ^[0-9]+$ ]] || span=10000
    : >"${log}"

    a_disk="$(quelo_bk_dest_disk "${arch_path}" 2>/dev/null || true)"
    if [[ -n "${a_disk}" ]]; then
      a0="$(quelo_bk_disk_rsect "${a_disk}" 2>/dev/null || true)"
      [[ "${a0}" =~ ^[0-9]+$ ]] && arch_meas=1
    fi
    if [[ -n "${dst_path}" ]]; then
      d_disk="$(quelo_bk_dest_disk "${dst_path}" 2>/dev/null || true)"
      if [[ -n "${d_disk}" && -n "${a_disk}" && "${d_disk}" == "${a_disk}" ]]; then
        # Stesso disco fisico: i settori letti contano archivio e destinazione
        # insieme, non separabili. Si mostra la meta' e la barra va sul totale.
        same_disk=1
      elif [[ -n "${d_disk}" && "${d_disk}" != "${a_disk}" ]]; then
        d0="$(quelo_bk_disk_rsect "${d_disk}" 2>/dev/null || true)"
        [[ "${d0}" =~ ^[0-9]+$ ]] && dst_meas=1
      fi
    fi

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
          return 130
          ;;
        m|M)
          quelo_bk_stop_job_pid "${pid}"
          wait "${pid}" 2>/dev/null || true
          QUELO_BK_CTRL_ABORT="menu"
          return 3
          ;;
      esac
      a_bytes=0; d_bytes=0
      # rchar del processo (tar/unzip): conta anche la cache. Si legge SEMPRE,
      # non solo nel ramo di ripiego, così il campione dice anche questo numero.
      rb=$(quelo_bk_read_bytes "${pid}")
      if ((arch_meas)); then
        a_now="$(quelo_bk_disk_rsect "${a_disk}" 2>/dev/null || true)"
        if [[ "${a_now}" =~ ^[0-9]+$ ]] && ((a_now >= a0)); then
          a_bytes=$(((a_now - a0) * 512))
          if ((same_disk)); then
            ((a_bytes > arch_size + dst_size)) && a_bytes=$((arch_size + dst_size))
          else
            ((a_bytes > arch_size)) && a_bytes="${arch_size}"
          fi
        fi
      fi
      if ((dst_meas)); then
        d_now="$(quelo_bk_disk_rsect "${d_disk}" 2>/dev/null || true)"
        if [[ "${d_now}" =~ ^[0-9]+$ ]] && ((d_now >= d0)); then
          d_bytes=$(((d_now - d0) * 512))
          ((d_bytes > dst_size)) && d_bytes="${dst_size}"
        fi
      fi
      if ((arch_meas && dst_meas)); then
        det="arch $(quelo_bk_human "${a_bytes}") / dest $(quelo_bk_human "${d_bytes}")"
        done=$((a_bytes + d_bytes))
        total=$((arch_size + dst_size))
        frac=$(quelo_bk_pct_bytes "${done}" "${total}" 0 1)
      elif ((arch_meas && same_disk)); then
        # Stesso disco: a_bytes e' gia' arch+dest insieme. Si mostra la meta'
        # (dati incomprimibili: arch ~= dest) e la barra corre sul totale reale.
        total=$((arch_size + dst_size))
        ((total < 1)) && total=1
        det="$(quelo_fmt "${T_BK_D_READ:-letti @SIZE@}" "SIZE=$(quelo_bk_human "$((a_bytes / 2))")")"
        done="${a_bytes}"
        frac=$(quelo_bk_pct_bytes "${a_bytes}" "${total}" 0 1)
      elif ((arch_meas)); then
        det="$(quelo_fmt "${T_BK_D_READ:-letti @SIZE@}" "SIZE=$(quelo_bk_human "${a_bytes}")")"
        done="${a_bytes}"
        frac=$(quelo_bk_pct_bytes "${a_bytes}" "${arch_size}" 0 1)
      else
        rb=$(quelo_bk_read_bytes "${pid}")
        det="$(quelo_fmt "${T_BK_D_READ:-letti @SIZE@}" "SIZE=$(quelo_bk_human "${rb}")")"
        frac=$(quelo_bk_pct_bytes "${rb}" "${arch_size}" 0 1)
      fi
      # IL LAVORO VERO: rchar conta anche la cache. Se i settori del
      # disco restano indietro (archivio appena letto, destinazione appena scritta:
      # nei campioni a=0 e d=0 mentre rchar = 4,75GB) la barra resterebbe a zero.
      # Si prende il valore PIU' ALTO fra settori e rchar: non si toglie niente,
      # e resta monotono perche' rchar cresce sempre.
      [[ "${rb}" =~ ^[0-9]+$ ]] || rb=0
      if [[ -n "${dst_path}" ]] && ((dst_size > 0)); then
        tw=$((arch_size + dst_size))
      else
        tw="${arch_size}"
      fi
      ((tw < 1)) && tw=1
      if ((rb > 0)) && ((rb * 10000 / tw > frac)); then
        det="$(quelo_fmt "${T_BK_D_READ_OF:-letti @DONE@ di @TOT@}" "DONE=$(quelo_bk_human "${rb}")" "TOT=$(quelo_bk_human "${tw}")")"
        done="${rb}"
        frac=$(quelo_bk_pct_bytes "${rb}" "${tw}" 0 1)
      fi
      # W: la barra non torna MAI indietro. All'uscita del processo
      # di verifica `rchar` va a 0 e senza questo la barra cadeva sulla misura dei
      # dischi: nei log 9999 → 6726 (tar.gz completo) e 9929 → 0 (veloce).
      if ((frac > QUELO_RS_CTRL_FRAC_MAX)); then
        QUELO_RS_CTRL_FRAC_MAX="${frac}"
      else
        frac="${QUELO_RS_CTRL_FRAC_MAX}"
        # Anche il numero sotto resta quello buono: con rchar a 0 direbbe "letti 0".
        [[ -n "${QUELO_RS_CTRL_DET:-}" ]] && det="${QUELO_RS_CTRL_DET}"
      fi
      pct=$((base + frac * span / 10000))
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" "${pct}" "${det}" "${hint}" 0 >/dev/null
      # CAMPIONE del controllo: numeri veri, così dal log si vede
      # quale misura resta a zero senza tirare a indovinare. Legato al job:
      # se QUELO_RS_T0 cambia si riparte, niente residui di run precedenti.
      if [[ "${QUELO_RS_CTRL_SAMPLES_T0}" != "${QUELO_RS_T0:-}" ]]; then
        QUELO_RS_CTRL_SAMPLES_T0="${QUELO_RS_T0:-}"
        QUELO_RS_CTRL_SAMPLES=()
        QUELO_RS_CTRL_FRAC_MAX=0
        QUELO_RS_CTRL_PCT=0
        QUELO_RS_CTRL_DET=""
      fi
      QUELO_RS_CTRL_SAMPLES+=("$(printf '%(%H:%M:%S)T' -1) fase=${hint} arch=${a_disk:-} a0=${a0:-0} a_now=${a_now:-} dest=${d_disk:-} d0=${d0:-0} d_now=${d_now:-} a=${a_bytes} d=${d_bytes} rchar=${rb} done=${done} tot=${total} pct=${pct}")
      ((${#QUELO_RS_CTRL_SAMPLES[@]} > 24)) && QUELO_RS_CTRL_SAMPLES=("${QUELO_RS_CTRL_SAMPLES[@]:1}")
      QUELO_RS_CTRL_DISK_SRC="${a_disk:-}"
      QUELO_RS_CTRL_SECT0_SRC="${a0:-0}"
      QUELO_RS_CTRL_DISK_DST="${d_disk:-}"
      QUELO_RS_CTRL_SECT0_DST="${d0:-0}"
      ((done > QUELO_RS_CTRL_DONE)) && QUELO_RS_CTRL_DONE="${done:-0}"
      ((pct > QUELO_RS_CTRL_PCT)) && QUELO_RS_CTRL_PCT="${pct}"
      QUELO_RS_CTRL_DET="${det}"
      ((rb > QUELO_RS_CTRL_RCHAR)) && QUELO_RS_CTRL_RCHAR="${rb:-0}"
      sleep 0.25
    done
    wait "${pid}"
    rc=$?
    return "${rc}"
  }

  quelo_rs_run_ctrl_targz() {
    local row="$1" ntot="${2:-1}" dest_out="$3" need="${4:-0}" arch_size="${5:-0}"
    local lvl="${QUELO_RS_CTRL_LVL}" log="/tmp/quelo-rs-ctrl-targz.out"
    local rc=0 diffs=0
    QUELO_BK_CTRL_ABORT=""
    QUELO_RS_CTRL_RAN=1
    ((ntot > 0)) || ntot=1
    [[ "${arch_size}" =~ ^[0-9]+$ ]] || arch_size=0
    ((arch_size < 1)) && arch_size=1

    case "${lvl}" in
      completo)
        quelo_bk_drop_pagecache || true
        quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 0 "${T_RS_D_CRC_ARCH:-CRC archivio…}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
        : >"${log}"
        quelo_rs_ctrl_watch_dual "${row}" "${T_RS_D_CRC_ARCH:-CRC archivio…}" "${log}" 0 3300 \
          "${QUELO_RS_RS_SRC}" "" "${arch_size}" 0 gzip -t "${QUELO_RS_RS_SRC}" >/dev/null
        rc=$?
        if [[ -n "${QUELO_BK_CTRL_ABORT}" ]]; then
          QUELO_RS_CTRL_MSG="${T_RS_CM_ABORT:-controllo annullato (verifica saltata)}"
          QUELO_RS_CTRL_ERR=0
          quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
          [[ "${QUELO_BK_CTRL_ABORT}" == "menu" ]] && return 3
          return 130
        fi
        if ((rc != 0)); then
          QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CM_GZIP_KO:-@LVL@: archivio corrotto (gzip -t rc=@RC@)}" "LVL=$(quelo_bk_lvl_label completo 2>/dev/null || echo completo)" "RC=${rc}")"
          QUELO_RS_CTRL_ERR=1
          quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
          return 1
        fi
        quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 3300 "${T_RS_CS_CMP_CONTENT:-confronto del contenuto…}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
        : >"${log}"
        quelo_rs_ctrl_watch_dual "${row}" "${T_RS_CS_CMP:-confronto…}" "${log}" 3300 6700 \
          "${QUELO_RS_RS_SRC}" "${dest_out}" "${arch_size}" "${need}" \
          tar -C "${dest_out}" -dzf "${QUELO_RS_RS_SRC}" >/dev/null
        rc=$?
        ;;
      *)
        quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 0 "${T_RS_CS_CMP_CONTENT:-confronto del contenuto…}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
        : >"${log}"
        quelo_rs_ctrl_watch_dual "${row}" "${T_RS_CS_CMP:-confronto…}" "${log}" 0 10000 \
          "${QUELO_RS_RS_SRC}" "${dest_out}" "${arch_size}" "${need}" \
          tar -C "${dest_out}" -dzf "${QUELO_RS_RS_SRC}" >/dev/null
        rc=$?
        ;;
    esac

    if [[ -n "${QUELO_BK_CTRL_ABORT}" ]]; then
      QUELO_RS_CTRL_MSG="${T_RS_CM_ABORT:-controllo annullato (verifica saltata)}"
      QUELO_RS_CTRL_ERR=0
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
      [[ "${QUELO_BK_CTRL_ABORT}" == "menu" ]] && return 3
      return 130
    fi

    diffs=$(grep -cve '^[[:space:]]*$' "${log}" 2>/dev/null || true)
    [[ "${diffs}" =~ ^[0-9]+$ ]] || diffs=0
    # Sezione «Controllo destinazione» del log, scritta da QUESTO job:
    # tar.gz/zip non la scrivevano mai e nel log restava quella di un altro motore.
    local ctrl_tool="tar -dzf (confronto contenuto)"
    [[ "${lvl}" == "completo" ]] && ctrl_tool+=" + gzip -t (CRC)"
    if ((rc == 0 && diffs == 0)); then
      QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CTRL_ALIGNED:-@LVL@: allineato . 0 differenze}" "LVL=$(quelo_bk_lvl_label "${lvl}" 2>/dev/null || echo "${lvl}")")"
      QUELO_RS_CTRL_ERR=0
      { printf 'Strumento: %s\n' "${ctrl_tool}"; printf 'Esito: %s\n' "${QUELO_RS_CTRL_MSG}"; } >>"${QUELO_RS_CTRL_LOG}" 2>/dev/null || true
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "OK" 1 >/dev/null
      return 0
    else
      QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CTRL_DIFFS:-@LVL@: differenze @D@}" "LVL=$(quelo_bk_lvl_label "${lvl}" 2>/dev/null || echo "${lvl}")" "D=${diffs}")"
      QUELO_RS_CTRL_ERR="${diffs}"
      ((diffs == 0)) && QUELO_RS_CTRL_ERR=1
      { printf 'Strumento: %s\n' "${ctrl_tool}"; printf 'Esito: %s\n' "${QUELO_RS_CTRL_MSG}"; } >>"${QUELO_RS_CTRL_LOG}" 2>/dev/null || true
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      return 1
    fi
  }

  # CONTROLLO zip: confronta ARCHIVIO <-> DESTINAZIONE (estrazione), MAI la
  # cartella originaria (spesso non piu' montata). zip non ha un confronto col
  # filesystem come tar -dzf: si confrontano i NOMI (unzip -Z1) con quelli della
  # destinazione (find). CRC = unzip -t. La barra avanza sui byte letti
  # dall'archivio (lato lento). Imposta QUELO_RS_CTRL_MSG/_ERR; rc 0 = allineato.
  quelo_rs_run_ctrl_zip() {
    local row="$1" ntot="${2:-1}" dest_out="$3" need="${4:-0}" arch_size="${5:-0}"
    local lvl="${QUELO_RS_CTRL_LVL}" log="/tmp/quelo-rs-ctrl-zip.out" dlog="/tmp/quelo-rs-ctrl-zip.diff"
    local rc=0 diffs=0
    local lst_src="" lst_zip=""
    local base=0 span=10000
    QUELO_BK_CTRL_ABORT=""
    QUELO_RS_CTRL_RAN=1
    ((ntot > 0)) || ntot=1
    [[ "${arch_size}" =~ ^[0-9]+$ ]] || arch_size=0
    ((arch_size < 1)) && arch_size=1

    # Fase 1: solo "completo" butta la page cache e rilegge l'archivio (CRC su
    # tutti i dati). "veloce" salta questa fase (nessun CRC, solo nomi).
    if [[ "${lvl}" == "completo" ]]; then
      base=8500; span=1500
      quelo_bk_drop_pagecache || true
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 0 "${T_RS_D_CRC_ARCH:-CRC archivio…}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
      : >"${log}"
      quelo_rs_ctrl_watch_dual "${row}" "${T_RS_D_CRC_ARCH:-CRC archivio…}" "${log}" 0 8500 \
        "${QUELO_RS_RS_SRC}" "" "${arch_size}" 0 unzip -t "${QUELO_RS_RS_SRC}" >/dev/null
      rc=$?
      if [[ -n "${QUELO_BK_CTRL_ABORT}" ]]; then
        QUELO_RS_CTRL_MSG="${T_RS_CM_ABORT:-controllo annullato (verifica saltata)}"
        QUELO_RS_CTRL_ERR=0
        quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_CANCEL:-ANNULLATO}" 0 >/dev/null
        [[ "${QUELO_BK_CTRL_ABORT}" == "menu" ]] && return 3
        return 130
      fi
      if ((rc != 0)); then
        QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CM_ZIP_KO:-@LVL@: archivio corrotto (unzip -t rc=@RC@)}" "LVL=$(quelo_bk_lvl_label completo 2>/dev/null || echo completo)" "RC=${rc}")"
        QUELO_RS_CTRL_ERR=1
        quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
        return 1
      fi
    fi

    # Fase 2: confronto dei NOMI archivio <-> destinazione. Lavoro sui metadati
    # (central directory + walk della destinazione), rapido: si esegue in un
    # colpo, con la barra che avanza per passi, come il ramo zip della BACKUP.
    quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" "${base}" "${T_BK_CS_NAMES_CMP:-confronto dei nomi…}" "${T_BK_ST_RUN:-in corso…}" 0 >/dev/null
    lst_src="$(mktemp)" || lst_src=""
    lst_zip="$(mktemp)" || lst_zip=""
    if [[ -z "${lst_src}" || -z "${lst_zip}" ]]; then
      QUELO_RS_CTRL_MSG="${lvl}: impossibile creare file temporanei"
      QUELO_RS_CTRL_ERR=1
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      [[ -n "${lst_src}" ]] && rm -f "${lst_src}"
      [[ -n "${lst_zip}" ]] && rm -f "${lst_zip}"
      return 1
    fi
    # elenco dell'archivio (unzip -Z1), senza slash finale ne' righe vuote
    unzip -Z1 "${QUELO_RS_RS_SRC}" 2>/dev/null | sed 's|/$||' | sed '/^$/d' \
      | LC_ALL=C sort -u >"${lst_zip}"
    quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" $((base + span / 2)) "${T_RS_CS_LIST_DST:-elenco della destinazione…}" "${T_BK_CS_CMP_NAMES:-confronta nomi…}" 0 >/dev/null
    (cd "${dest_out}" 2>/dev/null && find . -mindepth 1 -printf '%P\n') 2>/dev/null \
      | sed '/^$/d' | LC_ALL=C sort -u >"${lst_src}"
    quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" $((base + span * 3 / 4)) "${T_BK_CS_NAMES_CMP:-confronto dei nomi…}" "${T_BK_CS_CMP_NAMES:-confronta nomi…}" 0 >/dev/null
    if [[ ! -s "${lst_zip}" ]]; then
      # Archivio non vuoto (la STIMA lo ha gia' scartato) ma indice illeggibile.
      rc=1
      QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CM_IDX_KO:-@LVL@: indice archivio illeggibile}" "LVL=$(quelo_bk_lvl_label "${lvl}" 2>/dev/null || echo "${lvl}")")"
    else
      # voci dell'archivio ASSENTI nella destinazione = estrazione incompleta
      diffs=$(LC_ALL=C comm -23 "${lst_zip}" "${lst_src}" | grep -cve '^[[:space:]]*$' || true)
      [[ "${diffs}" =~ ^[0-9]+$ ]] || diffs=0
      {
        echo "${T_RS_REP_EXTRA_HDR:-== voci dell archivio assenti nella destinazione ==}"
        LC_ALL=C comm -23 "${lst_zip}" "${lst_src}"
      } >"${dlog}" 2>/dev/null || true
    fi
    rm -f "${lst_src}" "${lst_zip}" 2>/dev/null || true

    # Sezione «Controllo destinazione» del log, scritta da QUESTO job.
    local ctrl_tool="unzip -Z1 + find (confronto nomi)"
    [[ "${lvl}" == "completo" ]] && ctrl_tool+=" + unzip -t (CRC)"
    if ((rc == 0 && diffs == 0)); then
      QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CTRL_ALIGNED2:-@LVL@: allineato · 0 differenze}" "LVL=$(quelo_bk_lvl_label "${lvl}" 2>/dev/null || echo "${lvl}")")"
      QUELO_RS_CTRL_ERR=0
      { printf 'Strumento: %s\n' "${ctrl_tool}"; printf 'Esito: %s\n' "${QUELO_RS_CTRL_MSG}"; } >>"${QUELO_RS_CTRL_LOG}" 2>/dev/null || true
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "OK" 1 >/dev/null
      return 0
    else
      QUELO_RS_CTRL_MSG="$(quelo_fmt "${T_RS_CTRL_DIFFS:-@LVL@: differenze @D@}" "LVL=$(quelo_bk_lvl_label "${lvl}" 2>/dev/null || echo "${lvl}")" "D=${diffs}")"
      QUELO_RS_CTRL_ERR="${diffs}"
      ((diffs == 0)) && QUELO_RS_CTRL_ERR=1
      { printf 'Strumento: %s\n' "${ctrl_tool}"; printf 'Esito: %s\n' "${QUELO_RS_CTRL_MSG}"; } >>"${QUELO_RS_CTRL_LOG}" 2>/dev/null || true
      quelo_bk_draw_bar "${row}" "${T_BK_LBL_CHECK:-Controllo}" 10000 "${QUELO_RS_CTRL_MSG}" "${T_BK_ST_ERROR:-ERRORE}" 0 >/dev/null
      return 1
    fi
  }

  quelo_rs_run() {
    local op="$1"
    # Cassetto del controllo azzerato a OGNI job: senza questo, il
    # log di un job SENZA controllo mostrava la sezione «Controllo destinazione»
    # di un job PRECEDENTE (altro motore, altro esito). Ora ogni log racconta
    # solo il controllo del proprio job.
    : >"${QUELO_RS_CTRL_LOG}" 2>/dev/null || true
    # Baseline restic azzerate a OGNI job: erano globali di sessione,
    # quindi il log di un job senza controllo mostrava `repo=… letti=…` con i numeri
    # del restic controllato PRIMA (stessi sect0 in 5 log diversi).
    QUELO_RS_R_DISK=""; QUELO_RS_R_SECT0=0
    QUELO_RS_RD_DISK=""; QUELO_RS_RD_SECT0=0
    QUELO_RS_CTRL_RAN=0
    if [[ "${QUELO_RS_MODELLO}" == "rsync" ]]; then
      quelo_rs_run_job_rsync "${op}"
    elif [[ "${QUELO_RS_MODELLO}" == "tar.gz" ]]; then
      quelo_rs_run_job_targz "${op}"
    elif [[ "${QUELO_RS_MODELLO}" == "zip" ]]; then
      quelo_rs_run_job_zip "${op}"
    else
      quelo_rs_run_job "${op}"
    fi
  }

  quelo_rs_activate_idle() {
    fi="${fields[sel]}"
    case "${fi}" in
      MODELLO)
        QUELO_RS_MODE="opt_modello"
        QUELO_RS_SUB=0
        # Posiziona il cursore sul motore attuale.
        case "${QUELO_RS_MOTORE}" in
          restic) QUELO_RS_SUB=0 ;;
          rsync)  QUELO_RS_SUB=1 ;;
          tar.gz) QUELO_RS_SUB=2 ;;
          zip)    QUELO_RS_SUB=3 ;;
        esac
        QUELO_RS_MSG=""
        ;;
      SORGENTE)
        quelo_rs_start_path src
        case "${QUELO_RS_MOTORE}" in
          tar.gz) QUELO_RS_MSG="${T_RS_M_PICK_TAR:-Scegli il file archivio .tar.gz (backup).}" ;;
          zip)    QUELO_RS_MSG="${T_RS_M_PICK_ZIP:-Scegli il file archivio .zip (backup).}" ;;
          *)      QUELO_RS_MSG="${T_RS_M_PICK_DIR_RSYNC:-Scegli la cartella del backup (rsync).}" ;;
        esac
        QUELO_RS_MSG_OK=1
        ;;
      "BACKUP DA USARE")
        quelo_rs_start_path src
        QUELO_RS_MSG="${T_RS_M_ONLY_RESTIC:-Solo repo restic (config+data+snapshots+keys).}"
        QUELO_RS_MSG_OK=1
        ;;
      "DESTINAZIONE RESTORE")
        quelo_rs_start_path dst
        QUELO_RS_MSG="${T_RS_M_NEWFOLDER_HERE:-Qui nasce una cartella nuova col nome della sorgente.}"
        QUELO_RS_MSG_OK=1
        ;;
      CONTROLLO)
        QUELO_RS_MODE="opt_ctrl"
        QUELO_RS_SUB=0
        if [[ "${QUELO_RS_CTRL}" == "con" ]]; then
          case "${QUELO_RS_CTRL_LVL}" in
            completo) QUELO_RS_SUB=2 ;;
            *) QUELO_RS_SUB=1 ;;
          esac
        fi
        QUELO_RS_MSG=""
        ;;
      AVVISO_MAIL)
        quelo_rs_read_mail_inline
        return 0
        ;;
      AVVIA)
        if [[ "${QUELO_RS_MODELLO}" == "rsync" ]]; then
          if [[ -z "${QUELO_RS_RS_SRC}" || -z "${QUELO_RS_DST}" ]]; then
            QUELO_RS_MSG="${T_BK_M_SET_SRC_DST:-Imposta SORGENTE e DESTINAZIONE.}"
            QUELO_RS_MSG_OK=0
            return 0
          fi
          # La cartella che conta e' DEST/nome-originale, non il parent DEST:
          # si controlla quella (come fa restic), non il parent intero.
          quelo_rs_load_orig_name
          dst_probe="${QUELO_RS_DST}"
          if [[ -n "${QUELO_RS_ORIG_NAME}" && "${QUELO_RS_DST}" != "${QUELO_RS_RS_SRC}" ]]; then
            dst_probe="$(quelo_rs_out_path "${QUELO_RS_DST}" 2>/dev/null || true)"
            [[ -n "${dst_probe}" ]] || dst_probe="${QUELO_RS_DST}"
          fi
          if [[ -d "${dst_probe}" && -n "$(ls -A "${dst_probe}" 2>/dev/null)" \
            && -z "${QUELO_RS_DST_RESPONSE}" ]]; then
            QUELO_RS_DST_RESPONSE=""
            QUELO_RS_MODE="dst_exists"
            QUELO_RS_SUB=0
            QUELO_RS_MSG="${T_RS_M_DST_NOTEMPTY:-La destinazione non e vuota. Come procedo?}"
            QUELO_RS_MSG_OK=1
            return 0
          fi
          quelo_rs_run avvia
          return $?
        fi
        if [[ "${QUELO_RS_MODELLO}" == "tar.gz" ]]; then
          if [[ -z "${QUELO_RS_RS_SRC}" || -z "${QUELO_RS_DST}" ]]; then
            QUELO_RS_MSG="${T_RS_M_SET_TAR:-Imposta SORGENTE (file .tar.gz) e DESTINAZIONE.}"
            QUELO_RS_MSG_OK=0
            return 0
          fi
          quelo_rs_targz_root_name
          dst_probe="${QUELO_RS_DST}"
          if [[ -n "${QUELO_RS_ORIG_NAME}" ]]; then
            dst_probe="$(quelo_rs_out_path "${QUELO_RS_DST}" 2>/dev/null || true)"
            [[ -n "${dst_probe}" ]] || dst_probe="${QUELO_RS_DST}"
          fi
          if [[ -e "${dst_probe}" && -z "${QUELO_RS_DST_RESPONSE}" ]]; then
            QUELO_RS_DST_RESPONSE=""
            QUELO_RS_MODE="dst_exists"
            QUELO_RS_SUB=0
            QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_DST_EXISTS:-Esiste gia @NAME@. Come procedo?}" "NAME=$(basename "${dst_probe}")")"
            QUELO_RS_MSG_OK=1
            return 0
          fi
          quelo_rs_run avvia
          return $?
        fi
        if [[ "${QUELO_RS_MODELLO}" == "zip" ]]; then
          if [[ -z "${QUELO_RS_RS_SRC}" || -z "${QUELO_RS_DST}" ]]; then
            QUELO_RS_MSG="${T_RS_M_SET_ZIP:-Imposta SORGENTE (file .zip) e DESTINAZIONE.}"
            QUELO_RS_MSG_OK=0
            return 0
          fi
          quelo_rs_zip_root_name
          dst_probe="${QUELO_RS_DST}"
          if [[ -n "${QUELO_RS_ORIG_NAME}" ]]; then
            dst_probe="$(quelo_rs_out_path "${QUELO_RS_DST}" 2>/dev/null || true)"
            [[ -n "${dst_probe}" ]] || dst_probe="${QUELO_RS_DST}"
          fi
          if [[ -e "${dst_probe}" && -z "${QUELO_RS_DST_RESPONSE}" ]]; then
            QUELO_RS_DST_RESPONSE=""
            QUELO_RS_MODE="dst_exists"
            QUELO_RS_SUB=0
            QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_DST_EXISTS:-Esiste gia @NAME@. Come procedo?}" "NAME=$(basename "${dst_probe}")")"
            QUELO_RS_MSG_OK=1
            return 0
          fi
          quelo_rs_run avvia
          return $?
        fi
        if [[ -z "${QUELO_RS_REPO}" || -z "${QUELO_RS_DST}" ]]; then
          QUELO_RS_MSG="${T_RS_M_SET_BACKUP_DST:-Imposta BACKUP DA USARE e DESTINAZIONE.}"
          QUELO_RS_MSG_OK=0
          return 0
        fi
        dst_probe="$(quelo_rs_out_path "${QUELO_RS_DST}" 2>/dev/null || true)"
        if [[ -n "${dst_probe}" && -e "${dst_probe}" && -z "${QUELO_RS_DST_RESPONSE}" ]]; then
          QUELO_RS_DST_RESPONSE=""
          QUELO_RS_MODE="dst_exists"
          QUELO_RS_SUB=0
          QUELO_RS_MSG="$(quelo_fmt "${T_RS_M_DST_EXISTS:-Esiste gia @NAME@. Come procedo?}" "NAME=$(basename "${dst_probe}")")"
          QUELO_RS_MSG_OK=1
          return 0
        fi
        quelo_rs_run avvia
        return $?
        ;;
    esac
    return 0
  }

  while true; do
    if (( QUELO_RS_REPAINT == 2 )) && (( QUELO_RS_EXP_FIRST_ROW > 0 )); then
      # Frecce dentro una lista: solo titolo + voci. Se la geometria non c'è
      # (disegno non riuscito, pagina cambiata), si torna al disegno pieno.
      QUELO_RS_REPAINT=0
      QUELO_RS_NO_RELOAD=0
      quelo_rs_list_paint || quelo_rs_draw
    elif (( QUELO_RS_REPAINT )) && (( field_row0 > 0 )); then
      QUELO_RS_REPAINT=0
      quelo_rs_field_paint "${QUELO_RS_PREV_SEL}"
      quelo_rs_field_paint "${sel}"
      quelo_rs_caption_paint
      quelo_rs_legend_paint
      quelo_rs_msg_paint
    else
      quelo_rs_draw
    fi
    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -n "${key}" ]] || continue

    if [[ "${QUELO_RS_MODE}" != "idle" && "${QUELO_RS_MODE}" != "mail" ]]; then
      # Su ↑/↓ la lista non si ricostruisce: è già quella disegnata. Il find
      # resta solo per i tasti che possono cambiarne il contenuto (Invio, ESC…).
      case "${key}" in
        up|down) ;;
        *) quelo_rs_expand_load || true ;;
      esac
      case "${key}" in
        up)
          ((${#expand_items[@]} > 0)) || continue
          # Niente QUELO_RS_NO_RELOAD qui: il ridisegno mirato non ricarica, e
          # un flag lasciato a 1 farebbe saltare il caricamento al PROSSIMO
          # disegno pieno (lista vecchia con percorso nuovo: si apriva una
          # cartella sbagliata).
          QUELO_RS_PREV_SUB="${QUELO_RS_SUB}"
          QUELO_RS_REPAINT=2
          QUELO_RS_SUB=$((QUELO_RS_SUB - 1))
          ((QUELO_RS_SUB < 0)) && QUELO_RS_SUB=$((${#expand_items[@]} - 1))
          ;;
        down)
          ((${#expand_items[@]} > 0)) || continue
          QUELO_RS_PREV_SUB="${QUELO_RS_SUB}"
          QUELO_RS_REPAINT=2
          QUELO_RS_SUB=$((QUELO_RS_SUB + 1))
          ((QUELO_RS_SUB >= ${#expand_items[@]})) && QUELO_RS_SUB=0
          ;;
        enter)
          quelo_rs_expand_enter
          prc=$?
          [[ "${prc}" -eq 3 ]] && { echo menu; return 0; }
          ;;
        esc) quelo_rs_expand_esc ;;
        m|M) quelo_nav_busy; echo menu; return 0 ;;
        *) ;;
      esac
      continue
    fi

    # AVVISO MAIL: si digita direttamente in riga (si ridisegna solo quella).
    if [[ "${fields[sel]:-}" == "AVVISO_MAIL" ]] && quelo_rs_is_text_key "${key}"; then
      quelo_rs_mail_edit "${key}"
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
          quelo_rs_choice_accept || continue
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
        elif [[ "${key}" == "up" ]]; then
          sel=$((sel - 1))
          ((sel < 0)) && sel=$((nsel - 1))
        else
          sel=$((sel + 1))
          ((sel >= nsel)) && sel=0
        fi
        # Con un valore appena applicato la pagina può cambiare forma: disegno
        # completo. Altrimenti solo le due righe che cambiano.
        if ((hpend)); then
          QUELO_RS_REPAINT=0
        else
          QUELO_RS_PREV_SEL="${prev}"
          QUELO_RS_REPAINT=1
        fi
        ;;
      left|right)
        prev="${sel}"
        quelo_rs_fields_build
        case "${fields[sel]:-}" in
          MODELLO|CONTROLLO) quelo_rs_choice_cycle "${key}" ;;
        esac
        QUELO_RS_PREV_SEL="${prev}"
        QUELO_RS_REPAINT=1
        ;;
      enter)
        quelo_rs_fields_build
        case "${fields[sel]:-}" in
          MODELLO|CONTROLLO|AVVISO_MAIL)
            : # Invio non serve più: si sceglie con ←/→ e si accetta con ↑/↓
            ;;
          *)
            quelo_rs_activate_idle
            prc=$?
            [[ "${prc}" -eq 3 ]] && { echo menu; return 0; }
            ;;
        esac
        ;;
      esc)
        pend_fi=""
        pend_val=""
        pend_idx=0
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
      i|I)
        pend_fi=""
        pend_val=""
        pend_idx=0
        quelo_nav_busy
        echo intro
        return 0
        ;;
      h|H)
        # Help dal form RESTORE; al ritorno si ridisegna la pagina.
        pend_fi=""
        pend_val=""
        pend_idx=0
        hdest="$(quelo_nav_help_page)"
        case "${hdest}" in
          menu) quelo_nav_busy; echo menu; return 0 ;;
          intro) quelo_nav_busy; echo intro; return 0 ;;
        esac
        QUELO_RS_REPAINT=0
        ;;
      *) ;;
    esac
  done
}

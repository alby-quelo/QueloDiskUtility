# Quelo Disk Utility — motore CLONE. shellcheck shell=bash
#
# Motore REALE delle tre modalità: disco→immagine (save), immagine→disco
# (restore), disco→disco (clone device-to-device). Vedi quelo-clone.md.
#
# Formato immagine (VARIANTE A): una CARTELLA contenente:
#   sfdisk.dump                    — dump tabella partizioni (sfdisk --dump)
#   partclone.<fs>.<idx>[.zst|.gz] — un file per partizione (solo blocchi usati),
#                                    compresso con zstd (default), gzip -1
#                                    (macchine datate) o non compresso.
#
# Motore: `partclone` (chiamato da Quelo, mai copiato) + `zstd`/`gzip` per la
# compressione. Tabella gestita con sfdisk --dump / restore. Clone disco→disco
# via partclone device-to-device (blocchi usati), senza file intermedio.
#
# Log SEMPRE (successo+fallimento, rc+output) via `logger -t quelo-clone` →
# bundle QUELO-DATA (regola "prevedere SEMPRE il log dell'esito dei comandi").
#
# Le funzioni di barra/polling (quelo_cl_progress, quelo_bk_poll_key, ecc.)
# vivono nelle altre librerie: vengono risolte a runtime, quindi questo file
# può essere sorgente prima di quelo-clone-tui.sh senza problemi.

# Log con doppia destinazione: journal (logger) + file di job (se impostato).
# Il file serve per allegarlo alla mail di avviso in caso di errore.
quelo_cl_log() {
  local msg="$1"
  logger -t quelo-clone "${msg}"
  if [[ -n "${QUELO_CL_JOB_LOG}" ]]; then
    printf '%s  %s\n' "$(date '+%H:%M:%S')" "${msg}" >>"${QUELO_CL_JOB_LOG}" 2>/dev/null || true
  fi
}

# Registro dell'esito per la pagina finale (verde/giallo/rosso).
# - QUELO_CL_WARN: avvisi NON critici (una voce per riga) → esito GIALLO.
# - QUELO_CL_FAIL: errori CRITICI (una voce per riga) → esito ROSSO.
# Le funzioni quelo_cl_run_* azzerano il registro all'inizio e lo compilano
# durante l'esecuzione; la TUI lo legge per comporre la pagina di esito.
QUELO_CL_WARN=""
QUELO_CL_FAIL=""

# Registro ESITI per PARTIZIONE, per il report della mail (una riga per partizione):
#   idx|file-immagine|stato|nota
# - idx: posizione della partizione nella tabella (1..N), la stessa del file
#   partclone.<fs>.<idx>;
# - file-immagine: nome del file usato/scritto (vuoto se non c'e', es. clone);
# - stato: OK | AVVISI | ERRORE | ANNULLATO;
# - nota: testo breve (una riga).
# La gravità non scende mai: un controllo successivo può peggiorare l'esito,
# non migliorarlo. Vuoto/assente = partizione senza esito registrato.
QUELO_CL_STATUS=()

quelo_cl_status_clear() { QUELO_CL_STATUS=(); }

quelo_cl_status_rank() {
  case "${1:-}" in
    OK)       printf '0' ;;
    AVVISI)   printf '1' ;;
    *)        printf '2' ;;
  esac
}

# $1=idx $2=file-immagine (può essere vuoto: si conserva quello già noto)
# $3=stato (OK|AVVISI|ERRORE|ANNULLATO) $4=nota (facoltativa)
quelo_cl_status_set() {
  local idx="$1" file="$2" stato="$3" nota="${4:-}"
  local i ci cfile cstato cnota r rnew
  [[ "${idx}" =~ ^[0-9]+$ ]] || return 0
  r="$(quelo_cl_status_rank "${stato}")"
  for i in "${!QUELO_CL_STATUS[@]}"; do
    IFS='|' read -r ci cfile cstato cnota <<<"${QUELO_CL_STATUS[$i]}"
    [[ "${ci}" == "${idx}" ]] || continue
    rnew="$(quelo_cl_status_rank "${cstato}")"
    (( r >= rnew )) || return 0
    [[ -n "${file}" ]] || file="${cfile}"
    [[ -n "${nota}" ]] || nota="${cnota}"
    QUELO_CL_STATUS[$i]="${idx}|${file}|${stato}|${nota}"
    return 0
  done
  QUELO_CL_STATUS+=("${idx}|${file}|${stato}|${nota}")
}

# Legge l'esito di una partizione: stampa "file|stato|nota" (vuoto se assente).
quelo_cl_status_get() {
  local idx="$1" i ci cfile cstato cnota
  for i in "${!QUELO_CL_STATUS[@]}"; do
    IFS='|' read -r ci cfile cstato cnota <<<"${QUELO_CL_STATUS[$i]}"
    [[ "${ci}" == "${idx}" ]] || continue
    printf '%s|%s|%s' "${cfile}" "${cstato}" "${cnota}"
    return 0
  done
  return 1
}

quelo_cl_report_clear() {
  QUELO_CL_WARN=""; QUELO_CL_FAIL=""
  quelo_cl_status_clear
}
quelo_cl_warn() { QUELO_CL_WARN+="${1}"$'\n'; }
quelo_cl_fail() { QUELO_CL_FAIL+="${1}"$'\n'; }

# Dimensione umana con una cifra decimale (es. "10,8GB"), per far vedere che
# il contatore avanza anche tra un GB e l'altro (col solo intero sembra fermo).
# Stesso stile di quelo_bk_human ma con il decimale.
quelo_cl_human_dec() {
  local b="${1:-0}"
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  if command -v numfmt >/dev/null 2>&1; then
    numfmt --to=iec --suffix=B --format='%.1f' "${b}" 2>/dev/null && return 0
  fi
  printf '%s B' "${b}"
}

# Come quelo_cl_human_dec ma con DUE decimali (es. "10,80GB"): serve ai contatori
# delle barre del clone disco→disco, dove con un solo decimale il numero sembra
# fermo fra un GB e l'altro.
quelo_cl_human_dec2() {
  local b="${1:-0}"
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  if command -v numfmt >/dev/null 2>&1; then
    numfmt --to=iec --suffix=B --format='%.2f' "${b}" 2>/dev/null && return 0
  fi
  printf '%s B' "${b}"
}

# Tre puntini animati (si accendono uno alla volta) guidati dal contatore $1:
# fanno vedere che il lavoro non è fermo. Da usare nelle barre senza percentuale.
# Lo spazio INIZIALE e' obbligatorio: la traduzione a parole intere (T_CL_W_*)
# riconosce una parola solo se ha uno spazio dopo. Senza, l'ultima parola del
# dettaglio resta in italiano 5 fotogrammi su 6 («... non compressi·» invece di
# «... not compressed»).
quelo_cl_dots() {
  local n="${1:-0}"
  n=$(( (n / 4) % 6 ))
  case "${n}" in
    0) printf ' ·  ' ;;
    1) printf ' ·· ' ;;
    2) printf ' ···' ;;
    3) printf ' ·· ' ;;
    4) printf ' ·  ' ;;
    5) printf '    ' ;;
  esac
}

# Etichetta della compressione (1=zstd, 2=gzip, 3=nessuna) per i log di avvio:
# senza questa riga, dai log non si capisce con quale modalita' e' stata fatta
# un'immagine (cartella chiamata clone_gzip conteneva un salvataggio
# non compresso).
quelo_cl_compr_label() {
  case "${1:-1}" in
    1) printf 'zstd' ;;
    2) printf 'gzip' ;;
    *) printf 'nessuna' ;;
  esac
}


# ---------------------------------------------------------------------------
# Mapping filesystem (normalizzato) → binario partclone.
# Fallback partclone.dd (raw settore-per-settore) per swap/raw/ignoti.
# ---------------------------------------------------------------------------
quelo_cl_fs_to_pcl() {
  local fs
  fs="$(quelo_part_fs_norm "${1:-}")"
  case "${fs}" in
    ext4)                 printf 'partclone.extfs' ;;
    ntfs)                 printf 'partclone.ntfs' ;;
    fat)                  printf 'partclone.dd' ;;   # FAT/ESP: copia raw byte-identica (il clone a blocchi usati non è affidabile su ESP)
    exfat)                printf 'partclone.exfat' ;;
    btrfs)                printf 'partclone.btrfs' ;;
    xfs)                  printf 'partclone.xfs' ;;
    jfs)                  printf 'partclone.jfs' ;;
    ufs)                  printf 'partclone.ufs' ;;
    hfs|hfs+|hfsplus)     printf 'partclone.hfsplus' ;;
    reiserfs|reiser4)     printf 'partclone.reiserfs' ;;
    f2fs)                 printf 'partclone.f2fs' ;;
    nilfs2)               printf 'partclone.nilfs2' ;;
    swap|raw|"")          printf 'partclone.dd' ;;
    *)                    printf 'partclone.dd' ;;
  esac
}

# Da una percentuale stringa "42.50" a centesimi (0-10000). Tronca i decimali.
quelo_cl_pct_c() {
  local p="${1:-0}"
  p="${p%%.*}"
  [[ "${p}" =~ ^[0-9]+$ ]] || p=0
  ((p > 100)) && p=100
  printf '%s' "$((p * 100))"
}

# Come quelo_cl_pct_c ma tiene i DUE decimali: "0.63" -> 63, "16.33" -> 1633,
# "100.00" -> 10000. Serve SOLO alla barra del controllo non compresso: con
# quelo_cl_pct_c (che tronca) la barra avanzava a scatti dell'1% del file.
quelo_cl_pct_c_dec() {
  local p="${1:-0}" int dec
  p="${p//,/.}"
  int="${p%%.*}"
  dec=""
  [[ "${p}" == *.* ]] && dec="${p#*.}"
  [[ "${int}" =~ ^[0-9]+$ ]] || int=0
  dec="${dec}00"
  dec="${dec:0:2}"
  [[ "${dec}" =~ ^[0-9]+$ ]] || dec=0
  p=$(( int * 100 + 10#${dec} ))
  (( p > 10000 )) && p=10000
  printf '%s' "${p}"
}

# Estrae l'ultima percentuale di COPIA da un file di progresso partclone (stderr,
# con \r di sovrascrittura). Stampa la stringa es. "42.50".
# NB: partclone in locale it_IT usa la VIRGOLA decimale ("1,00%"), e la sola
# scansione bitmap emette un "Completed: 100.00%" col PUNTO (falso 100%). Si
# legge quindi la riga a blocchi "Complete: XX%" (presente SOLO durante la
# copia) e si accettano virgola e punto.
quelo_cl_pct_last() {
  local f="$1" v
  v="$(tr '\r' '\n' <"${f}" 2>/dev/null \
    | sed -n 's/.*Complete:[[:space:]]*\([0-9][0-9.,]*\)[[:space:]]*%.*/\1/p' \
    | tail -1)"
  if [[ -z "${v}" ]]; then
    v="$(tr '\r' '\n' <"${f}" 2>/dev/null \
      | sed -n 's/.*Completed:[[:space:]]*\([0-9][0-9.,]*\)[[:space:]]*%.*/\1/p' \
      | tail -1)"
    # B1: la bitmap stampa "Completed: 100.00%" PRIMA della copia.
    # Senza una riga "Complete:" vera, quel 100 non e' progresso: vale 0.
    [[ "${v}" == "100.00" || "${v}" == "100,00" ]] && v=""
  fi
  v="${v//,/.}"
  [[ -n "${v}" ]] && printf '%s' "${v}" || printf '0'
}

# ---------------------------------------------------------------------------
# SHA256 delle partizioni RAW (partclone.dd)
#
# partclone.dd copia byte per byte e NON scrive header ne' checksum: chkimg
# non sa leggerlo e il fsck non prova la fedelta' del contenuto. Per queste
# partizioni (MSR di Windows, swap, ESP) l'unica prova e' un hash:
#   - al salvataggio si calcola lo SHA256 della SORGENTE (il contenuto che
#     l'immagine deve avere) e si scrive SHA256SUMS nella cartella immagine;
#   - il controllo confronta il file immagine con quell'hash;
#   - il ripristino confronta la PARTIZIONE SCRITTA con quell'hash.
# Le immagini vecchie (senza SHA256SUMS) restano come prima: "raw non
# verificabile" (avviso), nessuna rottura di compatibilita'.
# NB: il ripristino confronta con l'hash fatto AL SALVATAGGIO, quindi per una
# swap non in uso (nostro caso) il confronto e' esatto.
# ---------------------------------------------------------------------------
QUELO_CL_SUMS="SHA256SUMS"
# Barra cumulativa dello SHA256: base = byte già hashati, tot = byte da hashare
# in tutta la fase (0/0 = comportamento per-file, come prima).
QUELO_CL_SHA_BASE=0
QUELO_CL_SHA_TOT=0
# S2: durante lo SHA del ripristino la barra Controllo avanza
# GIA' (cumulativa), invece di restare "in attesa". Acceso solo li'.
QUELO_CL_SHA_BAR_ON_CONTROLLO=0
# S3: byte della fase SHA raw, per il totale UNICO della barra
# Controllo (SHA + contenuto fs: una sola barra, mai azzerata).
QUELO_CL_RST_SHA_BYTES=0
# B2: byte fs scritti e totale unico della barra Controllo.
QUELO_CL_RST_FS_BYTES=0
QUELO_CL_RST_CHK_TOTAL=0
# Barra della DECOMPRESSIONE per il controllo: base = byte già decompressi,
# tot = byte da decomprimere in tutta la fase (0/0 = per-file).
QUELO_CL_DEC_BASE=0
QUELO_CL_DEC_TOT=0
# Barra del CONTROLLO (chkimg): base = byte verificati, tot = byte da verificare.
QUELO_CL_CHK_BASE=0
QUELO_CL_CHK_TOT=0
QUELO_CL_CHK_MAX=0
QUELO_CL_CHK_I=0
QUELO_CL_CHK_N=0

# SHA256 di un file o di un blocco/partizione, con barra a marquee + ESC.
# Durante lo SHA del salvataggio la riga Controllo NON si tocca: il conteggio
# va sulla riga di stato e "STO LAVORANDO" scende di una riga (riga vuota in
# mezzo). Alla fine il conteggio si cancella e tutto torna come prima.
quelo_cl_sha_status_begin() {
  quelo_work_start "STO LAVORANDO" 2
}

quelo_cl_sha_status_end() {
  local srow
  srow="$(quelo_status_row 2>/dev/null || true)"
  [[ -n "${srow}" ]] && quelo_put_line_raw "${srow}" "${C_RESET}" ""
  quelo_work_start "STO LAVORANDO"
}

# Disegna la barra del controllo con UN SOLO massimo globale
# (QUELO_CL_CHK_MAX): nessun ramo può farla tornare indietro. Se qualcuno ci
# prova, il tentativo resta nel log del bundle con il valore e il dettaglio.
quelo_cl_chk_draw() {
  local row="$1" label="$2" pct="$3" detail="${4:-}"
  # Modalita' "bytes": durante i controlli di coerenza (fsck) la barra resta
  # alla quota dei byte gia' confrontati; il dettaglio dice che si sta facendo
  # la coerenza, non il confronto.
  if [[ "${QUELO_CL_CHK_MODE}" == "bytes" && "${QUELO_CL_CHK_FS_DRAW}" == "1" ]]; then
    if (( QUELO_CL_CHK_TOT > 0 )); then
      pct=$(( QUELO_CL_CHK_BASE_B * 10000 / QUELO_CL_CHK_TOT ))
    else
      pct=0
    fi
    # Niente "barra indietro" durante la coerenza: resta al massimo raggiunto.
    (( pct > QUELO_CL_CHK_MAX )) && QUELO_CL_CHK_MAX="${pct}"
    pct="${QUELO_CL_CHK_MAX}"
    detail="coerenza filesystem (metadati)"
  fi
  [[ "${pct}" =~ ^[0-9]+$ ]] || pct=0
  (( pct > 10000 )) && pct=10000
  (( pct < 0 )) && pct=0
  if (( pct < QUELO_CL_CHK_MAX )); then
    quelo_cl_log "chk: barra indietro bloccata ${pct} -> ${QUELO_CL_CHK_MAX} (${detail:0:100})"
    pct="${QUELO_CL_CHK_MAX}"
  else
    QUELO_CL_CHK_MAX="${pct}"
  fi
  quelo_cl_progress "${row}" "${label}" "${pct}" "${detail}" 0 >/dev/null
}

# $1=riga barra  $2=file o /dev/...  $3=bar (default) | status | check  -> stampa l'hash.
# Ritorna 0 ok · 1 errore · 3 menu/ESC.
quelo_cl_sha256_block() {
  local row="$1" src="$2" mode="${3:-bar}"
  local outfile="${QUELO_DU_RUN_DIR:-/run/quelo-du}/log/sha-$(basename "${src##*/}").err" sumfile="/tmp/quelo-clone-sha.sum"
  local pid nav off=0 h rc size=0 rb pct det pct_max=0 samp=0 srow="" done_show="" tot_show=""
  local disk="" node_stat="" disk_stat="" phys0="" phys1="" dphys0="" dphys1=""
  local t0=0 t1=0 dt_ms=0 phys_b=0 dphys_b=0 mbps="" pct_phys=0 fout="" frc=0 fpart=""
  local fifo="" spid="" shbundle="" attempt="" dflag="" max_try=1 nxt=""
  local need_phys=1
  mkdir -p "$(dirname "${outfile}")" 2>/dev/null || true
  : >"${outfile}"
  rm -f "${sumfile}"
  if [[ -b "${src}" ]]; then
    size="$(blockdev --getsize64 "${src}" 2>/dev/null || echo 0)"
  else
    size="$(stat -c %s -- "${src}" 2>/dev/null || echo 0)"
  fi
  [[ "${size}" =~ ^[0-9]+$ ]] || size=0
  # Lettura FISICA: la cache di pagina NON e' una verifica (i byte restituiti da
  # read() possono venire dalla RAM). Per i dispositivi si flushattano i buffer
  # del disco e si misurano i settori letti davvero dal kernel: se il fisico non
  # copre la dimensione, il controllo non ha letto il supporto e lo diciamo.
  if [[ -b "${src}" ]]; then
    disk="$(lsblk -no PKNAME "${src}" 2>/dev/null | head -1 || true)"
    [[ -n "${disk}" ]] || disk="${src#/dev/}"
    disk="${disk#/dev/}"
    node_stat="/sys/class/block/$(basename "${src}")/stat"
    [[ -r "${node_stat}" ]] || node_stat=""
    disk_stat="/sys/block/${disk}/stat"
    [[ -r "${disk_stat}" ]] || disk_stat=""
    fout="$(blockdev --flushbufs "/dev/${disk}" 2>&1)"
    frc=$?
    quelo_cl_log "sha256 $(basename "${src}"): flushbufs /dev/${disk} rc=${frc}${fout:+ · ${fout}}"
    [[ -r "${node_stat}" ]] && phys0="$(awk '{print $3}' "${node_stat}" 2>/dev/null || true)"
    [[ -r "${disk_stat}" ]] && dphys0="$(awk '{print $3}' "${disk_stat}" 2>/dev/null || true)"
    quelo_cl_log "sha256 $(basename "${src}"): RAM $(awk '/^(MemTotal|MemAvailable|Cached):/{printf "%s=%dMB ", $1, $2/1024}' /proc/meminfo 2>/dev/null)"
  else
    # File immagine (controllo dei file): niente flush, ma si registra il supporto.
    need_phys=0
    fpart="$(findmnt -no SOURCE -T "${src}" 2>/dev/null | head -1 || true)"
    quelo_cl_log "sha256 $(basename "${src}"): file su ${fpart:-?} (nessun flush: e' l'immagine)"
  fi
  # (a) DISPOSITIVI: DUE tentativi con O_DIRECT e, se falliscono
  # entrambi, il TERZO senza flag (bufferizzato). Ogni tentativo e' loggato con
  # rc; prima di ogni ritentativo si rifa' flushbufs e si riparte da phys0/t0.
  max_try=1
  [[ -b "${src}" ]] && max_try=3
  for (( attempt = 1; attempt <= max_try; attempt++ )); do
    dflag=""
    if [[ -b "${src}" ]] && (( attempt <= 2 )); then dflag="iflag=direct"; fi
    : >"${outfile}"
    rm -f "${sumfile}"
    spid=""
    samp=0
    # pid DIRETTO del lettore: serve /proc/<pid>/io per la barra vera (con la
    # subshell il pid sarebbe quello della subshell, che non legge il file).
    if [[ -b "${src}" ]]; then
      # S1: il flusso passa da dd via FIFO; dd e' il figlio diretto, quindi
      # /proc/<pid>/io e' la sua misura vera (non quella di una subshell).
      fifo="${QUELO_DU_RUN_DIR:-/run/quelo-du}/sha.fifo"
      mkdir -p "$(dirname "${fifo}")" 2>/dev/null || true
      rm -f "${fifo}" 2>/dev/null || true
      if mkfifo "${fifo}" 2>/dev/null; then
        quelo_cl_log "sha256 $(basename "${src}"): tentativo ${attempt}/${max_try} — dd ${dflag:-senza flag} bs=4M via FIFO"
        sha256sum <"${fifo}" >"${sumfile}" 2>>"${outfile}" &
        spid=$!
        dd if="${src}" ${dflag} bs=4M of="${fifo}" status=none >/dev/null 2>>"${outfile}" &
        pid=$!
      else
        quelo_cl_log "sha256 $(basename "${src}"): FIFO non creabile — FALLBACK lettura NON diretta (la prova fisica dira' se e' cache)"
        sha256sum -- "${src}" >"${sumfile}" 2>"${outfile}" &
        pid=$!
      fi
    else
      sha256sum -- "${src}" >"${sumfile}" 2>"${outfile}" &
      pid=$!
    fi
    t0="$(date +%s%3N 2>/dev/null || echo 0)"
    [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
  while kill -0 "${pid}" 2>/dev/null; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc)
        quelo_bk_stop_job_pid "${pid}"
        wait "${pid}" 2>/dev/null || true
        if [[ -n "${spid}" ]]; then
          kill -TERM "${spid}" 2>/dev/null || true
          wait "${spid}" 2>/dev/null || true
        fi
        rm -f "${fifo}" 2>/dev/null || true
        rm -f "${sumfile}"
        return 3
        ;;
    esac
    rb="$(awk '/^rchar:/{print $2; exit}' "/proc/${pid}/io" 2>/dev/null || true)"
    if [[ "${mode}" == "status" ]]; then
      # Salvataggio: NIENTE barra. Solo conteggio sulla riga di stato.
      srow="$(quelo_status_row 2>/dev/null || true)"
      if [[ -n "${srow}" ]]; then
        if [[ "${rb}" =~ ^[0-9]+$ ]] && (( size > 0 )); then
          if (( QUELO_CL_SHA_TOT > 0 )); then
            done_show=$(( QUELO_CL_SHA_BASE + rb ))
            tot_show="${QUELO_CL_SHA_TOT}"
          else
            done_show="${rb}"
            tot_show="${size}"
          fi
          quelo_put_line_raw "${srow}" "${C_YELLOW}" \
            "SHA256 raw: $(quelo_cl_human_dec2 "${done_show}") di $(quelo_cl_human_dec2 "${tot_show}") · $(basename "${src}")$(quelo_cl_dots "${off}")"
        else
          quelo_put_line_raw "${srow}" "${C_YELLOW}" \
            "SHA256 raw: $(basename "${src}")$(quelo_cl_dots "${off}")"
        fi
        # S2: barra Controllo che AVANZA anche durante lo SHA
        # (cumulativa su tutta la fase). Solo nel ripristino: il salvataggio
        # tiene il suo comportamento.
        if [[ "${QUELO_CL_SHA_BAR_ON_CONTROLLO:-0}" == "1" ]]; then
          if [[ "${rb}" =~ ^[0-9]+$ ]] && (( size > 0 )); then
            if (( ${QUELO_CL_RST_CHK_TOTAL:-0} > 0 )); then
              pct=$(( (QUELO_CL_SHA_BASE + rb) * 10000 / QUELO_CL_RST_CHK_TOTAL ))
            elif (( QUELO_CL_SHA_TOT > 0 )); then
              pct=$(( (QUELO_CL_SHA_BASE + rb) * 10000 / QUELO_CL_SHA_TOT ))
            else
              pct=$(( rb * 10000 / size ))
            fi
            (( pct > 9990 )) && pct=9990
            quelo_cl_chk_draw "${row}" "Controllo" "${pct}" \
              "SHA256 ${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${src}") · $(quelo_cl_human_dec2 "${done_show:-${rb}}") di $(quelo_cl_human_dec2 "${tot_show:-${size}}")"
          fi
        fi
      fi
      if (( samp == 0 )); then
        if [[ "${rb}" =~ ^[0-9]+$ ]] && (( QUELO_CL_SHA_TOT > 0 )); then
          quelo_cl_log "sha256 $(basename "${src}"): campione rchar=${rb} size=${size} pct=$(( (QUELO_CL_SHA_BASE + rb) * 10000 / QUELO_CL_SHA_TOT ))"
        else
          quelo_cl_log "sha256 $(basename "${src}"): campione rchar=${rb:-?} size=${size}"
        fi
      fi
      samp=$(( (samp + 1) % 10 ))
    elif [[ "${rb}" =~ ^[0-9]+$ ]] && (( size > 0 )); then
      # Barra VERA: byte letti dal processo / dimensione del file.
      pct=$(( rb * 10000 / size ))
      # Se è impostato un totale di fase, la barra è CUMULATIVA (es. tutte le
      # partizioni raw): (byte già hashati + questo file) / totale.
      if (( QUELO_CL_SHA_TOT > 0 )); then
        pct=$(( (QUELO_CL_SHA_BASE + rb) * 10000 / QUELO_CL_SHA_TOT ))
      fi
      (( pct > 9990 )) && pct=9990
      if [[ "${mode}" == "check" ]]; then
        det="${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${src}") · SHA256: $(quelo_cl_human_dec2 "${rb}") di $(quelo_cl_human_dec2 "${size}") · totale $(quelo_bk_pct_fmt "${pct}")$(quelo_cl_dots "${off}")"
        quelo_cl_chk_draw "${row}" "Controllo" "${pct}" "${det}"
      else
        (( pct > pct_max )) && pct_max="${pct}"
        det="${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${src}") · SHA256: $(quelo_cl_human_dec2 "${rb}") di $(quelo_cl_human_dec2 "${size}") · totale $(quelo_bk_pct_fmt "${pct_max}")$(quelo_cl_dots "${off}")"
        quelo_cl_progress "${row}" "Controllo" "${pct_max}" "${det}" 0 >/dev/null
      fi
      if (( samp == 0 )); then
        quelo_cl_log "sha256 $(basename "${src}"): campione rchar=${rb} size=${size} pct=${pct_max}"
      fi
      samp=$(( (samp + 1) % 10 ))
    else
      # Misura non disponibile (o fonte non misurabile): barra indeterminata.
      quelo_cl_progress_marquee "${row}" "Controllo" "${off}" \
        "SHA256 $(basename "${src}")$(quelo_cl_dots "${off}")" >/dev/null
    fi
    off=$((off + 2))
    sleep 0.2
  done
  wait "${pid}"
  rc=$?
  if [[ -n "${spid}" ]]; then
    wait "${spid}" 2>/dev/null || true
  fi
  rm -f "${fifo}" 2>/dev/null || true
  if (( rc == 0 )); then
    break
  fi
  if [[ -b "${src}" ]] && (( attempt < max_try )); then
    quelo_cl_log "sha256 $(basename "${src}"): tentativo ${attempt}/${max_try} [${dflag:-senza flag}] FALLITO (rc=${rc}): $(tr '\r' '\n' <"${outfile}" 2>/dev/null | tail -n 2 | tr '\n' ' ')"
    if [[ -n "${disk}" ]]; then
      fout="$(blockdev --flushbufs "/dev/${disk}" 2>&1)"
      frc=$?
      quelo_cl_log "sha256 $(basename "${src}"): ritentativo — flushbufs /dev/${disk} rc=${frc}${fout:+ · ${fout}}"
      [[ -r "${node_stat}" ]] && phys0="$(awk '{print $3}' "${node_stat}" 2>/dev/null || true)"
    fi
    if (( attempt == 2 )); then nxt="SENZA O_DIRECT"; else nxt="con O_DIRECT"; fi
    quelo_cl_log "sha256 $(basename "${src}"): nuovo tentativo $((attempt + 1))/${max_try} ${nxt}"
    continue
  fi
  break
  done
  # Esito della lettura FISICA (solo dispositivi): settori letti dal kernel.
  if (( need_phys == 1 )); then
    t1="$(date +%s%3N 2>/dev/null || echo 0)"
    [[ "${t1}" =~ ^[0-9]+$ ]] || t1=0
    dt_ms=$(( t1 - t0 ))
    (( dt_ms < 0 )) && dt_ms=0
    [[ -r "${node_stat}" ]] && phys1="$(awk '{print $3}' "${node_stat}" 2>/dev/null || true)"
    [[ -r "${disk_stat}" ]] && dphys1="$(awk '{print $3}' "${disk_stat}" 2>/dev/null || true)"
    if [[ "${phys0}" =~ ^[0-9]+$ && "${phys1}" =~ ^[0-9]+$ ]]; then
      phys_b=$(( (phys1 - phys0) * 512 ))
      (( phys_b < 0 )) && phys_b=0
      (( dt_ms > 0 && phys_b > 0 )) && mbps=$(( phys_b / 1048576 * 1000 / dt_ms ))
      pct_phys=0
      (( size > 0 )) && pct_phys=$(( phys_b * 100 / size ))
      cache_note="PARZIALE"
      (( pct_phys >= 90 )) && cache_note="no"
      (( pct_phys < 10 )) && cache_note="SI"
      quelo_cl_log "sha256 $(basename "${src}"): lettura FISICA ${phys_b} byte (${pct_phys}% di ${size}) · ${dt_ms} ms · ${mbps:-?} MB/s · da_cache=${cache_note}"
      QUELO_CL_SHA_PHYS=$(( QUELO_CL_SHA_PHYS + phys_b ))
      # Il totale fisico va SU FILE (la funzione gira in una subshell via $( ):
      # una variabile qui dentro non arriverebbe mai al chiamante.
      printf '%s\n' "${phys_b}" >>"${QUELO_DU_RUN_DIR:-/run/quelo-du}/sha-phys.parts" 2>/dev/null || true
    else
      quelo_cl_log "sha256 $(basename "${src}"): lettura FISICA non misurabile (stat ${node_stat:-assente})"
    fi
    if [[ "${dphys0}" =~ ^[0-9]+$ && "${dphys1}" =~ ^[0-9]+$ ]]; then
      dphys_b=$(( (dphys1 - dphys0) * 512 ))
      (( dphys_b < 0 )) && dphys_b=0
      quelo_cl_log "sha256 $(basename "${src}"): disco /dev/${disk} settori letti delta=${dphys_b} byte"
    fi
  fi
  # stderr di dd/sha256sum NEL BUNDLE, sempre (prima restava in /tmp e si perdeva).
  shbundle="$(cat "${QUELO_DU_RUN_DIR:-/run/quelo-du}/log-session" 2>/dev/null || true)"
  if [[ -n "${shbundle}" && -d "${shbundle}" ]]; then
    mkdir -p "${shbundle}/system/var-log" 2>/dev/null || true
    cp -f "${outfile}" "${shbundle}/system/var-log/sha-$(basename "${src}").stderr" 2>/dev/null \
      || quelo_cl_log "sha256 $(basename "${src}"): copia stderr nel bundle FALLITA"
  fi
  h="$(awk 'NR==1{print $1}' "${sumfile}" 2>/dev/null)"
  rm -f "${sumfile}"
  if (( rc != 0 )) || [[ ! "${h}" =~ ^[0-9a-f]{64}$ ]]; then
    quelo_cl_log "sha256 ${src}: FALLITO (rc=${rc}): $(tr '\r' '\n' <"${outfile}" 2>/dev/null | tail -n 2 | tr '\n' ' ')"
    return 1
  fi
  printf '%s' "${h}"
  # In modalita' status niente "completato" sulla barra: la riga di stato la
  # pulisce quelo_cl_sha_status_end quando tutto lo SHA e' finito.
  [[ "${mode}" == "status" ]] && return 0
  # Fine file: la barra va alla QUOTA REALE di questo file sul totale del
  # controllo (10000 solo se non c'e' un totale di fase, cioe' un file solo).
  if (( QUELO_CL_SHA_TOT > 0 )); then
    pct=$(( (QUELO_CL_SHA_BASE + size) * 10000 / QUELO_CL_SHA_TOT ))
    (( pct > 9990 )) && pct=9990
  else
    pct=10000
  fi
  if [[ "${mode}" == "check" ]]; then
    quelo_cl_chk_draw "${row}" "Controllo" "${pct}" \
      "${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${src}") · SHA256 completato"
  else
    quelo_cl_progress "${row}" "Controllo" "${pct}" \
      "${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${src}") · SHA256 completato" 0 >/dev/null
  fi
  return 0
}

# Indice di partizione dal nome di un file immagine: partclone.ntfs.2.zst -> 2.
quelo_cl_image_idx() {
  local b="${1##*/}"
  b="${b%.zst}"; b="${b%.gz}"
  printf '%s' "${b##*.}"
}

# Filesystem dal nome di un file immagine: partclone.ntfs.2.zst -> ntfs,
# partclone.dd.1 -> raw (per il report; il nome del file e' l'unico dato
# disponibile prima che la partizione sia scritta).
quelo_cl_fs_from_image() {
  local b="${1##*/}"
  b="${b%.zst}"; b="${b%.gz}"
  b="${b#partclone.}"
  b="${b%.*}"
  case "${b}" in
    extfs)   printf 'ext4' ;;
    dd)      printf 'raw' ;;
    hfsplus) printf 'hfs+' ;;
    *)       printf '%s' "${b}" ;;
  esac
}

# SHA256 atteso per un file immagine, letto dal manifest della cartella.
# $1=cartella immagine  $2=nome file (es. partclone.dd.1). Vuoto se assente.
quelo_cl_sum_lookup() {
  local dir="$1" name="$2" h
  [[ -f "${dir}/${QUELO_CL_SUMS}" ]] || return 1
  h="$(awk -v n="${name}" '$2 == n {print $1; exit}' "${dir}/${QUELO_CL_SUMS}" 2>/dev/null)"
  [[ "${h}" =~ ^[0-9a-f]{64}$ ]] || return 1
  printf '%s' "${h}"
}

# ---------------------------------------------------------------------------
# SAVE
# ---------------------------------------------------------------------------

# Salva la tabella partizioni: sfdisk --dump → <outdir>/sfdisk.dump. 0/1.
quelo_cl_save_table() {
  local disk="$1" outdir="$2" dumpfile out
  dumpfile="${outdir}/sfdisk.dump"
  if out="$(sfdisk --dump "${disk}" 2>&1)"; then
    printf '%s\n' "${out}" >"${dumpfile}"
    quelo_cl_log "save table ${disk}: OK -> ${dumpfile}"
    return 0
  fi
  quelo_cl_log "save table ${disk}: FALLITO: ${out}"
  return 1
}

# --- Barra LETTURA del salvataggio (disco→immagine) su TUTTO il disco ---
# Totale = somma dei byte usati per partizione (raw/swap: dimensione piena).
# Letti  = settori letti dal disco SORGENTE (/sys/block/<src>/stat, campo 3).
# Come per il clone: non riparte a ogni partizione, non torna indietro, e il
# 100% si tocca solo alla fine.
QUELO_CL_SAVE_TOT_BYTES=0
QUELO_CL_SAVE_R_DISK=""
QUELO_CL_SAVE_R_SECT0=0
QUELO_CL_SAVE_PCT_R_MAX=0
QUELO_CL_SAVE_PCT_W_MAX=0
# Per la velocità (MB/s) e il rapporto di compressione.
QUELO_CL_SAVE_RB_PREV=0
QUELO_CL_SAVE_RB_T=0
QUELO_CL_SAVE_WB_PREV=0
QUELO_CL_SAVE_WB_T=0
QUELO_CL_SAVE_CB_PREV=0
QUELO_CL_SAVE_CB_T=0
QUELO_CL_SAVE_CUR_BYTES=0
QUELO_CL_SAVE_CUM_BYTES=0
# Byte DAVVERO compressi fin qui (file .zst/.gz chiusi) e byte attesi delle
# stesse partizioni: servono al numero cumulativo della barra Compressione.
QUELO_CL_SAVE_CUM_C=0
QUELO_CL_SAVE_CUM_CB=0
# Byte NON compressi fin qui (file .dd chiusi): serve alla ripartizione
# «file: A compressi + B non compressi» sotto la barra Scrittura.
QUELO_CL_SAVE_CUM_U=0
# Byte delle partizioni già lette (per la percentuale pesata) e della corrente.

# Velocità in MB/s con due decimali (virgola). $1=byte $2=millisecondi.
quelo_cl_rate2() {
  local b="${1:-0}" ms="${2:-0}"
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  [[ "${ms}" =~ ^[0-9]+$ ]] || ms=0
  awk -v b="${b}" -v ms="${ms}" 'BEGIN{ if (ms > 0) printf "%.2f", (b * 1000 / ms) / 1048576; else printf "0.00" }' | tr '.' ','
}

# Byte letti dal disco sorgente dall'inizio del salvataggio. Vuoto se non misurabile.
quelo_cl_save_bytes_read() {
  local v
  [[ -n "${QUELO_CL_SAVE_R_DISK}" ]] || return 1
  v="$(quelo_bk_disk_rsect "${QUELO_CL_SAVE_R_DISK}" 2>/dev/null)" || return 1
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  (( v < QUELO_CL_SAVE_R_SECT0 )) && return 1
  printf '%s' "$(( (v - QUELO_CL_SAVE_R_SECT0) * 512 ))"
}

# Disegna la barra Lettura: TUTTO il disco, percentuale pesata sulla partizione.
# $1=riga $2=idx $3=n $4=fs $5=pct della partizione (centesimi, da partclone)
# $6=1 → campione nel log. $7=compressione (3 = nessuna).
# Con "nessuna" la barra segue i BYTE LETTI davvero (gli stessi del testo) e il
# testo non mostra la percentuale: il pct di partclone va più piano dei byte
# (sulla macchina: pct_part 23% vs 28,8% del file ntfs) e faceva sembrare la Lettura
# indietro rispetto al GB mostrato.
quelo_cl_save_draw_read() {
  local row="$1" i="$2" n="$3" fs="$4" pp="${5:-0}" logit="${6:-0}" compr="${7:-0}"
  local tot="${QUELO_CL_SAVE_TOT_BYTES}" cum="${QUELO_CL_SAVE_CUM_BYTES}" cur="${QUELO_CL_SAVE_CUR_BYTES}"
  local rb pct pct_est det ok_r=1 now_t spd=""
  [[ "${tot}" =~ ^[0-9]+$ ]] || tot=0
  [[ "${cum}" =~ ^[0-9]+$ ]] || cum=0
  [[ "${cur}" =~ ^[0-9]+$ ]] || cur=0
  [[ "${pp}" =~ ^[0-9]+$ ]] || pp=0
  (( pp > 10000 )) && pp=10000
  if rb="$(quelo_cl_save_bytes_read 2>/dev/null)"; then :; else rb=""; ok_r=0; fi
  [[ "${rb}" =~ ^[0-9]+$ ]] || { rb=0; ok_r=0; }
  # Stima: (byte delle partizioni finite + quota vera di questa) / totale.
  # Con compressione "nessuna" la barra NON usa la stima ma i BYTE LETTI davvero
  # (rb/tot): il pct di partclone va più piano dei byte (sulla macchina: pct_part 23% vs
  # 28,8% del file ntfs) e faceva sembrare la Lettura indietro rispetto al GB.
  if (( tot > 0 )); then
    pct_est=$(( (cum + pp * cur / 10000) * 10000 / tot ))
  else
    pct_est=0
  fi
  (( pct_est > 9990 )) && pct_est=9990
  if [[ "${compr}" == "3" ]] && (( ok_r )) && (( tot > 0 )); then
    pct=$(( rb * 10000 / tot ))
  else
    pct="${pct_est}"
  fi
  (( pct > 9990 )) && pct=9990
  (( pct > QUELO_CL_SAVE_PCT_R_MAX )) && QUELO_CL_SAVE_PCT_R_MAX="${pct}"
  pct="${QUELO_CL_SAVE_PCT_R_MAX}"
  if (( ok_r )); then
    # Velocità di lettura (MB/s) sull'ultimo intervallo.
    now_t="$(date +%s%3N 2>/dev/null || echo 0)"
    [[ "${now_t}" =~ ^[0-9]+$ ]] || now_t=0
    if (( QUELO_CL_SAVE_RB_T > 0 && now_t > QUELO_CL_SAVE_RB_T && rb > QUELO_CL_SAVE_RB_PREV )); then
      spd="$(quelo_cl_rate2 "$(( rb - QUELO_CL_SAVE_RB_PREV ))" "$(( now_t - QUELO_CL_SAVE_RB_T ))")"
    fi
    QUELO_CL_SAVE_RB_PREV="${rb}"; QUELO_CL_SAVE_RB_T="${now_t}"
    if [[ "${compr}" == "3" ]]; then
      det="$(quelo_cl_human_dec2 "${rb}") letti"
    else
      det="$(quelo_cl_human_dec2 "${rb}") letti · $(quelo_bk_pct_fmt "${pct}")"
    fi
    [[ -n "${spd}" ]] && det+=" · ${spd}MB/s"
    det+=" · partizione ${i}/${n} ${fs}"
  else
    det="— letti · lettura non misurabile · partizione ${i}/${n} ${fs}"
  fi
  quelo_cl_progress "${row}" "Lettura" "${pct}" "${det}" 0 >/dev/null
  if [[ "${logit}" == "1" ]]; then
    quelo_cl_log "save: campione letti=${rb} tot=${tot} pct=${pct} pct_est=${pct_est} pct_part=${pp} misura=${ok_r} part=${i}/${n}"
  fi
}

# Salva UNA partizione con barra live + ESC/M + log.
#   partclone.<fs> -c -s <part> -o - | zstd -c > <outfile>.zst    (compr=1)
#   partclone.<fs> -c -s <part> -o - | gzip -1 -c > <outfile>.gz  (compr=2)
#   partclone.<fs> -c -s <part> -o <outfile>                       (compr=3)
# $1=riga barra $2=partizione $3=binario partclone $4=outfile $5=idx $6=n
# $7=fs normalizzato $8=compr(1/2/3)
# Ritorna: 0 ok · 1 ESC (annulla) · 2 errore · 3 menu.
quelo_cl_save_part() {
  local row_l="$1" row_c="$2" row_s="$3" part="$4" pcl="$5" outfile="$6" i="$7" n="$8" fs="$9" compr="${10}"
  local pctfile pctfile2 pid nav pct det rc wrote off=0 cur_c samp=0 now_t ratio cspd wspd pct_w pp cum_c att_c cleared_c=0 cur_f a_file b_file split cur_img=0 img_prev=0 img_t=0
  local pk="" probe="" prc=0
  pctfile="/tmp/quelo-clone-save.pct"
  pctfile2="/tmp/quelo-clone-comp.pct"
  : >"${pctfile}"; : >"${pctfile2}"
  if [[ "${pcl}" == "partclone.dd" ]]; then
    # partclone.dd è un clonatore RAW (niente -c, niente compressione).
    # stdout/stderr dei job: /dev/null all'esterno, le redirezioni interne
    # restano. La schermata gira in $(screen_clone): un figlio che tenesse
    # aperta quella pipe bloccherebbe la TUI (caso del 18 dic 2026).
    ( partclone.dd -s "${part}" -o "${outfile}" 2>>"${pctfile}" ) >/dev/null 2>&1 &
  elif [[ "${compr}" == "1" ]]; then
    ( set -o pipefail; "${pcl}" -c -s "${part}" -o - 2>>"${pctfile}" | zstd -f -o "${outfile}" - 2>>"${pctfile2}" ) >/dev/null 2>&1 &
  elif [[ "${compr}" == "2" ]]; then
    ( set -o pipefail; "${pcl}" -c -s "${part}" -o - 2>>"${pctfile}" | gzip -1 -c >"${outfile}" 2>>"${pctfile2}" ) >/dev/null 2>&1 &
  else
    ( "${pcl}" -c -s "${part}" -o "${outfile}" 2>>"${pctfile}" ) >/dev/null 2>&1 &
  fi
  pid=$!
  while kill -0 "${pid}" 2>/dev/null; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 1 ;;
    esac
    # Lettura su TUTTO il disco: percentuale pesata sulla quota VERA di questa
    # partizione (percentuale di partclone); il testo mostra solo i byte letti.
    # Un campione nel log ogni ~2 s.
    pp="$(quelo_cl_pct_c "$(quelo_cl_pct_last "${pctfile}")")"
    if (( samp == 0 )); then
      quelo_cl_save_draw_read "${row_l}" "${i}" "${n}" "${fs}" "${pp}" 1 "${compr}"
    else
      quelo_cl_save_draw_read "${row_l}" "${i}" "${n}" "${fs}" "${pp}" 0 "${compr}"
    fi
    samp=$(( (samp + 1) % 10 ))
    # L'offset del marquee avanza SEMPRE, anche con compressione "nessuna"
    # (row_c=0, niente barra Compressione): prima era dentro il ramo row_c e
    # con "nessuna" la barra Scrittura restava ferma al primo quarto, poi
    # saltava al 100% solo al flush finale.
    off=$((off + 2))
    now_t="$(date +%s%3N 2>/dev/null || echo 0)"
    [[ "${now_t}" =~ ^[0-9]+$ ]] || now_t=0
    if [[ "${row_c}" -gt 0 ]] && [[ "${pcl}" == "partclone.dd" ]] && (( cleared_c == 0 )); then
      # Partizione RAW (partclone.dd): qui non si comprime nulla → la riga
      # Compressione sparisce (label, barra e dettaglio).
      quelo_put_line_raw "${row_c}" "${C_RESET}" ""
      quelo_put_line_raw "$(( row_c + 1 ))" "${C_RESET}" ""
      quelo_put_line_raw "$(( row_c + 2 ))" "${C_RESET}" ""
      cleared_c=1
    fi
    if [[ "${row_c}" -gt 0 ]] && [[ "${pcl}" != "partclone.dd" ]]; then
      # zstd e gzip leggono da stdin (dimensione totale ignota a loro) e NON
      # emettono una percentuale reale → barra indeterminata. Il numero però è
      # CUMULATIVO su tutto il salvataggio (partizioni compresse già chiuse +
      # questo file) e il rapporto è quello medio finora.
      # Su partclone.dd (raw) la riga NON si disegna: lì non si comprime nulla.
      cur_c="$(stat -c %s "${outfile}" 2>/dev/null || echo 0)"
      [[ "${cur_c}" =~ ^[0-9]+$ ]] || cur_c=0
      cum_c=$(( QUELO_CL_SAVE_CUM_C + cur_c ))
      att_c=$(( QUELO_CL_SAVE_CUM_CB + QUELO_CL_SAVE_CUR_BYTES ))
      ratio=""
      if (( att_c > 0 )); then
        ratio=" · $(quelo_bk_pct_fmt "$(( cum_c * 10000 / att_c ))")"
      fi
      cspd=""
      if (( QUELO_CL_SAVE_CB_T > 0 && now_t > QUELO_CL_SAVE_CB_T && cur_c > QUELO_CL_SAVE_CB_PREV )); then
        cspd=" · $(quelo_cl_rate2 "$(( cur_c - QUELO_CL_SAVE_CB_PREV ))" "$(( now_t - QUELO_CL_SAVE_CB_T ))")MB/s"
      fi
      QUELO_CL_SAVE_CB_PREV="${cur_c}"; QUELO_CL_SAVE_CB_T="${now_t}"
      if [[ "${compr}" == "1" ]]; then
        quelo_cl_progress_marquee "${row_c}" "Compressione" "${off}" \
          "compressi $(quelo_cl_human_dec2 "${cum_c}")${ratio}${cspd} · ${i}/${n} zstd$(quelo_cl_dots "${off}")" >/dev/null
      else
        quelo_cl_progress_marquee "${row_c}" "Compressione" "${off}" \
          "compressi $(quelo_cl_human_dec2 "${cum_c}")${ratio}${cspd} · ${i}/${n} gzip$(quelo_cl_dots "${off}")" >/dev/null
      fi
    fi
    wrote="$(quelo_bk_written_now 2>/dev/null || true)"
    [[ "${wrote}" =~ ^[0-9]+$ ]] || wrote=0
    wspd=""
    if (( QUELO_CL_SAVE_WB_T > 0 && now_t > QUELO_CL_SAVE_WB_T && wrote > QUELO_CL_SAVE_WB_PREV )); then
      wspd=" · $(quelo_cl_rate2 "$(( wrote - QUELO_CL_SAVE_WB_PREV ))" "$(( now_t - QUELO_CL_SAVE_WB_T ))")MB/s"
    fi
    QUELO_CL_SAVE_WB_PREV="${wrote}"; QUELO_CL_SAVE_WB_T="${now_t}"
    # Ripartizione dei FILE prodotti (immagine): compressi + non compressi.
    # È la dimensione dei file, non i byte scritti sul disco: per questo va
    # etichettata «file:» (durante il job le due cose non coincidono).
    cur_f="$(stat -c %s "${outfile}" 2>/dev/null || echo 0)"
    [[ "${cur_f}" =~ ^[0-9]+$ ]] || cur_f=0
    a_file="${QUELO_CL_SAVE_CUM_C}"; b_file="${QUELO_CL_SAVE_CUM_U}"
    if [[ "${pcl}" == "partclone.dd" ]]; then
      b_file=$(( b_file + cur_f ))
    else
      a_file=$(( a_file + cur_f ))
    fi
    split=""
    if [[ "${compr}" != "3" ]]; then
      split=" · file: $(quelo_cl_human_dec2 "${a_file}") compressi + $(quelo_cl_human_dec2 "${b_file}") non compressi"
    fi
    if [[ "${compr}" == "3" ]]; then
      # Nessuna compressione: la barra usa i BYTE DEI FILE IMMAGINE (a_file+b_file),
      # non il df del filesystem di destinazione. Il df conta lo spazio allocato e
      # gli altri file sullo stesso supporto (log) e faceva sembrare la Scrittura
      # avanti rispetto alla Lettura. Il df resta solo per il flush.
      # La percentuale non si mostra: barra e GB sono la stessa misura.
      cur_img=$(( a_file + b_file ))
      pct_w=0
      if (( QUELO_CL_SAVE_TOT_BYTES > 0 )); then
        pct_w=$(( cur_img * 10000 / QUELO_CL_SAVE_TOT_BYTES ))
      fi
      (( pct_w > 9990 )) && pct_w=9990
      (( pct_w > QUELO_CL_SAVE_PCT_W_MAX )) && QUELO_CL_SAVE_PCT_W_MAX="${pct_w}"
      pct_w="${QUELO_CL_SAVE_PCT_W_MAX}"
      # Velocità sugli stessi byte immagine (non sul df): variabili dedicate,
      # così non si mescola con QUELO_CL_SAVE_WB_* usate dal ramo compresso.
      wspd=""
      if (( img_t > 0 && now_t > img_t && cur_img > img_prev )); then
        wspd=" · $(quelo_cl_rate2 "$(( cur_img - img_prev ))" "$(( now_t - img_t ))")MB/s"
      fi
      img_prev="${cur_img}"; img_t="${now_t}"
      quelo_cl_progress "${row_s}" "Scrittura" "${pct_w}" \
        "scritti $(quelo_cl_human_dec2 "${cur_img}") di $(quelo_cl_human_dec2 "${QUELO_CL_SAVE_TOT_BYTES}")${wspd}${split}$(quelo_cl_dots "${off}")" 0 >/dev/null
    else
      quelo_cl_progress_marquee "${row_s}" "Scrittura" "${off}" \
        "scritti $(quelo_cl_human_dec2 "${wrote}")${wspd}${split}$(quelo_cl_dots "${off}")" >/dev/null
    fi
    sleep 0.2
  done
  wait "${pid}"
  rc=$?
  if ((rc != 0)); then
    quelo_cl_log "save ${part}: FALLITO (rc=${rc}): $(tr '\r' '\n' <"${pctfile}" 2>/dev/null | tail -n 6 | tr '\n' ' ')"
    # Diagnostica del nodo: perche' l'apertura e' fallita, e se ora si apre.
    # Il messaggio di partclone ("open /dev/sdb1 error") non porta l'errno:
    # qui si vedono stato del nodo, disco padre e l'errore vero della prova.
    quelo_cl_log "save ${part}: nodo: $(ls -l --time-style=full-iso "${part}" 2>&1 | tr '\n' ' ')"
    quelo_cl_log "save ${part}: target: $(readlink -f "${part}" 2>&1) · $(stat -L -c '%F %s %A %U:%G' "${part}" 2>&1)"
    pk="$(lsblk -ndno PKNAME "${part}" 2>/dev/null | head -1)"
    [[ -n "${pk}" ]] && quelo_cl_log "save ${part}: disco padre /dev/${pk}: $(ls -l --time-style=full-iso "/dev/${pk}" 2>&1 | tr '\n' ' ')"
    probe="$(dd if="${part}" of=/dev/null bs=512 count=1 2>&1 >/dev/null)"; prc=$?
    quelo_cl_log "save ${part}: prova apertura rc=${prc} err=${probe:-nessuno}"
    return 2
  fi
  quelo_cl_log "save ${part}: OK -> ${outfile}"
  return 0
}

# Attende che il disco di destinazione abbia finito di scrivere DAVVERO.
# La barra resta al 95% (più veritiero del 100% quando il kernel/FUSE ha
# ancora dati in cache e il disco continua) e passa a 100% solo quando il
# contatore dei settori non cresce per ~2 s. Timeout 60 s con log.
# $1=riga $2=etichetta $3=counter (bk|cl|auto). Ritorna 0 ok · 1 ESC · 3 menu.
quelo_cl_settle_write() {
  local row="$1" label="$2" counter="${3:-auto}"
  local wrote prev="" stable=0 waited=0 nav nolog=0 timedout=0
  while :; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) return 1 ;;
    esac
    case "${counter}" in
      bk) wrote="$(quelo_bk_written_now 2>/dev/null || true)" ;;
      cl) wrote="$(quelo_cl_write_now 2>/dev/null || true)" ;;
      *)
        if [[ -n "${QUELO_CL_W_DISK:-}" ]]; then
          wrote="$(quelo_cl_write_now 2>/dev/null || true)"
        else
          wrote="$(quelo_bk_written_now 2>/dev/null || true)"
        fi
        ;;
    esac
    if [[ "${wrote}" =~ ^[0-9]+$ ]]; then
      if [[ "${wrote}" == "${prev}" ]]; then
        stable=$((stable + 1))
      else
        stable=0
        prev="${wrote}"
      fi
    else
      wrote=""
      stable=$((stable + 1))
      if (( nolog == 0 )); then
        quelo_cl_log "settle ${label}: contatore disco non disponibile, attesa 2s"
        nolog=1
      fi
    fi
    quelo_cl_progress "${row}" "${label}" 9500 \
      "attendo il disco... scritti $(quelo_cl_human_dec2 "${wrote:-0}")" >/dev/null
    (( stable >= 4 )) && break
    (( waited >= 120 )) && {
      timedout=1
      break
    }
    sleep 0.5
    waited=$((waited + 1))
  done
  quelo_cl_progress "${row}" "${label}" 10000 "scrittura completata" >/dev/null
  if (( timedout )); then
    quelo_cl_log "settle ${label}: timeout 60s (scritti ${wrote:-?})"
  else
    quelo_cl_log "settle ${label}: disco fermo (scritti ${wrote:-?})"
  fi
  return 0
}

# Flush della scrittura: la barra Scrittura resta al 95% mentre la cache si
# svuota, poi attende la quiescenza reale del disco prima del 100%.
# $2=counter (bk per cartella/backup, cl per disco nudo; default auto).
# 0 ok · 1 ESC · 3 menu.
quelo_cl_flush_write() {
  local row="$1" counter="${2:-auto}" dirty0 dirty remain pct nav
  dirty0="$(awk '/^(Dirty|Writeback):/{s+=$2} END{print s*1024}' /proc/meminfo 2>/dev/null || echo 0)"
  [[ "${dirty0}" =~ ^[0-9]+$ ]] || dirty0=0
  if ((dirty0 < 1)); then
    quelo_cl_settle_write "${row}" "Scrittura" "${counter}"
    return $?
  fi
  sync 2>/dev/null || true
  while :; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) return 1 ;;
    esac
    dirty="$(awk '/^(Dirty|Writeback):/{s+=$2} END{print s*1024}' /proc/meminfo 2>/dev/null || echo 0)"
    [[ "${dirty}" =~ ^[0-9]+$ ]] || dirty=0
    remain="${dirty}"
    pct=$(((dirty0 - dirty) * 10000 / dirty0))
    ((pct < 0)) && pct=0
    ((pct > 9500)) && pct=9500
    quelo_cl_progress "${row}" "Scrittura" "${pct}" "scrivo su disco... restano $(quelo_cl_human_dec2 "${remain}")" >/dev/null
    ((dirty == 0)) && break
    sleep 0.5
  done
  quelo_cl_settle_write "${row}" "Scrittura" "${counter}"
  return $?
}

# Salvataggio completo disco→immagine (variante A). Usa le globali
# QUELO_CL_SRC/DST/NAME/COMPR. Disegna frame + barra + riepilogo.
# Ritorna: 0 ok · 1 errore o ESC · 3 menu.
quelo_cl_run_save_impl() {
  local disk="${QUELO_CL_SRC}" outdir imgdir r row_l row_c row_s row_k
  local node start size typ fstype label pttype pcl outfile idx nparts compr old h chk_avvio
  local k2 u psz v cum=0
  local -a src_nodes=() src_fs=() raw_sums=() part_tot=() raw_hash_nodes=() raw_hash_idx=() sizes=()
  local i2 tot_sha sz
  local rc err=0
  compr="${QUELO_CL_COMPR:-1}"
  imgdir="${QUELO_CL_DST}/${QUELO_CL_NAME}"
  outdir="${imgdir}"
  QUELO_CL_ROW_K=""
  QUELO_CL_ROW_C=""
  quelo_cl_report_clear

  # Pre-validazione minima (il form già valida, qui per sicurezza).
  [[ -n "${disk}" && -n "${QUELO_CL_DST}" && -n "${QUELO_CL_NAME}" ]] || return 1

  # Log di job (per allegarlo alla mail di avviso in caso di errore).
  QUELO_CL_JOB_LOG="$(mktemp --suffix=.log /tmp/quelo-clone-log.XXXXXX 2>/dev/null)" || QUELO_CL_JOB_LOG=""
  if [[ -n "${QUELO_CL_JOB_LOG}" ]]; then
    {
      printf 'Quelo CLONE — disco→immagine — %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
      printf 'Sorgente: %s\nDestinazione: %s\nNome: %s\n\n' "${disk}" "${QUELO_CL_DST}" "${QUELO_CL_NAME}"
    } >"${QUELO_CL_JOB_LOG}"
  fi

  if ! type -P partclone.dd >/dev/null 2>&1; then
    quelo_cl_log "save: partclone non trovato (manca il pacchetto)"
    quelo_cl_fail "${T_CL_F_NOPARTCLONE:-partclone mancante: installa il pacchetto.}"
    return 1
  fi

  mkdir -p "${outdir}" 2>/dev/null || {
    quelo_cl_log "save: non riesco a creare ${outdir}"
    quelo_cl_fail "${T_CL_F_MKDIR:-Non riesco a creare la cartella immagine.}"
    return 1
  }

  # Cartella GIA' USATA: mai sovrascrivere in automatico. partclone.dd si
  # rifiuta di sovrascrivere ("Output file ... already exists") e il job
  # morirebbe a meta' (dopo un ESC, il nuovo tentativo nella stessa
  # cartella e' finito in ROSSO per questo motivo). Si blocca subito, PRIMA
  # di scrivere qualsiasi cosa, con un messaggio che dice cosa fare.
  old="$(find "${outdir}" -maxdepth 1 -type f \( -name 'sfdisk.dump' -o -name 'partclone.*' \) -printf '%f\n' 2>/dev/null | head -1)"
  if [[ -n "${old}" ]]; then
    quelo_cl_log "save ${disk}: cartella gia' usata (${old}) — ANNULLATO prima di scrivere"
    quelo_cl_fail "${T_CL_F_NAMEUSED:-Cartella gia usata: scegli un altro nome o svuotala.}"
    return 1
  fi
  # Modalita' e compressione nei log: senza questa riga la traccia non dice
  # con quale formato e' stata fatta l'immagine.
  if [[ "${QUELO_CL_CHECK}" == "1" ]]; then chk_avvio="sì"; else chk_avvio="no"; fi
  quelo_cl_log "save ${disk}: avvio -> ${outdir} (compressione: $(quelo_cl_compr_label "${compr}"), controllo: ${chk_avvio})"
  # P3 — se il controllo non è richiesto lo si dice subito nel log: senza questa
  # riga, un salvataggio senza verifica e uno con verifica saltata erano
  # indistinguibili.
  [[ "${chk_avvio}" == "no" ]] && quelo_cl_log "save ${disk}: controllo NON richiesto (impostato su No) — a fine salvataggio non ci sarà verifica"

  quelo_submenu_frame
  r="$(quelo_draw_header_block "CLONA DISCO — Disco → Immagine")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  row_l=$((r + 1))
  r="$(quelo_cl_progress "${row_l}" "Lettura" 0 "Preparazione...")"
  row_c=0
  if [[ "${compr}" != "3" ]]; then
    r=$((r + 1))
    row_c="${r}"
    r="$(quelo_cl_progress "${row_c}" "Compressione" 0 "Preparazione...")"
  fi
  r=$((r + 1))
  row_s="${r}"
  r="$(quelo_cl_progress "${row_s}" "Scrittura" 0 "Preparazione...")"
  r=$((r + 1))
  row_k="${r}"
  r="$(quelo_cl_progress "${row_k}" "Controllo" 0 "in attesa...")"
  QUELO_CL_ROW_K="${row_k}"
  QUELO_CL_ROW_C="${row_c}"
  quelo_status_set_after_content "${r}"
  # Pagine di avanzamento: legenda con il solo [ESC] (niente [M]).
  quelo_put_legend "@nom@${T_CL_LEG_RUN:-[ESC] Annulla}"
  quelo_busy_stop
  quelo_work_start "STO LAVORANDO"
  quelo_bk_written_start "${QUELO_CL_DST}" 2>/dev/null || true

  # Tabella.
  if ! quelo_cl_save_table "${disk}" "${outdir}"; then
    quelo_cl_fail "${T_CL_F_TABLE:-Scrittura tabella partizioni fallita.}"
    return 1
  fi

  # Partizioni sorgente (lette PRIMA di iterare: il polling tasti legge stdin,
  # quindi NON si fa "while read" su pipe dentro il loop di salvataggio).
  while IFS='|' read -r node start size typ fstype label pttype; do
    [[ "${node}" =~ ^/dev/ ]] || continue
    src_nodes+=("${node}")
    src_fs+=("${fstype}")
  done < <(quelo_part_read_table "${disk}" 2>/dev/null)
  nparts=${#src_nodes[@]}

  # Barra Lettura su TUTTO il disco: totale da leggere (byte usati per
  # partizione; per raw/swap la dimensione piena) + baseline dei settori letti
  # dal disco sorgente. Una sola salita continua, come in disco→disco.
  QUELO_CL_SAVE_TOT_BYTES=0
  QUELO_CL_SAVE_PCT_R_MAX=0
  QUELO_CL_SAVE_PCT_W_MAX=0
  QUELO_CL_SAVE_CUM_BYTES=0
  QUELO_CL_SAVE_CUM_C=0
  QUELO_CL_SAVE_CUM_CB=0
  QUELO_CL_SAVE_CUM_U=0
  cum=0
  for ((k2 = 0; k2 < nparts; k2++)); do
    u="$(quelo_part_fs_used "${src_nodes[$k2]}" 2>/dev/null || true)"
    if [[ ! "${u}" =~ ^[0-9]+$ ]] || (( u <= 0 )); then
      psz="$(quelo_part_read_table "${disk}" 2>/dev/null | awk -F'|' -v n="${src_nodes[$k2]}" '$1==n{print $3; exit}')"
      u=0
      [[ "${psz}" =~ ^[0-9]+$ ]] && u=$(( psz * 512 ))
    fi
    QUELO_CL_SAVE_TOT_BYTES=$(( QUELO_CL_SAVE_TOT_BYTES + u ))
    part_tot+=("${u}")
  done
  QUELO_CL_SAVE_R_DISK="${disk#/dev/}"
  [[ -r "/sys/block/${QUELO_CL_SAVE_R_DISK}/stat" ]] || QUELO_CL_SAVE_R_DISK=""
  if [[ -n "${QUELO_CL_SAVE_R_DISK}" ]]; then
    v="$(quelo_bk_disk_rsect "${QUELO_CL_SAVE_R_DISK}" 2>/dev/null || true)"
    if [[ "${v}" =~ ^[0-9]+$ ]]; then QUELO_CL_SAVE_R_SECT0="${v}"; else QUELO_CL_SAVE_R_DISK=""; fi
  fi
  [[ -n "${QUELO_CL_SAVE_R_DISK}" ]] || quelo_cl_log "save: lettura non misurabile su ${disk} (nessun /sys/block)"
  quelo_cl_log "save: totale da leggere ${QUELO_CL_SAVE_TOT_BYTES} byte su ${nparts} partizioni"

  if ((nparts == 0)); then
    # Disco senza tabella partizioni riconosciuta: fallback raw su tutto il disco.
    QUELO_CL_SAVE_TOT_BYTES="$(blockdev --getsize64 "${disk}" 2>/dev/null || echo 0)"
    [[ "${QUELO_CL_SAVE_TOT_BYTES}" =~ ^[0-9]+$ ]] || QUELO_CL_SAVE_TOT_BYTES=0
    QUELO_CL_SAVE_CUR_BYTES="${QUELO_CL_SAVE_TOT_BYTES}"
    quelo_cl_save_part "${row_l}" "${row_c}" "${row_s}" "${disk}" "partclone.dd" "${outdir}/partclone.dd.1" 1 1 "raw" "${compr}"
    rc=$?
    case "${rc}" in
      3) return 3 ;;
      1) quelo_cl_log "save ${disk}: annullato dall'utente (ESC) — immagine incompleta in ${outdir}"
         QUELO_CL_ABORTED=1; quelo_cl_fail "${T_CL_F_ABORT_SAVE:-Salvataggio annullato (ESC): immagine incompleta.}"
         return 1 ;;
      2) err=1 ;;
    esac
    if (( rc == 0 )); then
      quelo_cl_status_set 1 "partclone.dd.1" OK ""
    elif (( rc == 2 )); then
      quelo_cl_status_set 1 "partclone.dd.1" ERRORE "salvataggio fallito"
    fi
    # Disco intero copiato in raw: anche qui l'immagine non ha checksum
    # interne, quindi si salva lo SHA256 della sorgente nel manifest.
    if ((err == 0)); then
      quelo_cl_sha_status_begin
      h="$(quelo_cl_sha256_block "${row_k}" "${disk}" "status")"
      rc=$?
      quelo_cl_sha_status_end
      [[ "${rc}" -eq 3 ]] && return 3
      if [[ "${rc}" -eq 0 && "${h}" =~ ^[0-9a-f]{64}$ ]]; then
        raw_sums+=("${h}  partclone.dd.1")
        quelo_cl_log "sha256 ${disk}: ${h} -> partclone.dd.1"
        quelo_cl_status_set 1 "partclone.dd.1" OK "SHA256 calcolato"
      else
        quelo_cl_warn "$(basename "${disk}"): SHA256 non calcolato — immagine raw senza verifica del contenuto"
        quelo_cl_status_set 1 "partclone.dd.1" AVVISI "SHA256 non calcolato"
      fi
    fi
  else
    idx=0
    for ((k=0; k<nparts; k++)); do
      node="${src_nodes[$k]}"
      fstype="${src_fs[$k]}"
      idx=$((k + 1))
      pcl="$(quelo_cl_fs_to_pcl "${fstype}")"
      fs="$(quelo_part_fs_norm "${fstype}")"
      if [[ "${pcl}" == "partclone.dd" ]]; then
        outfile="${outdir}/${pcl}.${idx}"
      else
        case "${compr}" in
          1) outfile="${outdir}/${pcl}.${idx}.zst" ;;
          2) outfile="${outdir}/${pcl}.${idx}.gz" ;;
          *) outfile="${outdir}/${pcl}.${idx}" ;;
        esac
      fi
      QUELO_CL_SAVE_CUM_BYTES="${cum}"
      QUELO_CL_SAVE_CUR_BYTES="${part_tot[$k]:-0}"
      cum=$(( cum + ${part_tot[$k]:-0} ))
      quelo_cl_save_part "${row_l}" "${row_c}" "${row_s}" "${node}" "${pcl}" "${outfile}" "${idx}" "${nparts}" "${fs}" "${compr}"
      rc=$?
      case "${rc}" in
        3) return 3 ;;
        1) quelo_cl_log "save ${disk}: annullato dall'utente (ESC) alla partizione ${idx} (${node}) — immagine incompleta in ${outdir}"
           QUELO_CL_ABORTED=1; quelo_cl_fail "${T_CL_F_ABORT_SAVE:-Salvataggio annullato (ESC): immagine incompleta.}"
           return 1 ;;
        2) quelo_cl_fail "$(quelo_fmt "${T_CL_F_SAVE_PART:-Partizione @NODE@: salvataggio fallito.}" "NODE=${node}")"; err=1; break ;;
      esac
      if (( rc == 0 )); then
        quelo_cl_status_set "${idx}" "${outfile##*/}" OK ""
        # Accumulo dei byte DAVVERO compressi: solo su partizioni riuscite e solo
        # per i file .zst/.gz (le raw .dd non si comprimono). Serve al numero
        # cumulativo della barra Compressione e ai totali finali.
        case "${outfile}" in
          *.zst|*.gz)
            QUELO_CL_SAVE_CUM_C=$(( QUELO_CL_SAVE_CUM_C + $(stat -c %s "${outfile}" 2>/dev/null || echo 0) ))
            QUELO_CL_SAVE_CUM_CB=$(( QUELO_CL_SAVE_CUM_CB + ${part_tot[$k]:-0} ))
            # Dimensione decompressa per il controllo: zstd da pipe non la scrive
            # nell'header, quindi la registriamo qui.
            sizes+=("${outfile##*/}|${part_tot[$k]:-0}")
            ;;
          *)
            QUELO_CL_SAVE_CUM_U=$(( QUELO_CL_SAVE_CUM_U + $(stat -c %s "${outfile}" 2>/dev/null || echo 0) ))
            ;;
        esac
      elif (( rc == 2 )); then
        quelo_cl_status_set "${idx}" "${outfile##*/}" ERRORE "salvataggio fallito"
      fi
      # Partizione RAW (partclone.dd): lo SHA256 NON si fa adesso. Si fa DOPO
      # la scrittura, come primo passo del Controllo: così la riga Controllo
      # resta a zero (senza inganni) finché il salvataggio non è finito.
      if [[ "${pcl}" == "partclone.dd" ]]; then
        raw_hash_nodes+=("${node}")
        raw_hash_idx+=("${idx}")
      fi
    done
  fi

  # Flush della scrittura: la barra Scrittura sale davvero fino al 100%.
  if ((err == 0)); then
    # La lettura è finita: la barra va al 100% (durante il lavoro si ferma a 99,90%).
    quelo_cl_progress "${row_l}" "Lettura" 10000 \
      "$(quelo_cl_human_dec2 "${QUELO_CL_SAVE_TOT_BYTES}") · lettura completata" >/dev/null
    quelo_cl_flush_write "${row_s}" bk
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    [[ "${rc}" -ne 0 ]] && { quelo_cl_fail "${T_CL_F_FLUSH:-Flush della scrittura fallito.}"; err=1; }
    # Totali definitivi dell'immagine (solo se il job è andato a buon fine).
    # Con «nessuna» compressione la ripartizione sarebbe «0 + tutto»: inutile.
    if (( rc == 0 )) && [[ "${compr}" != "3" ]]; then
      quelo_cl_progress "${row_s}" "Scrittura" 10000 \
        "scrittura completata · file: $(quelo_cl_human_dec2 "${QUELO_CL_SAVE_CUM_C}") compressi + $(quelo_cl_human_dec2 "${QUELO_CL_SAVE_CUM_U}") non compr." 0 >/dev/null
    fi
  fi

  # SHA256 delle partizioni RAW: si fa ORA, dopo la scrittura, come primo passo
  # della fase di controllo. Barra cumulativa su tutte le raw (byte / totale) e
  # log di ogni hash. Il manifest si scrive subito dopo, come sempre.
  if ((err == 0)) && (( ${#raw_hash_nodes[@]} > 0 )); then
    tot_sha=0
    for node in "${raw_hash_nodes[@]}"; do
      sz="$(blockdev --getsize64 "${node}" 2>/dev/null || echo 0)"
      [[ "${sz}" =~ ^[0-9]+$ ]] || sz=0
      tot_sha=$(( tot_sha + sz ))
    done
    QUELO_CL_SHA_TOT="${tot_sha}"
    QUELO_CL_SHA_BASE=0
    quelo_cl_log "sha256 raw: avvio (${#raw_hash_nodes[@]} partizioni, ${tot_sha} byte)"
    quelo_cl_sha_status_begin
    for ((i2 = 0; i2 < ${#raw_hash_nodes[@]}; i2++)); do
      node="${raw_hash_nodes[$i2]}"
      idx="${raw_hash_idx[$i2]}"
      h="$(quelo_cl_sha256_block "${row_k}" "${node}" "status")"
      rc=$?
      [[ "${rc}" -eq 3 ]] && { quelo_cl_sha_status_end; return 3; }
      sz="$(blockdev --getsize64 "${node}" 2>/dev/null || echo 0)"
      [[ "${sz}" =~ ^[0-9]+$ ]] || sz=0
      QUELO_CL_SHA_BASE=$(( QUELO_CL_SHA_BASE + sz ))
      if [[ "${rc}" -eq 0 && "${h}" =~ ^[0-9a-f]{64}$ ]]; then
        raw_sums+=("${h}  partclone.dd.${idx}")
        quelo_cl_log "sha256 ${node}: ${h} -> partclone.dd.${idx}"
        quelo_cl_status_set "${idx}" "partclone.dd.${idx}" OK "SHA256 calcolato"
      else
        quelo_cl_warn "$(basename "${node}"): SHA256 non calcolato — partizione raw senza verifica del contenuto"
        quelo_cl_status_set "${idx}" "partclone.dd.${idx}" AVVISI "SHA256 non calcolato"
      fi
    done
    quelo_cl_sha_status_end
    quelo_cl_log "sha256 raw: completato (${QUELO_CL_SHA_BASE}/${tot_sha} byte)"
    QUELO_CL_SHA_TOT=0
    QUELO_CL_SHA_BASE=0
  fi

  # Manifest SHA256 delle partizioni raw: si scrive DOPO il flush, quando i
  # byte sono davvero sul supporto. Serve al controllo immagine e al ripristino.
  if ((err == 0)) && (( ${#raw_sums[@]} > 0 )); then
    if printf '%s\n' "${raw_sums[@]}" >"${outdir}/${QUELO_CL_SUMS}" 2>/dev/null; then
      quelo_cl_log "save ${disk}: ${QUELO_CL_SUMS} scritto (${#raw_sums[@]} partizioni raw)"
    else
      quelo_cl_log "save ${disk}: scrittura ${QUELO_CL_SUMS} FALLITA in ${outdir}"
      quelo_cl_fail "${T_CL_F_SUMS:-Non riesco a scrivere il file dei checksum.}"
      err=1
    fi
  fi

  # Dimensioni decompresse delle immagini compresse. Servono al controllo: `zstd
  # -l` NON le conosce quando la compressione arriva da una pipe (input stream),
  # e restituisce vuoto -> 0. Il file e' una riga per
  # immagine: "nome<TAB>byte decompressi".
  if ((err == 0)) && (( ${#sizes[@]} > 0 )); then
    if printf '%s\n' "${sizes[@]}" | tr '|' '\t' >"${outdir}/quelo-sizes.txt" 2>/dev/null; then
      quelo_cl_log "save ${disk}: quelo-sizes.txt scritto (${#sizes[@]} immagini compresse)"
    else
      quelo_cl_log "save ${disk}: scrittura quelo-sizes.txt FALLITA in ${outdir} (il controllo usera' i byte letti)"
    fi
  fi

  if ((err)); then
    quelo_cl_log "save ${disk}: completato con ERRORI -> ${outdir}"
    return 1
  fi
  # Il log deve dire la stessa cosa della mail/pagina: con avvisi NON e' "OK".
  if [[ -n "${QUELO_CL_WARN}" ]]; then
    quelo_cl_log "save ${disk}: OK con AVVISI -> ${outdir} (${nparts:-0} partizioni)"
    return 2
  fi
  quelo_cl_log "save ${disk}: OK -> ${outdir} (${nparts:-0} partizioni)"
  # Nessuna pausa di conferma: a fine salvataggio si va subito al controllo
  # (se richiesto) e poi alla mail, così l'esito arriva anche lavorando da remoto.
  return 0
}

# Wrapper pubblico: la riga "STO LAVORANDO" si ferma su OGNI uscita del motore
# (OK, errore, ESC, M) senza doverla ripetere in ogni return.
quelo_cl_run_save() {
  local rc
  quelo_cl_run_save_impl "$@"
  rc=$?
  quelo_work_stop
  return "${rc}"
}

# ---------------------------------------------------------------------------
# CONTROLLO (verifica immagine salvata)
# ---------------------------------------------------------------------------

# Dimensione decompressa (byte) di un file .zst/.gz, per la barra del controllo.
quelo_cl_uncompressed_size() {
  local f="$1" sz dir base
  dir="$(dirname "${f}")"
  base="${f##*/}"
  # 1) manifest scritto dal salvataggio (esatto): `zstd -l` da' vuoto se il file
  #    e' stato compresso da una pipe (input stream).
  if [[ -f "${dir}/quelo-sizes.txt" ]]; then
    sz="$(awk -F'\t' -v n="${base}" '$1==n{print $2; exit}' "${dir}/quelo-sizes.txt" 2>/dev/null || true)"
    if [[ "${sz}" =~ ^[0-9]+$ ]] && (( sz > 0 )); then
      printf '%s' "${sz}"
      return 0
    fi
  fi
  case "${f}" in
    *.gz) sz="$(gzip -l "${f}" 2>/dev/null | awk 'NR==2{print $2}')" ;;
    *.zst)
      sz="$(zstd -l "${f}" 2>/dev/null | awk 'NR==2{n=$5; u=$6; m=1; if(u=="KiB")m=1024; else if(u=="MiB")m=1048576; else if(u=="GiB")m=1073741824; else if(u=="TiB")m=1099511627776; printf "%d", n*m}')"
      ;;
    *) sz=0 ;;
  esac
  [[ "${sz}" =~ ^[0-9]+$ ]] && printf '%s' "${sz}" || printf '0'
}

# Verifica UN file immagine partclone. partclone.chkimg NON legge da stdin
# (la pipe e' supportata solo per il restore), quindi se il file e' compresso
# (.zst/.gz) si decomprime prima su un file temporaneo e poi si verifica.
# Il file temporaneo va NELLA CARTELLA DELL'IMMAGINE (non in /tmp, che sul live
# e' un tmpfs in RAM troppo piccolo per immagini grandi). Se lo spazio non
# basta si salta con avviso NON critico (l'immagine resta valida).
# Ritorna: 0 ok · 1 ESC · 2 errore (corruzione) · 3 menu · 4 non verificabile (spazio).
quelo_cl_chk_part() {
  local row="$1" img="$2" i="$3" n="$4" rowd="${5:-$1}"
  local src="${img}" tmp="" pctfile pid nav pct=0 det rc total cur dpct off samp=0 csize=0 rbc pct_c=0 pct_file=0 wdone=0 wsize szf=0 done_b=0
  local dir free need free_after
  pctfile="/tmp/quelo-clone-chk.pct"

  if [[ "${img}" == *.zst || "${img}" == *.gz ]]; then
    # Nessuna decompressione su disco: zstd -t / gzip -t verifica il file
    # compresso leggendolo a blocchi (RAM costante, zero spazio occupato).
    csize="$(stat -c %s "${img}" 2>/dev/null || echo 0)"
    [[ "${csize}" =~ ^[0-9]+$ ]] || csize=0
    : >"${pctfile}"
    quelo_cl_log "test compresso $(basename "${img}"): avvio (${csize} byte)"
    if [[ "${img}" == *.zst ]]; then
      zstd -t "${img}" >/dev/null 2>>"${pctfile}" &
    else
      gzip -t "${img}" >/dev/null 2>>"${pctfile}" &
    fi
    pid=$!
    off=0
    while kill -0 "${pid}" 2>/dev/null; do
      nav="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav}" in
        esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 1 ;;
      esac
      rbc="$(awk '/^rchar:/{print $2; exit}' "/proc/${pid}/io" 2>/dev/null || true)"
      [[ "${rbc}" =~ ^[0-9]+$ ]] || rbc=0
      szf="$(quelo_cl_uncompressed_size "${img}")"
      [[ "${szf}" =~ ^[0-9]+$ ]] && (( szf > 0 )) || szf="${csize}"
      done_b=0
      # Scala in KB: rbc*szf va in overflow a 64 bit (es. 5,6e10 * 7,7e10):
      # done_b diventava negativo e la barra restava ferma al 7%.
      (( csize > 0 )) && done_b=$(( (rbc / 1024) * (szf / 1024) / (csize / 1024) * 1024 ))
      dpct=0
      if (( QUELO_CL_CHK_TOT > 0 )); then
        dpct=$(( (QUELO_CL_CHK_BASE + done_b) * 10000 / QUELO_CL_CHK_TOT ))
      elif (( csize > 0 )); then
        dpct=$(( rbc * 10000 / csize ))
      fi
      (( dpct > 9990 )) && dpct=9990
      quelo_cl_chk_draw "${row}" "Controllo" "${dpct}" \
        "${i}/${n} · $(basename "${img}") · test compresso: $(quelo_cl_human_dec2 "${done_b}") di $(quelo_cl_human_dec2 "${szf}") · totale $(quelo_bk_pct_fmt "${dpct}")$(quelo_cl_dots "${off}")"
      if (( samp == 0 )); then
        quelo_cl_log "test compresso $(basename "${img}"): campione rchar=${rbc} csize=${csize} done=${done_b} totale=${dpct}"
      fi
      samp=$(( (samp + 1) % 10 ))
      off=$((off + 2))
      sleep 0.2
    done
    wait "${pid}"
    rc=$?
    if ((rc != 0)); then
      quelo_cl_log "chk ${img}: test compresso FALLITO (rc=${rc}): $(tr '\r' '\n' <"${pctfile}" 2>/dev/null | tail -n 6 | tr '\n' ' ')"
      return 2
    fi
    quelo_cl_log "chk ${img}: test compresso OK (rc=0)"
    # Fine file: la barra va alla quota ESATTA del file (non resta all'ultimo
    # campione), come fanno gia' lo SHA e partclone.chkimg.
    if (( QUELO_CL_CHK_TOT > 0 )) && (( szf > 0 )); then
      dpct=$(( (QUELO_CL_CHK_BASE + szf) * 10000 / QUELO_CL_CHK_TOT ))
      (( dpct > 9990 )) && dpct=9990
      quelo_cl_chk_draw "${row}" "Controllo" "${dpct}" \
        "${i}/${n} · $(basename "${img}") · test compresso completato · $(quelo_cl_human_dec2 "${szf}") · totale $(quelo_bk_pct_fmt "${dpct}")"
    fi
    return 0
  fi

  # Dimensione dell'immagine per la barra: si legge UNA volta qui (il file non
  # cambia durante il controllo). Prima si usava ${total}, mai assegnata: sotto
  # `set -u` era un errore fatale e il ramo non compresso moriva qui.
  wsize="$(stat -c %s "${img}" 2>/dev/null || echo 0)"
  [[ "${wsize}" =~ ^[0-9]+$ ]] || wsize=0
  quelo_cl_log "chk ${img}: verifica partclone.chkimg avvio (${wsize} byte)"
  : >"${pctfile}"
  ( partclone.chkimg -s "${src}" 2>>"${pctfile}" ) >/dev/null 2>&1 &
  pid=$!
  while kill -0 "${pid}" 2>/dev/null; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) quelo_cl_log "chk ${img}: ANNULLATO (ESC) a ${pct_c:-0}"; quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; rm -f "${tmp}" || true; return 1 ;;
    esac
    pct="$(quelo_cl_pct_last "${pctfile}")"
    pct_file="$(quelo_cl_pct_c_dec "${pct}")"
    # Barra CUMULATIVA (come la Lettura): (file già verificati + quota vera di
    # questo) / totale. Così non riparte da 0 a ogni file. wsize è letto una
    # volta prima del ciclo (sopra).
    pct_c="${pct_file}"
    if (( QUELO_CL_CHK_TOT > 0 )); then
      pct_c=$(( (QUELO_CL_CHK_BASE + pct_file * wsize / 10000) * 10000 / QUELO_CL_CHK_TOT ))
    fi
    (( pct_c > 9990 )) && pct_c=9990
    wdone=$(( pct_file * wsize / 10000 ))
    det="${i}/${n} · $(basename "${img}") · verifica: $(quelo_cl_human_dec2 "${wdone}") di $(quelo_cl_human_dec2 "${wsize}") · $(quelo_bk_pct_fmt "${pct_c}")"
    quelo_cl_chk_draw "${row}" "Controllo" "${pct_c}" "${det}"
    if (( samp == 0 )); then
      quelo_cl_log "chk ${img}: campione pct_file=${pct_file} totale=${pct_c} size=${wsize}"
    fi
    samp=$(( (samp + 1) % 10 ))
    sleep 0.2
  done
  wait "${pid}"
  rc=$?
  rm -f "${tmp}" || true
  if ((rc != 0)); then
    quelo_cl_log "chk ${img}: FALLITO (rc=${rc}): $(tr '\r' '\n' <"${pctfile}" 2>/dev/null | tail -n 6 | tr '\n' ' ')"
    return 2
  fi
  quelo_cl_log "chk ${img}: OK (rc=0)"
  # Fine file: la barra va alla QUOTA REALE di questo file sul totale del
  # controllo (10000 solo se non c'e' un totale di fase, cioe' un file solo).
  if (( QUELO_CL_CHK_TOT > 0 )); then
    pct_c=$(( (QUELO_CL_CHK_BASE + wsize) * 10000 / QUELO_CL_CHK_TOT ))
    (( pct_c > 9990 )) && pct_c=9990
  else
    pct_c=10000
  fi
  quelo_cl_chk_draw "${row}" "Controllo" "${pct_c}" \
    "${i}/${n} · $(basename "${img}") · verifica: totale $(quelo_bk_pct_fmt "${pct_c}")"
  return 0
}

# Controllo completo di un'immagine (variante A): verifica sfdisk.dump e tutti
# i file partclone.<fs>.<idx>[.zst] nella cartella QUELO_CL_DST/QUELO_CL_NAME.
# Ritorna: 0 ok · 1 errore/ESC · 3 menu.
quelo_cl_run_check_impl() {
  local imgdir r row i n total rc err=0 want got rowc="" tot_dec=0 tot_sha=0 tot_chk=0 szf=0
  local verified=0 k=0 t1 dt pct_q=0
  local -a files=()
  imgdir="${QUELO_CL_DST}/${QUELO_CL_NAME}"

  [[ -n "${QUELO_CL_DST}" && -n "${QUELO_CL_NAME}" ]] || return 1
  if [[ ! -d "${imgdir}" || ! -f "${imgdir}/sfdisk.dump" ]]; then
    quelo_cl_log "chk: immagine non trovata in ${imgdir}"
    quelo_cl_fail "${T_CL_F_NOIMG:-Immagine non trovata nella cartella.}"
    return 1
  fi

  if [[ -n "${QUELO_CL_ROW_K:-}" ]]; then
    # Stessa pagina del salvataggio: riusa la riga "Controllo".
    row="${QUELO_CL_ROW_K}"
  else
    quelo_submenu_frame
    r="$(quelo_draw_header_block "CLONA DISCO — Controllo immagine")"
    r="${r//[^0-9]/}"
    [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
    row=$((r + 1))
    quelo_status_set_after_content "${row}"
    # Pagine di avanzamento: legenda con il solo [ESC] (niente [M]).
  quelo_put_legend "@nom@${T_CL_LEG_RUN:-[ESC] Annulla}"
    quelo_busy_stop
  fi
  # Riga animata anche quando il controllo riusa la pagina del salvataggio.
  quelo_work_start "STO LAVORANDO"

  mapfile -t files < <(find "${imgdir}" -maxdepth 1 -type f -name 'partclone.*' -printf '%f\n' 2>/dev/null | sort)
  total=${#files[@]}
  if ((total == 0)); then
    quelo_cl_log "chk ${imgdir}: nessun file partclone.* trovato"
    quelo_cl_fail "${T_CL_F_NOFILES:-Nessun file partclone.* nella cartella.}"
    return 1
  fi
  quelo_cl_log "chk ${imgdir}: sfdisk.dump presente, ${total} file immagine"

  # Prima di leggere le immagini si sincronizza la cartella: il salvataggio scrive
  # decine di GB via ntfs-3g, che continua a riversarli dopo l'ultimo file;
  # leggere mentre il flush e' in corso blocca i comandi sull'I/O. rc + tempo nel
  # log.
  t1="$(quelo_cl_now_ms)"
  sync -f "${imgdir}" 2>/dev/null
  rc=$?
  quelo_cl_log "chk ${imgdir}: sync -f prima del controllo rc=${rc} ($(quelo_cl_ms "${t1}")ms)"

  # Totali di fase: servono alle barre CUMULATIVE del controllo (decompressione
  # e SHA256 dei file raw), così non ripartono da zero a ogni file.
  tot_dec=0; tot_sha=0; tot_chk=0
  k=0
  for f in "${files[@]}"; do
    k=$((k + 1))
    t1="$(quelo_cl_now_ms)"
    case "${f}" in
      *.zst|*.gz)
        szf="$(quelo_cl_uncompressed_size "${imgdir}/${f}")"
        [[ "${szf}" =~ ^[0-9]+$ ]] || szf=0
        tot_dec=$(( tot_dec + szf ))
        tot_chk=$(( tot_chk + szf ))
        ;;
      partclone.dd.*)
        szf="$(stat -c %s "${imgdir}/${f}" 2>/dev/null || echo 0)"
        [[ "${szf}" =~ ^[0-9]+$ ]] || szf=0
        tot_sha=$(( tot_sha + szf ))
        ;;
      *)
        szf="$(stat -c %s "${imgdir}/${f}" 2>/dev/null || echo 0)"
        [[ "${szf}" =~ ^[0-9]+$ ]] || szf=0
        tot_chk=$(( tot_chk + szf ))
        ;;
    esac
    # Ogni file lascia traccia: questo ciclo non deve restare muto (senza log non
    # si sa quale file e' lento).
    dt="$(quelo_cl_ms "${t1}")"
    quelo_cl_log "chk: totali ${k}/${total} ${f} -> ${szf} byte (${dt} ms)"
  done
  QUELO_CL_DEC_TOT="${tot_dec}"; QUELO_CL_DEC_BASE=0
  # UNA sola barra per TUTTO il controllo: SHA256 dei file raw + chkimg delle
  # immagini. Così la riga Controllo fa una sola salita (niente 0→100 ripetuti).
  QUELO_CL_SHA_TOT=0; QUELO_CL_SHA_BASE=0
  QUELO_CL_CHK_TOT=$(( tot_chk + tot_sha )); QUELO_CL_CHK_BASE=0; QUELO_CL_CHK_MAX=0
  rowc="${QUELO_CL_ROW_C:-}"
  quelo_cl_log "chk: totali di fase (decompressione ${tot_dec}, sha raw ${tot_sha}, chk ${tot_chk}, totale controllo $(( tot_chk + tot_sha )) byte)"

  # Riga Controllo: se il controllo riusa la pagina del salvataggio, la barra
  # e' gia' a 0 «in attesa» (riga 799) e NON si riscrive: nessun secondo zero.
  # Solo per un controllo lanciato da solo si disegna lo stato iniziale.
  if [[ -z "${QUELO_CL_ROW_K:-}" ]]; then
    quelo_cl_progress "${row}" "Controllo" 0 "in attesa…" >/dev/null
  fi

  i=0
  for f in "${files[@]}"; do
    i=$((i + 1))
    if [[ "${f}" == partclone.dd.* ]]; then
      # Immagine raw: chkimg non la legge, ma se il manifest SHA256 c'e' si
      # verifica il FILE (le immagini nuove lo hanno sempre).
      want="$(quelo_cl_sum_lookup "${imgdir}" "${f}" || true)"
      if [[ -n "${want}" ]]; then
        szf="$(stat -c %s "${imgdir}/${f}" 2>/dev/null || echo 0)"
        [[ "${szf}" =~ ^[0-9]+$ ]] || szf=0
        # La barra dello SHA256 usa totale e base del CONTROLLO: una sola salita.
        QUELO_CL_SHA_TOT="${QUELO_CL_CHK_TOT}"
        QUELO_CL_SHA_BASE="${QUELO_CL_CHK_BASE}"
        QUELO_CL_CHK_I="${i}"; QUELO_CL_CHK_N="${total}"
        got="$(quelo_cl_sha256_block "${row}" "${imgdir}/${f}" "check")"
        rc=$?
        QUELO_CL_SHA_TOT=0; QUELO_CL_SHA_BASE=0
        [[ "${rc}" -eq 3 ]] && return 3
        QUELO_CL_CHK_BASE=$(( QUELO_CL_CHK_BASE + szf ))
        # Il massimo globale vive nel padre: il blocco SHA gira in $(...) e le
        # sue variabili non tornano su. Allineo il massimo alla quota del file.
        pct_q=$(( QUELO_CL_CHK_BASE * 10000 / QUELO_CL_CHK_TOT ))
        (( pct_q > QUELO_CL_CHK_MAX )) && QUELO_CL_CHK_MAX="${pct_q}"
        if [[ "${rc}" -eq 0 && "${got}" == "${want}" ]]; then
          quelo_cl_log "chk ${imgdir}/${f}: OK (sha256)"
          verified=$(( verified + 1 ))
          quelo_cl_status_set "$(quelo_cl_image_idx "${f}")" "${f}" OK "SHA256 OK"
        else
          quelo_cl_log "chk ${imgdir}/${f}: FALLITO (sha256 ${got:-?} != atteso ${want})"
          quelo_cl_fail "$(quelo_fmt "${T_CL_F_SHA:-Immagine @F@: SHA256 diverso (corrotta).}" "F=${f}")"
          quelo_cl_status_set "$(quelo_cl_image_idx "${f}")" "${f}" ERRORE "SHA256 diverso dal manifest"
          err=1
          break
        fi
      else
        quelo_cl_log "chk ${imgdir}/${f}: immagine raw (partclone.dd), senza ${QUELO_CL_SUMS} — non verificabile — saltata"
        quelo_cl_warn "${f}: raw senza SHA256, non verificabile con chkimg — verifica manuale consigliata"
        quelo_cl_status_set "$(quelo_cl_image_idx "${f}")" "${f}" AVVISI "raw senza SHA256"
      fi
      continue
    fi
    quelo_cl_chk_part "${row}" "${imgdir}/${f}" "${i}" "${total}" "${rowc}"
    rc=$?
    # Base per il file successivo (barre cumulative).
    case "${f}" in
      *.zst|*.gz)
        szf="$(quelo_cl_uncompressed_size "${imgdir}/${f}")"
        [[ "${szf}" =~ ^[0-9]+$ ]] || szf=0
        QUELO_CL_DEC_BASE=$(( QUELO_CL_DEC_BASE + szf ))
        QUELO_CL_CHK_BASE=$(( QUELO_CL_CHK_BASE + szf ))
        ;;
      *)
        szf="$(stat -c %s "${imgdir}/${f}" 2>/dev/null || echo 0)"
        [[ "${szf}" =~ ^[0-9]+$ ]] || szf=0
        QUELO_CL_CHK_BASE=$(( QUELO_CL_CHK_BASE + szf ))
        ;;
    esac
    case "${rc}" in
      3) return 3 ;;
      1) return 1 ;;
      2) quelo_cl_fail "$(quelo_fmt "${T_CL_F_CHKIMG:-Immagine @F@: controllo chkimg fallito.}" "F=${f}")"
         quelo_cl_status_set "$(quelo_cl_image_idx "${f}")" "${f}" ERRORE "chkimg fallito"
         err=1; break ;;
      4) quelo_cl_warn "${f}: non verificabile (spazio insufficiente per la decompressione)"
         quelo_cl_status_set "$(quelo_cl_image_idx "${f}")" "${f}" AVVISI "spazio insufficiente per il controllo"
         continue ;;
      0) quelo_cl_status_set "$(quelo_cl_image_idx "${f}")" "${f}" OK "chkimg OK"
         verified=$(( verified + 1 )) ;;
    esac
  done

  QUELO_CL_DEC_TOT=0; QUELO_CL_SHA_TOT=0; QUELO_CL_CHK_TOT=0
  if ((err)); then
    quelo_cl_log "chk ${imgdir}: completato con ERRORI"
    return 1
  fi
  # P2 — il controllo non può "non verificare niente" e risultare OK (è quello
  # che è successo: usciva il report come se fosse andato tutto bene).
  if (( verified == 0 )); then
    if [[ -n "${QUELO_CL_WARN}" ]]; then
      quelo_cl_log "chk ${imgdir}: NESSUN file verificato (solo avvisi) — ${total} file"
      return 2
    fi
    quelo_cl_log "chk ${imgdir}: NESSUN file verificato su ${total} — ERRORE"
    quelo_cl_fail "$(quelo_fmt "${T_CL_F_NOVERIFIED:-Controllo: nessun file verificato su @T@.}" "T=${total}")"
    return 1
  fi
  quelo_cl_log "chk ${imgdir}: verificati ${verified}/${total} file"
  # La riga Controllo arriva al 100% SOLO qui: e' la fine vera del controllo.
  quelo_cl_chk_draw "${row}" "Controllo" 10000 \
    "controllo completato · verificati ${verified}/${total} file"
  if [[ -n "${QUELO_CL_WARN}" ]]; then
    quelo_cl_log "chk ${imgdir}: completato con AVVISI (${total} file)"
    return 2
  fi
  quelo_cl_log "chk ${imgdir}: OK (${total} file)"
  return 0
}

# Wrapper pubblico: ferma la riga "STO LAVORANDO" su ogni uscita del controllo.
quelo_cl_run_check() {
  local rc
  quelo_cl_run_check_impl "$@"
  rc=$?
  quelo_work_stop
  return "${rc}"
}

# ---------------------------------------------------------------------------
# RIPRISTINO (immagine → disco, variante A) — motore REALE
# ---------------------------------------------------------------------------

# Byte scritti sul DISCO di destinazione (barra Scrittura del ripristino).
# quelo_bk_written_start misura una CARTELLA montata (findmnt + df): su un
# disco nudo /dev/sdX non esiste un mount e df finisce sul device in scrittura,
# restando bloccato >120s ("scritti 0,0B" per tutto il ripristino e
# "task df blocked for more than 120 seconds" nel kernel). Qui si leggono i
# settori scritti del disco in /sys/block/<disco>/stat, senza mount ne' df.
QUELO_CL_W_DISK=""
QUELO_CL_W_SECT0=0

# $1 = device (/dev/sdc o /dev/sdc2). 0 ok · 1 non misurabile.
quelo_cl_write_start() {
  local dev="$1" name v
  QUELO_CL_W_DISK=""; QUELO_CL_W_SECT0=0
  [[ -b "${dev}" ]] || return 1
  # Disco intero: PKNAME vuoto -> si usa NAME. Partizione: PKNAME = disco.
  name="$(lsblk -ndno PKNAME "${dev}" 2>/dev/null | head -1)"
  [[ -n "${name}" ]] || name="$(lsblk -ndno NAME "${dev}" 2>/dev/null | head -1)"
  [[ -n "${name}" && -r "/sys/block/${name}/stat" ]] || return 1
  v="$(quelo_bk_disk_wsect "${name}")" || return 1
  QUELO_CL_W_DISK="${name}"
  QUELO_CL_W_SECT0="${v}"
  return 0
}

# Byte posati sul disco da quelo_cl_write_start. Vuoto se non misurabile.
quelo_cl_write_now() {
  local v
  [[ -n "${QUELO_CL_W_DISK}" ]] || return 1
  v="$(quelo_bk_disk_wsect "${QUELO_CL_W_DISK}")" || return 1
  (( v < QUELO_CL_W_SECT0 )) && return 1
  printf '%s' "$(( (v - QUELO_CL_W_SECT0) * 512 ))"
}

# Lettura dell'immagine nel ripristino: una barra sola, cumulativa su tutte
# le partizioni. Byte letti dal disco SORGENTE dall'inizio del ripristino
# (stessa misura della Lettura del salvataggio); totale = somma dei byte dei
# file partclone.* (i byte veri, non l'impronta della tabella).
QUELO_CL_RST_TOT_BYTES=0
QUELO_CL_RST_R_DISK=""
QUELO_CL_RST_R_SECT0=0
QUELO_CL_RST_PCT_MAX=0
QUELO_CL_RST_W_PCT_MAX=0
QUELO_CL_RST_HAS_COMP=0
QUELO_CL_RST_RB_PREV=0
QUELO_CL_RST_RB_T=0
# Barra Scrittura GLOBALE dei ripristini compressi (pesata sulle partizioni).
QUELO_CL_RST_W_TOTAL=0   # somma dei pesi di tutti i file immagine
QUELO_CL_RST_W_DONE=0    # pesi delle partizioni gia' completate
QUELO_CL_RST_W_I=0       # peso della partizione in corso
declare -A QUELO_CL_RST_W=()
# Byte letti FISICAMENTE dai dispositivi nella fase SHA (prova nel log che la
# verifica non e' stata soddisfatta dalla cache di pagina).
QUELO_CL_SHA_PHYS=0
# Hash e dimensione del flusso SCRITTO su ogni partizione durante il ripristino
# (calcolati al volo con tee + sha256sum + wc: la CPU fa 281 MB/s, il disco 39
# MB/s, quindi non rallenta). Servono al Controllo per provare che i dati
# scritti sono identici all'immagine, senza rileggere l'immagine.
declare -A QUELO_CL_RST_EXPECT=()
declare -A QUELO_CL_RST_WBYTES=()
# Stessi dati indicizzati per NUMERO di partizione (il Controllo non conosce i
# nomi dei file immagine).
declare -A QUELO_CL_RST_EXPECT_IDX=()
declare -A QUELO_CL_RST_WBYTES_IDX=()
# Modalita' della barra Controllo: "pct" (storica) o "bytes" (confronto
# contenuto: la barra misura i byte riletti dal disco).
QUELO_CL_CHK_MODE="pct"
QUELO_CL_CHK_BASE_B=0
QUELO_CL_CHK_FS_DRAW=0

# Byte letti dal disco sorgente dall'inizio del ripristino. Vuoto se non misurabile.
quelo_cl_restore_bytes_read() {
  local v
  [[ -n "${QUELO_CL_RST_R_DISK}" ]] || return 1
  v="$(quelo_bk_disk_rsect "${QUELO_CL_RST_R_DISK}" 2>/dev/null)" || return 1
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  (( v < QUELO_CL_RST_R_SECT0 )) && return 1
  printf '%s' "$(( (v - QUELO_CL_RST_R_SECT0) * 512 ))"
}

# Ripristina UNA partizione con barre live + ESC/M + log.
# partclone.restore legge da stdin (pipe supportata solo per il restore).
# $1=riga Lettura $2=riga Decompressione $3=riga Scrittura $4=partizione
# $5=file $6=idx $7=n.
# Ritorna: 0 ok · 1 ESC · 2 errore · 3 menu.
quelo_cl_restore_part() {
  local row_l="$1" row_d="$2" row_s="$3" node="$4" file="$5" i="$6" n="$7"
  local pctfile pid nav pct pct_c dets rc wrote off=0 is_comp=0 rb pct_r rdet rspd now_t samp=0 pct_w wspd wprev=0 wt=0 wsamp=0 cleared_d=0
  local wstart=0 wpart=0 wend=0
  pctfile="/tmp/quelo-clone-restore.pct"
  : >"${pctfile}"
  # Hash del flusso SCRITTO (tee + sha256sum + wc): il Controllo lo userà per
  # confrontare, rileggendo dal disco, che i dati siano identici all'immagine.
  local expsum="" expsize=""
  local sumdir="${QUELO_DU_RUN_DIR:-/run/quelo-du}/rst-sums"
  mkdir -p "${sumdir}" 2>/dev/null || sumdir="/tmp"
  if [[ "${file##*/}" != partclone.dd.* ]]; then
    expsum="${sumdir}/$(basename "${file}").sum"
    expsize="${sumdir}/$(basename "${file}").len"
    rm -f "${expsum}" "${expsize}"
  fi
  if [[ "${file##*/}" == partclone.dd.* ]]; then
    # partclone.dd produce un'immagine RAW (niente header partclone): si
    # ripristina con partclone.dd, non con partclone.restore.
    ( partclone.dd -s "${file}" -o "${node}" 2>>"${pctfile}" ) >/dev/null 2>&1 &
  elif [[ "${file}" == *.zst ]]; then
    is_comp=1
    ( set -o pipefail; zstd -dc "${file}" 2>>"${pctfile}" | tee >(sha256sum >"${expsum}" 2>/dev/null) >(wc -c >"${expsize}" 2>/dev/null) | partclone.restore -s - -o "${node}" 2>>"${pctfile}" ) >/dev/null 2>&1 &
  elif [[ "${file}" == *.gz ]]; then
    is_comp=1
    ( set -o pipefail; gzip -dc "${file}" 2>>"${pctfile}" | tee >(sha256sum >"${expsum}" 2>/dev/null) >(wc -c >"${expsize}" 2>/dev/null) | partclone.restore -s - -o "${node}" 2>>"${pctfile}" ) >/dev/null 2>&1 &
  else
    # Immagine NON compressa: stesso flusso, letto dal file via tee (niente
    # seconda lettura dell'immagine).
    ( set -o pipefail; tee >(sha256sum >"${expsum}" 2>/dev/null) >(wc -c >"${expsize}" 2>/dev/null) <"${file}" | partclone.restore -s - -o "${node}" 2>>"${pctfile}" ) >/dev/null 2>&1 &
  fi
  pid=$!
  # Baseline dei byte scritti sul disco PRIMA di questa partizione: serve al
  # dettaglio "scritti" della partizione corrente (barra Scrittura globale).
  wstart="$(quelo_cl_write_now 2>/dev/null || true)"
  [[ "${wstart}" =~ ^[0-9]+$ ]] || wstart=0
  while kill -0 "${pid}" 2>/dev/null; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 1 ;;
    esac
    # Lettura dell'immagine: barra unica, cumulativa su tutte le partizioni.
    # Byte letti davvero dal disco sorgente / totale dei file immagine.
    rb="$(quelo_cl_restore_bytes_read 2>/dev/null || true)"
    now_t="$(date +%s%3N 2>/dev/null || echo 0)"
    [[ "${now_t}" =~ ^[0-9]+$ ]] || now_t=0
    if [[ "${rb}" =~ ^[0-9]+$ ]]; then
      if (( QUELO_CL_RST_TOT_BYTES > 0 )); then
        pct_r=$(( rb * 10000 / QUELO_CL_RST_TOT_BYTES ))
      else
        pct_r=0
      fi
      (( pct_r > 9990 )) && pct_r=9990
      (( pct_r > QUELO_CL_RST_PCT_MAX )) && QUELO_CL_RST_PCT_MAX="${pct_r}"
      pct_r="${QUELO_CL_RST_PCT_MAX}"
      rspd=""
      if (( QUELO_CL_RST_RB_T > 0 && now_t > QUELO_CL_RST_RB_T && rb > QUELO_CL_RST_RB_PREV )); then
        rspd="$(quelo_cl_rate2 "$(( rb - QUELO_CL_RST_RB_PREV ))" "$(( now_t - QUELO_CL_RST_RB_T ))" )"
      fi
      QUELO_CL_RST_RB_PREV="${rb}"; QUELO_CL_RST_RB_T="${now_t}"
      rdet="$(quelo_cl_human_dec2 "${rb}") letti"
      [[ -n "${rspd}" ]] && rdet+=" · ${rspd}MB/s"
      rdet+=" · partizione ${i}/${n}"
      quelo_cl_progress "${row_l}" "Lettura" "${pct_r}" "${rdet}" 0 >/dev/null
      if (( samp == 0 )); then
        quelo_cl_log "restore: campione letti=${rb} tot=${QUELO_CL_RST_TOT_BYTES} pct=${pct_r} part=${i}/${n}"
      fi
      samp=$(( (samp + 1) % 10 ))
    else
      quelo_cl_progress "${row_l}" "Lettura" 0 "— letti · lettura non misurabile · partizione ${i}/${n}" 0 >/dev/null
    fi
    if [[ "${row_d}" -gt 0 && "${is_comp}" == "0" ]] && (( cleared_d == 0 )); then
      # File non compresso dentro un'immagine compressa (es. i .dd): la riga
      # Decompressione non c'entra piu', va pulita (restava "Partizione 4/6").
      quelo_put_line_raw "${row_d}" "${C_RESET}" ""
      quelo_put_line_raw "$(( row_d + 1 ))" "${C_RESET}" ""
      quelo_put_line_raw "$(( row_d + 2 ))" "${C_RESET}" ""
      cleared_d=1
    fi
    if [[ "${row_d}" -gt 0 && "${is_comp}" == "1" ]]; then
      # zstd/gzip -dc non emette percentuale: barra indeterminata.
      quelo_cl_progress_marquee "${row_d}" "Decompressione" "${off}" "Partizione ${i}/${n}" >/dev/null
      off=$((off + 2))
    fi
    wrote="$(quelo_cl_write_now 2>/dev/null || true)"
    [[ "${wrote}" =~ ^[0-9]+$ ]] || wrote=0
    # Velocità di scrittura (comune ai due rami).
    wspd=""
    if (( wt > 0 && now_t > wt && wrote > wprev )); then
      wspd="$(quelo_cl_rate2 "$(( wrote - wprev ))" "$(( now_t - wt ))" )"
    fi
    wprev="${wrote}"; wt="${now_t}"
    if (( QUELO_CL_RST_HAS_COMP == 0 )) && (( QUELO_CL_RST_TOT_BYTES > 0 )); then
      # IMMAGINE NON COMPRESSA: barra cumulativa sui BYTE SCRITTI (totale = byte
      # dei file immagine). Comportamento gia' verificato: non si tocca.
      pct_w=$(( wrote * 10000 / QUELO_CL_RST_TOT_BYTES ))
      (( pct_w > 9990 )) && pct_w=9990
      (( pct_w > QUELO_CL_RST_W_PCT_MAX )) && QUELO_CL_RST_W_PCT_MAX="${pct_w}"
      pct_w="${QUELO_CL_RST_W_PCT_MAX}"
      dets="scritti $(quelo_cl_human_dec2 "${wrote}") di $(quelo_cl_human_dec2 "${QUELO_CL_RST_TOT_BYTES}")"
      [[ -n "${wspd}" ]] && dets+=" · ${wspd}MB/s"
      dets+=" · partizione ${i}/${n} · $(basename "${node}")"
      quelo_cl_progress "${row_s}" "Scrittura" "${pct_w}" "${dets}" 0 >/dev/null
      if (( wsamp == 0 )); then
        quelo_cl_log "restore: scritto=${wrote} tot=${QUELO_CL_RST_TOT_BYTES} pct=${pct_w} part=${i}/${n}"
      fi
      wsamp=$(( (wsamp + 1) % 10 ))
    else
      # IMMAGINE COMPRESSA: UNA barra Scrittura GLOBALE, pesata sulle partizioni.
      # La % di partclone misura solo l'avanzamento DENTRO la partizione
      # corrente; il valore globale non torna mai indietro e arriva a 100 una
      # volta sola. Il dettaglio NON mostra la % di partizione (era questa a
      # confondere): mostra i byte scritti di questa partizione, e la % a
      # schermo (una sola) e' quella globale (leadpct=1, default).
      pct="$(quelo_cl_pct_last "${pctfile}")"
      pct_c="$(quelo_cl_pct_c "${pct}")"
      (( pct_c > 9500 )) && pct_c=9500
      if (( QUELO_CL_RST_W_TOTAL > 0 )); then
        pct_w=$(( (QUELO_CL_RST_W_DONE * 10000 + QUELO_CL_RST_W_I * pct_c) / QUELO_CL_RST_W_TOTAL ))
      else
        pct_w="${pct_c}"
      fi
      (( pct_w > 9990 )) && pct_w=9990
      (( pct_w > QUELO_CL_RST_W_PCT_MAX )) && QUELO_CL_RST_W_PCT_MAX="${pct_w}"
      pct_w="${QUELO_CL_RST_W_PCT_MAX}"
      wpart=$(( wrote - wstart ))
      (( wpart < 0 )) && wpart=0
      dets="Partizione ${i}/${n} · $(basename "${node}") · scritti $(quelo_cl_human_dec2 "${wpart}")"
      [[ -n "${wspd}" ]] && dets+=" · ${wspd}MB/s"
      quelo_cl_progress "${row_s}" "Scrittura" "${pct_w}" "${dets}"
      if (( wsamp == 0 )); then
        quelo_cl_log "restore: scritto=${wrote} parz=${wpart} globale=${pct_w} pct_part=${pct_c} peso=${QUELO_CL_RST_W_I} done=${QUELO_CL_RST_W_DONE} tot=${QUELO_CL_RST_W_TOTAL} part=${i}/${n}"
      fi
      wsamp=$(( (wsamp + 1) % 10 ))
    fi
    sleep 0.2
  done
  wait "${pid}"
  rc=$?
  if ((rc != 0)); then
    quelo_cl_log "restore ${node}: FALLITO (rc=${rc}): $(tr '\r' '\n' <"${pctfile}" 2>/dev/null | tail -n 6 | tr '\n' ' ')"
    return 2
  fi
  # Hash/dimensione del flusso scritto: base di confronto per il Controllo.
  if [[ -n "${expsum}" ]]; then
    # NB: il contatore dei tentativi e' "try", NON "i": "i" e' il numero di
    # partizione (parametro $6) e serve come chiave di QUELO_CL_RST_EXPECT_IDX
    # (il Controllo cerca li' per indice 1..N). Riusare "i" come contatore
    # salvava la base hash con chiave 0/1 e il confronto non partiva mai.
    local sumt="" sumln="" try=0
    while (( try < 300 )); do
      sumt="$(awk 'NR==1{print $1}' "${expsum}" 2>/dev/null || true)"
      sumln="$(cat "${expsize}" 2>/dev/null || true)"
      if [[ "${sumt}" =~ ^[0-9a-f]{64}$ && "${sumln}" =~ ^[0-9]+$ ]]; then
        break
      fi
      sleep 0.1
      try=$((try+1))
    done
    if [[ "${sumt}" =~ ^[0-9a-f]{64}$ && "${sumln}" =~ ^[0-9]+$ ]]; then
      QUELO_CL_RST_EXPECT["$(basename "${file}")"]="${sumt}"
      QUELO_CL_RST_WBYTES["$(basename "${file}")"]="${sumln}"
      QUELO_CL_RST_EXPECT_IDX["${i}"]="${sumt}"
      QUELO_CL_RST_WBYTES_IDX["${i}"]="${sumln}"
      quelo_cl_log "restore ${node}: flusso scritto=${sumln} byte · sha256=${sumt} (base per il Controllo)"
    else
      quelo_cl_log "restore ${node}: ATTENZIONE hash del flusso scritto non disponibile (${expsum:-vuoto}) — il Controllo farà solo coerenza+lettura"
    fi
  fi
  wend="$(quelo_cl_write_now 2>/dev/null || true)"
  [[ "${wend}" =~ ^[0-9]+$ ]] || wend=0
  quelo_cl_log "restore ${node}: scrittura fine — parz=$(( wend - wstart )) globale=${QUELO_CL_RST_W_PCT_MAX} peso=${QUELO_CL_RST_W_I} done=${QUELO_CL_RST_W_DONE}/${QUELO_CL_RST_W_TOTAL}"
  quelo_cl_log "restore ${node}: OK <- ${file}"
  return 0
}

# Estrae l'ultima percentuale "XX%" / "XX.XX%" da un output di verifica (e2fsck).
quelo_cl_pct_any() {
  local f="$1" v
  v="$(tr '\r' '\n' <"${f}" 2>/dev/null | grep -oE '[0-9][0-9.,]*[[:space:]]*(%|percent)' | tail -1)"
  if [[ -z "${v}" ]]; then
    # e2fsck -C 2 stampa righe con il solo numero (es. " 12.34").
    v="$(tr '\r' '\n' <"${f}" 2>/dev/null | grep -oE '^[[:space:]]*[0-9]+([.,][0-9]+)?[[:space:]]*$' | tail -1)"
  fi
  v="${v//[^0-9.,]/}"
  v="${v//,/.}"
  [[ -n "${v}" ]] && printf '%s' "${v}" || printf '0'
}

# Verifica UN filesystem con la barra Controllo CUMULATIVA (come il check del
# salvataggio). ext4: e2fsck -fn -C 2 (percentuale). ntfs: ntfsresize -c
# (scansione strutturale reale, MFT/bitmap/dirty flag). Altri (fat/exfat):
# quelo_part_fsck (verifica veloce); swap: solo la firma.
# $1=riga barra $2=nodo $3=fstype $4=peso in byte sul totale del controllo.
# Ritorna 0 ok · 1 NON ok · 2 non verificabile · 3 menu/ESC ·
#         4 nessun filesystem (partizione MSR/raw: nulla da verificare).
quelo_cl_verify_fs() {
  local row="$1" node="$2" fstype="$3" weight="${4:-0}"
  local norm pctfile pid nav pct rc off=0 pctf pct_c wdone det samp=0 vkind
  [[ "${weight}" =~ ^[0-9]+$ ]] || weight=0
  norm="$(quelo_part_fs_norm "${fstype}")"
  # Partizione SENZA filesystem (MSR di Windows, partizione raw, o "part"
  # restituito da versioni precedenti del fallback lsblk): non c'e' nulla da
  # verificare, quindi NON e' un avviso. Prima usciva "non verificabile" e
  # ogni clone/ripristino di un disco Windows diventava GIALLO.
  case "${norm}" in
    ""|raw|part|disk)
      quelo_cl_log "verify ${node}: nessun filesystem (${fstype:-vuoto}) — nulla da verificare"
      return 4
      ;;
  esac
  if [[ "${norm}" == "ntfs" ]]; then
    # NTFS: scansione strutturale REALE in sola lettura (MFT/bitmap/dirty flag)
    # con ntfsresize -c. Prima si usava ntfsinfo -m, che legge solo
    # l'intestazione (0,5 s su 83 GB e nessuna verifica).
    type -P ntfsresize >/dev/null 2>&1 || {
      quelo_cl_log "verify ${node}: ntfsresize non trovato"
      return 2
    }
    pctfile="/tmp/quelo-clone-verify-ntfs.pct"
    : >"${pctfile}"
    ( ntfsresize -c "${node}" </dev/null >"${pctfile}" 2>&1 ) &
    pid=$!
    while kill -0 "${pid}" 2>/dev/null; do
      nav="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav}" in
        esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 3 ;;
      esac
      pct="$(quelo_cl_pct_any "${pctfile}")"
      pctf="$(quelo_cl_pct_c_dec "${pct}")"
      wdone=$(( pctf * weight / 10000 ))
      pct_c="${pctf}"
      if (( QUELO_CL_CHK_TOT > 0 )); then
        pct_c=$(( (QUELO_CL_CHK_BASE + wdone) * 10000 / QUELO_CL_CHK_TOT ))
      fi
      (( pct_c > 9990 )) && pct_c=9990
      det="${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${node}") · verifica completa: $(quelo_cl_human_dec2 "${wdone}") di $(quelo_cl_human_dec2 "${weight}") · totale $(quelo_bk_pct_fmt "${pct_c}")"
      quelo_cl_chk_draw "${row}" "Controllo" "${pct_c}" "${det}"
      if (( samp == 0 )); then
        quelo_cl_log "verify ${node}: campione pct=${pctf} pct_raw=${pct} totale=${pct_c} peso=${weight}"
      fi
      samp=$(( (samp + 1) % 10 ))
      sleep 0.2
    done
    wait "${pid}"
    rc=$?
    pct_c=0
    if (( QUELO_CL_CHK_TOT > 0 )); then
      pct_c=$(( (QUELO_CL_CHK_BASE + weight) * 10000 / QUELO_CL_CHK_TOT ))
    fi
    (( pct_c > 9990 )) && pct_c=9990
    quelo_cl_chk_draw "${row}" "Controllo" "${pct_c}" \
      "${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${node}") · verifica completa: totale $(quelo_bk_pct_fmt "${pct_c}")"
    if (( rc == 0 )); then
      quelo_cl_log "verify ${node}: ntfs OK (ntfsresize -c)"
      return 0
    fi
    quelo_cl_log "verify ${node}: ntfs NON OK (rc=${rc}): $(tr '\r' '\n' <"${pctfile}" 2>/dev/null | tail -n 3 | tr '\n' ' ')"
    return 1
  fi
  if [[ "${norm}" != "ext4" ]]; then
    # Altri filesystem senza percentuale interna (fat/exfat: verifica veloce;
    # swap: solo la firma del volume). La barra resta alla quota raggiunta e
    # avanza di un peso a fine verifica.
    if [[ "${norm}" == "swap" ]]; then vkind="verifica: firma"; else vkind="verifica completa"; fi
    ( quelo_part_fsck "${node}" "${fstype}" quelo-clone ) >/dev/null 2>&1 &
    pid=$!
    while kill -0 "${pid}" 2>/dev/null; do
      nav="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav}" in
        esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 3 ;;
      esac
      pct_c=0
      (( QUELO_CL_CHK_TOT > 0 )) && pct_c=$(( QUELO_CL_CHK_BASE * 10000 / QUELO_CL_CHK_TOT ))
      (( pct_c > 9990 )) && pct_c=9990
      det="${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${node}") · ${vkind} · totale $(quelo_bk_pct_fmt "${pct_c}")$(quelo_cl_dots "${off}")"
      quelo_cl_chk_draw "${row}" "Controllo" "${pct_c}" "${det}"
      if (( samp == 0 )); then
        quelo_cl_log "verify ${node}: campione pct=0 totale=${pct_c} peso=${weight}"
      fi
      samp=$(( (samp + 1) % 10 ))
      off=$((off + 2))
      sleep 0.2
    done
    wait "${pid}"
    rc=$?
    pct_c=0
    (( QUELO_CL_CHK_TOT > 0 )) && pct_c=$(( (QUELO_CL_CHK_BASE + weight) * 10000 / QUELO_CL_CHK_TOT ))
    (( pct_c > 9990 )) && pct_c=9990
    quelo_cl_chk_draw "${row}" "Controllo" "${pct_c}" \
      "${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${node}") · ${vkind} · totale $(quelo_bk_pct_fmt "${pct_c}")"
    return "${rc}"
  fi
  pctfile="/tmp/quelo-clone-verify.pct"
  : >"${pctfile}"
  ( e2fsck -fn -C 2 "${node}" </dev/null >/dev/null 2>>"${pctfile}" ) &
  pid=$!
  while kill -0 "${pid}" 2>/dev/null; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 3 ;;
    esac
    pct="$(quelo_cl_pct_any "${pctfile}")"
    pctf="$(quelo_cl_pct_c_dec "${pct}")"
    wdone=$(( pctf * weight / 10000 ))
    pct_c="${pctf}"
    if (( QUELO_CL_CHK_TOT > 0 )); then
      pct_c=$(( (QUELO_CL_CHK_BASE + wdone) * 10000 / QUELO_CL_CHK_TOT ))
    fi
    (( pct_c > 9990 )) && pct_c=9990
    det="${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${node}") · verifica completa: $(quelo_cl_human_dec2 "${wdone}") di $(quelo_cl_human_dec2 "${weight}") · totale $(quelo_bk_pct_fmt "${pct_c}")"
    quelo_cl_chk_draw "${row}" "Controllo" "${pct_c}" "${det}"
    if (( samp == 0 )); then
      quelo_cl_log "verify ${node}: campione pct=${pctf} pct_raw=${pct} totale=${pct_c} peso=${weight}"
    fi
    samp=$(( (samp + 1) % 10 ))
    sleep 0.2
  done
  wait "${pid}"
  rc=$?
  pct_c=0
  if (( QUELO_CL_CHK_TOT > 0 )); then
    pct_c=$(( (QUELO_CL_CHK_BASE + weight) * 10000 / QUELO_CL_CHK_TOT ))
  fi
  (( pct_c > 9990 )) && pct_c=9990
  quelo_cl_chk_draw "${row}" "Controllo" "${pct_c}" \
    "${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${node}") · verifica completa: totale $(quelo_bk_pct_fmt "${pct_c}")"
  (( rc <= 1 )) && return 0
  return 1
}

# Confronto del CONTENUTO scritto con l'immagine: rigenera il flusso con
# partclone.<fs> in sola lettura (solo blocchi usati) e confronta lo SHA256 con
# quello calcolato durante la scrittura. Lettura FISICA (flushbufs) e barra
# cumulativa sui byte attesi.
# $1=riga  $2=nodo  $3=fstype  $4=hash atteso  $5=byte attesi  $6=byte gia' fatti
# Ritorna 0 = identico · 1 = diverso/errore · 2 = non eseguibile · 3 = ESC/M.
quelo_cl_verify_content() {
  local row="$1" node="$2" fstype="$3" want="$4" want_b="$5" base_b="${6:-0}"
  local norm pcl sumfile errfile pid nav rc off=0 got rb pct_c det samp=0
  local disk="" node_stat="" phys0="" phys1="" phys_b=0 t0=0 t1=0 dt_ms=0 mbps="" fout="" frc=0
  norm="$(quelo_part_fs_norm "${fstype}")"
  pcl="$(quelo_cl_fs_to_pcl "${norm}" 2>/dev/null || true)"
  if [[ -z "${want}" || -z "${pcl}" ]]; then
    quelo_cl_log "verify $(basename "${node}"): confronto contenuto non eseguibile (hash=${want:+si} tool=${pcl:-?}) — solo coerenza"
    quelo_cl_warn "$(basename "${node}"): confronto con l'immagine non eseguito (hash di riferimento assente)"
    return 2
  fi
  if [[ "${pcl}" == "partclone.dd" ]]; then
    # Immagine raw: il contenuto e' gia' verificato dallo SHA della fase raw.
    quelo_cl_log "verify $(basename "${node}"): confronto contenuto non applicabile (partclone.dd: coperto dallo SHA raw)"
    return 2
  fi
  if ! type -P "${pcl}" >/dev/null 2>&1; then
    quelo_cl_log "verify $(basename "${node}"): ${pcl} non trovato — solo coerenza"
    quelo_cl_warn "$(basename "${node}"): confronto con l'immagine non eseguito (${pcl} non disponibile)"
    return 2
  fi
  # S3: procedura RISCRITTA. Niente rchar della subshell (era
  # sempre 0), niente blocchi infiniti: percentuale presa da partclone
  # (stderr, -f 1), log e stderr SEMPRE nel bundle, watchdog 60 s, prova
  # fisica (settori letti dal kernel) obbligatoria.
  local logdir plog perr pctf done_b pct_q last_pct="" last_phys="" stall=0 phys_meas=0 bundle="" pct_phys=0 attempt="" dflag="" warn_pct=0 warn_no_pct=0
  logdir="${QUELO_DU_RUN_DIR:-/run/quelo-du}/log"
  mkdir -p "${logdir}" 2>/dev/null || true
  plog="${logdir}/partclone-$(basename "${node}").log"
  perr="${logdir}/partclone-$(basename "${node}").stderr"
  sumfile="${logdir}/partclone-$(basename "${node}").sum"
  errfile="${perr}"
  : >"${sumfile}"; : >"${errfile}"; : >"${plog}"
  disk="$(lsblk -no PKNAME "${node}" 2>/dev/null | head -1 || true)"
  disk="${disk#/dev/}"
  if [[ -n "${disk}" ]]; then
    fout="$(blockdev --flushbufs "/dev/${disk}" 2>&1)"
    frc=$?
    quelo_cl_log "verify $(basename "${node}"): flushbufs /dev/${disk} rc=${frc}${fout:+ · ${fout}}"
    node_stat="/sys/class/block/$(basename "${node}")/stat"
    [[ -r "${node_stat}" ]] || node_stat=""
    [[ -r "${node_stat}" ]] && phys0="$(awk '{print $3}' "${node_stat}" 2>/dev/null || true)"
  fi
  [[ "${phys0}" =~ ^[0-9]+$ ]] && phys_meas=1
  t0="$(date +%s%3N 2>/dev/null || echo 0)"
  [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
  # -I: check fs gia' fatto prima (ntfsresize -c / fsck); -L: log raccolto;
  # -f 1: percentuale ogni secondo; stdin CHIUSO: nessuna attesa di input.
  # (b) tentativo 1 con --read-direct-io (lettura senza cache fatta
  # dal tool), tentativo 2 SENZA se il primo fallisce. Ogni tentativo e' loggato.
  for (( attempt = 1; attempt <= 2; attempt++ )); do
    dflag=""
    (( attempt == 1 )) && dflag="--read-direct-io"
    rm -f "${sumfile}"
    quelo_cl_log "verify $(basename "${node}"): tentativo ${attempt}/2 — ${pcl} -c ${dflag:-senza read-direct-io} -I -L ${plog} -f 1 (stdin chiuso) | sha256sum"
    ( set -o pipefail; "${pcl}" -c -s "${node}" -o - ${dflag} -I -L "${plog}" -f 1 </dev/null 2>>"${errfile}" | sha256sum >"${sumfile}" ) >/dev/null 2>&1 &
    pid=$!
    last_phys="${phys0}"
  while kill -0 "${pid}" 2>/dev/null; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) quelo_cl_log "verify $(basename "${node}"): ANNULLATO (ESC) — partclone fermato"; quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 3 ;;
    esac
    pctf="$(quelo_cl_pct_last "${errfile}")"
    pct_c="$(quelo_cl_pct_c_dec "${pctf}")"
    (( pct_c > 9990 )) && pct_c=9990
    # (b) WARN una volta sola se la percentuale non arriva ma i settori si muovono.
    if (( pct_c > 0 )); then
      warn_no_pct=0
    else
      warn_no_pct=$((warn_no_pct + 1))
      if (( warn_no_pct >= 150 )) && (( warn_pct == 0 )); then
        quelo_cl_log "verify $(basename "${node}"): percentuale partclone assente (settori in lettura: barra ferma, misura fisica ok)"
        warn_pct=1
      fi
    fi
    done_b=$(( want_b * pct_c / 10000 ))
    pct_q=0
    if (( QUELO_CL_CHK_TOT > 0 )); then
      pct_q=$(( (base_b + done_b) * 10000 / QUELO_CL_CHK_TOT ))
      (( pct_q > 9990 )) && pct_q=9990
    fi
    det="${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${node}") · confronto immagine: $(quelo_cl_human_dec2 "${done_b}") di $(quelo_cl_human_dec2 "${want_b}") · totale $(quelo_bk_pct_fmt "${pct_q}")"
    quelo_cl_chk_draw "${row}" "Controllo" "${pct_q}" "${det}"
    if (( samp == 0 )); then
      quelo_cl_log "verify $(basename "${node}"): confronto partclone=${pctf}% done=${done_b} atteso=${want_b} pct=${pct_q} part=${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} stallo=${stall}"
    fi
    samp=$(( (samp + 1) % 10 ))
    phys1=""
    [[ -n "${node_stat}" ]] && phys1="$(awk '{print $3}' "${node_stat}" 2>/dev/null || true)"
    if [[ "${pctf}" == "${last_pct}" && "${phys1}" == "${last_phys}" ]]; then
      stall=$((stall + 1))
    else
      stall=0
      last_pct="${pctf}"
      last_phys="${phys1}"
    fi
    if (( stall >= 300 )); then
      # 300 giri x 0,2 s = 60 s senza NESSUN avanzamento: stallo dichiarato.
      quelo_bk_stop_job_pid "${pid}"
      wait "${pid}" 2>/dev/null || true
      quelo_cl_log "verify $(basename "${node}"): STALLO (60 s senza progresso ne' letture fisiche) — partclone fermato · ultimo stderr: $(tr '\r' '\n' <"${errfile}" 2>/dev/null | tail -n 3 | tr '\n' ' ')"
      return 1
    fi
    off=$((off + 2))
    sleep 0.2
  done
  wait "${pid}"
  rc=$?
  if (( rc == 0 )); then
    break
  fi
  if (( attempt < 2 )); then
    quelo_cl_log "verify $(basename "${node}"): tentativo ${attempt}/2 [${dflag:-senza flag}] FALLITO (rc=${rc}): $(tr '\r' '\n' <"${errfile}" 2>/dev/null | tail -n 2 | tr '\n' ' ')"
    if [[ -n "${disk}" ]]; then
      fout="$(blockdev --flushbufs "/dev/${disk}" 2>&1)"
      frc=$?
      quelo_cl_log "verify $(basename "${node}"): ritentativo — flushbufs /dev/${disk} rc=${frc}${fout:+ · ${fout}}"
      [[ -r "${node_stat}" ]] && phys0="$(awk '{print $3}' "${node_stat}" 2>/dev/null || true)"
    fi
    quelo_cl_log "verify $(basename "${node}"): nuovo tentativo 2/2 SENZA read-direct-io"
    t0="$(date +%s%3N 2>/dev/null || echo 0)"
    [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
    continue
  fi
  break
  done
  t1="$(date +%s%3N 2>/dev/null || echo 0)"
  [[ "${t1}" =~ ^[0-9]+$ ]] || t1=0
  dt_ms=$(( t1 - t0 ))
  (( dt_ms < 0 )) && dt_ms=0
  phys1=""
  [[ -n "${node_stat}" ]] && phys1="$(awk '{print $3}' "${node_stat}" 2>/dev/null || true)"
  if [[ "${phys0}" =~ ^[0-9]+$ && "${phys1}" =~ ^[0-9]+$ ]]; then
    phys_b=$(( (phys1 - phys0) * 512 ))
    (( phys_b < 0 )) && phys_b=0
  fi
  (( dt_ms > 0 && phys_b > 0 )) && mbps=$(( phys_b / 1048576 * 1000 / dt_ms ))
  got="$(awk 'NR==1{print $1}' "${sumfile}" 2>/dev/null || true)"
  quelo_cl_log "verify $(basename "${node}"): confronto contenuto atteso=${want} letto=${got:-?} fisico=${phys_b} byte · ${dt_ms} ms · ${mbps:-?} MB/s · rc=${rc}"
  # Log e stderr di partclone NEL BUNDLE, sempre (prima finivano in /tmp, persi).
  bundle="$(cat "${QUELO_DU_RUN_DIR:-/run/quelo-du}/log-session" 2>/dev/null || true)"
  if [[ -n "${bundle}" && -d "${bundle}" ]]; then
    mkdir -p "${bundle}/system/var-log" 2>/dev/null || true
    cp -f "${plog}" "${bundle}/system/var-log/partclone-$(basename "${node}").log" 2>/dev/null \
      || quelo_cl_log "verify $(basename "${node}"): copia log partclone nel bundle FALLITA"
    cp -f "${perr}" "${bundle}/system/var-log/partclone-$(basename "${node}").stderr" 2>/dev/null \
      || quelo_cl_log "verify $(basename "${node}"): copia stderr partclone nel bundle FALLITA"
  fi
  if (( rc != 0 )); then
    quelo_cl_log "verify $(basename "${node}"): confronto FALLITO rc=${rc}: $(tr '\r' '\n' <"${errfile}" 2>/dev/null | tail -n 2 | tr '\n' ' ')"
    return 1
  fi
  if (( phys_meas == 1 )) && (( want_b > 0 )); then
    pct_phys=$(( phys_b * 100 / want_b ))
    if (( pct_phys < 90 )); then
      quelo_cl_log "verify $(basename "${node}"): lettura NON fisica (${phys_b}/${want_b} byte dal disco, ${pct_phys}%) — verifica NON valida"
      return 1
    fi
  elif (( phys_meas == 0 )); then
    quelo_cl_log "verify $(basename "${node}"): lettura fisica NON misurabile (stat assente) — verifica senza prova disco"
  fi
  if [[ ! "${got}" =~ ^[0-9a-f]{64} ]]; then
    quelo_cl_log "verify $(basename "${node}"): hash del confronto non leggibile"
    return 1
  fi
  if [[ "${got}" == "${want}" ]]; then
    quelo_cl_log "verify $(basename "${node}"): CONTENUTO IDENTICO all'immagine"
    return 0
  fi
  quelo_cl_log "verify $(basename "${node}"): CONTENUTO DIVERSO dall'immagine"
  return 1
}

# Verifica post-ripristino: tabella partizioni + filesystem (sola lettura).
# La barra Controllo e' CUMULATIVA su tutti i fsck, come il check del
# salvataggio: un solo totale in byte (peso = dimensione partizione), massimo
# monotono, N/M reale, "in attesa" fino al primo controllo.
# $1=riga barra $2=disco. Ritorna 0 ok · 1 errori · 3 menu/ESC.
quelo_cl_verify_disk() {
  local row="$1" disk="$2"
  local node start size typ fstype label pttype rc err=0 k ck=0 verified=0 m=0 tot=0 w chk pct_q c_rc=0 tot_glob=0
  local want="" want_b=0 tot_w=0 pct_b=0
  local -a v_nodes=() v_fss=() v_w=() v_check=() v_want=() v_wantb=()
  k=0
  # Tabella PRIMA di verificare (il polling tasti legge stdin).
  while IFS='|' read -r node start size typ fstype label pttype; do
    [[ "${node}" =~ ^/dev/ ]] || continue
    k=$((k + 1))
    v_nodes+=("${node}")
    v_fss+=("${fstype}")
    w=0
    [[ "${size}" =~ ^[0-9]+$ ]] && w=$(( size * 512 ))
    chk=0
    case "$(quelo_part_fs_norm "${fstype}")" in
      ""|raw|part|disk) chk=0 ;;
      swap) chk=1; w=1048576; m=$((m + 1)); tot=$((tot + w)) ;;
      *) chk=1; m=$((m + 1)); tot=$((tot + w)) ;;
    esac
    want=""; want_b=0
    if [[ "${chk}" == "1" ]]; then
      want="${QUELO_CL_RST_EXPECT_IDX[${k}]:-}"
      want_b="${QUELO_CL_RST_WBYTES_IDX[${k}]:-0}"
      [[ "${want_b}" =~ ^[0-9]+$ ]] || want_b=0
      if [[ -n "${want}" ]] && (( want_b > 0 )); then
        tot_w=$(( tot_w + want_b ))
      else
        want=""; want_b=0
      fi
    fi
    v_want+=("${want}")
    v_wantb+=("${want_b}")
    v_w+=("${w}")
    v_check+=("${chk}")
  done < <(quelo_part_read_table "${disk}" 2>/dev/null)
  QUELO_CL_CHK_BASE=0; QUELO_CL_CHK_MAX=0; QUELO_CL_CHK_BASE_B=0
  if (( ${QUELO_CL_RST_CHK_TOTAL:-0} > 0 )); then
    tot_glob="${QUELO_CL_RST_CHK_TOTAL}"
  else
    tot_glob=$(( tot_w + ${QUELO_CL_RST_SHA_BYTES:-0} ))
  fi
  if (( tot_w > 0 )); then
    QUELO_CL_CHK_MODE="bytes"
    QUELO_CL_CHK_TOT="${tot_glob}"
    # S3: UNA barra sola per TUTTO il Controllo: parte dal lavoro
    # gia' fatto nella fase SHA raw (letture fisiche) e non torna mai indietro.
    if (( QUELO_CL_CHK_TOT > 0 )); then
      QUELO_CL_CHK_MAX=$(( ${QUELO_CL_RST_SHA_BYTES:-0} * 10000 / QUELO_CL_CHK_TOT ))
    fi
    quelo_cl_log "verify: confronto contenuto attivo — ${tot_w} byte scritti + ${QUELO_CL_RST_SHA_BYTES:-0} SHA raw = ${QUELO_CL_CHK_TOT} byte (barra unica, da $(( QUELO_CL_CHK_MAX / 100 ))%)"
  else
    QUELO_CL_CHK_MODE="pct"
    QUELO_CL_CHK_TOT="${tot}"
    quelo_cl_log "verify: hash di riferimento assenti — solo coerenza (barra a ${tot} byte di partizioni)"
    # Avviso IN PAGINA: senza base hash il livello 3 non si puo'
    # fare, quindi la pagina non deve poter dire TUTTO OK senza dichiararlo.
    quelo_cl_warn "Controllo: confronto con l'immagine non eseguito (hash di riferimento assenti) — solo coerenza"
  fi
  if sfdisk --verify "${disk}" >/dev/null 2>&1; then
    quelo_cl_log "verify ${disk}: tabella partizioni OK"
  else
    quelo_cl_log "verify ${disk}: tabella partizioni NON valida"
    err=1
  fi
  partprobe "${disk}" 2>/dev/null || true
  for ((k=0; k<${#v_nodes[@]}; k++)); do
    node="${v_nodes[$k]}"
    fstype="${v_fss[$k]}"
    if [[ "${v_check[$k]}" == "1" ]]; then
      ck=$((ck + 1))
      QUELO_CL_CHK_I="${ck}"; QUELO_CL_CHK_N="${m}"
      quelo_cl_log "verify: controllo ${ck}/${m} ${node} peso=${v_w[$k]}"
      QUELO_CL_CHK_FS_DRAW=1
      quelo_cl_verify_fs "${row}" "${node}" "${fstype}" "${v_w[$k]}"
      rc=$?
      QUELO_CL_CHK_FS_DRAW=0
    else
      QUELO_CL_CHK_FS_DRAW=1
      quelo_cl_verify_fs "${row}" "${node}" "${fstype}" 0
      rc=$?
      QUELO_CL_CHK_FS_DRAW=0
    fi
    case "${rc}" in
      0) quelo_cl_log "verify ${node}: filesystem OK"
         quelo_cl_status_set "$((k + 1))" "" OK "fsck OK"
         verified=$((verified + 1)) ;;
      1) quelo_cl_log "verify ${node}: filesystem NON OK"; quelo_cl_fail "$(quelo_fmt "${T_CL_F_FS:-Verifica @NODE@: filesystem NON OK.}" "NODE=$(basename "${node}")")"; err=1
         quelo_cl_status_set "$((k + 1))" "" ERRORE "fsck NON OK" ;;
      2) quelo_cl_log "verify ${node}: filesystem non verificabile"; quelo_cl_warn "$(basename "${node}"): filesystem non verificabile — verifica manuale consigliata"
         quelo_cl_status_set "$((k + 1))" "" AVVISI "filesystem non verificabile" ;;
      3) return 3 ;;
      4) :   # nessun filesystem: gia' loggato, non e' un avviso
         quelo_cl_status_set "$((k + 1))" "" OK "nessun filesystem" ;;
    esac
    # Log SEMPRE, per partizione: il confronto del contenuto e' stato eseguito
    # o no, e perche'. Senza queste righe il bundle taceva proprio quando il
    # confronto veniva saltato (e la pagina poteva dire TUTTO OK senza livello 3).
    if [[ "${v_check[$k]}" == "1" ]]; then
      if (( rc != 0 )); then
        quelo_cl_log "verify $(basename "${node}"): confronto contenuto NON eseguito (coerenza non OK, rc=${rc})"
      elif [[ -n "${v_want[$k]}" ]]; then
        quelo_cl_log "verify $(basename "${node}"): confronto contenuto ESEGUITO (atteso=${v_want[$k]} byte=${v_wantb[$k]})"
      else
        quelo_cl_log "verify $(basename "${node}"): confronto contenuto NON eseguito (hash di riferimento assente)"
      fi
    fi
    # COERENZA ok: ora si prova che i byte scritti siano IDENTICI all'immagine,
    # rileggendoli dal disco (solo blocchi usati) e confrontando lo SHA256.
    if (( rc == 0 )) && [[ -n "${v_want[$k]}" ]]; then
      quelo_cl_verify_content "${row}" "${node}" "${fstype}" "${v_want[$k]}" "${v_wantb[$k]}" "${QUELO_CL_CHK_BASE_B}"
      c_rc=$?
      case "${c_rc}" in
        0) quelo_cl_status_set "$((k + 1))" "" OK "contenuto identico" ;;
        1) quelo_cl_fail "$(quelo_fmt "${T_CL_F_CONTENT:-@NODE@: contenuto diverso dall immagine.}" "NODE=$(basename "${node}")")"
           quelo_cl_status_set "$((k + 1))" "" ERRORE "contenuto diverso"
           err=1 ;;
        3) return 3 ;;
        *) : ;;
      esac
      QUELO_CL_CHK_BASE_B=$(( QUELO_CL_CHK_BASE_B + v_wantb[$k] ))
      pct_b=0
      if (( QUELO_CL_CHK_TOT > 0 )); then
        pct_b=$(( QUELO_CL_CHK_BASE_B * 10000 / QUELO_CL_CHK_TOT ))
        (( pct_b > 9990 )) && pct_b=9990
      fi
      quelo_cl_chk_draw "${row}" "Controllo" "${pct_b}" \
        "${QUELO_CL_CHK_I}/${QUELO_CL_CHK_N} · $(basename "${node}") · confronto completato"
    fi
    if [[ "${v_check[$k]}" == "1" && "${QUELO_CL_CHK_MODE}" == "pct" ]]; then
      QUELO_CL_CHK_BASE=$(( QUELO_CL_CHK_BASE + v_w[$k] ))
      if (( QUELO_CL_CHK_TOT > 0 )); then
        pct_q=$(( QUELO_CL_CHK_BASE * 10000 / QUELO_CL_CHK_TOT ))
        (( pct_q > QUELO_CL_CHK_MAX )) && QUELO_CL_CHK_MAX="${pct_q}"
      fi
    fi
  done
  if (( err == 0 )); then
    quelo_cl_chk_draw "${row}" "Controllo" 10000 \
      "controllo completato · verificati ${verified}/${m}"
    quelo_cl_log "restore: controlli completati · verificati ${verified}/${m}"
    quelo_cl_log "verify ${disk}: verifica completata OK"
  else
    quelo_cl_log "verify ${disk}: verifica completata con ERRORI"
  fi
  QUELO_CL_CHK_TOT=0
  QUELO_CL_CHK_MODE="pct"
  QUELO_CL_CHK_BASE_B=0
  return "${err}"
}

# ---------------------------------------------------------------------------
# CONTROLLO del clone disco→disco — funzioni SEPARATE, solo per il CLONE.
# Perché separate: `quelo_cl_verify_disk`/`quelo_cl_verify_fs` le usa anche il
# RIPRISTINO e non si toccano.
# Qui la barra è VERA: avanza di 1/N a ogni partizione controllata e, dove il
# tool fornisce una percentuale (ext4 con `e2fsck -C 2`), avanza anche dentro
# la partizione. Per ntfs/fat/exfat/swap nessun tool dà una percentuale: il
# dettaglio lo dice («senza percentuale») e la barra avanza al completamento.
# ---------------------------------------------------------------------------

# $1=riga $2=nodo $3=fstype $4=base (0..10000) $5=peso (0..10000) $6=prefisso.
# Ritorna 0 ok · 1 NON ok · 2 non verificabile · 3 ESC/M · 4 nessun filesystem.
quelo_cl_verify_fs_parts() {
  local row="$1" node="$2" fstype="$3" base="${4:-0}" peso="${5:-10000}" pref="${6:-}"
  local norm pctfile pid nav pct pct_in rc off=0 fine
  [[ "${base}" =~ ^[0-9]+$ ]] || base=0
  [[ "${peso}" =~ ^[0-9]+$ ]] || peso=10000
  fine=$(( base + peso ))
  (( fine > 10000 )) && fine=10000
  norm="$(quelo_part_fs_norm "${fstype}")"
  case "${norm}" in
    ""|raw|part|disk)
      # Stesso testo della funzione del ripristino: i log restano confrontabili.
      quelo_cl_log "verify ${node}: nessun filesystem (${fstype:-vuoto}) — nulla da verificare"
      return 4
      ;;
  esac
  if [[ "${norm}" != "ext4" ]]; then
    # Nessun tool dà una percentuale: dentro la partizione barra indeterminata,
    # e nel dettaglio lo si scrive.
    ( quelo_part_fsck "${node}" "${fstype}" quelo-clone ) >/dev/null 2>&1 &
    pid=$!
    while kill -0 "${pid}" 2>/dev/null; do
      nav="$(quelo_bk_poll_key 2>/dev/null || true)"
      case "${nav}" in
        esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 3 ;;
      esac
      quelo_cl_progress_marquee "${row}" "Controllo" "${off}" \
        "${pref}Verifica filesystem $(basename "${node}") (${fstype:-?}) · senza percentuale" >/dev/null
      off=$((off + 2))
      sleep 0.1
    done
    wait "${pid}"
    rc=$?
    quelo_cl_progress "${row}" "Controllo" "${fine}" \
      "${pref}Verifica filesystem $(basename "${node}") (${fstype:-?}) · controllo completato" >/dev/null
    return "${rc}"
  fi
  pctfile="/tmp/quelo-clone-verify-parts.pct"
  : >"${pctfile}"
  ( e2fsck -fn -C 2 "${node}" </dev/null >/dev/null 2>>"${pctfile}" ) &
  pid=$!
  while kill -0 "${pid}" 2>/dev/null; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 3 ;;
    esac
    pct_in="$(quelo_cl_pct_c "$(quelo_cl_pct_any "${pctfile}")")"
    # Percentuale VERA dentro la partizione, riportata sulla sua fetta (${peso}).
    pct=$(( base + pct_in * peso / 10000 ))
    (( pct > fine )) && pct="${fine}"
    quelo_cl_progress "${row}" "Controllo" "${pct}" \
      "${pref}Verifica filesystem $(basename "${node}") (ext4) · $(quelo_bk_pct_fmt "${pct_in}")" >/dev/null
    sleep 0.2
  done
  wait "${pid}"
  rc=$?
  quelo_cl_progress "${row}" "Controllo" "${fine}" \
    "${pref}Verifica filesystem $(basename "${node}") (ext4) · controllo completato" >/dev/null
  (( rc <= 1 )) && return 0
  return 1
}

# Controllo del clone disco→disco: tabella partizioni + ogni filesystem, con la
# barra su base PARTIZIONI (1/N per partizione, % vera dentro l'ext4).
# $1=riga barra $2=disco. Ritorna 0 ok · 1 errori · 3 ESC/M.
quelo_cl_verify_disk_parts() {
  local row="$1" disk="$2"
  local node start size typ fstype label pttype rc err=0 k np base peso pref t0
  t0="$(quelo_cl_now_ms)"
  quelo_cl_progress "${row}" "Controllo" 0 "Verifica tabella partizioni..." >/dev/null
  if sfdisk --verify "${disk}" >/dev/null 2>&1; then
    quelo_cl_log "verify ${disk}: tabella partizioni OK"
  else
    quelo_cl_log "verify ${disk}: tabella partizioni NON valida"
    err=1
  fi
  partprobe "${disk}" 2>/dev/null || true
  # Lettura tabella PRIMA di verificare (il polling tasti legge stdin).
  local -a v_nodes=() v_fss=()
  while IFS='|' read -r node start size typ fstype label pttype; do
    [[ "${node}" =~ ^/dev/ ]] || continue
    v_nodes+=("${node}")
    v_fss+=("${fstype}")
  done < <(quelo_part_read_table "${disk}" 2>/dev/null)
  np=${#v_nodes[@]}
  (( np < 1 )) && np=1
  for ((k=0; k<${#v_nodes[@]}; k++)); do
    node="${v_nodes[$k]}"
    fstype="${v_fss[$k]}"
    base=$(( k * 10000 / np ))
    peso=$(( 10000 / np ))
    pref="$((k + 1))/${np} · "
    quelo_cl_verify_fs_parts "${row}" "${node}" "${fstype}" "${base}" "${peso}" "${pref}"
    rc=$?
    case "${rc}" in
      0) quelo_cl_log "verify ${node}: filesystem OK"
         quelo_cl_status_set "$((k + 1))" "" OK "fsck OK" ;;
      1) quelo_cl_log "verify ${node}: filesystem NON OK"
         quelo_cl_fail "$(quelo_fmt "${T_CL_F_FS:-Verifica @NODE@: filesystem NON OK.}" "NODE=$(basename "${node}")")"; err=1
         quelo_cl_status_set "$((k + 1))" "" ERRORE "fsck NON OK" ;;
      2) quelo_cl_log "verify ${node}: filesystem non verificabile"
         quelo_cl_warn "$(basename "${node}"): filesystem non verificabile — verifica manuale consigliata"
         quelo_cl_status_set "$((k + 1))" "" AVVISI "filesystem non verificabile" ;;
      3) return 3 ;;
      4) # nessun filesystem: gia' loggato, non e' un avviso
         quelo_cl_status_set "$((k + 1))" "" OK "nessun filesystem" ;;
    esac
  done
  if (( err == 0 )); then
    quelo_cl_progress "${row}" "Controllo" 10000 \
      "${np}/${np} partizioni · controllo completato · $(quelo_cl_ms "${t0}") ms" >/dev/null
    quelo_cl_log "verify ${disk}: verifica completata OK"
  else
    quelo_cl_progress "${row}" "Controllo" 10000 \
      "${np}/${np} partizioni · controllo terminato CON ERRORI · $(quelo_cl_ms "${t0}") ms" >/dev/null
    quelo_cl_log "verify ${disk}: verifica terminata con ERRORI"
  fi
  return "${err}"
}

# Ripristino completo immagine→disco (variante A). Usa le globali
# QUELO_CL_SRC (cartella immagine) e QUELO_CL_DST (disco destinazione).
# Ritorna: 0 ok · 1 errore o ESC · 3 menu.
quelo_cl_run_restore_impl() {
  local disk="${QUELO_CL_DST}" imgdir="${QUELO_CL_SRC}" r row_l row_d row_s row_k
  local node start size typ fstype label pttype file base fidx idx rc err=0 has_comp=0 compr part want got sz srcpart srcdisk nid kk nsha tot_sha pct_done
  local -a parts=() files=()

  quelo_cl_report_clear
  [[ -n "${disk}" && -n "${imgdir}" ]] || return 1

  # Log di job (per allegarlo alla mail in caso di errore).
  QUELO_CL_JOB_LOG="$(mktemp --suffix=.log /tmp/quelo-clone-log.XXXXXX 2>/dev/null)" || QUELO_CL_JOB_LOG=""
  if [[ -n "${QUELO_CL_JOB_LOG}" ]]; then
    {
      printf 'Quelo CLONE — immagine→disco — %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
      printf 'Immagine: %s\nDestinazione: %s\n\n' "${imgdir}" "${disk}"
    } >"${QUELO_CL_JOB_LOG}"
  fi

  if ! type -P partclone.restore >/dev/null 2>&1; then
    quelo_cl_log "restore: partclone non trovato (manca il pacchetto)"
    return 1
  fi
  [[ -f "${imgdir}/sfdisk.dump" ]] || {
    quelo_cl_log "restore: immagine non valida (manca sfdisk.dump)"
    return 1
  }

  # File immagine (per capire se serve la barra Decompressione).
  mapfile -t files < <(find "${imgdir}" -maxdepth 1 -type f -name 'partclone.*' -printf '%f\n' 2>/dev/null | sort)
  has_comp=0
  for f in "${files[@]}"; do
    [[ "${f}" == *.zst || "${f}" == *.gz ]] && { has_comp=1; break; }
  done
  QUELO_CL_RST_HAS_COMP="${has_comp}"

  # Totale Lettura = byte dei file immagine (per proviamo: ~132,13 GB).
  QUELO_CL_RST_TOT_BYTES=0
  for f in "${files[@]}"; do
    sz="$(stat -c %s "${imgdir}/${f}" 2>/dev/null || echo 0)"
    [[ "${sz}" =~ ^[0-9]+$ ]] && QUELO_CL_RST_TOT_BYTES=$(( QUELO_CL_RST_TOT_BYTES + sz ))
  done

  # Pesi della barra Scrittura: dimensione del file immagine di ogni partizione
  # (per i non compressi e' il dato esatto: i byte da scrivere). Serve alla
  # barra GLOBALE dei ripristini compressi: una sola 0->100, mai un 100 per
  # partizione.
  QUELO_CL_RST_W=()
  QUELO_CL_RST_W_TOTAL=0
  QUELO_CL_RST_W_DONE=0
  QUELO_CL_RST_W_I=0
  for f in "${files[@]}"; do
    base="${f%.zst}"; base="${base%.gz}"; fidx="${base##*.}"
    sz="$(stat -c %s "${imgdir}/${f}" 2>/dev/null || echo 0)"
    [[ "${sz}" =~ ^[0-9]+$ ]] || sz=0
    QUELO_CL_RST_W["${fidx}"]="${sz}"
    QUELO_CL_RST_W_TOTAL=$(( QUELO_CL_RST_W_TOTAL + sz ))
  done
  {
    printf 'restore: pesi scrittura (partizione=byte):'
    for f in "${files[@]}"; do
      base="${f%.zst}"; base="${base%.gz}"; fidx="${base##*.}"
      printf ' %s=%s' "${fidx}" "${QUELO_CL_RST_W[${fidx}]:-0}"
    done
    printf ' · totale=%s\n' "${QUELO_CL_RST_W_TOTAL}"
  } >/tmp/quelo-clone-rst-pesi.txt 2>/dev/null || true
  quelo_cl_log "restore: pesi scrittura$(for f in "${files[@]}"; do base="${f%.zst}"; base="${base%.gz}"; fidx="${base##*.}"; printf ' %s=%s' "${fidx}" "${QUELO_CL_RST_W[${fidx}]:-0}"; done) totale=${QUELO_CL_RST_W_TOTAL}"
  if (( QUELO_CL_RST_W_TOTAL == 0 )); then
    quelo_cl_log "restore: ATTENZIONE pesi scrittura a zero — la barra compressa torna per partizione (fallback)"
  fi

  # Compressione presente nell'immagine (per il log di avvio): zstd, gzip,
  # "zstd/gzip" se mista, "nessuna" se i file sono gia' decompressi.
  compr="nessuna"
  if [[ "${has_comp}" == "1" ]]; then
    compr="$(for f in "${files[@]}"; do
      case "${f}" in
        *.zst) printf 'zstd\n' ;;
        *.gz)  printf 'gzip\n' ;;
      esac
    done | sort -u | paste -sd/ -)"
    [[ -n "${compr}" ]] || compr="compressa"
  fi
  quelo_cl_log "restore ${disk}: avvio <- ${imgdir} (compressione: ${compr})"

  quelo_submenu_frame
  r="$(quelo_draw_header_block "CLONA DISCO — Immagine → Disco")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  row_d=0
  r=$((r + 1))
  row_l="${r}"
  r="$(quelo_cl_progress "${row_l}" "Lettura" 0 "Preparazione...")"
  r=$((r + 1))
  if [[ "${has_comp}" == "1" ]]; then
    row_d="${r}"
    r="$(quelo_cl_progress "${row_d}" "Decompressione" 0 "Preparazione...")"
    r=$((r + 1))
  fi
  row_s="${r}"
  r="$(quelo_cl_progress "${row_s}" "Scrittura" 0 "Preparazione...")"
  r=$((r + 1))
  row_k="${r}"
  r="$(quelo_cl_progress "${row_k}" "Controllo" 0 "in attesa...")"
  quelo_status_set_after_content "${r}"
  # Pagine di avanzamento: legenda con il solo [ESC] (niente [M]).
  quelo_put_legend "@nom@${T_CL_LEG_RUN:-[ESC] Annulla}"
  quelo_busy_stop
  quelo_work_start "STO LAVORANDO"
  # Barra Scrittura: si misurano i settori scritti sul DISCO (non df/mount).
  if quelo_cl_write_start "${disk}" 2>/dev/null; then
    quelo_cl_log "restore: scrittura disco=${QUELO_CL_W_DISK} settori0=${QUELO_CL_W_SECT0}"
  else
    quelo_cl_log "restore: scrittura non misurabile (disco ${disk})"
  fi

  # 1) Tabella partizioni.
  if ! sfdisk --force --wipe always "${disk}" <"${imgdir}/sfdisk.dump" >/dev/null 2>&1; then
    quelo_cl_log "restore ${disk}: scrittura tabella partizioni FALLITA"
    quelo_cl_fail "${T_CL_F_TABLE:-Scrittura tabella partizioni fallita.}"
    return 1
  fi
  quelo_cl_log "restore ${disk}: tabella partizioni OK"
  partprobe "${disk}" 2>/dev/null || true

  # 2) Dati delle partizioni (indice = posizione nell'immagine).
  mapfile -t parts < <(quelo_part_read_table "${disk}" 2>/dev/null)

  if ((${#parts[@]} == 0)); then
    quelo_cl_log "restore ${disk}: nessuna partizione rilevata dopo la tabella"
    quelo_cl_fail "${T_CL_F_NOPARTS:-Nessuna partizione rilevata dopo la tabella.}"
    return 1
  fi

  # Lettura immagine: disco sorgente + baseline dei settori PRIMA del loop
  # (il disco non e' ancora stato letto dalle partclone).
  QUELO_CL_RST_R_DISK=""
  QUELO_CL_RST_R_SECT0=0
  QUELO_CL_RST_PCT_MAX=0
  QUELO_CL_RST_W_PCT_MAX=0
  QUELO_CL_RST_RB_PREV=0
  QUELO_CL_RST_RB_T=0
  srcpart="$(findmnt -no SOURCE -T "${imgdir}" 2>/dev/null | head -1 || true)"
  if [[ "${srcpart}" == /dev/* ]]; then
    srcdisk="$(lsblk -no PKNAME "${srcpart}" 2>/dev/null | head -1 || true)"
    [[ -n "${srcdisk}" ]] || srcdisk="${srcpart#/dev/}"
    srcdisk="${srcdisk#/dev/}"
    if [[ -r "/sys/block/${srcdisk}/stat" ]]; then
      sz="$(quelo_bk_disk_rsect "${srcdisk}" 2>/dev/null || true)"
      if [[ "${sz}" =~ ^[0-9]+$ ]]; then
        QUELO_CL_RST_R_DISK="${srcdisk}"
        QUELO_CL_RST_R_SECT0="${sz}"
      fi
    fi
  fi
  if [[ -z "${QUELO_CL_RST_R_DISK}" ]]; then
    quelo_cl_log "restore: lettura immagine non misurabile (sorgente ${srcpart:-?})"
  else
    quelo_cl_log "restore: lettura disco=${QUELO_CL_RST_R_DISK} tot=${QUELO_CL_RST_TOT_BYTES} settori0=${QUELO_CL_RST_R_SECT0}"
  fi

  idx=0
  for part in "${parts[@]}"; do
    IFS='|' read -r node start size typ fstype label pttype <<<"${part}"
    [[ "${node}" =~ ^/dev/ ]] || continue
    idx=$((idx + 1))
    file=""
    for f in "${files[@]}"; do
      base="${f%.zst}"; base="${base%.gz}"
      fidx="${base##*.}"
      [[ "${fidx}" == "${idx}" ]] && { file="${f}"; break; }
    done
    if [[ -z "${file}" ]]; then
      quelo_cl_log "restore ${node}: file immagine per la partizione ${idx} non trovato"
      quelo_cl_fail "$(quelo_fmt "${T_CL_F_NOIMGFILE:-Partizione @NODE@: file immagine mancante.}" "NODE=${node}")"
      err=1
      continue
    fi
    QUELO_CL_RST_W_I="${QUELO_CL_RST_W[${idx}]:-0}"
    quelo_cl_log "restore ${node}: scrittura peso=${QUELO_CL_RST_W_I} (completato ${QUELO_CL_RST_W_DONE}/${QUELO_CL_RST_W_TOTAL}) file=${file}"
    quelo_cl_restore_part "${row_l}" "${row_d}" "${row_s}" "${node}" "${imgdir}/${file}" "${idx}" "$((${#parts[@]}))"
    rc=$?
    case "${rc}" in
      3) return 3 ;;
      1) quelo_cl_log "restore ${disk}: annullato dall'utente (ESC) alla partizione ${idx} (${node})"
         QUELO_CL_ABORTED=1; quelo_cl_fail "${T_CL_F_ABORT_REST:-Ripristino annullato (ESC): disco incompleto.}"
         return 1 ;;
      2) quelo_cl_fail "$(quelo_fmt "${T_CL_F_REST_PART:-Partizione @NODE@: ripristino fallito.}" "NODE=${node}")"; err=1; break ;;
    esac
    if (( rc == 0 )); then
      quelo_cl_status_set "${idx}" "${file}" OK ""
      QUELO_CL_RST_W_DONE=$(( QUELO_CL_RST_W_DONE + QUELO_CL_RST_W_I ))
      # Chiusura ESATTA del tratto: dentro la partizione la % di partclone e'
      # limitata al 95% del peso, quindi senza questo passo la barra globale
      # resterebbe indietro fino al primo campione della partizione dopo.
      if (( QUELO_CL_RST_W_TOTAL > 0 )); then
        pct_done=$(( QUELO_CL_RST_W_DONE * 10000 / QUELO_CL_RST_W_TOTAL ))
        (( pct_done > 9990 )) && pct_done=9990
        (( pct_done > QUELO_CL_RST_W_PCT_MAX )) && QUELO_CL_RST_W_PCT_MAX="${pct_done}"
        pct_done="${QUELO_CL_RST_W_PCT_MAX}"
        quelo_cl_progress "${row_s}" "Scrittura" "${pct_done}" "Partizione ${idx}/$((${#parts[@]})) completata" >/dev/null
      fi
      quelo_cl_log "restore: peso completato ${idx}/$((${#parts[@]})): ${QUELO_CL_RST_W_DONE}/${QUELO_CL_RST_W_TOTAL} — barra=${QUELO_CL_RST_W_PCT_MAX}"
      quelo_cl_log "restore: scritto dopo partizione ${idx}/$((${#parts[@]})) (${node}): $(quelo_cl_write_now 2>/dev/null || echo 0)"
    elif (( rc == 2 )); then
      quelo_cl_status_set "${idx}" "${file}" ERRORE "ripristino fallito"
    fi
  done

  # Lettura completata: 100% (solo se il giro non si e' fermato su un errore).
  if (( err == 0 )); then
    quelo_cl_progress "${row_l}" "Lettura" 10000 "letti $(quelo_cl_human_dec2 "${QUELO_CL_RST_TOT_BYTES}") · completata" 0 >/dev/null
    quelo_cl_log "restore: lettura completata (${QUELO_CL_RST_TOT_BYTES} byte)"
  fi

  # Flush della scrittura (la barra Scrittura sale davvero fino al 100%).
  if ((err == 0)); then
    quelo_cl_flush_write "${row_s}" cl
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    [[ "${rc}" -ne 0 ]] && { quelo_cl_fail "${T_CL_F_FLUSH:-Flush della scrittura fallito.}"; err=1; }
  fi
  if ((err == 0)); then
    if (( QUELO_CL_RST_HAS_COMP == 0 )); then
      quelo_cl_log "restore: scrittura completata (scritto=$(quelo_cl_write_now 2>/dev/null || echo 0) di ${QUELO_CL_RST_TOT_BYTES})"
    else
      quelo_cl_log "restore: scrittura completata (scritto=$(quelo_cl_write_now 2>/dev/null || echo 0) byte)"
    fi
  fi

  # Fase SHA delle partizioni raw: come il salvataggio, il conteggio va sulla
  # riga di stato (SHA256 raw: X di Y · sdcN) e STO LAVORANDO scende di 2
  # righe; la riga Controllo resta a 0 «in attesa».
  if ((err == 0)); then
    local -a sha_nodes=() sha_files=() sha_idxs=()
    nid=0
    for part in "${parts[@]}"; do
      IFS='|' read -r node start size typ fstype label pttype <<<"${part}"
      [[ "${node}" =~ ^/dev/ ]] || continue
      nid=$((nid + 1))
      file=""
      for f in "${files[@]}"; do
        base="${f%.zst}"; base="${base%.gz}"
        fidx="${base##*.}"
        [[ "${fidx}" == "${nid}" ]] && { file="${f}"; break; }
      done
      [[ "${file}" == partclone.dd.* ]] || continue
      sha_nodes+=("${node}"); sha_files+=("${file}"); sha_idxs+=("${nid}")
    done
    nsha=${#sha_nodes[@]}
    if (( nsha > 0 )); then
      tot_sha=0
      for node in "${sha_nodes[@]}"; do
        sz="$(blockdev --getsize64 "${node}" 2>/dev/null || echo 0)"
        [[ "${sz}" =~ ^[0-9]+$ ]] || sz=0
        tot_sha=$(( tot_sha + sz ))
      done
      QUELO_CL_SHA_TOT="${tot_sha}"; QUELO_CL_SHA_BASE=0; QUELO_CL_SHA_PHYS=0
      QUELO_CL_RST_SHA_BYTES="${tot_sha}"
      # B2: totale UNICO della barra Controllo = SHA raw + byte fs
      # scritti (gia' noti qui dal registro WBYTES_IDX). Se assente, fallback.
      local fsb=0 kfs=""
      for kfs in "${!QUELO_CL_RST_WBYTES_IDX[@]}"; do
        fsb=$(( fsb + ${QUELO_CL_RST_WBYTES_IDX[$kfs]:-0} ))
      done
      QUELO_CL_RST_FS_BYTES="${fsb}"
      if (( fsb > 0 )); then
        QUELO_CL_RST_CHK_TOTAL=$(( tot_sha + fsb ))
      else
        QUELO_CL_RST_CHK_TOTAL=0
      fi
      quelo_cl_log "sha256 raw: totale unico barra Controllo = ${tot_sha} SHA + ${fsb} fs = ${QUELO_CL_RST_CHK_TOTAL} byte"
      QUELO_CL_SHA_BAR_ON_CONTROLLO=1
      : >"${QUELO_DU_RUN_DIR:-/run/quelo-du}/sha-phys.parts" 2>/dev/null || true
      quelo_cl_log "sha256 raw: avvio (${nsha} partizioni, ${tot_sha} byte) · RAM $(awk '/^(MemTotal|MemAvailable|Cached):/{printf "%s=%dMB ", $1, $2/1024}' /proc/meminfo 2>/dev/null)"
      quelo_cl_sha_status_begin
      for ((kk=0; kk<nsha; kk++)); do
        node="${sha_nodes[$kk]}"; file="${sha_files[$kk]}"; nid="${sha_idxs[$kk]}"
        sz="$(blockdev --getsize64 "${node}" 2>/dev/null || echo 0)"
        [[ "${sz}" =~ ^[0-9]+$ ]] || sz=0
        want="$(quelo_cl_sum_lookup "${imgdir}" "${file}" || true)"
        if [[ -z "${want}" ]]; then
          quelo_cl_log "restore ${node}: SHA256 non disponibile per ${file} (immagine senza ${QUELO_CL_SUMS})"
          quelo_cl_warn "$(basename "${node}"): SHA256 non disponibile (immagine senza ${QUELO_CL_SUMS}) — contenuto raw non verificato"
          quelo_cl_status_set "${nid}" "${file}" AVVISI "SHA256 non disponibile"
          QUELO_CL_SHA_BASE=$(( QUELO_CL_SHA_BASE + sz ))
          continue
        fi
        got="$(quelo_cl_sha256_block "${row_k}" "${node}" "status")"
        rc=$?
        if (( rc == 3 )); then
          quelo_cl_sha_status_end
          QUELO_CL_SHA_TOT=0; QUELO_CL_SHA_BASE=0
          QUELO_CL_SHA_BAR_ON_CONTROLLO=0
          return 3
        fi
        QUELO_CL_SHA_BASE=$(( QUELO_CL_SHA_BASE + sz ))
        if (( rc == 0 )) && [[ "${got}" == "${want}" ]]; then
          quelo_cl_log "restore ${node}: SHA256 OK (${file})"
          quelo_cl_status_set "${nid}" "${file}" OK "SHA256 OK"
        else
          quelo_cl_log "restore ${node}: SHA256 DIVERSO (atteso ${want}, letto ${got:-?})"
          quelo_cl_fail "$(quelo_fmt "${T_CL_F_RAW:-@NODE@: contenuto raw diverso (SHA256).}" "NODE=$(basename "${node}")")"
          quelo_cl_status_set "${nid}" "${file}" ERRORE "SHA256 diverso"
          err=1
          break
        fi
      done
      quelo_cl_sha_status_end
      phys_sum="$(awk '{s+=$1} END{print s+0}' "${QUELO_DU_RUN_DIR:-/run/quelo-du}/sha-phys.parts" 2>/dev/null || true)"
      [[ "${phys_sum}" =~ ^[0-9]+$ ]] || phys_sum=0
      quelo_cl_log "sha256 raw: completato (${QUELO_CL_SHA_BASE}/${tot_sha} byte · letti fisicamente ${phys_sum} byte)"
      rm -f "${QUELO_DU_RUN_DIR:-/run/quelo-du}/sha-phys.parts" 2>/dev/null || true
      QUELO_CL_SHA_BAR_ON_CONTROLLO=0
      QUELO_CL_SHA_TOT=0; QUELO_CL_SHA_BASE=0
    fi
  fi

  # 3) Verifica post-ripristino (se richiesta).
  if ((err == 0)) && [[ "${QUELO_CL_CHECK}" == "1" ]]; then
    quelo_cl_verify_disk "${row_k}" "${disk}"
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    [[ "${rc}" -ne 0 ]] && err=1
  fi

  if ((err)); then
    quelo_cl_log "restore ${disk}: completato con ERRORI"
    return 1
  fi
  if [[ -n "${QUELO_CL_WARN}" ]]; then
    quelo_cl_log "restore ${disk}: OK con AVVISI (${idx} partizioni)"
    return 2
  fi
  quelo_cl_log "restore ${disk}: OK (${idx} partizioni)"
  return 0
}

# Wrapper pubblico: ferma la riga "STO LAVORANDO" su ogni uscita del ripristino.
quelo_cl_run_restore() {
  local rc
  quelo_cl_run_restore_impl "$@"
  rc=$?
  quelo_work_stop
  return "${rc}"
}

# ---------------------------------------------------------------------------
# CLONE DIRETTO (disco → disco) — motore REALE
# ---------------------------------------------------------------------------

# --- Barre del clone disco→disco ancorate ai BYTE REALI dei due dischi ---
# Lettura   = settori letti dal disco SORGENTE (/sys/block/<src>/stat, campo 3).
# Scrittura = settori scritti sul disco DESTINAZIONE (quelo_cl_write_now, campo 7).
# Totale    = somma dei byte da copiare (usati per partizione; per raw/swap la
#             dimensione della partizione).
# Le due barre valgono su TUTTO il clone: non si azzerano a ogni partizione e non
# tornano mai indietro (massimo memorizzato).
QUELO_CL_TOT_BYTES=0
QUELO_CL_R_DISK=""
QUELO_CL_R_SECT0=0
QUELO_CL_PCT_R_MAX=0
QUELO_CL_PCT_W_MAX=0
QUELO_CL_CUR_IDX=0
QUELO_CL_CUR_N=0
QUELO_CL_CUR_FS=""
QUELO_CL_ROW_R=0
QUELO_CL_ROW_W=0

# Byte letti dal disco sorgente dall'inizio del clone (vuoto se non misurabile).
quelo_cl_bytes_read() {
  local v
  [[ -n "${QUELO_CL_R_DISK}" ]] || return 1
  v="$(quelo_bk_disk_rsect "${QUELO_CL_R_DISK}" 2>/dev/null)" || return 1
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  (( v < QUELO_CL_R_SECT0 )) && return 1
  printf '%s' "$(( (v - QUELO_CL_R_SECT0) * 512 ))"
}

# Disegna le due barre del clone con i byte REALI. $1=1 → campione nel log.
quelo_cl_draw_dual() {
  local logit="${1:-0}" tot="${QUELO_CL_TOT_BYTES}" rb wb pr pw dr det1 det2 part rbr wbr
  local ok_r=1 ok_w=1
  [[ "${tot}" =~ ^[0-9]+$ ]] || tot=0
  if rb="$(quelo_cl_bytes_read 2>/dev/null)"; then :; else rb=""; ok_r=0; fi
  if wb="$(quelo_cl_write_now 2>/dev/null)"; then :; else wb=""; ok_w=0; fi
  [[ "${rb}" =~ ^[0-9]+$ ]] || { rb=0; ok_r=0; }
  [[ "${wb}" =~ ^[0-9]+$ ]] || { wb=0; ok_w=0; }
  # Il dato VERO serve al log; a schermo non si mostra mai "più del totale"
  # (partclone legge anche bitmap/metadati e può superare i byte utili stimati).
  rbr="${rb}"; wbr="${wb}"
  if (( tot > 0 )); then
    (( rb > tot )) && rb="${tot}"
    (( wb > tot )) && wb="${tot}"
  fi
  if (( ok_r )) && (( tot > 0 )); then pr=$(( rb * 10000 / tot )); else pr=0; fi
  if (( ok_w )) && (( tot > 0 )); then pw=$(( wb * 10000 / tot )); else pw=0; fi
  # Mai finta 100%: il 100 si disegna solo a disco fermo (quelo_cl_flush_clone).
  (( pr > 9990 )) && pr=9990
  (( pw > 9990 )) && pw=9990
  (( pr > QUELO_CL_PCT_R_MAX )) && QUELO_CL_PCT_R_MAX="${pr}"
  (( pw > QUELO_CL_PCT_W_MAX )) && QUELO_CL_PCT_W_MAX="${pw}"
  pr="${QUELO_CL_PCT_R_MAX}"; pw="${QUELO_CL_PCT_W_MAX}"
  dr=$(( rb - wb )); (( dr < 0 )) && dr=0
  part=""
  (( QUELO_CL_CUR_IDX > 0 )) && part=" · partizione ${QUELO_CL_CUR_IDX}/${QUELO_CL_CUR_N} ${QUELO_CL_CUR_FS}"
  # Se una misura non c'e', non si inventa un numero: lo si dice.
  if (( ok_r )); then
    det1="$(quelo_cl_human_dec2 "${rb}") di $(quelo_cl_human_dec2 "${tot}") ($(quelo_bk_pct_fmt "${pr}"))${part}"
  else
    det1="— di $(quelo_cl_human_dec2 "${tot}") · lettura non misurabile${part}"
  fi
  if (( ok_w )); then
    det2="$(quelo_cl_human_dec2 "${wb}") di $(quelo_cl_human_dec2 "${tot}") ($(quelo_bk_pct_fmt "${pw}")) · in coda $(quelo_cl_human_dec2 "${dr}")${part}"
  else
    det2="— di $(quelo_cl_human_dec2 "${tot}") · scrittura non misurabile${part}"
  fi
  quelo_cl_progress "${QUELO_CL_ROW_R}" "Lettura sorgente" "${pr}" "${det1}" 0 >/dev/null
  quelo_cl_progress "${QUELO_CL_ROW_W}" "Scrittura destinazione" "${pw}" "${det2}" 0 >/dev/null
  if [[ "${logit}" == "1" ]]; then
    quelo_cl_log "clone: campione letti=${rbr} scritti=${wbr} tot=${tot} pct_r=${pr} pct_w=${pw} misura_r=${ok_r} misura_w=${ok_w} part=${QUELO_CL_CUR_IDX}/${QUELO_CL_CUR_N}"
  fi
}

# Flush finale del clone disco→disco: la Scrittura continua a seguire i byte
# REALI finché il disco di destinazione non è fermo; il 100% si disegna SOLO a
# disco fermo. Se l'attesa scade, lo si dice (barra al 99,90%): mai finta 100%.
# $1=riga Lettura $2=riga Scrittura. 0 ok · 1 ESC · 3 menu.
quelo_cl_flush_clone() {
  local row1="$1" row2="$2" w prev="" stable=0 waited=0 nav tot det
  tot="${QUELO_CL_TOT_BYTES}"
  [[ "${tot}" =~ ^[0-9]+$ ]] || tot=0
  sync 2>/dev/null
  quelo_cl_log "clone: sync finale rc=$?"
  while :; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) return 1 ;;
    esac
    quelo_cl_draw_dual 1
    w="$(quelo_cl_write_now 2>/dev/null || true)"
    if [[ "${w}" =~ ^[0-9]+$ ]]; then
      if [[ "${w}" == "${prev}" ]]; then stable=$((stable + 1)); else stable=0; prev="${w}"; fi
    else
      stable=$((stable + 1))
    fi
    (( stable >= 4 )) && break
    (( waited >= 120 )) && { stable=0; break; }
    sleep 0.5
    waited=$((waited + 1))
  done
  w="$(quelo_cl_write_now 2>/dev/null)" || w=""
  [[ "${w}" =~ ^[0-9]+$ ]] || w=""
  det="$(quelo_cl_human_dec2 "${tot}") di $(quelo_cl_human_dec2 "${tot}")"
  quelo_cl_progress "${row1}" "Lettura sorgente" 10000 "${det} (100,00%) · lettura completata" 0 >/dev/null
  if [[ -z "${w}" ]]; then
    # Senza il metro reale non si dichiara "scrittura completata".
    quelo_cl_progress "${row2}" "Scrittura destinazione" 9990 \
      "— di $(quelo_cl_human_dec2 "${tot}") · scrittura non misurabile" 0 >/dev/null
    quelo_cl_log "clone: flush finale senza misura di scrittura"
  elif (( stable >= 4 )); then
    quelo_cl_progress "${row2}" "Scrittura destinazione" 10000 "${det} (100,00%) · scrittura completata" 0 >/dev/null
    quelo_cl_log "clone: flush finale completo (scritti ${w})"
  else
    quelo_cl_progress "${row2}" "Scrittura destinazione" 9990 \
      "$(quelo_cl_human_dec2 "${w}") di $(quelo_cl_human_dec2 "${tot}") · disco ancora occupato (attesa 60s scaduta)" 0 >/dev/null
    quelo_cl_log "clone: flush finale in TIMEOUT 60s (scritti ${w})"
  fi
  return 0
}

# Clona UNA partizione disco→disco con DUE barre live (lettura + scrittura).
# Metodo Clonezilla: solo blocchi usati, via pipe partclone.<fs> -c (lettura)
# | partclone.restore (scrittura). NIENTE dd raw (salvo fallback partclone.dd).
# $1=riga barra lettura $2=riga barra scrittura $3=sorgente $4=destinazione
# $5=binario partclone $6=fs normalizzato $7=idx $8=n.
# Ritorna: 0 ok · 1 ESC · 2 errore · 3 menu.
quelo_cl_clone_part() {
  local row1="$1" row2="$2" src="$3" dst="$4" pcl="$5" fs="$6" i="$7" n="$8"
  local pct1 pct2 pid nav rc samp=0
  pct1="/tmp/quelo-clone-read.pct"
  pct2="/tmp/quelo-clone-write.pct"
  : >"${pct1}"; : >"${pct2}"
  # Barre su TUTTO il clone: la partizione in corso è solo un dettaglio del testo.
  QUELO_CL_CUR_IDX="${i}"; QUELO_CL_CUR_N="${n}"; QUELO_CL_CUR_FS="${fs}"
  QUELO_CL_ROW_R="${row1}"; QUELO_CL_ROW_W="${row2}"
  if [[ "${pcl}" == "partclone.dd" ]]; then
    # partclone.dd è un clonatore RAW: device-to-device diretto.
    ( partclone.dd -s "${src}" -o "${dst}" 2>>"${pct1}" ) >/dev/null 2>&1 &
  else
    ( set -o pipefail; "${pcl}" -c -s "${src}" -o - 2>>"${pct1}" | partclone.restore -s - -o "${dst}" 2>>"${pct2}" ) >/dev/null 2>&1 &
  fi
  pid=$!
  while kill -0 "${pid}" 2>/dev/null; do
    nav="$(quelo_bk_poll_key 2>/dev/null || true)"
    case "${nav}" in
      esc) quelo_bk_stop_job_pid "${pid}"; wait "${pid}" 2>/dev/null || true; return 1 ;;
    esac
    # Barre sui byte REALI dei due dischi; un campione nel log ogni ~2 s.
    if (( samp == 0 )); then quelo_cl_draw_dual 1; else quelo_cl_draw_dual 0; fi
    samp=$(( (samp + 1) % 10 ))
    sleep 0.2
  done
  wait "${pid}"
  rc=$?
  if ((rc != 0)); then
    quelo_cl_log "clone ${src} -> ${dst}: FALLITO (rc=${rc}): $(tr '\r' '\n' <"${pct1}" 2>/dev/null | tail -n 4 | tr '\n' ' ')"
    return 2
  fi
  quelo_cl_log "clone ${src} -> ${dst}: OK"
  return 0
}

# Clone completo disco→disco (device-to-device). Usa le globali QUELO_CL_SRC
# (sorgente) e QUELO_CL_DST (destinazione). Metodo Clonezilla: sfdisk (tabella)
# + partclone.<fs> per partizione (solo blocchi usati). Se richiesto
# (QUELO_CL_CHECK=1) verifica la destinazione (sfdisk --verify + fsck).
# Ritorna: 0 ok · 1 errore o ESC · 3 menu.
quelo_cl_run_clone_impl() {
  local src="${QUELO_CL_SRC}" dst="${QUELO_CL_DST}" r row1 row2
  local node start size typ fstype label pttype pcl fs dnode idx nparts rc err=0 tmpdump
  local v k u psz tot=0
  local -a src_nodes=() src_fs=() dst_nodes=()

  quelo_cl_report_clear
  [[ -n "${src}" && -n "${dst}" ]] || return 1

  # Log di job (per allegarlo alla mail in caso di errore).
  QUELO_CL_JOB_LOG="$(mktemp --suffix=.log /tmp/quelo-clone-log.XXXXXX 2>/dev/null)" || QUELO_CL_JOB_LOG=""
  if [[ -n "${QUELO_CL_JOB_LOG}" ]]; then
    {
      printf 'Quelo CLONE — disco→disco — %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
      printf 'Sorgente: %s\nDestinazione: %s\n\n' "${src}" "${dst}"
    } >"${QUELO_CL_JOB_LOG}"
  fi

  if ! type -P partclone.restore >/dev/null 2>&1; then
    quelo_cl_log "clone: partclone non trovato (manca il pacchetto)"
    quelo_cl_fail "${T_CL_F_NOPARTCLONE:-partclone mancante: installa il pacchetto.}"
    return 1
  fi
  quelo_cl_log "clone ${src} -> ${dst}: avvio (disco->disco, solo blocchi usati)"
  # Misure reali delle due barre: byte scritti sul disco di destinazione e byte
  # letti dal disco sorgente. Baseline azzerate qui: valgono per TUTTO il clone.
  if ! quelo_cl_write_start "${dst}" 2>/dev/null; then
    # Mai un fallimento silenzioso. Senza /sys/block/<disco>/stat la
    # barra Scrittura non ha un metro reale e resta a zero (lo dice a schermo).
    quelo_cl_log "clone: scrittura non misurabile su ${dst} (nessun /sys/block/<disco>/stat)"
  fi
  QUELO_CL_TOT_BYTES=0; QUELO_CL_PCT_R_MAX=0; QUELO_CL_PCT_W_MAX=0
  QUELO_CL_CUR_IDX=0; QUELO_CL_CUR_N=0; QUELO_CL_CUR_FS=""
  QUELO_CL_R_DISK="${src#/dev/}"
  [[ -r "/sys/block/${QUELO_CL_R_DISK}/stat" ]] || QUELO_CL_R_DISK=""
  if [[ -n "${QUELO_CL_R_DISK}" ]]; then
    v="$(quelo_bk_disk_rsect "${QUELO_CL_R_DISK}" 2>/dev/null || true)"
    if [[ "${v}" =~ ^[0-9]+$ ]]; then QUELO_CL_R_SECT0="${v}"; else QUELO_CL_R_DISK=""; fi
  fi
  [[ -n "${QUELO_CL_R_DISK}" ]] || quelo_cl_log "clone: lettura non misurabile su ${src} (nessun /sys/block)"

  quelo_submenu_frame
  r="$(quelo_draw_header_block "CLONA DISCO — Disco → Disco")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  # I due dischi in chiaro sopra le barre (solo il nome: sdb, sdc, nvme0n1).
  quelo_put_line_raw "${r}" "${C_HINT}" "   Sorgente:      ${src#/dev/}"
  r=$((r + 1))
  quelo_put_line_raw "${r}" "${C_HINT}" "   Destinazione:  ${dst#/dev/}"
  r=$((r + 1))
  r=$((r + 1))                      # riga vuota prima delle barre
  row1="${r}"
  r="$(quelo_cl_progress "${row1}" "Lettura sorgente" 0 "Preparazione...")"
  r=$((r + 1))                      # riga vuota fra le due barre
  row2="${r}"
  r="$(quelo_cl_progress "${row2}" "Scrittura destinazione" 0 "Preparazione...")"
  QUELO_CL_ROW_R="${row1}"; QUELO_CL_ROW_W="${row2}"
  # Riga di stato (Screenshot/input) DOPO l'ultima barra: con "${row1}" finiva
  # dentro la barra "Lettura sorgente" e "Screenshot…" cancellava la barra
  # (visto sulla macchina in disco→disco, unico modo con due barre una sotto l'altra).
  quelo_status_set_after_content "${r}"
  # Pagine di avanzamento: legenda con il solo [ESC] (niente [M]).
  quelo_put_legend "@nom@${T_CL_LEG_RUN:-[ESC] Annulla}"
  quelo_busy_stop
  quelo_work_start "STO LAVORANDO"

  # Partizioni sorgente.
  while IFS='|' read -r node start size typ fstype label pttype; do
    [[ "${node}" =~ ^/dev/ ]] || continue
    src_nodes+=("${node}")
    src_fs+=("${fstype}")
  done < <(quelo_part_read_table "${src}" 2>/dev/null)
  nparts=${#src_nodes[@]}
  # Totale da copiare per le due barre: byte USATI per partizione; per raw/swap
  # (filesystem non misurabile) la dimensione piena della partizione.
  for ((k=0; k<nparts; k++)); do
    u="$(quelo_part_fs_used "${src_nodes[$k]}" 2>/dev/null || true)"
    if [[ ! "${u}" =~ ^[0-9]+$ ]] || (( u <= 0 )); then
      psz="$(quelo_part_read_table "${src}" 2>/dev/null | awk -F'|' -v n="${src_nodes[$k]}" '$1==n{print $3; exit}')"
      u=0
      [[ "${psz}" =~ ^[0-9]+$ ]] && u=$(( psz * 512 ))
    fi
    tot=$(( tot + u ))
  done
  QUELO_CL_TOT_BYTES="${tot}"
  quelo_cl_log "clone: totale da copiare ${tot} byte su ${nparts} partizioni"
  quelo_cl_draw_dual 0

  if ((nparts == 0)); then
    # Disco senza tabella partizioni riconosciuta: fallback raw su tutto il disco.
    QUELO_CL_TOT_BYTES="$(blockdev --getsize64 "${src}" 2>/dev/null || echo 0)"
    [[ "${QUELO_CL_TOT_BYTES}" =~ ^[0-9]+$ ]] || QUELO_CL_TOT_BYTES=0
    quelo_cl_log "clone: totale raw ${QUELO_CL_TOT_BYTES} byte (${src})"
    quelo_cl_draw_dual 0
    quelo_cl_log "clone ${src}: nessuna partizione, fallback raw (partclone.dd)"
    quelo_cl_clone_part "${row1}" "${row2}" "${src}" "${dst}" "partclone.dd" "raw" 1 1
    rc=$?
    case "${rc}" in
      3) return 3 ;;
      1) quelo_cl_log "clone ${src} -> ${dst}: annullato dall'utente (ESC)"
         QUELO_CL_ABORTED=1; quelo_cl_fail "${T_CL_F_ABORT_CLONE:-Clone annullato (ESC): destinazione incompleta.}"
         return 1 ;;
      2) err=1 ;;
    esac
    if (( rc == 0 )); then
      quelo_cl_status_set 1 "" OK ""
    elif (( rc == 2 )); then
      quelo_cl_status_set 1 "" ERRORE "clonazione fallita"
    fi
  else
    # 1) Tabella partizioni: dump sorgente → restore destinazione.
    tmpdump="$(mktemp /tmp/quelo-clone-sfdisk.XXXXXX 2>/dev/null)"
    if [[ -z "${tmpdump}" ]]; then
      quelo_cl_log "clone: mktemp fallito"
      quelo_cl_fail "${T_CL_F_TMP:-Creazione del file temporaneo fallita.}"
      return 1
    fi
    if ! sfdisk --dump "${src}" >"${tmpdump}" 2>/dev/null; then
      quelo_cl_log "clone ${src}: dump tabella partizioni FALLITO"
      quelo_cl_fail "${T_CL_F_DUMP:-Dump della tabella partizioni fallito.}"
      rm -f "${tmpdump}" || true
      return 1
    fi
    if ! sfdisk --force --wipe always "${dst}" <"${tmpdump}" >/dev/null 2>&1; then
      quelo_cl_log "clone ${dst}: scrittura tabella partizioni FALLITA"
      quelo_cl_fail "${T_CL_F_TABLE:-Scrittura tabella partizioni fallita.}"
      rm -f "${tmpdump}" || true
      return 1
    fi
    rm -f "${tmpdump}" || true
    quelo_cl_log "clone: tabella partizioni copiata ${src} -> ${dst}"
    partprobe "${dst}" 2>/dev/null || true

    # 2) Mappa partizioni destinazione (stesso ordine, tabella identica).
    while IFS='|' read -r node start size typ fstype label pttype; do
      [[ "${node}" =~ ^/dev/ ]] || continue
      dst_nodes+=("${node}")
    done < <(quelo_part_read_table "${dst}" 2>/dev/null)

    if (( ${#dst_nodes[@]} != nparts )); then
      quelo_cl_log "clone: partizioni destinazione (${#dst_nodes[@]}) != sorgente (${nparts})"
      quelo_cl_fail "$(quelo_fmt "${T_CL_F_COUNT:-Partizioni: destinazione @D@, sorgente @S@.}" "D=${#dst_nodes[@]}" "S=${nparts}")"
      err=1
    else
      idx=0
      for ((k=0; k<nparts; k++)); do
        node="${src_nodes[$k]}"
        dnode="${dst_nodes[$k]}"
        fstype="${src_fs[$k]}"
        idx=$((k + 1))
        pcl="$(quelo_cl_fs_to_pcl "${fstype}")"
        fs="$(quelo_part_fs_norm "${fstype}")"
        quelo_cl_clone_part "${row1}" "${row2}" "${node}" "${dnode}" "${pcl}" "${fs}" "${idx}" "${nparts}"
        rc=$?
        case "${rc}" in
          3) return 3 ;;
          1) quelo_cl_log "clone ${src} -> ${dst}: annullato dall'utente (ESC) alla partizione ${idx} (${node})"
             QUELO_CL_ABORTED=1; quelo_cl_fail "${T_CL_F_ABORT_CLONE:-Clone annullato (ESC): destinazione incompleta.}"
             return 1 ;;
          2) quelo_cl_fail "$(quelo_fmt "${T_CL_F_CLONE_PART:-Partizione @NODE@: clonazione fallita.}" "NODE=${node}")"; err=1; break ;;
        esac
        if (( rc == 0 )); then
          quelo_cl_status_set "${idx}" "" OK ""
        elif (( rc == 2 )); then
          quelo_cl_status_set "${idx}" "" ERRORE "clonazione fallita"
        fi
      done
    fi
  fi

  # Flush finale: le barre seguono i byte reali finché la destinazione è ferma.
  if ((err == 0)); then
    quelo_cl_flush_clone "${row1}" "${row2}"
    rc=$?
    case "${rc}" in
      3) return 3 ;;
      1) quelo_cl_log "clone ${src} -> ${dst}: annullato dall'utente (ESC) durante la scrittura finale"
         QUELO_CL_ABORTED=1; quelo_cl_fail "${T_CL_F_ABORT_CLONE:-Clone annullato (ESC): destinazione incompleta.}"
         return 1 ;;
    esac
  fi

  # 3) Verifica post-clone (se richiesta).
  if ((err == 0)) && [[ "${QUELO_CL_CHECK}" == "1" ]]; then
    # Il controllo è in SOLA LETTURA: la barra Scrittura non serve più e va tolta
    # (righe: spazio vuoto + label + barra + dettaglio della Scrittura).
    for ((k = row1 + 3; k <= row1 + 6; k++)); do
      quelo_put_line_raw "${k}" "${C_RESET}" ""
    done
    quelo_cl_verify_disk_parts "${row1}" "${dst}"
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    [[ "${rc}" -ne 0 ]] && err=1
  fi

  if ((err)); then
    quelo_cl_log "clone ${src} -> ${dst}: completato con ERRORI"
    return 1
  fi
  if [[ -n "${QUELO_CL_WARN}" ]]; then
    quelo_cl_log "clone ${src} -> ${dst}: OK con AVVISI (${nparts} partizioni)"
    return 2
  fi
  quelo_cl_log "clone ${src} -> ${dst}: OK (${nparts} partizioni)"
  return 0
}

# Wrapper pubblico: ferma la riga "STO LAVORANDO" su ogni uscita del clone.
quelo_cl_run_clone() {
  local rc
  quelo_cl_run_clone_impl "$@"
  rc=$?
  quelo_work_stop
  return "${rc}"
}

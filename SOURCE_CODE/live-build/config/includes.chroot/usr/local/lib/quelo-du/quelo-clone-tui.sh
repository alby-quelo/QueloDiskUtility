# Quelo Disk Utility — TUI "CLONA DISCO". shellcheck shell=bash
#
# Motore REALE per le tre modalità, via quelo-clone-lib.sh (partclone chiamato
# da Quelo, mai copiato). Vedi quelo-clone.md (radice del repo) per il design.
#
# - disco→immagine:  sfdisk --dump + partclone.<fs> (solo blocchi usati),
#                     compressione zstd/gzip, controllo partclone.chkimg.
# - immagine→disco:   sfdisk restore + partclone.restore (pipe zstd/gzip),
#                     verifica sfdisk --verify + fsck.
# - disco→disco:      sfdisk + partclone device-to-device (solo blocchi usati),
#                     DUE barre (lettura + scrittura), verifica opzionale.
# Email di avviso a fine processo (facoltativa, best-effort).
#
# Barre di progresso: stessa larghezza della TUI "Partiziona"
# (quelo_menu_line_width), a blocchi █/░ su una sola printf.

# Stato della schermata (globale, come QUELO_RS_* in restore).
QUELO_CL_MODE=""            # disk2disk = disco→disco · di = disco→immagine · id = immagine→disco
QUELO_CL_SRC=""             # disco sorgente (/dev/sdb) o cartella immagine (id)
QUELO_CL_SRC_LBL=""         # etichetta breve sorgente (per il riepilogo)
QUELO_CL_DST=""             # disco destinazione (/dev/sdc) o mountpoint cartella (di)
QUELO_CL_DST_LBL=""         # etichetta breve destinazione
QUELO_CL_NAME=""            # nome immagine (solo di)
QUELO_CL_COMPR="3"          # 1=zstd  2=gzip  3=nessuna (default: nessuna)
QUELO_CL_CHECK="1"          # 1=Sì (verifica dopo salvataggio)  0=No (solo di)
QUELO_CL_MAIL_TO=""         # email per l'avviso a fine processo (vuoto = nessun avviso)
QUELO_CL_JOB_LOG=""         # percorso file di log del job clone (allegato in caso di errore)
QUELO_CL_MAIL_NOTE=""      # esito invio mail per la pagina finale ("Email inviata a: ..." / vuoto)
QUELO_CL_IMG_BYTES="0"      # impronta immagine (byte) per il ripristino (id)
QUELO_CL_DST_BYTES="0"      # dimensione disco destinazione (byte) per il ripristino
QUELO_CL_FIT_KEY=""         # cache del confronto impronta/disco (id)
QUELO_CL_EST_BYTES="0"      # byte necessari stimati (blocchi usati reali)
QUELO_CL_NEED_BYTES="0"     # spazio necessario stimato (compressione + margine, solo di)
QUELO_CL_EST_NPART="0"      # numero partizioni del sorgente
QUELO_CL_EST_HUMAN=""       # stima leggibile (con/senza zstd)
QUELO_CL_FREE_BYTES="0"     # spazio disponibile destinazione (di = cartella)
QUELO_CL_EST_KEY=""         # chiave cache byte usati (mode|src): se uguale, niente rimisura
QUELO_CL_EST_RAW_BYTES="0"  # byte di raw/swap: nell'immagine pesano quanto la partizione intera
QUELO_CL_SRC_DISK=""        # disco sorgente misurato alla scelta (/dev/sdc)
QUELO_CL_SRC_USED_FS="0"    # somma dei byte usati delle partizioni con filesystem
QUELO_CL_SRC_RAW_BYTES="0"  # somma delle dimensioni di raw/swap
QUELO_CL_SRC_UNMEASURED=""  # partizioni non misurabili (nessun numero inventato)
QUELO_CL_SRC_UNMEASURED_BYTES="0"  # somma delle dimensioni delle partizioni non lette
QUELO_CL_SRC_UNMEASURED_MAX="0"    # dimensione della piu' grande partizione non letta
QUELO_CL_SRC_EST_USED="0"          # base calcolo: usati noti + 75% delle non lette
QUELO_CL_SRC_EST_MAXPART="0"       # base temporaneo: max(usati noti, 75% della piu' grande non letta)
QUELO_CL_SRC_STATE="ok"      # ok | unmeasured | noread (disco assente o tabella illeggibile)
QUELO_CL_SRC_SPACE_BYTES="0" # spazio mostrato sotto Sorgente (dati reali + 1 GiB)
QUELO_CL_SRC_SPACE_HUMAN=""  # testo gia' formattato, sempre 2 decimali
QUELO_CL_SRC_MAXPART="0"    # partizione piu' grande con filesystem (decompressione del controllo)
QUELO_CL_SRC_NPART="0"      # numero di partizioni viste alla scelta
QUELO_CL_EST_PID=""         # PID del job di stima in background (P2)
QUELO_CL_EST_PENDING=0      # 1 = job avviato, risultato non ancora letto
QUELO_CL_EST_FILE=""        # file risultato del job (/run/quelo-du/clone-est.$$)
QUELO_CL_EST_DIR="/run/quelo-du"  # cartella del file di risultato (test: override)
QUELO_CL_EST_SEQ=0          # contatore job: file unici, nessuna corsa tra job vecchi/nuovi
QUELO_CL_FREE_KEY=""        # chiave cache spazio libero (mode|dst)
QUELO_CL_FREE_OK=0          # 1 = spazio libero misurato davvero (df riuscito)
C_ORANGE=$'\033[1;35m'      # arancio: slot 5 ridefinito da quelo_palette_partizioni
QUELO_CL_T0=0               # epoch di inizio del lavoro (per il report della mail)

# ---------------------------------------------------------------------------
# Diagnostica dei tempi — solo misura, nessun cambio di
# comportamento. Scrive nel journal con logger -t quelo-clone: finisce nel
# bundle QUELO-DATA (journal-full.txt) e dice DOVE vanno i minuti della
# pagina scelte (elenco dischi, etichette, stima). Regola del 4 ottobre:
# si misura sulla macchina, non si ipotizza.
# ---------------------------------------------------------------------------
quelo_cl_now_ms() {
  local n
  n="$(date +%s%3N 2>/dev/null || true)"
  if [[ "${n}" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "${n}"
  else
    printf '%s000\n' "$(date +%s 2>/dev/null || echo 0)"
  fi
}

# Millisecondi trascorsi da $1 (timestamp di quelo_cl_now_ms).
quelo_cl_ms() {
  local t0="${1:-0}" now
  now="$(quelo_cl_now_ms)"
  [[ "${t0}" =~ ^[0-9]+$ ]] || t0="${now}"
  (( now >= t0 )) || t0="${now}"
  printf '%s' "$(( now - t0 ))"
}

# Log di un tempo/evento della TUI CLONA. Best-effort: se logger non c'e',
# non deve rompere la schermata (non e' un comando che cambia stato).
quelo_cl_tlog() {
  logger -t quelo-clone "tui: $*" 2>/dev/null || true
}

# --- Parole dentro i dettagli delle barre ------------------------------------
# Il motore compone i dettagli con numeri, percentuali e puntini animati: il
# confronto a stringa intera o a template non basta. Qui si sostituiscono
# PAROLE INTERE da un elenco CHIUSO (T_CL_W_* in it.sh), e SOLO quando la lingua
# attiva non e' l'italiano: numeri, misure e nomi file restano identici.
QUELO_CL_W_PAIRS=()
QUELO_CL_W_READY=0

quelo_cl_tr_words_init() {
  local v
  QUELO_CL_W_PAIRS=()
  QUELO_CL_W_READY=1
  while IFS= read -r v; do
    [[ -n "${v}" ]] || continue
    QUELO_CL_W_PAIRS+=("${!v-}")
  done < <(compgen -A variable T_CL_W_ 2>/dev/null || true)
}

quelo_cl_tr_words() {
  local t="${1:-}" p
  [[ -n "${t}" ]] || { printf '%s' "${t}"; return 0; }
  [[ "${QUELO_LANG:-it}" == "it" ]] && { printf '%s' "${t}"; return 0; }
  (( QUELO_CL_W_READY )) || quelo_cl_tr_words_init
  t=" ${t} "
  for p in "${QUELO_CL_W_PAIRS[@]}"; do
    [[ -n "${p}" ]] || continue
    t="${t// ${p%%|*} / ${p#*|} }"
  done
  printf '%s' "${t:1:${#t}-2}"
}

# ---------------------------------------------------------------------------
# CAMPI DI TESTO IN LINEA (stesso metodo di QUELO-CONNECTION: niente editor
# separato). Si scrive direttamente sul campo evidenziato; Su/Giu' cambiano
# campo e il valore resta; Backspace cancella l'ultimo carattere.
# $1=name|mail (quale campo) · primo argomento di kind: mode:indice del campo.
# ---------------------------------------------------------------------------
quelo_cl_text_kind() {
  case "${1:-}:${2:-}" in
    di:3) printf '%s' name ;;
    di:6|disk2disk:4|id:4) printf '%s' mail ;;
  esac
}

quelo_cl_text_label() {
  case "${1:-}" in
    name) printf '%s' "${T_CL_F_NAME:-Nome immagine:  }" ;;
    mail) printf '%s' "${T_CL_F_MAIL:-Invia avvisi a:  }" ;;
  esac
}

quelo_cl_text_placeholder() {
  case "${1:-}" in
    name) printf '%s' "${T_CL_PH_TYPE:-[digita]}" ;;
    mail) printf '%s' "${T_CL_PH_NONE:-[nessuno]}" ;;
  esac
}

quelo_cl_text_get() {
  case "${1:-}" in
    name) printf '%s' "${QUELO_CL_NAME}" ;;
    mail) printf '%s' "${QUELO_CL_MAIL_TO}" ;;
  esac
}

quelo_cl_text_regex() {
  case "${1:-}" in
    name) printf '%s' '^[A-Za-z0-9._-]$' ;;
    mail) printf '%s' '^[A-Za-z0-9._@+-]$' ;;
  esac
}

quelo_cl_text_max() {
  # Spazio utile sulla riga del campo (prefisso " > [N]  " + etichetta): il
  # valore non supera la larghezza della TUI, cosi' resta tutto visibile.
  local what="${1:-}" idx="${2:-0}" p lbl width
  p=" > [${idx}]  "
  lbl="$(quelo_cl_text_label "${what}")"
  width="$(quelo_menu_line_width)"
  [[ "${width}" =~ ^[0-9]+$ ]] || width=60
  printf '%s' "$(( width - ${#p} - ${#lbl} ))"
}

quelo_cl_text_append() {
  local what="${1:-}" ch="${2:-}" idx="${3:-0}" cur max
  cur="$(quelo_cl_text_get "${what}")"
  max="$(quelo_cl_text_max "${what}" "${idx}")"
  (( max < 1 )) && max=1
  (( ${#cur} < max )) || return 0
  case "${what}" in
    name) QUELO_CL_NAME+="${ch}" ;;
    mail) QUELO_CL_MAIL_TO+="${ch}" ;;
  esac
}

quelo_cl_text_backspace() {
  case "${1:-}" in
    name) QUELO_CL_NAME="${QUELO_CL_NAME%?}" ;;
    mail) QUELO_CL_MAIL_TO="${QUELO_CL_MAIL_TO%?}" ;;
  esac
}

# Testo da mostrare per il campo: da evidenziato il valore (anche vuoto: il
# cursore sta in coda all'etichetta); non evidenziato il segnaposto se vuoto.
quelo_cl_text_display() {
  local what="${1:-}" sel="${2:-0}" idx="${3:-0}" lbl val
  lbl="$(quelo_cl_text_label "${what}")"
  val="$(quelo_cl_text_get "${what}")"
  if [[ "${sel}" == "${idx}" ]] || [[ -n "${val}" ]]; then
    printf '%s%s' "${lbl}" "${val}"
  else
    printf '%s%s' "${lbl}" "$(quelo_cl_text_placeholder "${what}")"
  fi
}

# Cursore in coda al valore del campo di testo evidenziato (riga/colonna TUI).
quelo_cl_text_cursor() {
  local mode="${1:-}" sel="${2:-0}" what row p lbl val col
  what="$(quelo_cl_text_kind "${mode}" "${sel}")"
  [[ -n "${what}" ]] || return 0
  row="${QUELO_CL_FIELD_ROW[${sel}]:-0}"
  [[ "${row}" =~ ^[0-9]+$ ]] && (( row > 0 )) || return 0
  p=" > [${sel}]  "
  lbl="$(quelo_cl_text_label "${what}")"
  val="$(quelo_cl_text_get "${what}")"
  col=$((MENU_COL + ${#p} + ${#lbl} + ${#val}))
  quelo_cup "${row}" "${col}"
}

# ---------------------------------------------------------------------------
# TRADUZIONE DEI MESSAGGI DEL MOTORE (solo visualizzazione).
# Il motore NON si tocca: produce testo italiano (stati, note, avvisi). Qui quel
# testo viene confrontato con l'indice T_CL_SRC_* del dizionario e si stampa la
# voce della lingua attiva (T_CL_TR_<stesso nome>). Testo non in indice: esce
# INVARIATO e si segnala una volta nel journal (tag quelo-i18n).
# Gira solo su stringhe gia' prodotte: non puo' influenzare il comando.
# ---------------------------------------------------------------------------
QUELO_CL_TR_SRC=()
QUELO_CL_TR_DST=()
QUELO_CL_TR_READY=0

# Costruisce l'indice una volta per guscio: dall'elenco delle variabili
# T_CL_SRC_* (gia' lette dal dizionario) al nome della voce tradotta.
quelo_cl_tr_init() {
  local v name
  QUELO_CL_TR_SRC=()
  QUELO_CL_TR_DST=()
  QUELO_CL_TR_READY=1
  while IFS= read -r v; do
    [[ -n "${v}" ]] || continue
    name="${v#T_CL_SRC_}"
    QUELO_CL_TR_SRC+=("${!v-}")
    QUELO_CL_TR_DST+=("T_CL_TR_${name}")
  done < <(compgen -A variable T_CL_SRC_ 2>/dev/null || true)
}

# Segnalazione UNA volta per testo (marcatore in /run): serve a trovare le voci
# mancanti nel bundle. Best-effort: se fallisce si perde solo la segnalazione.
quelo_cl_tr_miss() {
  local text="$1" dir="/run/quelo-du" tag h
  [[ -d "${dir}" ]] || return 0
  h="$(printf '%s' "${text}" | md5sum 2>/dev/null | cut -c1-12)"
  [[ -n "${h}" ]] || return 0
  tag="${dir}/i18n-miss.${h}"
  [[ -e "${tag}" ]] && return 0
  : >"${tag}" 2>/dev/null || return 0
  logger -t quelo-i18n -- "testo del motore non tradotto: ${text}" 2>/dev/null || true
}

# Traduce un testo del motore. Nessun match = stringa identica (fail-safe).
quelo_cl_tr() {
  local text="${1:-}" i k out pre suf cap
  [[ -n "${text}" ]] || { printf '%s' "${text}"; return 0; }
  (( QUELO_CL_TR_READY )) || quelo_cl_tr_init
  for i in "${!QUELO_CL_TR_SRC[@]}"; do
    [[ -n "${QUELO_CL_TR_SRC[i]}" ]] || continue
    if [[ "${text}" == "${QUELO_CL_TR_SRC[i]}" ]]; then
      k="${QUELO_CL_TR_DST[i]}"
      out="${!k-}"
      if [[ -n "${out}" ]]; then printf '%s' "${out}"; return 0; fi
      break
    fi
  done
  # Template con UNA parte variabile (@S@): prefisso + cattura + suffisso.
  # La parte catturata viene REINSERITA IDENTICA (nessun numero riformattato).
  # Due passate: prima i template con suffisso (piu' specifici), poi quelli
  # senza. Senza questo, "Partizione @S@" catturerebbe "Partizione 2/4 completata".
  local pass
  for pass in 1 0; do
    for i in "${!QUELO_CL_TR_SRC[@]}"; do
      [[ "${QUELO_CL_TR_SRC[i]}" == *"@S@"* ]] || continue
      pre="${QUELO_CL_TR_SRC[i]%%@S@*}"
      suf="${QUELO_CL_TR_SRC[i]#*@S@}"
      [[ "${suf}" == *"@S@"* ]] && continue    # due parti variabili: non gestito
      if (( pass == 1 )); then
        [[ -n "${suf}" ]] || continue
      else
        [[ -z "${suf}" ]] || continue
      fi
      [[ ${#text} -ge $(( ${#pre} + ${#suf} )) ]] || continue
      [[ "${text}" == "${pre}"*"${suf}" ]] || continue
      k="${QUELO_CL_TR_DST[i]}"
      out="${!k-}"
      [[ -n "${out}" ]] || continue
      cap="${text:${#pre}:$(( ${#text} - ${#pre} - ${#suf} ))}"
      printf '%s' "${out//@S@/${cap}}"
      return 0
    done
  done
  quelo_cl_tr_miss "${text}"
  printf '%s' "${text}"
}

# ---------------------------------------------------------------------------
# Lettura reale (sola lettura): dischi, etichette, stima, destinazioni.
# ---------------------------------------------------------------------------

# Etichetta disco per il selettore: "sdb  55,9G  ext4 ntfs fat32 exfat swap".
quelo_cl_disk_label() {
  local disk="$1" name size fss kind node s z fstype label t0
  t0="$(quelo_cl_now_ms)"
  name="${disk#/dev/}"
  size="$(lsblk -dno SIZE "${disk}" 2>/dev/null | head -1 || true)"
  fss=""
  while IFS='|' read -r kind node s z fstype label; do
    [[ "${kind}" == "part" ]] || continue
    [[ -n "${fstype}" ]] || fstype="raw"
    fss+=" ${fstype}"
  done < <(quelo_part_read_model "${disk}" 2>/dev/null)
  quelo_cl_tlog "label ${disk} $(quelo_cl_ms "${t0}")ms fs=${fss# }"
  printf '%s  %s %s' "${name}" "${size}" "${fss}"
}

# Riassunto disco per la pagina di esito: disco + partizioni con ESITO e NOTA
# (dal registro QUELO_CL_STATUS, per indice di partizione come lo scrive il
# motore). Se un esito non c'e' si mostra "-".
quelo_cl_disk_summary() {
  local disk="$1" node start size typ fstype label pttype sz total k=0 st note out cfile
  total="$(lsblk -dno SIZE "${disk}" 2>/dev/null | head -1 || true)"
  printf '  %s  %s\n' "${disk}" "${total}"
  printf '    %-8s  %-7s  %10s  %-8s  %s\n' "PART" "FS" "${T_CL_R_H_SIZE:-DIMENSIONE}" "${T_CL_R_H_RES:-ESITO}" "${T_CL_R_H_NOTE:-NOTA}"
  while IFS='|' read -r node start size typ fstype label pttype; do
    [[ "${node}" =~ ^/dev/ ]] || continue
    k=$((k + 1))
    [[ -n "${fstype}" ]] || fstype="raw"
    sz="$(quelo_part_human_bytes_dec $((size * 512)))"
    st=""; note=""
    if out="$(quelo_cl_status_get "${k}" 2>/dev/null)"; then
      IFS='|' read -r cfile st note <<<"${out}"
    fi
    [[ -n "${st}" ]] || st="-"
    # Stesso dato del motore, nella lingua attiva (solo visualizzazione).
    st="$(quelo_cl_tr "${st}")"
    if [[ -n "${note}" ]]; then note="$(quelo_cl_tr "${note}")"; fi
    printf '    %-8s  %-7s  %10s  %-8s  %s\n' "$(basename "${node}")" "${fstype}" "${sz}" "${st}" "${note}"
  done < <(quelo_part_read_table "${disk}" 2>/dev/null)
}

# Stima (reale): somma dei blocchi usati di ogni partizione + conteggio +
# MASSIMO per partizione (serve allo spazio extra della decompressione del
# controllo). Stampa "bytes|npart|maxpart". Le partizioni non misurabili
# contano comunque nel conteggio ma non aggiungono byte.
quelo_cl_estimate() {
  local disk="$1" tot=0 np=0 maxp=0 kind node s z fstype label u t0 tpart
  t0="$(quelo_cl_now_ms)"
  while IFS='|' read -r kind node s z fstype label; do
    [[ "${kind}" == "part" ]] || continue
    np=$((np + 1))
    tpart="$(quelo_cl_now_ms)"
    u="$(quelo_part_fs_used "${node}" 2>/dev/null || true)"
    quelo_cl_tlog "estimate ${disk} part ${node} fs=${fstype:-raw} $(quelo_cl_ms "${tpart}")ms used=${u:-0}"
    [[ "${u}" =~ ^[0-9]+$ ]] || continue
    tot=$((tot + u))
    (( u > maxp )) && maxp="${u}"
  done < <(quelo_part_read_model "${disk}" 2>/dev/null)
  quelo_cl_tlog "estimate ${disk} totale $(quelo_cl_ms "${t0}")ms bytes=${tot} npart=${np} maxpart=${maxp}"
  printf '%s|%s|%s\n' "${tot}" "${np}" "${maxp}"
}

# Misura della SORGENTE alla scelta del disco.
# Per ogni partizione: filesystem -> mount RO temporaneo + statvfs (~80-300 ms);
# raw/swap -> dimensione (blockdev, istantaneo). Se il mount non riesce si legge
# dagli indici del filesystem; se anche quello fallisce NON si inventa un numero:
# la partizione finisce in QUELO_CL_SRC_UNMEASURED.
# Niente `ntfsresize -i` (26 s misurati sul 77 GB): bastano gli indici.
# Memorizza QUELO_CL_SRC_* e rende questi numeri la stima del form (niente job).
# Byte leggibili con SEMPRE due decimali (virgola), senza togliere ",00".
# Solo per la riga sotto Sorgente: quelo_bk_human resta com'e' per le altre sezioni.
quelo_cl_human2() {
  local b="${1:-0}" out
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  if command -v numfmt >/dev/null 2>&1; then
    out="$(numfmt --to=iec --suffix=B --format=%.2f "${b}" 2>/dev/null || true)"
    if [[ -n "${out}" ]]; then
      printf '%s' "${out//./,}"
      return 0
    fi
  fi
  printf '%s B' "${b}"
}

quelo_cl_src_measure() {
  local disk="$1" kind node s z fstype label mp base bs blocks bfree size used rc
  local t0 tp tot_fs=0 raw_b=0 maxp=0 np=0 unmeasured="" unmeasured_b=0 unmeasured_max=0 est_unknown_max=0
  t0="$(quelo_cl_now_ms)"
  while IFS='|' read -r kind node s z fstype label; do
    [[ "${kind}" == "part" ]] || continue
    np=$((np + 1))
    tp="$(quelo_cl_now_ms)"
    size="$(blockdev --getsize64 "${node}" 2>/dev/null || echo 0)"
    [[ "${size}" =~ ^[0-9]+$ ]] || size=0
    if [[ -z "${fstype}" || "${fstype}" == "swap" ]]; then
      raw_b=$(( raw_b + size ))
      quelo_cl_log "src_measure ${node}: raw/swap -> dimensione ${size} byte ($(quelo_cl_ms "${tp}")ms)"
      continue
    fi
    mp="$(findmnt -no TARGET --source "${node}" 2>/dev/null | head -1 || true)"
    if [[ -z "${mp}" ]]; then
      base="/run/quelo-src/${node##*/}"
      mkdir -p "${base}" 2>/dev/null || true
      mount -o ro,noatime "${node}" "${base}" 2>/dev/null
      rc=$?
      quelo_cl_log "src_measure ${node}: mount ro rc=${rc} ${base} ($(quelo_cl_ms "${tp}")ms)"
      if (( rc == 0 )); then
        mp="${base}"
      else
        rmdir "${base}" 2>/dev/null || true
      fi
    fi
    used=""
    if [[ -n "${mp}" ]]; then
      read -r bs blocks bfree < <(stat -f -c '%S %b %f' "${mp}" 2>/dev/null || true)
      if [[ "${bs}" =~ ^[0-9]+$ && "${blocks}" =~ ^[0-9]+$ && "${bfree}" =~ ^[0-9]+$ ]] \
         && (( blocks >= bfree )); then
        used=$(( (blocks - bfree) * bs ))
      fi
      if [[ "${mp}" == /run/quelo-src/* ]]; then
        umount "${mp}" 2>/dev/null
        quelo_cl_log "src_measure ${node}: umount rc=$? ($(quelo_cl_ms "${tp}")ms)"
        rmdir "${mp}" 2>/dev/null || true
      fi
    fi
    if [[ -z "${used}" ]]; then
      # Secondo tentativo REALE, senza montare: indici del filesystem.
      used="$(quelo_part_fs_used "${node}" 2>/dev/null || true)"
      if [[ "${used}" =~ ^[0-9]+$ ]]; then
        quelo_cl_log "src_measure ${node}: ${fstype} letto dagli indici: usati=${used} byte ($(quelo_cl_ms "${tp}")ms)"
      else
        used=""
        unmeasured="${unmeasured} ${node}"
        unmeasured_b=$(( unmeasured_b + size ))
        (( size > unmeasured_max )) && unmeasured_max="${size}"
        quelo_cl_log "src_measure ${node}: ${fstype} NON misurabile (mount e indici): nessun byte inventato ($(quelo_cl_ms "${tp}")ms)"
      fi
    else
      quelo_cl_log "src_measure ${node}: ${fstype} usati=${used} byte ($(quelo_cl_ms "${tp}")ms)"
    fi
    if [[ -n "${used}" ]]; then
      tot_fs=$(( tot_fs + used ))
      (( used > maxp )) && maxp="${used}"
    fi
  done < <(quelo_part_read_model "${disk}" 2>/dev/null)
  QUELO_CL_SRC_DISK="${disk}"
  QUELO_CL_SRC_USED_FS="${tot_fs}"
  QUELO_CL_SRC_RAW_BYTES="${raw_b}"
  QUELO_CL_SRC_MAXPART="${maxp}"
  QUELO_CL_SRC_NPART="${np}"
  QUELO_CL_SRC_UNMEASURED="${unmeasured}"
  QUELO_CL_SRC_UNMEASURED_BYTES="${unmeasured_b}"
  QUELO_CL_SRC_UNMEASURED_MAX="${unmeasured_max}"
  QUELO_CL_SRC_EST_USED=$(( tot_fs + unmeasured_b * 75 / 100 ))
  QUELO_CL_SRC_EST_MAXPART="${maxp}"
  est_unknown_max=$(( unmeasured_max * 75 / 100 ))
  (( est_unknown_max > QUELO_CL_SRC_EST_MAXPART )) && QUELO_CL_SRC_EST_MAXPART="${est_unknown_max}"
  QUELO_CL_SRC_STATE="ok"
  if [[ ! -b "${disk}" ]]; then
    QUELO_CL_SRC_STATE="noread"
    QUELO_CL_SRC_SPACE_BYTES=0
    QUELO_CL_SRC_SPACE_HUMAN="${T_CL_NODISK:-disco non presente}"
  elif [[ -z "$(quelo_part_pttype "${disk}")" ]]; then
    QUELO_CL_SRC_STATE="noread"
    QUELO_CL_SRC_SPACE_BYTES=0
    QUELO_CL_SRC_SPACE_HUMAN="${T_CL_NOTABLE:-tabella partizioni non leggibile}"
  elif [[ -n "${unmeasured}" ]]; then
    QUELO_CL_SRC_STATE="unmeasured"
    QUELO_CL_SRC_SPACE_BYTES=0
    QUELO_CL_SRC_SPACE_HUMAN="$(quelo_fmt "${T_CL_NOUSED:-spazio dati usati non disponibili (@S@)}" "S=${unmeasured# }")"
  else
    QUELO_CL_SRC_SPACE_BYTES=$(( tot_fs + raw_b + 1073741824 ))
    QUELO_CL_SRC_SPACE_HUMAN="~$(quelo_cl_human2 "${QUELO_CL_SRC_SPACE_BYTES}")"
  fi
  # Il form usa QUESTI numeri: per il disco->immagine non serve il job in background.
  QUELO_CL_EST_BYTES="${tot_fs}"
  QUELO_CL_EST_NPART="${np}"
  QUELO_CL_EST_MAXPART="${maxp}"
  QUELO_CL_EST_RAW_BYTES="${raw_b}"
  QUELO_CL_EST_KEY="di|${disk}"
  quelo_cl_est_need di
  quelo_cl_log "src_measure ${disk}: OK usati_fs=${tot_fs} raw_swap=${raw_b} maxpart=${maxp} npart=${np} non_misurabili=${unmeasured:-nessuno} est_used=${QUELO_CL_SRC_EST_USED} est_temp=${QUELO_CL_SRC_EST_MAXPART} spazio=${QUELO_CL_SRC_SPACE_BYTES} totale=$(quelo_cl_ms "${t0}")ms"
}

# Mountpoint scrivibili (destinazione immagine): "path|free_bytes".
# Esclusi pseudo-filesystem, live e overlay-root (effimeri o di sistema).
quelo_cl_list_writable() {
  local mp opts fstype free line t0 n=0
  t0="$(quelo_cl_now_ms)"
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    mp="$(awk '{print $1}' <<<"${line}")"
    fstype="$(awk '{print $2}' <<<"${line}")"
    opts="$(awk '{print $3}' <<<"${line}")"
    case "${mp}" in
      /run/*|/proc/*|/sys/*|/dev/*|/lib/live/*|/run/live/*) continue ;;
    esac
    case "${fstype}" in
      overlay|tmpfs|squashfs|proc|sysfs|devtmpfs|devpts) continue ;;
    esac
    [[ "${opts}" == *"rw"* ]] || continue
    [[ -d "${mp}" && -w "${mp}" ]] || continue
    free="$(df -B1 --output=avail "${mp}" 2>/dev/null | tail -1 | tr -d '[:space:]' || true)"
    [[ "${free}" =~ ^[0-9]+$ ]] || free=0
    n=$((n + 1))
    printf '%s|%s\n' "${mp}" "${free}"
  done < <(findmnt -rn -o TARGET,FSTYPE,OPTIONS 2>/dev/null)
  quelo_cl_tlog "writable mounts=${n} $(quelo_cl_ms "${t0}")ms"
}

# Partizioni NON montate, montabili e non di sistema: "dev|fstype|size|label".
# Servono alla destinazione delle immagini: scegliendone una si monta (Fase 2).
# Esclusi: live, dischi di sistema, QUELO-DATA (già montata), swap/LUKS/LVM/RAID/
# zfs/squashfs (quelo_disks_fstype_mountable), device read-only, partizioni montate.
quelo_cl_list_unmounted_parts() {
  local line name fstype typ size lbl ro dev disk syslive n=0
  syslive=" $( { quelo_disks_live_disk 2>/dev/null
                 quelo_disks_system_disks 2>/dev/null; } | sort -u | tr '\n' ' ') "
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    name=""; fstype=""; typ=""; size=""; lbl=""; ro=""
    # Ancore con spazio: senza, TYPE="part" verrebbe trovato DENTRO FSTYPE="ntfs"
    # (bug preso dal test isolato: l'elenco usciva sempre vuoto).
    [[ "${line}" =~ (^|[[:space:]])NAME=\"([^\"]*)\" ]] && name="${BASH_REMATCH[2]}"
    [[ "${line}" =~ (^|[[:space:]])FSTYPE=\"([^\"]*)\" ]] && fstype="${BASH_REMATCH[2]}"
    [[ "${line}" =~ (^|[[:space:]])TYPE=\"([^\"]*)\" ]] && typ="${BASH_REMATCH[2]}"
    [[ "${line}" =~ (^|[[:space:]])SIZE=\"([^\"]*)\" ]] && size="${BASH_REMATCH[2]}"
    [[ "${line}" =~ (^|[[:space:]])LABEL=\"([^\"]*)\" ]] && lbl="${BASH_REMATCH[2]}"
    [[ "${line}" =~ (^|[[:space:]])RO=\"([^\"]*)\" ]] && ro="${BASH_REMATCH[2]}"
    [[ "${typ}" == "part" ]] || continue
    [[ -n "${fstype}" ]] || continue
    [[ "${ro}" == "1" ]] && continue
    quelo_disks_fstype_mountable "${fstype}" || continue
    dev="/dev/${name}"
    [[ -n "$(findmnt -no TARGET "${dev}" 2>/dev/null)" ]] && continue
    disk="$(lsblk -ndno PKNAME "${dev}" 2>/dev/null | head -1)"
    [[ -n "${disk}" ]] || continue
    [[ "${syslive}" == *" ${disk} "* || "${syslive}" == *" /dev/${disk} "* ]] && continue
    n=$((n + 1))
    printf '%s|%s|%s|%s\n' "${dev}" "${fstype}" "${size}" "${lbl}"
  done < <(lsblk -Pno NAME,FSTYPE,TYPE,SIZE,LABEL,RO 2>/dev/null)
  quelo_cl_tlog "unmounted parts=${n}"
}

# Monta una partizione come destinazione immagini, in /media/quelo-<dev>.
# Stampa il punto di mount; su errore imposta QD_MOUNT_ERR (output del mount).
# Logga mkdir e mount (rc + output).
quelo_cl_mount_dest() {
  local dev="$1" fstype="$2" base mp k=2
  base="/media/quelo-${dev#/dev/}"
  mp="${base}"
  QD_MOUNT_ERR=""
  if mountpoint -q "${mp}" 2>/dev/null; then
    printf '%s' "${mp}"
    return 0
  fi
  while [[ -e "${mp}" || -L "${mp}" ]]; do
    mp="${base}-${k}"
    k=$((k + 1))
    (( k > 20 )) && break
  done
  mkdir -p /media 2>/dev/null || true
  if ! mkdir "${mp}" 2>/dev/null; then
    logger -t quelo-clone "mkdir ${mp} rc=1" 2>/dev/null || true
    QD_MOUNT_ERR="$(quelo_fmt "${T_CL_MKDIR_FAIL:-mkdir @S@ fallita}" "S=${mp}")"
    return 1
  fi
  logger -t quelo-clone "mkdir ${mp} rc=0" 2>/dev/null || true
  quelo_disks_mount_part "${dev}" "${fstype}" "${mp}"
  if (( $? != 0 )); then
    QD_MOUNT_ERR="${QD_MOUNT_OUT:-errore sconosciuto}"
    rmdir "${mp}" 2>/dev/null || true
    quelo_cl_log "mount dest ${dev} -> ${mp}: FALLITO (${QD_MOUNT_ERR})"
    return 1
  fi
  quelo_cl_log "mount dest ${dev} -> ${mp}: OK (${fstype})"
  printf '%s' "${mp}"
  return 0
}


# scrivibili. Stampa "path|free_bytes" del mount di appartenenza.
quelo_cl_find_images() {
  local entry mp free t0 n=0
  t0="$(quelo_cl_now_ms)"
  while IFS='|' read -r mp free; do
    [[ -n "${mp}" && -d "${mp}" ]] || continue
    while IFS= read -r entry; do
      [[ -n "${entry}" ]] || continue
      n=$((n + 1))
      printf '%s|%s\n' "${entry}" "${free}"
    done < <(find "${mp}" -maxdepth 2 -type f -name 'sfdisk.dump' -printf '%h\n' 2>/dev/null | sort -u)
  done < <(quelo_cl_list_writable)
  quelo_cl_tlog "find_images voci=${n} $(quelo_cl_ms "${t0}")ms"
}

# Impronta totale dell'immagine (byte): fine massima delle partizioni dalla
# sfdisk.dump. Serve a capire se il disco di destinazione è abbastanza grande.
quelo_cl_image_footprint() {
  local imgdir="$1" dump line start size end maxend=0 ssz=512
  dump="${imgdir}/sfdisk.dump"
  [[ -f "${dump}" ]] || { printf '0'; return 0; }
  while IFS= read -r line; do
    case "${line}" in
      sector-size:*) ssz="$(awk '{print $2}' <<<"${line}" 2>/dev/null)"; [[ "${ssz}" =~ ^[0-9]+$ ]] || ssz=512 ;;
      *start=*)
        start="$(sed -n 's/.*start=[[:space:]]*\([0-9][0-9]*\).*/\1/p' <<<"${line}")"
        size="$(sed -n 's/.*size=[[:space:]]*\([0-9][0-9]*\).*/\1/p' <<<"${line}")"
        [[ "${start}" =~ ^[0-9]+$ && "${size}" =~ ^[0-9]+$ ]] || continue
        end=$((start + size)); (( end > maxend )) && maxend=${end}
        ;;
    esac
  done <"${dump}"
  printf '%s' "$((maxend * ssz))"
}

# Aggiorna le globali di stima: i BYTE USATI dipendono solo da mode|src (misura
# lenta: ntfsresize/dumpe2fs per ogni partizione), mentre lo SPAZIO NECESSARIO
# dipende dalla compressione ed è un calcolo istantaneo. Tenerli separati evita
# di ri-misurare le partizioni a ogni cambio di "Compr.".
quelo_cl_est_need() {
  local mode="$1" used="${QUELO_CL_EST_BYTES:-0}" need lbl
  [[ "${used}" =~ ^[0-9]+$ ]] || used=0
  case "${mode}" in
    disk2disk)
      QUELO_CL_NEED_BYTES="0"
      QUELO_CL_EST_HUMAN="$(quelo_bk_human "${used}") ${T_CL_COMP_NONE:-(non compresso)}"
      ;;
    di)
      # Spazio necessario stimato: compressione + margine di sicurezza ~15-20%.
      case "${QUELO_CL_COMPR}" in
        1) need=$(( used * 7 / 10 + ${QUELO_CL_EST_RAW_BYTES:-0} )); lbl="zstd" ;;      # ~60% + margine → ~70%
        2) need=$(( used * 8 / 10 + ${QUELO_CL_EST_RAW_BYTES:-0} )); lbl="gzip" ;;      # ~70% + margine → ~80%
        *) need=$(( (used + ${QUELO_CL_EST_RAW_BYTES:-0}) * 103 / 100 + 1073741824 )); lbl="nessuna" ;;  # misurato +3,2% + 1 GiB
      esac
      QUELO_CL_NEED_BYTES="${need}"
      QUELO_CL_EST_HUMAN="~$(quelo_bk_human "${need}") (${lbl}, con margine)"
      ;;
    id)
      QUELO_CL_NEED_BYTES="0"
      QUELO_CL_EST_HUMAN="?"   # si ricava dall'immagine scelta
      ;;
  esac
}

# Avvia la misura dei byte usati in BACKGROUND: la pagina
# scelte non deve piu' bloccare la TUI per minuti su USB lenti. Un solo job
# alla volta; il risultato e' scritto in modo atomico in /run/quelo-du.
quelo_cl_estimate_start() {
  local mode="$1" src="${QUELO_CL_SRC}" key file
  (( QUELO_CL_EST_PENDING )) && return 1
  [[ -n "${src}" ]] || return 1
  [[ "${mode}" == "di" ]] || return 1
  mkdir -p "${QUELO_CL_EST_DIR}" 2>/dev/null || true
  key="${mode}|${src}"
  QUELO_CL_EST_SEQ=$(( QUELO_CL_EST_SEQ + 1 ))
  file="${QUELO_CL_EST_DIR}/clone-est.$$.${QUELO_CL_EST_SEQ}"
  rm -f "${file}" "${file}.part" "${file}.cancel" 2>/dev/null || true
  QUELO_CL_EST_FILE="${file}"
  QUELO_CL_EST_PENDING=1
  quelo_cl_tlog "est start ${key}"
  (
    set +m 2>/dev/null || true
    out="$(quelo_cl_estimate "${src}" 2>/dev/null || true)"
    # Form uscito nel frattempo (cancel): non lasciare risultati orfani.
    [[ -e "${file}.cancel" ]] && exit 0
    printf '%s\n%s\n' "${key}" "${out}" >"${file}.part" 2>/dev/null \
      && mv -f "${file}.part" "${file}" 2>/dev/null
  ) >/dev/null 2>&1 &
  QUELO_CL_EST_PID=$!
  disown "${QUELO_CL_EST_PID}" 2>/dev/null || true
  return 0
}

# Legge il risultato del job se pronto.
# Ritorna 0 = aggiornato · 1 = ancora in corso · 2 = risultato vecchio/fallito
# (il chiamante puo' riavviare la misura con quelo_cl_refresh_est).
quelo_cl_estimate_poll() {
  local mode="$1" key used np cur file maxp
  local -a lines=()
  (( QUELO_CL_EST_PENDING )) || return 1
  file="${QUELO_CL_EST_FILE:-}"
  [[ -n "${file}" ]] || return 1
  if [[ ! -s "${file}" ]]; then
    if [[ -n "${QUELO_CL_EST_PID:-}" ]] && kill -0 "${QUELO_CL_EST_PID}" 2>/dev/null; then
      return 1
    fi
    QUELO_CL_EST_PENDING=0; QUELO_CL_EST_PID=""
    quelo_cl_tlog "est poll: job terminato senza risultato"
    return 2
  fi
  mapfile -t lines <"${file}" 2>/dev/null || true
  rm -f "${file}" "${file}.part" 2>/dev/null || true
  QUELO_CL_EST_PENDING=0; QUELO_CL_EST_PID=""
  key="${lines[0]:-}"
  used="${lines[1]:-}"
  # Formato: bytes|npart|maxpart
  np="${used#*|}"; np="${np%%|*}"
  maxp="${used##*|}"
  used="${used%%|*}"
  cur="${mode}|${QUELO_CL_SRC}"
  if [[ "${key}" != "${cur}" ]]; then
    quelo_cl_tlog "est stale ${key} (atteso ${cur})"
    QUELO_CL_EST_MAXPART=0
    return 2
  fi
  [[ "${used}" =~ ^[0-9]+$ ]] || used=0
  [[ "${np}" =~ ^[0-9]+$ ]] || np=0
  [[ "${maxp}" =~ ^[0-9]+$ ]] || maxp=0
  QUELO_CL_EST_BYTES="${used}"; QUELO_CL_EST_NPART="${np}"; QUELO_CL_EST_MAXPART="${maxp}"; QUELO_CL_EST_KEY="${key}"
  quelo_cl_est_need "${mode}"
  quelo_cl_tlog "est done ${key} used=${used} npart=${np} maxpart=${maxp}"
  return 0
}

# Ferma il job (uscita dal form, cambio modalita', AVVIA): il job vede il file
# cancel e non scrive risultati orfani.
quelo_cl_estimate_stop() {
  local pid="${QUELO_CL_EST_PID:-}" file="${QUELO_CL_EST_FILE:-}"
  if [[ -n "${pid}" ]]; then
    [[ -n "${file}" ]] && : >"${file}.cancel" 2>/dev/null || true
    kill -TERM "${pid}" 2>/dev/null || true
  fi
  QUELO_CL_EST_PID=""; QUELO_CL_EST_PENDING=0
  [[ -n "${file}" ]] && rm -f "${file}" "${file}.part" 2>/dev/null || true
  QUELO_CL_EST_FILE=""
}

# Aggiorna la stima SENZA misurare: se i byte usati sono in cache (mode|src)
# ricalcola solo lo spazio necessario (istantaneo); altrimenti avvia il job in
# background e mostra "calcolo in corso...". Ritorna 0 = valore pronto,
# 1 = misura in corso (nessun blocco della TUI).
quelo_cl_refresh_est() {
  local mode="$1" key
  # disco->disco: la stima NON serve (nessun controllo spazio). Non leggere le
  # partizioni: era un costo inutile proprio nel percorso del lag (P2).
  if [[ "${mode}" == "disk2disk" ]]; then
    QUELO_CL_EST_BYTES="0"; QUELO_CL_EST_NPART="0"; QUELO_CL_EST_MAXPART="0"; QUELO_CL_NEED_BYTES="0"
    QUELO_CL_EST_HUMAN="${T_CL_COMP_NOTNEEDED:-non calcolato (non serve al clone)}"
    QUELO_CL_EST_KEY=""
    return 0
  fi
  key="${mode}|${QUELO_CL_SRC}"
  if [[ "${key}" == "${QUELO_CL_EST_KEY}" && -n "${QUELO_CL_EST_HUMAN}" ]]; then
    quelo_cl_est_need "${mode}"
    quelo_cl_tlog "est hit ${key}"
    return 0
  fi
  QUELO_CL_EST_BYTES="0"; QUELO_CL_EST_NPART="0"; QUELO_CL_NEED_BYTES="0"; QUELO_CL_EST_HUMAN="?"
  case "${mode}" in
    di)
      [[ -n "${QUELO_CL_SRC}" ]] || { quelo_cl_tlog "est skip: sorgente vuota"; return 0; }
      QUELO_CL_EST_HUMAN="calcolo in corso..."
      quelo_cl_estimate_start "${mode}" || true
      quelo_cl_tlog "est pending ${key}"
      return 1
      ;;
    id)
      QUELO_CL_EST_KEY="${key}"
      quelo_cl_est_need "${mode}"
      ;;
  esac
  return 0
}

# Spazio disponibile della destinazione (solo di = cartella). Cache come stima.
quelo_cl_refresh_free() {
  local key free t0
  key="${QUELO_CL_MODE}|${QUELO_CL_DST}"
  if [[ "${key}" == "${QUELO_CL_FREE_KEY}" ]]; then
    quelo_cl_tlog "free hit ${key}"
    return 0
  fi
  QUELO_CL_FREE_KEY="${key}"
  QUELO_CL_FREE_BYTES="0"
  QUELO_CL_FREE_OK=0
  [[ "${QUELO_CL_MODE}" == "di" && -n "${QUELO_CL_DST}" ]] || return 0
  t0="$(quelo_cl_now_ms)"
  free="$(df -B1 --output=avail "${QUELO_CL_DST}" 2>/dev/null | tail -1 | tr -d '[:space:]' || true)"
  if [[ "${free}" =~ ^[0-9]+$ ]]; then
    QUELO_CL_FREE_BYTES="${free}"
    QUELO_CL_FREE_OK=1
  fi
  quelo_cl_tlog "free ${key} $(quelo_cl_ms "${t0}")ms bytes=${QUELO_CL_FREE_BYTES}"
}

# Impronta immagine + dimensione disco destinazione (solo id = ripristino).
quelo_cl_refresh_fit() {
  local key
  key="${QUELO_CL_MODE}|${QUELO_CL_SRC}|${QUELO_CL_DST}"
  [[ "${key}" == "${QUELO_CL_FIT_KEY}" ]] && return 0
  QUELO_CL_FIT_KEY="${key}"
  QUELO_CL_IMG_BYTES="0"; QUELO_CL_DST_BYTES="0"; QUELO_CL_SRC_DISK_BYTES="0"
  case "${QUELO_CL_MODE}" in
    id)
      [[ -n "${QUELO_CL_SRC}" ]] && QUELO_CL_IMG_BYTES="$(quelo_cl_image_footprint "${QUELO_CL_SRC}")"
      ;;
    disk2disk)
      # Capacita dei due dischi: serve all avviso e al blocco quando la
      # destinazione e minore della sorgente (il clone non puo riuscire).
      [[ -n "${QUELO_CL_SRC}" ]] && QUELO_CL_SRC_DISK_BYTES="$(lsblk -bno SIZE "${QUELO_CL_SRC}" 2>/dev/null | head -1 | tr -d '[:space:]' || true)"
      ;;
    *) return 0 ;;
  esac
  [[ -n "${QUELO_CL_DST}" ]] && QUELO_CL_DST_BYTES="$(lsblk -bno SIZE "${QUELO_CL_DST}" 2>/dev/null | head -1 | tr -d '[:space:]' || true)"
  [[ "${QUELO_CL_IMG_BYTES}" =~ ^[0-9]+$ ]] || QUELO_CL_IMG_BYTES="0"
  [[ "${QUELO_CL_SRC_DISK_BYTES}" =~ ^[0-9]+$ ]] || QUELO_CL_SRC_DISK_BYTES="0"
  [[ "${QUELO_CL_DST_BYTES}" =~ ^[0-9]+$ ]] || QUELO_CL_DST_BYTES="0"
}

# ---------------------------------------------------------------------------
# Barra di progresso: larghezza = zona menu (stessa della TUI "Partiziona").
# ---------------------------------------------------------------------------

# $1=riga  $2=etichetta  $3=pct (centesimi 0-10000)  $4=dettaglio opzionale.
# $5=0: NON stampare la percentuale davanti al dettaglio (dettaglio che la
# contiene già, es. Lettura CLONA). Default 1 = comportamento storico.
# Stampa su stdout la prossima riga libera (come quelo_part_draw_bar).
quelo_cl_progress() {
  local row="$1" label="$2" pct="$3" detail="${4:-}" leadpct="${5:-1}"
  local width filled empty
  # Solo le PAROLE: etichetta e dettaglio passano dal traduttore. Geometria,
  # percentuale e caratteri della barra restano esattamente come sono.
  label="$(quelo_cl_tr "${label}")"
  if [[ -n "${detail}" ]]; then detail="$(quelo_cl_tr "${detail}")"; fi
  # Parole sciolte dentro i dettagli composti dal motore (solo parole intere).
  label="$(quelo_cl_tr_words "${label}")"
  if [[ -n "${detail}" ]]; then detail="$(quelo_cl_tr_words "${detail}")"; fi
  [[ "${pct}" =~ ^[0-9]+$ ]] || pct=0
  ((pct > 10000)) && pct=10000
  ((pct < 0)) && pct=0
  width="$(quelo_menu_line_width)"
  filled=$((pct * width / 10000))
  empty=$((width - filled))
  quelo_put_line_raw "${row}" "${C_TEXT}" " ${label}"
  row=$((row + 1))
  printf '\033[%s;%sH%s%s%s%s%s' \
    "${row}" "${MENU_COL}" \
    "${C_ERBA}" "$(quelo_part_rep "${filled}" '█')" \
    "${C_RESET}${C_BINARIO}" "$(quelo_part_rep "${empty}" '░')" \
    "${C_RESET}" >"${OUT}"
  row=$((row + 1))
  if [[ -n "${detail}" ]]; then
    if [[ "${leadpct}" == "0" ]]; then
      quelo_put_line_raw "${row}" "${C_HINT}" " ${detail}"
    else
      quelo_put_line_raw "${row}" "${C_HINT}" " $(quelo_bk_pct_fmt "${pct}")  ${detail}"
    fi
    row=$((row + 1))
  fi
  printf '%s\n' "${row}"
}

# Barra "indeterminata": un segmento pieno scorre dentro la barra (senza %).
# $1=riga $2=etichetta $3=offset(0..) $4=dettaglio. Ritorna la prossima riga libera.
quelo_cl_progress_marquee() {
  local row="$1" label="$2" off="$3" detail="${4:-}"
  local width seg i bar=""
  # Come sopra: solo etichetta e dettaglio, nessun tocco alla barra.
  label="$(quelo_cl_tr "${label}")"
  if [[ -n "${detail}" ]]; then detail="$(quelo_cl_tr "${detail}")"; fi
  label="$(quelo_cl_tr_words "${label}")"
  if [[ -n "${detail}" ]]; then detail="$(quelo_cl_tr_words "${detail}")"; fi
  width="$(quelo_menu_line_width)"
  seg=$((width / 4)); (( seg < 1 )) && seg=1
  [[ "${off}" =~ ^[0-9]+$ ]] || off=0
  off=$((off % width))
  for (( i=0; i<width; i++ )); do
    if (( (i - off + width) % width < seg )); then bar+='█'; else bar+='░'; fi
  done
  quelo_put_line_raw "${row}" "${C_TEXT}" " ${label}"
  row=$((row + 1))
  printf '\033[%s;%sH%s%s%s%s%s' \
    "${row}" "${MENU_COL}" \
    "${C_ERBA}" "${bar}" \
    "${C_RESET}${C_BINARIO}" "" \
    "${C_RESET}" >"${OUT}"
  row=$((row + 1))
  if [[ -n "${detail}" ]]; then
    quelo_put_line_raw "${row}" "${C_HINT}" "   ${detail}"
    row=$((row + 1))
  fi
  printf '%s\n' "${row}"
}

# ---------------------------------------------------------------------------
# Selettori (overlay list_pick) per sorgente / destinazione / immagine.
# Ritornano: 0 = valore impostato · 3 = menu · 2 = intro. (ESC = resta nel form)
# ---------------------------------------------------------------------------
quelo_cl_mode_title() {
  case "$1" in
    disk2disk) printf '%s' "${T_CL_MODE_D2D:-Disco → Disco}" ;;
    di)        printf '%s' "${T_CL_MODE_D2I:-Disco → Immagine}" ;;
    id)        printf '%s' "${T_CL_MODE_I2D:-Immagine → Disco}" ;;
  esac
}

quelo_cl_pick_disk() {
  local title="$1" live="$2" role="${3:-}" pick rc nav dest dsk t0 on_src=0
  local -a disks=() labels=()
  t0="$(quelo_cl_now_ms)"
  mapfile -t disks < <(quelo_part_list_disks "${live}" 2>/dev/null)
  quelo_cl_tlog "pick '${title}': list $(quelo_cl_ms "${t0}")ms dischi=${#disks[@]}"
  # Non si sceglie lo stesso disco dall altra parte:
  # la sorgente non compare fra le destinazioni e viceversa. Il controllo in
  # quelo_cl_validate resta come seconda barriera.
  local other=""
  local -a keep=()
  if [[ "${role}" == "src" ]]; then other="${QUELO_CL_DST}"; else other="${QUELO_CL_SRC}"; fi
  if [[ -n "${other}" ]]; then
    for dsk in "${disks[@]}"; do
      [[ "${dsk}" == "${other}" ]] && continue
      keep+=("${dsk}")
    done
    disks=("${keep[@]}")
  fi
  if ((${#disks[@]} == 0)); then
    if [[ -n "${other}" ]]; then
      quelo_pause_msg "${title}" "${T_CL_DISK_NONE_OTHER:-Nessun altro disco disponibile.}"
    else
      quelo_pause_msg "${title}" "${T_CL_DISK_NONE:-Nessun disco disponibile (solo il live).}"
    fi
    quelo_return_if_nav $? || return $?
    return 0
  fi
  for dsk in "${disks[@]}"; do
    labels+=("$(quelo_cl_disk_label "${dsk}")")
  done
  quelo_cl_tlog "pick '${title}': labels $(quelo_cl_ms "${t0}")ms"
  # I tasti premuti durante la lettura (lsblk/sfdisk possono essere lenti su
  # USB) non devono selezionare una voce appena il picker appare.
  quelo_tty_drain
  pick="$(quelo_tui_list_pick "${title}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" -- "${labels[@]}")"
  rc=$?
  nav="$(quelo_nav)"
  dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
  case "${dest}" in
    menu) return 3 ;;
    intro) return 2 ;;
    back) return 0 ;;   # ESC = resta nel form
  esac
  # Ruolo ESPLICITO ("src"/"dst"): il titolo e tradotto e non puo piu fare
  # da discriminante. Senza ruolo (chiamanti vecchi) resta il titolo.
  if [[ "${role}" == "src" ]]; then
    on_src=1
  elif [[ -z "${role}" ]]; then
    case "${title}" in *SORGENTE*|*IMMAGINE*) on_src=1 ;; esac
  fi
  if (( on_src )); then
    QUELO_CL_SRC="${disks[$((pick - 1))]}"
    QUELO_CL_SRC_LBL="$(quelo_cl_disk_label "${QUELO_CL_SRC}")"
  else
    QUELO_CL_DST="${disks[$((pick - 1))]}"
    QUELO_CL_DST_LBL="$(quelo_cl_disk_label "${QUELO_CL_DST}")"
  fi
  return 0
}

# Accorcia un percorso per la riga di stato: se è lungo mostra la coda.
quelo_cl_path_short() {
  local p="$1" max="${2:-90}" tail
  (( ${#p} <= max )) && { printf '%s' "${p}"; return 0; }
  tail="${p: -$((max - 1))}"
  [[ "${tail}" == */* ]] && tail="${tail#*/}"
  printf '…/%s' "${tail}"
}

# Browser delle cartelle DENTRO una destinazione già scelta (Fase 3).
# La prima voce conferma la cartella corrente, le altre sono le sottocartelle:
# Invio entra, ESC risale (e al livello iniziale torna all'elenco).
# $1 = percorso di partenza. $2 = "dest" (default) o "image".
# 0 = scelta · 1 = indietro · 3 = menu · 2 = intro.
quelo_cl_browse_dir() {
  local root="$1" role="${2:-dest}" cur="$1" pick rc nav dest i first browse_title
  local -a dirs=() entries=()
  if [[ "${role}" == "image" ]]; then
    first="${T_CL_BD_USE_IMG:-[ ✓ Usa questa cartella ]}"
    browse_title="${T_CL_BD_T_IMG:-CARTELLA DELL’IMMAGINE}"
  else
    first="${T_CL_BD_SAVE_HERE:-[ ✓ Salva in questa cartella ]}"
    browse_title="${T_CL_BD_T_DST:-CARTELLA DI DESTINAZIONE}"
  fi
  while true; do
    dirs=(); entries=("${first}")
    while IFS= read -r d; do
      [[ -n "${d}" ]] || continue
      dirs+=("${d}")
      entries+=("${d}/")
    done < <(find "${cur}" -mindepth 1 -maxdepth 1 -type d -not -name '.*' \
               -printf '%f\n' 2>/dev/null | sort)
    quelo_cl_tlog "browse ${cur}: sottocartelle=${#dirs[@]}"
    quelo_tty_drain
    pick="$(quelo_tui_list_pick "${browse_title}" \
      "$(quelo_cl_path_short "${cur}")" -- "${entries[@]}")"
    rc=$?
    nav="$(quelo_nav)"
    dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
    case "${dest}" in
      menu) return 3 ;;
      intro) return 2 ;;
      back)
        if [[ "${cur}" == "${root}" ]]; then return 1; fi
        cur="$(dirname "${cur}")"
        continue
        ;;
    esac
    if (( pick == 1 )); then
      if [[ "${role}" == "image" ]]; then
        if [[ ! -f "${cur}/sfdisk.dump" ]]; then
          quelo_cl_log "immagine rifiutata: ${cur} (manca sfdisk.dump)"
          quelo_pause_msg "${T_CL_T_PICK_IMG:-SCEGLI L’IMMAGINE}" \
            "${T_CL_BD_NOIMG_1:-Questa cartella non contiene un’immagine (manca sfdisk.dump).}"$'\n\n'\
            "${T_CL_BD_NOIMG_2:-Scegli la cartella giusta o torna indietro con ESC.}"
          rc=$?
          quelo_return_if_nav "${rc}" || return $?
          continue
        fi
        QUELO_CL_SRC="${cur}"
        QUELO_CL_SRC_LBL="$(quelo_cl_path_short "${cur}" 60)"
        quelo_cl_log "immagine scelta: ${cur}"
        return 0
      fi
      QUELO_CL_DST="${cur}"
      QUELO_CL_DST_LBL="$(quelo_cl_path_short "${cur}" 60)"
      quelo_cl_log "destinazione scelta: ${cur}"
      return 0
    fi
    i=$((pick - 2))
    (( i >= 0 && i < ${#dirs[@]} )) || continue
    [[ -d "${cur%/}/${dirs[$i]}" ]] || continue
    cur="${cur%/}/${dirs[$i]}"
  done
}

# 0 = l'oggetto (device o mountpoint) appartiene al DISCO SORGENTE scelto.
# Serve a non poter scegliere la sorgente come destinazione.
quelo_cl_on_src_disk() {
  local what="$1" dev base
  [[ -n "${what}" && -n "${QUELO_CL_SRC}" ]] || return 1
  if [[ "${what}" == /dev/* ]]; then
    dev="${what}"
  else
    dev="$(findmnt -no SOURCE -T "${what}" 2>/dev/null | head -1 || true)"
  fi
  [[ -n "${dev}" ]] || return 1
  [[ "${dev}" == "${QUELO_CL_SRC}" ]] && return 0
  base="$(lsblk -no PKNAME "${dev}" 2>/dev/null | head -1 || true)"
  if [[ -z "${base}" ]]; then
    base="${dev##*/}"
    base="${base%p[0-9]*}"
    base="${base%%[0-9]*}"
  fi
  [[ "/dev/${base}" == "${QUELO_CL_SRC}" ]]
}

quelo_cl_pick_folder() {
  local role="$1" pick rc nav dest t0 mp free dev fs sz lbl
  local -a entries=() vals=() kinds=() fss=()
  t0="$(quelo_cl_now_ms)"
  local title
  if [[ "${role}" == "image" ]]; then title="${T_CL_T_PICK_IMG:-SCEGLI L’IMMAGINE}"
  else title="${T_CL_T_PICK_DST:-SCEGLI LA DESTINAZIONE}"; fi
  while true; do
    entries=(); vals=(); kinds=(); fss=()
    if [[ "${role}" == "image" ]]; then
      # A) immagini gia' trovate (scorciatoia di sempre, nessuna regressione)
      while IFS='|' read -r mp free; do
        [[ -n "${mp}" ]] || continue
        vals+=("${mp}"); kinds+=("img"); fss+=("")
        entries+=("${mp}${T_CL_PF_IMG_FOUND:-   (immagine trovata)}")
      done < <(quelo_cl_find_images)
      # B) supporti montati scrivibili: si naviga nelle cartelle (come la destinazione)
      while IFS='|' read -r mp free; do
        [[ -n "${mp}" ]] || continue
        vals+=("${mp}"); kinds+=("mnt"); fss+=("")
        entries+=("$(quelo_fmt "${T_CL_PF_MOUNTED:-@P@   liberi @F@   [montato]}" "P=${mp}" "F=$(quelo_bk_human "${free}")")")
      done < <(quelo_cl_list_writable)
      # C) partizioni non montate: si montano alla selezione, poi si naviga
      while IFS='|' read -r dev fs sz lbl; do
        [[ -n "${dev}" ]] || continue
        vals+=("${dev}"); kinds+=("dev"); fss+=("${fs}")
        if [[ -n "${lbl}" ]]; then
          entries+=("$(quelo_fmt "${T_CL_PF_DEV_LBL:-@P@   @F@   @S@   @L@   [da montare]}" "P=${dev}" "F=${fs}" "S=${sz}" "L=${lbl}")")
        else
          entries+=("$(quelo_fmt "${T_CL_PF_DEV:-@P@   @F@   @S@   [da montare]}" "P=${dev}" "F=${fs}" "S=${sz}")")
        fi
      done < <(quelo_cl_list_unmounted_parts)
    else
      # 1) mountpoint scrivibili già montati (comportamento di sempre)
      while IFS='|' read -r mp free; do
        [[ -n "${mp}" ]] || continue
        if quelo_cl_on_src_disk "${mp}"; then
          quelo_cl_log "dest: esclusa ${mp} (disco sorgente ${QUELO_CL_SRC})"
          continue
        fi
        vals+=("${mp}"); kinds+=("mnt"); fss+=("")
        entries+=("$(quelo_fmt "${T_CL_PF_MOUNTED:-@P@   liberi @F@   [montato]}" "P=${mp}" "F=$(quelo_bk_human "${free}")")")
      done < <(quelo_cl_list_writable)
      # 2) partizioni NON montate, montabili, non di sistema: si montano
      #    scegliendole (Fase 2). Il punto di mount si vede nella riga Destinaz.
      while IFS='|' read -r dev fs sz lbl; do
        [[ -n "${dev}" ]] || continue
        if quelo_cl_on_src_disk "${dev}"; then
          quelo_cl_log "dest: esclusa ${dev} (disco sorgente ${QUELO_CL_SRC})"
          continue
        fi
        vals+=("${dev}"); kinds+=("dev"); fss+=("${fs}")
        if [[ -n "${lbl}" ]]; then
          entries+=("$(quelo_fmt "${T_CL_PF_DEV_LBL:-@P@   @F@   @S@   @L@   [da montare]}" "P=${dev}" "F=${fs}" "S=${sz}" "L=${lbl}")")
        else
          entries+=("$(quelo_fmt "${T_CL_PF_DEV:-@P@   @F@   @S@   [da montare]}" "P=${dev}" "F=${fs}" "S=${sz}")")
        fi
      done < <(quelo_cl_list_unmounted_parts)
    fi
    if ((${#vals[@]} == 0)); then
      quelo_cl_tlog "pick_folder ${role}: voci=0 $(quelo_cl_ms "${t0}")ms"
      if [[ "${role}" == "image" ]]; then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" \
          "${T_CL_PF_NONE_IMG:-Nessun disco disponibile o nessuna immagine trovata.}"
      else
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" \
          "${T_CL_PF_NONE_DST:-Nessuna destinazione scrivibile trovata (o nessuna immagine presente).}"
      fi
      quelo_return_if_nav $? || return $?
      return 0
    fi
    quelo_cl_tlog "pick_folder ${role}: voci=${#vals[@]} $(quelo_cl_ms "${t0}")ms"
    # Come per i dischi: scarta i tasti premuti durante la ricerca delle cartelle.
    quelo_tty_drain
    pick="$(quelo_tui_list_pick "${title}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" -- "${entries[@]}")"
    rc=$?
    nav="$(quelo_nav)"
    dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
    case "${dest}" in
      menu) return 3 ;;
      intro) return 2 ;;
      back) return 0 ;;   # ESC = resta nel form
    esac
    (( pick >= 1 && pick <= ${#vals[@]} )) || continue
    if [[ "${role}" == "image" && "${kinds[$((pick - 1))]}" == "img" ]]; then
      # Scorciatoia: cartella immagine gia' trovata (comportamento di sempre).
      QUELO_CL_SRC="${vals[$((pick - 1))]}"
      QUELO_CL_SRC_LBL="${QUELO_CL_SRC}"
      quelo_cl_log "immagine scelta: ${QUELO_CL_SRC}"
      return 0
    fi
    if [[ "${kinds[$((pick - 1))]}" == "mnt" ]]; then
      mp="${vals[$((pick - 1))]}"
    else
      # Voce da montare: mkdir + mount. Se fallisce si mostra l'errore del mount
      # e si torna all'elenco: nessun mount forzato.
      dev="${vals[$((pick - 1))]}"
      fs="${fss[$((pick - 1))]}"
      quelo_busy_start "$(quelo_fmt "${T_CL_BUSY_MOUNT:-Monto @P@}" "P=${dev}")"
      mp="$(quelo_cl_mount_dest "${dev}" "${fs}")"
      rc=$?
      quelo_busy_stop
      if (( rc != 0 )); then
        quelo_pause_msg "${T_CL_T_MOUNTFAIL:-MONTAGGIO FALLITO}" \
          "$(quelo_fmt "${T_CL_MNT_1:-Non riesco a montare @P@.}" "P=${dev}")"$'\n\n'\
          "${QD_MOUNT_ERR:-${T_CL_MNT_UNKNOWN:-errore sconosciuto}}"$'\n\n'\
          "${T_CL_MNT_2:-Scegli un’altra posizione.}"
        rc=$?
        quelo_return_if_nav "${rc}" || return $?
        continue
      fi
    fi
    # Fase 3: dentro il supporto si naviga e si sceglie la cartella
    # (destinazione immagine per di, cartella immagine per id).
    quelo_cl_browse_dir "${mp}" "${role}"
    rc=$?
    case "${rc}" in
      3) return 3 ;;
      2) return 2 ;;
      1) continue ;;   # ESC al primo livello: torna all'elenco destinazioni
    esac
    return 0
  done
}

# ---------------------------------------------------------------------------
# Attivazione campo (Invio): ritorna 0=resta nel form · 1=esci dal form
# (torna alla scelta modalità) · 3=menu · 2=intro.
# ---------------------------------------------------------------------------
quelo_cl_activate() {
  local mode="$1" sel="$2" live out rc severity mail_esito waited poll_rc fails pre_fail pre_msg pre_mp
  live="$(quelo_live_disk 2>/dev/null || true)"
  case "${mode}" in
    disk2disk)
      case "${sel}" in
        1) quelo_cl_pick_disk "${T_CL_T_SRC:-SORGENTE (leggi da)}" "${live}" src; rc=$? ;;
        2) quelo_cl_pick_disk "${T_CL_T_DST:-DESTINAZIONE (scrivi su)}" "${live}" dst; rc=$? ;;
        3)
          if [[ "${QUELO_CL_CHECK}" == "1" ]]; then QUELO_CL_CHECK="0"; else QUELO_CL_CHECK="1"; fi
          rc=0
          ;;
        4) rc=0 ;;   # Invia avvisi a: si scrive in linea nel form
        5) rc=99 ;;   # AVVIA
      esac
      ;;
    di)
      case "${sel}" in
        1)
          quelo_cl_pick_disk "${T_CL_T_SRC:-SORGENTE (leggi da)}" "${live}" src
          rc=$?
          # S2: appena scelto il disco sorgente si misurano le sue partizioni
          # (mount ro + statvfs, raw/swap dalla dimensione): ~0,3 s, e i numeri
          # sono pronti PRIMA che si arrivi alla compressione e ad AVVIA.
          if (( rc == 0 )) && [[ -n "${QUELO_CL_SRC}" ]]; then
            quelo_cl_src_measure "${QUELO_CL_SRC}"
          fi
          ;;
        2) quelo_cl_pick_folder "dest"; rc=$? ;;
        3) rc=0 ;;   # Nome immagine: si scrive in linea nel form
        4)
          if [[ "${QUELO_CL_COMPR}" == "1" ]]; then QUELO_CL_COMPR="2"
          elif [[ "${QUELO_CL_COMPR}" == "2" ]]; then QUELO_CL_COMPR="3"
          else QUELO_CL_COMPR="1"; fi
          rc=0
          ;;
        5)
          # NIENTE toggle su Invio: era la trappola (un Invio "per confermare"
          # spegneva il controllo senza dirlo). Il valore si cambia SOLO con
          # Sinistra/Destra, e le due opzioni restano sempre in vista sul campo.
          rc=0
          ;;
        6) rc=0 ;;   # Invia avvisi a: si scrive in linea nel form
        7) rc=99 ;;   # AVVIA
      esac
      ;;
    id)
      case "${sel}" in
        1) quelo_cl_pick_folder "image"; rc=$? ;;
        2)
          if [[ "${QUELO_CL_CHECK}" == "1" ]]; then QUELO_CL_CHECK="0"; else QUELO_CL_CHECK="1"; fi
          rc=0
          ;;
        3) quelo_cl_pick_disk "${T_CL_T_DST:-DESTINAZIONE (scrivi su)}" "${live}" dst; rc=$? ;;
        4) rc=0 ;;   # Invia avvisi a: si scrive in linea nel form
        5) rc=99 ;;   # AVVIA
      esac
      ;;
  esac
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${rc}" -eq 2 ]] && return 2
  # AVVIA (rc=99): validazione + conferma CLONA + motore (reale per disco→immagine).
  if [[ "${rc}" -eq 99 ]]; then
    # P2: il risultato della stima serve solo a disco->immagine (controllo
    # spazio). Se il job e' ancora in corso, attendi QUI con lo spinner: e'
    # l'unico punto in cui il blocco e' voluto. Per le altre modalita' il job
    # va fermato prima del motore, per non competere in I/O col clone.
    if [[ "${mode}" == "di" && -n "${QUELO_CL_SRC}" \
      && "${QUELO_CL_EST_KEY}" != "di|${QUELO_CL_SRC}" ]]; then
      waited=0
      fails=0
      quelo_busy_start "${T_CL_B_CALC:-Calcolo spazio}"
      while [[ "${QUELO_CL_EST_KEY}" != "di|${QUELO_CL_SRC}" ]] && (( waited < 1500 )); do
        poll_rc=0
        quelo_cl_estimate_poll "di" || poll_rc=$?
        if (( poll_rc == 2 )); then
          fails=$((fails + 1))
          (( fails >= 3 )) && break
          quelo_cl_refresh_est "di"
        elif (( poll_rc == 1 && QUELO_CL_EST_PENDING == 0 )); then
          quelo_cl_refresh_est "di"
        fi
        sleep 0.2
        waited=$((waited + 1))
      done
      quelo_busy_stop
      if [[ "${QUELO_CL_EST_KEY}" != "di|${QUELO_CL_SRC}" ]]; then
        # Niente errori silenziosi: la stima non e' arrivata, il controllo
        # spazio non puo' essere fatto. Si avvisa e si prosegue solo su Invio.
        quelo_cl_tlog "est wait di: TIMEOUT key=${QUELO_CL_EST_KEY} waited=${waited} fails=${fails}"
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" \
          "${T_CL_VAL_EST_LATE:-Stima spazio non completata: il controllo dello spazio libero verra’ saltato.}"
        quelo_return_if_nav $? || return $?
      fi
      quelo_cl_tlog "est wait di: key=${QUELO_CL_EST_KEY} waited=${waited}"
    fi
    quelo_cl_estimate_stop
    quelo_cl_validate "${mode}"
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    [[ "${rc}" -ne 0 ]] && return 0
    # P1 — PRE-VOLO, prima di far perdere un'ora: se il controllo è richiesto,
    # si verifica ADESSO che la destinazione sia montata e scrivibile e che i
    # tool del controllo esistano. Ogni esito va nel log, successo e fallimento
    # Se manca qualcosa NON si parte: si torna al form e lo si dice.
    if [[ "${mode}" == "di" && "${QUELO_CL_CHECK}" == "1" ]]; then
      pre_fail=0
      pre_msg=""
      if [[ ! -d "${QUELO_CL_DST}" ]]; then
        quelo_cl_log "pre-volo: destinazione ${QUELO_CL_DST} NON esiste"
        pre_fail=1
        pre_msg+="$(quelo_fmt "${T_CL_PRE_NODST:-La destinazione non esiste: @S@}" "S=${QUELO_CL_DST}")"$'\n'
      else
        pre_mp="$(findmnt -no TARGET -T "${QUELO_CL_DST}" 2>/dev/null || true)"
        if [[ -z "${pre_mp}" ]]; then
          quelo_cl_log "pre-volo: ${QUELO_CL_DST} NON risulta su un filesystem montato"
          pre_fail=1
          pre_msg+="$(quelo_fmt "${T_CL_PRE_NOMOUNT:-La destinazione non risulta montata: @S@}" "S=${QUELO_CL_DST}")"$'\n'
        else
          quelo_cl_log "pre-volo: destinazione ${QUELO_CL_DST} montata su ${pre_mp}"
        fi
        if [[ -w "${QUELO_CL_DST}" ]]; then
          quelo_cl_log "pre-volo: destinazione ${QUELO_CL_DST} scrivibile"
        else
          quelo_cl_log "pre-volo: destinazione ${QUELO_CL_DST} NON scrivibile"
          pre_fail=1
          pre_msg+="$(quelo_fmt "${T_CL_PRE_NOWRITE:-La destinazione non e scrivibile: @S@}" "S=${QUELO_CL_DST}")"$'\n'
        fi
      fi
      if type -P partclone.chkimg >/dev/null 2>&1; then
        quelo_cl_log "pre-volo: partclone.chkimg presente"
      else
        quelo_cl_log "pre-volo: partclone.chkimg NON trovato"
        pre_fail=1
        pre_msg+="${T_CL_PRE_NOCHKIMG:-Manca partclone.chkimg: il controllo non potrebbe girare.}"$'\n'
      fi
      case "${QUELO_CL_COMPR}" in
        1)
          if type -P zstd >/dev/null 2>&1; then
            quelo_cl_log "pre-volo: zstd presente"
          else
            quelo_cl_log "pre-volo: zstd NON trovato"
            pre_fail=1
            pre_msg+="${T_CL_PRE_NOZSTD:-Manca zstd: il controllo non potrebbe decomprimere.}"$'\n'
          fi
          ;;
        2)
          if type -P gzip >/dev/null 2>&1; then
            quelo_cl_log "pre-volo: gzip presente"
          else
            quelo_cl_log "pre-volo: gzip NON trovato"
            pre_fail=1
            pre_msg+="${T_CL_PRE_NOGZIP:-Manca gzip: il controllo non potrebbe decomprimere.}"$'\n'
          fi
          ;;
      esac
      if (( pre_fail )); then
        quelo_cl_log "pre-volo: NON si parte (controllo richiesto, pre-volo fallito)"
        quelo_cl_pause_msg "${T_CL_PRE_TITLE:-CONTROLLO NON POSSIBILE}" "${pre_msg}"$'\n'"${T_CL_PRE_1:-Il salvataggio non e’ stato avviato.}"$'\n'"${T_CL_PRE_2:-Sistema il problema, oppure imposta Controlla su No (Sinistra/Destra).}"
        quelo_return_if_nav $? || return $?
        return 0
      fi
      quelo_cl_log "pre-volo: OK (destinazione montata e scrivibile, tool presenti)"
    fi
    quelo_safety_confirm "${T_CL_T_CONFIRM:-CLONA DISCO}" "${T_CF_W_CLONE:-CLONA}"
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    [[ "${rc}" -eq 1 ]] && return 0
    # Inizio del lavoro: da qui parte il cronometro del report mail.
    QUELO_CL_T0="$(date +%s)"
    if [[ "${mode}" == "di" ]]; then
      quelo_cl_run_save
      rc=$?
      [[ "${rc}" -eq 3 ]] && return 3
      if [[ "${rc}" -eq 1 ]]; then
        # Salvataggio fallito/annullato: rosso, avvisa e resta nel form.
        quelo_cl_send_notify_mail "ERRORE"
        quelo_cl_show_result "CLONA DISCO — Disco → Immagine" "err" ""
        rc=$?
        [[ "${rc}" -eq 3 ]] && return 3
        return 0
      fi
      # Salvataggio riuscito (0 o 2): se richiesto, verifica l'immagine salvata.
      severity="ok"
      if [[ "${QUELO_CL_CHECK}" == "1" ]]; then
        quelo_cl_run_check
        rc=$?
        [[ "${rc}" -eq 3 ]] && return 3
        if [[ "${rc}" -eq 1 ]]; then
          quelo_cl_send_notify_mail "ERRORE"
          quelo_cl_show_result "CLONA DISCO — Disco → Immagine" "err" ""
          rc=$?
          [[ "${rc}" -eq 3 ]] && return 3
          return 0
        fi
        [[ -n "${QUELO_CL_WARN}" ]] && severity="warn"
      fi
      mail_esito="OK"
      [[ "${severity}" == "warn" ]] && mail_esito="AVVISI"
      quelo_cl_send_notify_mail "${mail_esito}"
      quelo_cl_show_result "CLONA DISCO — Disco → Immagine" "${severity}" "$(quelo_cl_disk_summary "${QUELO_CL_SRC}")"
      rc=$?
      [[ "${rc}" -eq 3 ]] && return 3
      [[ "${rc}" -eq 1 ]] && return 0
      return 1
    fi
    if [[ "${mode}" == "id" ]]; then
      quelo_cl_run_restore
      rc=$?
      [[ "${rc}" -eq 3 ]] && return 3
      if [[ "${rc}" -eq 1 ]]; then
        quelo_cl_send_notify_mail "ERRORE"
        quelo_cl_show_result "CLONA DISCO — Immagine → Disco" "err" ""
        rc=$?
        [[ "${rc}" -eq 3 ]] && return 3
        return 0
      fi
      severity="ok"
      [[ "${rc}" -eq 2 ]] && severity="warn"
      mail_esito="OK"
      [[ "${severity}" == "warn" ]] && mail_esito="AVVISI"
      quelo_cl_send_notify_mail "${mail_esito}"
      quelo_cl_show_result "CLONA DISCO — Immagine → Disco" "${severity}" "$(quelo_cl_disk_summary "${QUELO_CL_DST}")"
      rc=$?
      [[ "${rc}" -eq 3 ]] && return 3
      [[ "${rc}" -eq 1 ]] && return 0
      return 1
    fi
    quelo_cl_run_clone
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    if [[ "${rc}" -eq 1 ]]; then
      quelo_cl_send_notify_mail "ERRORE"
      quelo_cl_show_result "CLONA DISCO — Disco → Disco" "err" ""
      rc=$?
      [[ "${rc}" -eq 3 ]] && return 3
      return 0
    fi
    severity="ok"
    [[ "${rc}" -eq 2 ]] && severity="warn"
    mail_esito="OK"
    [[ "${severity}" == "warn" ]] && mail_esito="AVVISI"
    quelo_cl_send_notify_mail "${mail_esito}"
    quelo_cl_show_result "CLONA DISCO — Disco → Disco" "${severity}" "$(quelo_cl_disk_summary "${QUELO_CL_DST}")"
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    [[ "${rc}" -eq 1 ]] && return 0
    return 1
  fi
  return 0
}

# Pagina di esito finale (verde/giallo/rosso): corpo colorato riga per riga
# (niente wrap, spazi preservati come quelo_pause_msg) + attesa [Invio]/[ESC]/[M].
# $1=titolo $2=severità (ok|warn|err) $3=riassunto (per ok/warn).
# Ritorna il codice di navigazione di quelo_tui_pause: 0=Invio · 1=ESC · 3=M.
quelo_cl_show_result() {
  local title="$1" severity="$2" summary="$3"
  local color body detail r line limit drawn warn_tr wline
  # Annullamento voluto dall'utente (ESC): non e' un errore.
  if [[ "${severity}" == "err" && "${QUELO_CL_ABORTED:-0}" == "1" ]]; then
    severity="cancel"
  fi
  QUELO_CL_ABORTED=0   # consumato: un errore successivo non e' un annullamento
  case "${severity}" in
    ok)     color="${C_GREEN}" ;;
    warn)   color="${C_YELLOW}" ;;
    cancel) color="${C_YELLOW}" ;;
    err)    color="${C_ALARM}" ;;
    *)      color="${C_TEXT}" ;;
  esac
  case "${severity}" in
    ok)
      body="${T_CL_RES_OK:-TUTTO OK}

${summary}"
      ;;
    warn)
      # Gli avvisi arrivano dal motore: si traducono riga per riga (solo video).
      warn_tr=""
      while IFS= read -r wline; do
        warn_tr+="$(quelo_cl_tr "${wline}")"$'\n'
      done <<<"${QUELO_CL_WARN}"
      body="${T_CL_RES_WARN:-ESEGUITO con errori NON critici}

${summary}

${T_CL_RES_AVVISI:-Avvisi:}
${warn_tr}${T_CL_RES_FIX1:-Come risolvere manualmente: avvia il disco clonato e controlla}
${T_CL_RES_FIX2:-le partizioni segnalate (oppure esegui fsck/chkimg a mano).}"
      ;;
    cancel)
      detail="$(quelo_cl_tr "${QUELO_CL_FAIL:-${T_CL_RES_FAIL_DEF:-Processo interrotto.}}")"
      body="${T_CL_RES_CANCEL:-OPERAZIONE ANNULLATA}

${detail}"
      ;;
    err)
      detail="$(quelo_cl_tr "${QUELO_CL_FAIL:-${T_CL_RES_FAIL_DEF:-Processo interrotto o errore sconosciuto.}}")"
      body="${T_CL_RES_ERR:-ERRORI CRITICI / FALLIMENTO}

${detail}"
      ;;
  esac
  if [[ -n "${QUELO_CL_MAIL_NOTE}" ]]; then
    body+="

${QUELO_CL_MAIL_NOTE}"
  fi
  QUELO_GOTO_MAIN=0
  quelo_submenu_frame
  r="$(quelo_draw_header_block "${title}")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  limit="$(quelo_content_last_row)"
  drawn=0
  while IFS= read -r line; do
    ((r > limit)) && break
    quelo_put_line_raw "${r}" "${color}" "${line}"
    # Log COMPLETO della pagina: ogni riga DISEGNATA finisce nel bundle,
    # cosi' quello che si vede a schermo e' dimostrabile dal log.
    quelo_cl_log "esito pagina riga ${r}: ${line}"
    r=$((r + 1))
    drawn=$((drawn + 1))
  done <<<"${body}"
  quelo_cl_log "esito pagina: severity=${severity} righe disegnate=${drawn} limite=${limit}"
  quelo_status_set_after_content "${r}"
  quelo_tui_pause "${T_CL_PAUSE_CONT:-[Invio] continua}  ·  ${QUELO_NAV_LEGEND}"
}

# Validazione prima di CLONA. Stampa avvisi e ritorna 0 se ok, 1 se bloccante.
quelo_cl_validate() {
  local mode="$1" ok=1
  case "${mode}" in
    disk2disk)
      if [[ -z "${QUELO_CL_SRC}" || -z "${QUELO_CL_DST}" ]]; then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" "${T_CL_VAL_BOTH:-Scegli sia la sorgente che la destinazione.}"
        quelo_return_if_nav $? || return $?
        ok=0
      elif [[ "${QUELO_CL_SRC}" == "${QUELO_CL_DST}" ]]; then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" "${T_CL_VAL_SAME:-Sorgente e destinazione non possono essere lo stesso disco.}"
        quelo_return_if_nav $? || return $?
        ok=0
      elif [[ "${QUELO_CL_SRC_DISK_BYTES}" =~ ^[0-9]+$ && "${QUELO_CL_DST_BYTES}" =~ ^[0-9]+$ ]] \
        && (( QUELO_CL_SRC_DISK_BYTES > QUELO_CL_DST_BYTES )); then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" "${T_CL_VAL_DST_SMALL:-La destinazione è più piccola della sorgente: il clone non può riuscire.}"
        quelo_return_if_nav $? || return $?
        ok=0
      fi
      ;;
    di)
      if [[ -z "${QUELO_CL_SRC}" || -z "${QUELO_CL_DST}" ]]; then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" "${T_CL_VAL_SRC_DST:-Scegli sorgente e destinazione.}"
        quelo_return_if_nav $? || return $?
        ok=0
      elif [[ -z "${QUELO_CL_NAME}" ]]; then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" "${T_CL_VAL_NAME:-Inserisci il nome dell’immagine.}"
        quelo_return_if_nav $? || return $?
        ok=0
      elif [[ "${QUELO_CL_NEED_BYTES}" =~ ^[0-9]+$ ]] \
        && (( QUELO_CL_NEED_BYTES > QUELO_CL_FREE_BYTES )); then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" "${T_CL_VAL_NOSPACE:-Spazio insufficiente sulla destinazione.}"
        quelo_return_if_nav $? || return $?
        ok=0
      fi
      ;;
    id)
      if [[ -z "${QUELO_CL_SRC}" || -z "${QUELO_CL_DST}" ]]; then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" "${T_CL_VAL_IMG_DST:-Scegli l’immagine e la destinazione.}"
        quelo_return_if_nav $? || return $?
        ok=0
      elif [[ "${QUELO_CL_IMG_BYTES}" =~ ^[0-9]+$ && "${QUELO_CL_DST_BYTES}" =~ ^[0-9]+$ ]] \
        && (( QUELO_CL_IMG_BYTES > QUELO_CL_DST_BYTES )); then
        quelo_pause_msg "${T_CL_TITLE:-CLONA DISCO}" "${T_CL_VAL_IMG_BIG:-Il disco di destinazione è troppo piccolo per l’immagine.}"
        quelo_return_if_nav $? || return $?
        ok=0
      fi
      ;;
  esac
  return $((1 - ok))
}

# ---------------------------------------------------------------------------
# REPORT per la mail (testo a colonne fisse; l'HTML lo impagina in <pre>,
# quindi l'allineamento resta). Dati: registro QUELO_CL_STATUS del motore,
# tabella partizioni reale (sfdisk), contenuto della cartella immagine.
# ---------------------------------------------------------------------------

# Compressione di un'immagine: zstd | gzip | nessuna | mista.
# I partclone.dd sono SEMPRE non compressi: non contano nella scelta.
quelo_cl_image_compr() {
  local dir="$1" f has_z=0 has_g=0
  for f in "${dir}"/partclone.*; do
    [[ -f "${f}" ]] || continue
    [[ "${f##*/}" == partclone.dd.* ]] && continue
    case "${f}" in
      *.zst) has_z=1 ;;
      *.gz)  has_g=1 ;;
    esac
  done
  if (( has_z && has_g )); then printf '%s' "${T_CL_C_MISTA:-mista}"
  elif (( has_z )); then printf 'zstd'
  elif (( has_g )); then printf 'gzip'
  else printf '%s' "${T_CL_C_NONE:-nessuna}"; fi
}

quelo_cl_image_nfiles() {
  local n
  n="$(find "$1" -maxdepth 1 -type f -name 'partclone.*' 2>/dev/null | wc -l)"
  printf '%s' "${n:-0}"
}

# "Lavoro": tipo di operazione, con la compressione dove ha senso.
quelo_cl_mail_mode_label() {
  case "${QUELO_CL_MODE}" in
    disk2disk) printf '%s' "${T_CL_MODE_D2D:-Disco → Disco}" ;;
    di) printf '%s' "$(quelo_fmt "${T_CL_R_DI:-Disco → Immagine (compressione: @S@)}" "S=$(quelo_cl_tr "$(quelo_cl_compr_label "${QUELO_CL_COMPR}")")")" ;;
    id) printf '%s' "$(quelo_fmt "${T_CL_R_ID:-Immagine → Disco (compressione: @S@)}" "S=$(quelo_cl_image_compr "${QUELO_CL_SRC}")")" ;;
    *) printf '%s' "${QUELO_CL_MODE:-?}" ;;
  esac
}

# "disco — modello (dimensione)".
quelo_cl_mail_disk_line() {
  local disk="$1" model size
  model="$(lsblk -dno MODEL "${disk}" 2>/dev/null | head -1 | sed 's/[[:space:]]*$//')"
  size="$(lsblk -dno SIZE "${disk}" 2>/dev/null | head -1)"
  printf '%s' "${disk}"
  [[ -n "${model}" ]] && printf ' — %s' "${model}"
  [[ -n "${size}" ]] && printf ' (%s)' "${size}"
}

# Tabella partizioni di un disco. $1=disco · $2=1 aggiunge ESITO e NOTA.
quelo_cl_mail_parts() {
  local disk="$1" withst="${2:-0}"
  local node start size typ fstype label pttype k=0 sz st nota f
  while IFS='|' read -r node start size typ fstype label pttype; do
    [[ "${node}" =~ ^/dev/ ]] || continue
    k=$((k + 1))
    [[ -n "${fstype}" ]] || fstype="raw"
    sz="$(quelo_part_human_bytes_dec $((size * 512)))"
    if (( withst )); then
      st=""; nota=""
      IFS='|' read -r f st nota < <(quelo_cl_status_get "${k}" || true)
      [[ -n "${st}" ]] || st="—"
      st="$(quelo_cl_tr "${st}")"
      if [[ -n "${nota}" ]]; then nota="$(quelo_cl_tr "${nota}")"; fi
      printf '  %2d  %-10s  %-10s  %10s  %-9s  %s\n' \
        "${k}" "$(basename "${node}")" "${fstype}" "${sz}" "${st}" "${nota}"
    else
      printf '  %2d  %-10s  %-10s  %10s\n' \
        "${k}" "$(basename "${node}")" "${fstype}" "${sz}"
    fi
  done < <(quelo_part_read_table "${disk}" 2>/dev/null)
  (( k > 0 )) || printf '%s\n' "${T_CL_R_NOPART:-  (nessuna partizione rilevata)}"
}

# Tabella contenuto immagine (file partclone.* ordinati per indice).
# $1=cartella · $2=1 aggiunge ESITO e NOTA.
quelo_cl_mail_image() {
  local dir="$1" withst="${2:-0}"
  local idx b sz st nota fe f
  local -a rows=()
  if [[ ! -d "${dir}" ]]; then
    printf '%s\n' "${T_CL_R_NOIMGDIR:-  (cartella immagine non trovata)}"
    return 0
  fi
  for f in "${dir}"/partclone.*; do
    [[ -f "${f}" ]] || continue
    idx="$(quelo_cl_image_idx "${f}")"
    [[ "${idx}" =~ ^[0-9]+$ ]] || continue
    rows+=("${idx}|${f##*/}")
  done
  if ((${#rows[@]} == 0)); then
    printf '%s\n' "${T_CL_R_NOIMGFILES:-  (nessun file partclone.*)}"
    return 0
  fi
  while IFS='|' read -r idx b; do
    sz="$(stat -c %s "${dir}/${b}" 2>/dev/null || echo 0)"
    [[ "${sz}" =~ ^[0-9]+$ ]] || sz=0
    if (( withst )); then
      st=""; nota=""
      IFS='|' read -r fe st nota < <(quelo_cl_status_get "${idx}" || true)
      [[ -n "${st}" ]] || st="—"
      st="$(quelo_cl_tr "${st}")"
      if [[ -n "${nota}" ]]; then nota="$(quelo_cl_tr "${nota}")"; fi
      printf '  %2d  %-26s  %-10s  %10s  %-9s  %s\n' \
        "${idx}" "${b}" "$(quelo_cl_fs_from_image "${b}")" \
        "$(quelo_part_human_bytes_dec "${sz}")" "${st}" "${nota}"
    else
      printf '  %2d  %-26s  %-10s  %10s\n' \
        "${idx}" "${b}" "$(quelo_cl_fs_from_image "${b}")" \
        "$(quelo_part_human_bytes_dec "${sz}")"
    fi
  done < <(printf '%s\n' "${rows[@]}" | sort -t'|' -k1,1n)
}

# Conteggio esiti: stampa "ok|avvisi|errori".
quelo_cl_mail_counts() {
  local i ci cfile cstato cnota ok=0 w=0 e=0
  for i in "${!QUELO_CL_STATUS[@]}"; do
    IFS='|' read -r ci cfile cstato cnota <<<"${QUELO_CL_STATUS[$i]}"
    case "${cstato}" in
      OK)     ok=$((ok + 1)) ;;
      AVVISI) w=$((w + 1)) ;;
      *)      e=$((e + 1)) ;;
    esac
  done
  printf '%d|%d|%d' "${ok}" "${w}" "${e}"
}

# Inizio / fine / durata del lavoro. $1=epoch di fine.
quelo_cl_mail_time() {
  local t0="${QUELO_CL_T0:-0}" t1="$1" dur
  [[ "${t0}" =~ ^[0-9]+$ ]] || t0=0
  if [[ "${t1}" =~ ^[0-9]+$ ]] && (( t1 > 0 )); then :; else t1="$(date +%s)"; fi
  if (( t0 > 0 )); then
    printf '%s%s\n' "${T_CL_R_START:-Inizio:        }" "$(date -d "@${t0}" '+%d/%m/%Y %H:%M:%S')"
  else
    printf '%s%s\n' "${T_CL_R_START:-Inizio:        }" "${T_CL_R_ND:-n/d}"
  fi
  printf '%s%s\n' "${T_CL_R_END:-Fine:          }" "$(date -d "@${t1}" '+%d/%m/%Y %H:%M:%S')"
  if (( t0 > 0 && t1 >= t0 )); then
    dur=$((t1 - t0))
    printf '%s%s\n' "${T_CL_R_DUR:-Durata:        }" "$(quelo_fmt "${T_CL_R_DUR_FMT:-@M@ min @S@ s}" "M=$((dur / 60))" "S=$((dur % 60))")"
  fi
}

# Corpo testuale del report. $1=esito (OK|AVVISI|ERRORE) · $2=epoch fine.
quelo_cl_mail_report() {
  local esito="$1" t1="${2:-}" body counts ok w e imgdir wtr wl
  body="${T_CL_R_HDR:-Quelo Disk Utility — CLONE DISCO}
${T_CL_R_WORK:-Lavoro:        }$(quelo_cl_mail_mode_label)
${T_CL_R_RES:-Esito:         }$(quelo_cl_tr "${esito}")

$(quelo_cl_mail_time "${t1}")
"
  case "${QUELO_CL_MODE}" in
    di)
      imgdir="${QUELO_CL_DST}/${QUELO_CL_NAME}"
      body+="
${T_CL_R_SRC:-SORGENTE:      }$(quelo_cl_mail_disk_line "${QUELO_CL_SRC}")
$(quelo_cl_mail_parts_header 0)
$(quelo_cl_mail_parts "${QUELO_CL_SRC}" 0)

${T_CL_R_DST:-DESTINAZIONE:  }${imgdir}  $(quelo_fmt "${T_CL_R_IMGINFO:-(immagine, compressione: @C@, @N@ file)}" "C=$(quelo_cl_image_compr "${imgdir}")" "N=$(quelo_cl_image_nfiles "${imgdir}")")
$(quelo_cl_mail_image_header 1)
$(quelo_cl_mail_image "${imgdir}" 1)
"
      ;;
    id)
      body+="
${T_CL_R_SRC:-SORGENTE:      }${QUELO_CL_SRC}  $(quelo_fmt "${T_CL_R_IMGINFO:-(immagine, compressione: @C@, @N@ file)}" "C=$(quelo_cl_image_compr "${QUELO_CL_SRC}")" "N=$(quelo_cl_image_nfiles "${QUELO_CL_SRC}")")
$(quelo_cl_mail_image_header 1)
$(quelo_cl_mail_image "${QUELO_CL_SRC}" 1)

${T_CL_R_DST:-DESTINAZIONE:  }$(quelo_cl_mail_disk_line "${QUELO_CL_DST}")
$(quelo_cl_mail_parts_header 1)
$(quelo_cl_mail_parts "${QUELO_CL_DST}" 1)
"
      ;;
    *)
      body+="
${T_CL_R_SRC:-SORGENTE:      }$(quelo_cl_mail_disk_line "${QUELO_CL_SRC}")
$(quelo_cl_mail_parts_header 0)
$(quelo_cl_mail_parts "${QUELO_CL_SRC}" 0)

${T_CL_R_DST:-DESTINAZIONE:  }$(quelo_cl_mail_disk_line "${QUELO_CL_DST}")
$(quelo_cl_mail_parts_header 1)
$(quelo_cl_mail_parts "${QUELO_CL_DST}" 1)
"
      ;;
  esac
  counts="$(quelo_cl_mail_counts)"
  IFS='|' read -r ok w e <<<"${counts}"
  body+="
$(quelo_fmt "${T_CL_R_SUM:-RIEPILOGO:     }${T_CL_R_PARTS:-@N@ partizioni · @O@ OK · @W@ avvisi · @E@ errori}" "N=${#QUELO_CL_STATUS[@]}" "O=${ok}" "W=${w}" "E=${e}")
"
  if [[ -n "${QUELO_CL_WARN}" ]]; then
    # Gli avvisi arrivano dal motore: si traducono riga per riga come fa la
    # pagina d esito (quelo_cl_show_result), cosi la mail in inglese non
    # contiene testi italiani. In italiano quelo_cl_tr restituisce la riga
    # identica, quindi il corpo non cambia.
    wtr=""
    while IFS= read -r wl; do
      [[ -z "${wl//[[:space:]]/}" ]] && continue
      wtr+="- $(quelo_cl_tr "${wl}")"$'\n'
    done <<<"${QUELO_CL_WARN}"
    body+="
${T_CL_R_WARN_H:-AVVISI}
${wtr}"
  fi
  if [[ -n "${QUELO_CL_FAIL}" ]]; then
    body+="
${T_CL_R_ERR_H:-ERRORI}
$(printf '%s' "${QUELO_CL_FAIL}" | sed '/^[[:space:]]*$/d; s/^/- /')
"
  fi
  if [[ "${esito}" == "ERRORE" ]]; then
    body+="
${T_CL_R_INCOMPLETE:-Il processo NON è stato completato: comandi e output sono nel log allegato.}
"
  fi
  printf '%s' "${body}"
}

# Intestazioni delle tabelle (stesse larghezze delle righe: allineamento certo).
quelo_cl_mail_parts_header() {
  if [[ "${1:-0}" == "1" ]]; then
    printf '  %2s  %-10s  %-10s  %10s  %-9s  %s\n' \
      "#" "${T_CL_R_H_PART:-PARTIZIONE}" "FILESYSTEM" "${T_CL_R_H_SIZE:-DIMENSIONE}" "${T_CL_R_H_RES:-ESITO}" "${T_CL_R_H_NOTE:-NOTA}"
  else
    printf '  %2s  %-10s  %-10s  %10s\n' \
      "#" "${T_CL_R_H_PART:-PARTIZIONE}" "FILESYSTEM" "${T_CL_R_H_SIZE:-DIMENSIONE}"
  fi
}

quelo_cl_mail_image_header() {
  if [[ "${1:-0}" == "1" ]]; then
    printf '  %2s  %-26s  %-10s  %10s  %-9s  %s\n' \
      "#" "${T_CL_R_H_FILE:-FILE}" "FILESYSTEM" "${T_CL_R_H_SIZE:-DIMENSIONE}" "${T_CL_R_H_RES:-ESITO}" "${T_CL_R_H_NOTE:-NOTA}"
  else
    printf '  %2s  %-26s  %-10s  %10s\n' "#" "${T_CL_R_H_FILE:-FILE}" "FILESYSTEM" "${T_CL_R_H_SIZE:-DIMENSIONE}"
  fi
}

# Mail di avviso a fine processo (facoltativa). Usa l'SMTP già configurato in RETE.
# $1 = esito ("OK" · "AVVISI" · "ERRORE"). Allega SEMPRE il log di job (se c'è):
# è il dettaglio comando-per-comando del report.
# Imposta QUELO_CL_MAIL_NOTE per la pagina di esito ("Email inviata a: ...").
quelo_cl_send_notify_mail() {
  local esito="$1" to="${QUELO_CL_MAIL_TO}" subject body html msgfile rc
  QUELO_CL_MAIL_NOTE=""
  # ESC durante il lavoro = ANNULLAMENTO, non errore: la stessa cosa che fa
  # la pagina d esito leggendo QUELO_CL_ABORTED. La mail e la prova di chi
  # ha interrotto, quindi deve dirlo.
  if [[ "${QUELO_CL_ABORTED:-0}" == "1" && "${esito}" == "ERRORE" ]]; then esito="ANNULLATO"; fi
  [[ -n "${to}" ]] || return 0
  if ! command -v msmtp >/dev/null 2>&1; then
    QUELO_CL_MAIL_NOTE="$(quelo_fmt "${T_CL_R_NOMAIL_MSMTP:-Email NON inviata a: @S@ (msmtp assente)}" "S=${to}")"
    return 1
  fi
  if ! command -v quelo_email_load >/dev/null 2>&1; then
    QUELO_CL_MAIL_NOTE="$(quelo_fmt "${T_CL_R_NOMAIL_LIB:-Email NON inviata a: @S@ (lib email assente)}" "S=${to}")"
    return 1
  fi
  quelo_email_load 2>/dev/null || true
  if ! quelo_email_is_configured 2>/dev/null; then
    QUELO_CL_MAIL_NOTE="$(quelo_fmt "${T_CL_R_NOMAIL_CFG:-Email NON inviata a: @S@ (email non configurata in RETE)}" "S=${to}")"
    return 1
  fi
  quelo_email_write_msmtprc "$(quelo_profile_session_get 2>/dev/null || true)" 2>/dev/null || true

  subject="$(quelo_fmt "${T_CL_R_SUBJ:-Quelo CLONE @S@}" "S=$(quelo_cl_tr "${esito}")")"
  if [[ -n "${QUELO_CL_NAME}" ]]; then
    subject+=": ${QUELO_CL_NAME}"
  elif [[ "${QUELO_CL_MODE}" == "id" && -n "${QUELO_CL_DST_LBL}" ]]; then
    subject+=": ${QUELO_CL_DST_LBL}"
  elif [[ "${QUELO_CL_MODE}" == "disk2disk" && -n "${QUELO_CL_DST_LBL}" ]]; then
    subject+=": ${QUELO_CL_DST_LBL}"
  fi

  # Corpo = report dettagliato (lavoro, orari, sorgente, destinazione, esiti).
  body="$(quelo_cl_mail_report "${esito}" 2>/dev/null || true)"
  if [[ -z "${body}" ]]; then
    body="${T_CL_R_HDR:-Quelo Disk Utility — CLONE DISCO}
${T_CL_R_WORK:-Lavoro:        }$(quelo_cl_mail_mode_label)
${T_CL_R_RES:-Esito:         }$(quelo_cl_tr "${esito}")
"
  fi

  # Log SEMPRE allegato (anche con OK/AVVISI): e' il dettaglio comando per
  # comando del report. Copia con nome parlante (lavoro + data/ora di inizio)
  # per ritrovarla in casella; l'originale in /tmp resta com'e'.
  local -a att=()
  local attfile="" attcopy=0 tstamp
  if [[ -n "${QUELO_CL_JOB_LOG}" && -f "${QUELO_CL_JOB_LOG}" ]] && command -v base64 >/dev/null 2>&1; then
    if [[ "${QUELO_CL_T0:-0}" =~ ^[0-9]+$ ]] && (( QUELO_CL_T0 > 0 )); then
      tstamp="$(date -d "@${QUELO_CL_T0}" '+%Y%m%d-%H%M')"
    else
      tstamp="$(date '+%Y%m%d-%H%M')"
    fi
    attfile="$(mktemp "/tmp/quelo-clone-${QUELO_CL_MODE:-job}-${tstamp}-XXXX.log" 2>/dev/null)" || attfile=""
    if [[ -n "${attfile}" ]] && cp -f "${QUELO_CL_JOB_LOG}" "${attfile}" 2>/dev/null; then
      attcopy=1
      att+=("${attfile}")
    else
      attfile="${QUELO_CL_JOB_LOG}"
      att+=("${attfile}")
    fi
    body+="
$(quelo_fmt "${T_CL_R_LOGATT:-Log completo allegato: @F@}" "F=${attfile##*/}")
"
  else
    body+="
${T_CL_R_LOGNONE:-Log completo: non allegato (log assente o base64 non disponibile)}
"
  fi

  msgfile="$(mktemp /tmp/quelo-clone-mail.XXXXXX)" || {
    (( attcopy == 1 )) && [[ -n "${attfile}" ]] && rm -f "${attfile}"
    QUELO_CL_MAIL_NOTE="$(quelo_fmt "${T_CL_R_NOMAIL_COMPOSE:-Email NON inviata a: @S@ (composizione fallita)}" "S=${to}")"
    return 1
  }
  html="$(quelo_email_report_html "CLONE" "${QUELO_CL_NAME:-${QUELO_CL_DST_LBL:-clone}}" "${esito}" "${body}" 2>/dev/null || true)"
  if ((${#att[@]} > 0)); then
    quelo_email_compose "${msgfile}" "${to}" "${subject}" "${body}" "${html}" "${att[@]}"
  else
    quelo_email_compose "${msgfile}" "${to}" "${subject}" "${body}" "${html}"
  fi || {
    rm -f "${msgfile}"
    (( attcopy == 1 )) && [[ -n "${attfile}" ]] && rm -f "${attfile}"
    QUELO_CL_MAIL_NOTE="$(quelo_fmt "${T_CL_R_NOMAIL_COMPOSE:-Email NON inviata a: @S@ (composizione fallita)}" "S=${to}")"
    return 1
  }
  msmtp --read-envelope-from -t <"${msgfile}"
  rc=$?
  rm -f "${msgfile}"
  (( attcopy == 1 )) && [[ -n "${attfile}" ]] && rm -f "${attfile}"
  if [[ "${rc}" -eq 0 ]]; then
    QUELO_CL_MAIL_NOTE="$(quelo_fmt "${T_CL_R_MAILSENT:-Email inviata a: @S@}" "S=${to}")"
  else
    QUELO_CL_MAIL_NOTE="$(quelo_fmt "${T_CL_R_NOMAIL_RC:-Email NON inviata a: @S@ (rc=@R@)}" "S=${to}" "R=${rc}")"
  fi
  return "${rc}"
}

# ---------------------------------------------------------------------------
# Disegno del form (pagina singola, tutto in una pagina).
# Ritorna la prossima riga libera.
# ---------------------------------------------------------------------------
quelo_cl_field_row() {
  local row="$1" sel="$2" idx="$3" text="$4"
  QUELO_CL_FIELD_ROW[idx]="${row}"
  QUELO_CL_FIELD_TEXT[idx]="${text}"
  quelo_cl_render_field "${row}" "${sel}" "${idx}" "${text}"
  QUELO_CL_NEXT_ROW=$((row + 1))
}

# Righe e testi dei campi dell'ultimo disegno: servono per ridisegnare SOLO
# la riga che perde/prende l'evidenziazione quando si usano le frecce.
QUELO_CL_FIELD_ROW=()
QUELO_CL_FIELD_TEXT=()
QUELO_CL_NEXT_ROW=0
QUELO_CL_FORM_NEXT_ROW=0

quelo_cl_render_field() {
  local row="$1" sel="$2" idx="$3" text="$4"
  if [[ "${idx}" -eq "${sel}" ]]; then
    quelo_put_line_raw "${row}" "${C_MENU_SEL}" " > [${idx}]  ${text}"
  else
    quelo_put_line_raw "${row}" "${C_MENU}" "   [${idx}]  ${text}"
  fi
}

# Ridisegna UNA riga di campo (freccia su/giù e scrittura in linea: solo la
# riga coinvolta, senza rifare tutta la pagina). Per i campi di testo il testo
# si ricalcola dal valore corrente (quelo_cl_text_display).
# $1=mode $2=sel corrente $3=campo da ridisegnare.
quelo_cl_repaint_field() {
  local mode="$1" sel="$2" idx="$3" row text what
  row="${QUELO_CL_FIELD_ROW[idx]:-}"
  [[ -n "${row}" ]] || return 1
  what="$(quelo_cl_text_kind "${mode}" "${idx}")"
  if [[ -n "${what}" ]]; then
    text="$(quelo_cl_text_display "${what}" "${sel}" "${idx}")"
  else
    text="${QUELO_CL_FIELD_TEXT[idx]:-}"
  fi
  [[ -n "${text}" ]] || return 1
  quelo_cl_render_field "${row}" "${sel}" "${idx}" "${text}"
}

# Cambia "sul posto" i campi a scelta chiusa (Sì/No, compressione); i campi
# picker/testo/AVVIA si aprono con Invio. $1=mode $2=campo $3=left|right.
# Ritorna 0 se ha cambiato un valore, 1 se il campo non ha scelte in linea.
quelo_cl_cycle_field() {
  local mode="$1" sel="$2" dir="${3:-right}" c
  case "${mode}:${sel}" in
    disk2disk:3|di:5|id:2)
      if [[ "${QUELO_CL_CHECK}" == "1" ]]; then QUELO_CL_CHECK="0"; else QUELO_CL_CHECK="1"; fi
      # Ogni modifica deve lasciare traccia: il valore scelto va nel
      # log, non solo il tasto premuto.
      if [[ "${QUELO_CL_CHECK}" == "1" ]]; then
        quelo_cl_log "form: Controlla = Sì (${mode}, tasto ${dir})"
      else
        quelo_cl_log "form: Controlla = No (${mode}, tasto ${dir})"
      fi
      return 0
      ;;
    di:4)
      c="${QUELO_CL_COMPR}"
      if [[ "${dir}" == "left" ]]; then
        case "${c}" in 1) c=3 ;; 2) c=1 ;; 3) c=2 ;; *) c=1 ;; esac
      else
        case "${c}" in 1) c=2 ;; 2) c=3 ;; 3) c=1 ;; *) c=1 ;; esac
      fi
      QUELO_CL_COMPR="${c}"
      return 0
      ;;
  esac
  return 1
}

quelo_cl_draw_form() {
  local mode="$1" sel="$2" r="$3"
  local comp_lbl chk_lbl chk_opt free_txt free_ok fit_ok chk_need chk_margin chk_txt chk_col chk_verdict verd_lbl
  QUELO_CL_FIELD_ROW=()
  QUELO_CL_FIELD_TEXT=()
  case "${mode}" in
    disk2disk)
      quelo_cl_field_row "${r}" "${sel}" 1 "${T_CL_F_SRC:-Sorgente :  }${QUELO_CL_SRC_LBL:-${T_CL_PH_PICK:-[scegli]}}"; r="${QUELO_CL_NEXT_ROW}"
      if [[ -n "${QUELO_CL_SRC}" ]]; then
        if [[ "${QUELO_CL_EST_NPART}" =~ ^[0-9]+$ ]] && (( QUELO_CL_EST_NPART > 0 )); then
          quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_CL_EST_SPACE_N:-   spazio stimato: @S@ · @N@ partizioni}" "S=${QUELO_CL_EST_HUMAN}" "N=${QUELO_CL_EST_NPART}")"
        else
          quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_CL_EST_SPACE:-   spazio stimato: @S@}" "S=${QUELO_CL_EST_HUMAN}")"
        fi
        r=$((r + 1))
      fi
      r=$((r + 1))                      # riga vuota dopo la Sorgente (estetica)
      quelo_cl_field_row "${r}" "${sel}" 2 "${T_CL_F_DST:-Destinazione :  }${QUELO_CL_DST_LBL:-${T_CL_PH_PICK:-[scegli]}}"; r="${QUELO_CL_NEXT_ROW}"
      # Destinazione minore della sorgente: avviso IMMEDIATO (e blocco
      # all AVVIA in quelo_cl_validate). Il clone non puo riuscire.
      if [[ "${QUELO_CL_SRC_DISK_BYTES}" =~ ^[0-9]+$ && "${QUELO_CL_DST_BYTES}" =~ ^[0-9]+$ ]] \
        && (( QUELO_CL_SRC_DISK_BYTES > QUELO_CL_DST_BYTES )); then
        quelo_put_line_raw "${r}" "${C_ALARM}" "$(quelo_fmt "${T_CL_FIT_D2D:-   ⚠ destinazione più piccola della sorgente (@S@ < @D@)}" "S=$(quelo_bk_human "${QUELO_CL_SRC_DISK_BYTES}")" "D=$(quelo_bk_human "${QUELO_CL_DST_BYTES}")")"
        r=$((r + 1))
      fi
      r=$((r + 1))                      # riga vuota dopo la Destinazione (estetica)
      if [[ "${QUELO_CL_CHECK}" == "1" ]]; then chk_lbl="${T_CL_V_YES_CLONE:-Sì (verifica dopo il clone)}"
      else chk_lbl="${T_CL_V_NO:-No}"; fi
      quelo_cl_field_row "${r}" "${sel}" 3 "${T_CL_F_CHECK:-Controlla :  }${chk_lbl}"; r="${QUELO_CL_NEXT_ROW}"
      r=$((r + 1))                      # riga vuota dopo Controlla (estetica)
      quelo_cl_field_row "${r}" "${sel}" 4 "$(quelo_cl_text_display mail "${sel}" 4)"; r="${QUELO_CL_NEXT_ROW}"
      r=$((r + 1))                      # riga vuota (estetica)
      quelo_cl_field_row "${r}" "${sel}" 5 "${T_CL_ACT_CLONE:-AVVIA clone}"; r="${QUELO_CL_NEXT_ROW}"
      r=$((r + 1))                      # riga vuota (estetica)
      quelo_put_line_raw "${r}" "${C_ALARM}" "   ${T_CL_A_DST_UPPER:-ATTENZIONE: LA DESTINAZIONE VERRÀ SOVRASCRITTA.}"
      r=$((r + 1))
      ;;
    di)
      quelo_cl_field_row "${r}" "${sel}" 1 "${T_CL_F_SRC:-Sorgente :  }${QUELO_CL_SRC_LBL:-${T_CL_PH_PICK:-[scegli]}}"; r="${QUELO_CL_NEXT_ROW}"
      case "${QUELO_CL_SRC_STATE}" in
        noread)     src_col="${C_ALARM}" ;;
        unmeasured) src_col="${C_YELLOW}" ;;
        *)          src_col="${C_HINT}" ;;
      esac
      # «Spazio necessario»: con compressione "nessuna" mostra/usa lo STESSO
      # numero della validazione all'avvio (QUELO_CL_NEED_BYTES); zstd/gzip
      # restano con QUELO_CL_SRC_SPACE_* come prima (ramo else).
      need_human="${QUELO_CL_SRC_SPACE_HUMAN}"
      need_bytes="${QUELO_CL_SRC_SPACE_BYTES}"
      if [[ "${QUELO_CL_COMPR}" == "3" ]] \
         && [[ "${QUELO_CL_NEED_BYTES}" =~ ^[0-9]+$ ]] && (( QUELO_CL_NEED_BYTES > 0 )); then
        need_human="$(quelo_bk_human "${QUELO_CL_NEED_BYTES}" 2)"
        need_bytes="${QUELO_CL_NEED_BYTES}"
      fi
      [[ "${need_bytes}" =~ ^[0-9]+$ ]] || need_bytes=0
      quelo_put_line_raw "${r}" "${src_col}" "$(quelo_fmt "${T_CL_NEED:-   Spazio necessario: @S@}" "S=${need_human}")"
      r=$((r + 1))
      r=$((r + 1))                      # riga vuota (estetica)
      quelo_cl_field_row "${r}" "${sel}" 2 "${T_CL_F_DST_COLON:-Destinazione:  }${QUELO_CL_DST_LBL:-${T_CL_PH_PICKCART:-[scegli cartella]}}"; r="${QUELO_CL_NEXT_ROW}"
      if [[ -n "${QUELO_CL_DST}" ]]; then
        if (( QUELO_CL_FREE_OK == 0 )); then
          free_col="${C_YELLOW}"
          free_txt="${T_CL_FREE_ND:-non determinabile}"
        elif [[ -z "${QUELO_CL_SRC}" ]]; then
          free_col="${C_YELLOW}"
          free_txt="$(quelo_bk_human "${QUELO_CL_FREE_BYTES}" 2)${T_CL_FREE_PICK:-   scegli sorgente per calcolare}"
        elif [[ "${QUELO_CL_SRC_STATE}" == "noread" ]]; then
          free_col="${C_ALARM}"
          free_txt="$(quelo_bk_human "${QUELO_CL_FREE_BYTES}" 2)${T_CL_FREE_CHKSRC:-   controlla disco sorgente}"
        elif [[ "${QUELO_CL_SRC_STATE}" == "unmeasured" ]]; then
          free_col="${C_YELLOW}"
          free_txt="$(quelo_bk_human "${QUELO_CL_FREE_BYTES}" 2)${T_CL_FREE_NOUSED:-   dimensione dati sorgente non disponibili}"
        elif (( need_bytes <= QUELO_CL_FREE_BYTES )); then
          free_col="${C_GREEN_B}"
          free_txt="$(quelo_bk_human "${QUELO_CL_FREE_BYTES}" 2)${T_CL_FREE_OK:-   ✓ sufficiente}"
        else
          free_col="${C_ALARM}"
          free_txt="$(quelo_bk_human "${QUELO_CL_FREE_BYTES}" 2)${T_CL_FREE_KO:-   ⚠ insufficiente}"
        fi
        quelo_put_line_raw "${r}" "${free_col}" "$(quelo_fmt "${T_CL_FREE:-   Spazio disponibile: @F@}" "F=${free_txt}")"
        r=$((r + 1))
      fi
      r=$((r + 1))                      # riga vuota (estetica)
      quelo_cl_field_row "${r}" "${sel}" 3 "$(quelo_cl_text_display name "${sel}" 3)"; r="${QUELO_CL_NEXT_ROW}"
      r=$((r + 1))                      # riga vuota (estetica)
      if [[ "${QUELO_CL_COMPR}" == "1" ]]; then comp_lbl="${T_CL_COMPR_ZSTD:-zstd (compressa)}"
      elif [[ "${QUELO_CL_COMPR}" == "2" ]]; then comp_lbl="${T_CL_COMPR_GZIP:-gzip (macchine datate)}"
      else comp_lbl="${T_CL_COMPR_NONE:-nessuna}"; fi
      quelo_cl_field_row "${r}" "${sel}" 4 "${T_CL_F_COMPR:-Compressione:  }${comp_lbl}"; r="${QUELO_CL_NEXT_ROW}"
      r=$((r + 1))                      # riga vuota (estetica)
      # Scelta ESPLICITA sul campo, senza aprire un secondo input: le due
      # opzioni sempre in vista, quella attiva fra parentesi quadre. Si cambia
      # SOLO con Sinistra/Destra (quelo_cl_cycle_field): Invio qui non tocca
      # niente, così un Invio "per confermare" non può più spegnere il
      # controllo di nascosto (log tasti 00:21:17).
      if [[ "${QUELO_CL_CHECK}" == "1" ]]; then chk_opt="${T_CL_CHK_ON:-[Sì]  No}"
      else chk_opt="${T_CL_CHK_OFF:- Sì  [No]}"; fi
      quelo_cl_field_row "${r}" "${sel}" 5 "${T_CL_F_CHECKIMG:-Controlla immagine :  }${chk_opt}"; r="${QUELO_CL_NEXT_ROW}"
      # Blocco «spazio per il controllo» (4 righe): i numeri sono gia' in memoria
      # (misura della sorgente + spazio libero destinazione), quindi cambia
      # ALL'ISTANTE cambiando compressione. Con controllo e compressione attivi
      # e' il dettaglio del controllo: la riga sotto Sorgente resta invariata.
      # Il controllo decomprime un file alla volta nella cartella immagine:
      # oltre all'immagine servono i temporanei della partizione piu' grande.
      # Avvisa, non blocca: chi ha lo spazio che ha deve poter partire lo stesso.
      if [[ "${QUELO_CL_CHECK}" == "1" ]] && [[ "${QUELO_CL_COMPR}" != "3" ]]; then
        chk_img=$(( QUELO_CL_SRC_EST_USED + QUELO_CL_SRC_RAW_BYTES ))
        if [[ "${QUELO_CL_SRC_STATE}" != "noread" ]] \
           && [[ "${chk_img}" =~ ^[0-9]+$ ]] && (( chk_img > 0 )); then
          chk_need=$(( chk_img * 105 / 100 + 1073741824 ))
          chk_over=$(( chk_need - chk_img ))
          if (( QUELO_CL_FREE_BYTES * 100 >= chk_need * 100 )); then
            chk_col="${C_GREEN_B}"; chk_verdict="OK"
          elif (( QUELO_CL_FREE_BYTES * 100 >= chk_need * 92 )); then
            chk_col="${C_YELLOW}"; chk_verdict="borderline per controllo"
          else
            chk_col="${C_ALARM}"; chk_verdict="INSUFFICIENTE"
          fi
          # 4 righe, tutti i numeri a 2 decimali (xx,yyGB): totale + verdetto,
          # immagine, temporanei per il controllo, spazio disponibile.
          quelo_put_line_raw "${r}" "${chk_col}" "$(quelo_fmt "${T_CL_CHK_NEED:-    Spazio necessario stimato:  ~@S@}" "S=$(quelo_bk_human "${chk_need}" 2)")"
          r=$((r + 1))
          quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_CL_CHK_IMG:-  @S@ immagine}" "S=$(quelo_bk_human "${chk_img}" 2)")"
          r=$((r + 1))
          quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_CL_CHK_OVER:-  + @S@ tolleranza 5% + paracadute 1GB}" "S=$(quelo_bk_human "${chk_over}" 2)")"
          r=$((r + 1))
          case "${chk_verdict}" in
            OK) verd_lbl="${T_CL_VERD_OK:-OK}" ;;
            "borderline per controllo") verd_lbl="${T_CL_VERD_BORDER:-borderline per controllo}" ;;
            INSUFFICIENTE) verd_lbl="${T_CL_VERD_KO:-INSUFFICIENTE}" ;;
            *) verd_lbl="${chk_verdict}" ;;
          esac
          quelo_put_line_raw "${r}" "${chk_col}" "$(quelo_fmt "${T_CL_CHK_FREE:-  Spazio disponibile @S@ @V@}" "S=$(quelo_bk_human "${QUELO_CL_FREE_BYTES}" 2)" "V=${verd_lbl}")"
          r=$((r + 1))
          # Messaggi sotto il verdetto: riga vuota prima del primo, riga vuota fra i messaggi.
          if [[ -n "${QUELO_CL_SRC_UNMEASURED}" ]] \
             || [[ "${chk_verdict}" == "borderline per controllo" ]] \
             || [[ "${chk_verdict}" == "INSUFFICIENTE" ]]; then
            r=$((r + 1))                      # riga vuota prima dei messaggi
          fi
          if [[ -n "${QUELO_CL_SRC_UNMEASURED}" ]]; then
            quelo_palette_partizioni
            quelo_put_line_raw "${r}" "${C_ORANGE}" "${T_CL_WARN_TITLE:-   STIMA DIMENSIONE SORGENTE APPROSSIMATIVA:}"
            r=$((r + 1))
            if [[ "${chk_verdict}" == "OK" ]]; then
              quelo_put_line_raw "${r}" "${C_ORANGE}" "${T_CL_WARN_NOT100:-   esecuzione controllo non garantita al 100%}"
            else
              quelo_put_line_raw "${r}" "${C_ORANGE}" "${T_CL_WARN_NOSPACE:-   il controllo potrebbe non concludersi per mancanza spazio}"
            fi
            r=$((r + 1))
          fi
          if [[ "${chk_verdict}" == "INSUFFICIENTE" ]]; then
            if [[ -n "${QUELO_CL_SRC_UNMEASURED}" ]]; then
              r=$((r + 1))                    # riga vuota fra i messaggi
              warn_col="${chk_col}"
            else
              quelo_palette_partizioni
              warn_col="${C_ORANGE}"
            fi
            quelo_put_line_raw "${r}" "${warn_col}" "${T_CL_WARN_ADVISE:-   si consiglia di non avviare controllo o cambiare destinazione}"
            r=$((r + 1))
          elif [[ "${chk_verdict}" == "borderline per controllo" ]] && [[ -z "${QUELO_CL_SRC_UNMEASURED}" ]]; then
            quelo_palette_partizioni
            quelo_put_line_raw "${r}" "${C_ORANGE}" "${T_CL_WARN_MAYBE:-   il controllo potrebbe non concludersi}"
            r=$((r + 1))
          fi
        else
          quelo_put_line_raw "${r}" "${C_YELLOW}" "${T_CL_CHK_RUNNING:-   Spazio per il controllo: calcolo in corso…}"
          r=$((r + 1))
        fi
      fi
      r=$((r + 1))                      # riga vuota (estetica)
      quelo_cl_field_row "${r}" "${sel}" 6 "$(quelo_cl_text_display mail "${sel}" 6)"; r="${QUELO_CL_NEXT_ROW}"
      r=$((r + 1))                      # riga vuota (estetica)
      quelo_cl_field_row "${r}" "${sel}" 7 "${T_CL_ACT_SAVE:-AVVIA salvataggio}"; r="${QUELO_CL_NEXT_ROW}"
      ;;
    id)
      quelo_cl_field_row "${r}" "${sel}" 1 "${T_CL_F_IMG:-Immagine :  }${QUELO_CL_SRC_LBL:-${T_CL_PH_PICK:-[scegli]}}"; r="${QUELO_CL_NEXT_ROW}"
      if [[ "${QUELO_CL_IMG_BYTES}" =~ ^[0-9]+$ && "${QUELO_CL_IMG_BYTES}" != "0" ]]; then
        quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_CL_IMG_SIZE:-   Dimensione immagine: ~@S@}" "S=$(quelo_cl_human_dec2 "${QUELO_CL_IMG_BYTES}")")"
        r=$((r + 1))
      fi
      r=$((r + 1))                      # riga vuota (estetica, come negli altri modi)
      if [[ "${QUELO_CL_CHECK}" == "1" ]]; then chk_lbl="${T_CL_V_YES_REST:-Sì (verifica dopo il ripristino)}"
      else chk_lbl="${T_CL_V_NO:-No}"; fi
      quelo_cl_field_row "${r}" "${sel}" 2 "${T_CL_F_CHECK:-Controlla :  }${chk_lbl}"; r="${QUELO_CL_NEXT_ROW}"
      r=$((r + 1))                      # riga vuota (estetica)
      quelo_cl_field_row "${r}" "${sel}" 3 "${T_CL_F_DST_SHORT:-Destinaz.:  }${QUELO_CL_DST_LBL:-${T_CL_PH_PICK:-[scegli]}}"; r="${QUELO_CL_NEXT_ROW}"
      quelo_put_line_raw "${r}" "${C_ALARM}" "   ${T_CL_A_DST:-ATTENZIONE: la destinazione verrà SOVRASCRITTA.}"
      r=$((r + 1))                      # l'avviso resta: il "Disco:" va sotto
      if [[ "${QUELO_CL_DST_BYTES}" =~ ^[0-9]+$ && "${QUELO_CL_DST_BYTES}" != "0" ]]; then
        if (( QUELO_CL_IMG_BYTES > QUELO_CL_DST_BYTES )); then fit_ok="${T_CL_FIT_KO:-⚠ disco troppo piccolo}"
        else fit_ok="${T_CL_FIT_OK:-✓ disco adeguato}"; fi
        quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_CL_DISK_LINE:-   Disco: @S@   @F@}" "S=$(quelo_bk_human "${QUELO_CL_DST_BYTES}")" "F=${fit_ok}")"
        r=$((r + 1))
      fi
      r=$((r + 1))                      # riga vuota (estetica)
      quelo_cl_field_row "${r}" "${sel}" 4 "$(quelo_cl_text_display mail "${sel}" 4)"; r="${QUELO_CL_NEXT_ROW}"
      r=$((r + 1))
      quelo_cl_field_row "${r}" "${sel}" 5 "${T_CL_ACT_RESTORE:-AVVIA ripristino}"; r="${QUELO_CL_NEXT_ROW}"
      ;;
  esac
  QUELO_CL_FORM_NEXT_ROW="${r}"
}

# ---------------------------------------------------------------------------
# Form: ciclo editor della pagina singola. Ritorna 3=menu · 2=intro · 1=indietro.
# ---------------------------------------------------------------------------
quelo_cl_form() {
  local mode="$1" nfields sel key r rc title prev need_draw=1 tdraw poll_rc hdest tkind re
  case "${mode}" in
    disk2disk) nfields=5 ;;
    di) nfields=7 ;;
    id) nfields=5 ;;
  esac
  title="${T_CL_TITLE:-CLONA DISCO} — $(quelo_cl_mode_title "${mode}")"
  sel=1
  while true; do
    if ((need_draw)); then
      tdraw="$(quelo_cl_now_ms)"
      # P2: la stima non si misura piu' qui: parte in background e la TUI
      # resta reattiva. Niente drain, i tasti premuti mentre il job lavora
      # devono restare validi (la vecchia attesa sincrona li perdeva).
      quelo_cl_refresh_est "${mode}"
      quelo_cl_refresh_free
      quelo_cl_refresh_fit
      quelo_submenu_frame
      r="$(quelo_draw_header_block "${title}")"
      r="${r//[^0-9]/}"
      [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
      r=$((r + 1))
      quelo_cl_draw_form "${mode}" "${sel}" "${r}"
      r="${QUELO_CL_FORM_NEXT_ROW}"
      quelo_status_set_after_content "${r}"
      quelo_put_legend "${T_NAV_FORM:-↑↓ naviga  ·  ←→ cambia  ·  [ESC] Indietro  ·  [M] Menu principale}"
      quelo_busy_stop
      quelo_cl_text_cursor "${mode}" "${sel}"
      need_draw=0
      quelo_cl_tlog "draw mode=${mode} sel=${sel} $(quelo_cl_ms "${tdraw}")ms"
    fi
    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -n "${key}" ]] && quelo_cl_tlog "key=${key} sel=${sel} mode=${mode}"
    # P2: se il job di stima ha finito, aggiorna i valori e ridisegna; se il
    # risultato e' di una sorgente vecchia, riavvia la misura.
    poll_rc=0
    quelo_cl_estimate_poll "${mode}" || poll_rc=$?
    if (( poll_rc == 0 )); then
      need_draw=1
    elif (( poll_rc == 2 )); then
      quelo_cl_refresh_est "${mode}"
      need_draw=1
    fi
    # Campi di testo (Nome immagine e «Invia avvisi a»): scrittura diretta sul
    # campo evidenziato, come in QUELO-CONNECTION. Backspace cancella l'ultimo
    # carattere, Invio passa al campo successivo, Su/Giù cambiano campo e il
    # valore resta (e' gia' nella variabile). Gli altri tasti seguono il
    # percorso normale (frecce, ESC, ...).
    tkind="$(quelo_cl_text_kind "${mode}" "${sel}")"
    if [[ -n "${tkind}" ]]; then
      case "${key}" in
        $'\177'|$'\b')
          quelo_cl_text_backspace "${tkind}"
          quelo_cl_repaint_field "${mode}" "${sel}" "${sel}"
          quelo_cl_text_cursor "${mode}" "${sel}"
          continue
          ;;
        enter)
          prev="${sel}"
          sel=$((sel + 1))
          (( sel > nfields )) && sel=1
          quelo_cl_repaint_field "${mode}" "${sel}" "${prev}"
          quelo_cl_repaint_field "${mode}" "${sel}" "${sel}"
          quelo_cl_text_cursor "${mode}" "${sel}"
          continue
          ;;
        *)
          re="$(quelo_cl_text_regex "${tkind}")"
          if [[ "${#key}" -eq 1 && "${key}" =~ ${re} ]]; then
            quelo_cl_text_append "${tkind}" "${key}" "${sel}"
            quelo_cl_repaint_field "${mode}" "${sel}" "${sel}"
            quelo_cl_text_cursor "${mode}" "${sel}"
            continue
          fi
          ;;
      esac
    fi
    case "${key}" in
      up)
        prev="${sel}"
        sel=$((sel - 1))
        ((sel < 1)) && sel=${nfields}
        if [[ "${sel}" != "${prev}" ]]; then
          quelo_cl_repaint_field "${mode}" "${sel}" "${prev}"
          quelo_cl_repaint_field "${mode}" "${sel}" "${sel}"
          quelo_cl_text_cursor "${mode}" "${sel}"
        fi
        ;;
      down)
        prev="${sel}"
        sel=$((sel + 1))
        ((sel > nfields)) && sel=1
        if [[ "${sel}" != "${prev}" ]]; then
          quelo_cl_repaint_field "${mode}" "${sel}" "${prev}"
          quelo_cl_repaint_field "${mode}" "${sel}" "${sel}"
          quelo_cl_text_cursor "${mode}" "${sel}"
        fi
        ;;
      left|right)
        # Sinistra/destra cambiano il valore dei campi con scelte chiuse
        # (Sì/No, compressione). Su picker/testo/AVVIA non fanno nulla: quelli
        # si aprono con Invio o col numero del campo.
        if quelo_cl_cycle_field "${mode}" "${sel}" "${key}"; then
          need_draw=1
        fi
        ;;
      enter)
        quelo_cl_activate "${mode}" "${sel}"
        rc=$?
        case "${rc}" in 3) quelo_cl_estimate_stop; return 3 ;; 2) quelo_cl_estimate_stop; return 2 ;; 1) quelo_cl_estimate_stop; return 1 ;; esac
        need_draw=1
        ;;
      [1-9])
        ((key <= nfields)) || continue
        sel="${key}"
        quelo_cl_activate "${mode}" "${sel}"
        rc=$?
        case "${rc}" in 3) quelo_cl_estimate_stop; return 3 ;; 2) quelo_cl_estimate_stop; return 2 ;; 1) quelo_cl_estimate_stop; return 1 ;; esac
        need_draw=1
        ;;
      esc) quelo_nav_busy; quelo_cl_estimate_stop; return 1 ;;
      m|M) quelo_nav_busy; quelo_cl_estimate_stop; quelo_nav_write main; return 3 ;;
      i|I) quelo_nav_busy; quelo_cl_estimate_stop; quelo_nav_write intro; return 2 ;;
      h|H)
        # Help dal form CLONA; al ritorno si ridisegna il form.
        hdest="$(quelo_nav_help_page)"
        case "${hdest}" in
          menu) quelo_nav_write main; return 3 ;;
          intro) quelo_nav_write intro; return 2 ;;
        esac
        need_draw=1
        ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# Ingresso: scelta modalità, poi form. Ritorna "menu"/"back"/"intro" via echo.
# ---------------------------------------------------------------------------
screen_clone() {
  local pick rc nav dest mode
  # Indice dei messaggi del motore: costruito una volta per pagina.
  quelo_cl_tr_init
  while true; do
    pick="$(quelo_tui_list_pick "${T_CL_TITLE:-CLONA DISCO}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" --gap \
      "${T_CL_MODE_ASK:-Scegli la modalità:}" "" -- \
      "${T_CL_MODE_ITEM_D2D:-Disco → Disco         (clone diretto)}" \
      "${T_CL_MODE_ITEM_D2I:-Disco → Immagine      (salva su immagine)}" \
      "${T_CL_MODE_ITEM_I2D:-Immagine → Disco      (ripristina da immagine)}")"
    rc=$?
    nav="$(quelo_nav)"
    dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
    [[ -n "${dest}" ]] && { echo "${dest}"; return 0; }
    case "${pick}" in
      1) mode=disk2disk ;;
      2) mode=di ;;
      3) mode=id ;;
      *) continue ;;
    esac
    # Reset stato per la modalità scelta (ferma anche un'eventuale stima in corso).
    quelo_cl_estimate_stop
    QUELO_CL_MODE="${mode}"
    QUELO_CL_SRC=""; QUELO_CL_SRC_LBL=""
    QUELO_CL_DST=""; QUELO_CL_DST_LBL=""
    QUELO_CL_NAME=""; QUELO_CL_COMPR="3"; QUELO_CL_CHECK="1"; QUELO_CL_MAIL_TO=""; QUELO_CL_JOB_LOG=""; QUELO_CL_IMG_BYTES="0"; QUELO_CL_DST_BYTES="0"; QUELO_CL_FIT_KEY=""
    QUELO_CL_EST_BYTES="0"; QUELO_CL_EST_NPART="0"; QUELO_CL_EST_MAXPART="0"; QUELO_CL_EST_RAW_BYTES="0"; QUELO_CL_EST_HUMAN=""; QUELO_CL_NEED_BYTES="0"
    QUELO_CL_SRC_DISK=""; QUELO_CL_SRC_USED_FS="0"; QUELO_CL_SRC_RAW_BYTES="0"; QUELO_CL_SRC_MAXPART="0"; QUELO_CL_SRC_NPART="0"
    QUELO_CL_FREE_BYTES="0"
    QUELO_CL_SRC_DISK_BYTES="0"
    QUELO_CL_EST_KEY=""; QUELO_CL_FREE_KEY=""
    QUELO_CL_EST_PID=""; QUELO_CL_EST_PENDING=0; QUELO_CL_EST_FILE=""
    QUELO_CL_T0=0
    quelo_cl_form "${mode}"
    rc=$?
    case "${rc}" in
      3) echo menu; return 0 ;;
      2) echo intro; return 0 ;;
      1|*) continue ;;   # ESC dal form -> torna alla scelta modalità
    esac
  done
}

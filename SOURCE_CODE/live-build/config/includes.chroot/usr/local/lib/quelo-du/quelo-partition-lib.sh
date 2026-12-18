#!/bin/bash
# Quelo Disk Utility — libreria motore partizioni (sezione "Partiziona Dischi")
#
# Fase 1: mappa colore filesystem -> colore partizione.
# Il motore partizioni vive qui, isolato.
#
# Regola grafica: nella barra "prima/dopo" ogni partizione
# ha UN colore; il testo descrittore e il comando che la riguarda seguono lo
# STESSO colore della partizione. Filesystem non elencati: colore di riserva
# distinguibile dagli altri gia' usati in quel momento (quella barra).

[[ "${BASH_SOURCE[0]}" == "${0}" ]] && set -euo pipefail

# ---------------------------------------------------------------------------
# Colori partizione (mappa semantica filesystem -> colore).
# La tinta "arancio" non esiste nella palette base del framebuffer: si ricava
# ridefinendo la tinta magenta (slot 5), che in tutto il progetto non usa
# nessuno — stesso trucco del verde-erba (slot 6, ciano) di quelo-tui-common.
# La tinta "raw" (partizione creata ma non ancora formattata) usa lo slot 3
# (giallo NON grassetto, inutilizzato) ridefinito a rosa: un colore ben
# distinto da fat32 (giallo bright, slot 11), dall'arancio exfat (slot 5) e
# dal grigio dello spazio libero.
# ---------------------------------------------------------------------------
QUELO_PART_ORANGE_RGB="ff8c00"          # 255,140,0 — arancio
QUELO_PART_RAW_RGB="ff69b4"             # 255,105,180 — rosa
C_PART_EXT4=$'\033[1;34m'               # blu
C_PART_NTFS=$'\033[1;32m'               # verde
C_PART_SWAP=$'\033[1;31m'               # rosso
C_PART_FAT=$'\033[1;33m'                # giallo (bright — slot 11)
C_PART_EXFAT=$'\033[1;35m'              # arancio (magenta ridefinito)
C_PART_FREE=$'\033[37m'                 # grigio — spazio libero (parte vuota)
C_PART_RAW=$'\033[33m'                  # rosa (slot 3 ridefinito)

# Riserva per filesystem non elencati: codici distinti dai colori della mappa
# fissa. Ordine = priorita'. Il primo NON gia' usato nella barra corrente vince.
QUELO_PART_RESERVE=(
  $'\033[1;36m'   # ciano brillante
  $'\033[1;37m'   # bianco brillante
)

# Ridefinisce le tinte partizioni: magenta (slot 5) ad arancio e giallo NON
# grassetto (slot 3) a rosa per il raw. Non tocca il verde-erba
# (slot 6) ne' il resto. Da chiamare quando si entra nella schermata partizioni
# (Fase successiva), NON in fase 1-2.
quelo_palette_partizioni() {
  printf '\033]P5%s' "${QUELO_PART_ORANGE_RGB}" >"${OUT}" 2>/dev/null || true
  printf '\033]P3%s' "${QUELO_PART_RAW_RGB}" >"${OUT}" 2>/dev/null || true
}

# Normalizza il filesystem in una chiave della mappa (minuscolo, alias).
quelo_part_fs_norm() {
  local fs="${1:-}"
  fs="${fs,,}"
  fs="${fs//[[:space:]]/}"
  case "${fs}" in
    ext2|ext3|ext4) printf 'ext4' ;;
    ntfs|ntfs3) printf 'ntfs' ;;
    swap|linux-swap|linux-swap\(v1\)|linux-swap\(v2\)|swsusp) printf 'swap' ;;
    vfat|fat|fat12|fat16|fat32|msdos) printf 'fat' ;;
    exfat) printf 'exfat' ;;
    "") printf 'raw' ;;
    *) printf '%s' "${fs}" ;;
  esac
}

# Un codice colore e' gia' tra quelli usati?
quelo_part_color_used() {
  local c="$1" u
  shift
  for u in "$@"; do
    [[ "${u}" == "${c}" ]] && return 0
  done
  return 1
}

# Colore della partizione dato il filesystem. Argomenti opzionali dopo il primo:
# i codici colore GIA' usati nella barra corrente, per la riserva dei non
# elencati. Stampa il codice ANSI (con escape) del colore scelto.
quelo_part_fs_color() {
  local fs="$1"
  shift
  local norm c r
  norm="$(quelo_part_fs_norm "${fs}")"
  case "${norm}" in
    ext4) printf '%s' "${C_PART_EXT4}"; return 0 ;;
    ntfs) printf '%s' "${C_PART_NTFS}"; return 0 ;;
    swap) printf '%s' "${C_PART_SWAP}"; return 0 ;;
    fat)  printf '%s' "${C_PART_FAT}";  return 0 ;;
    exfat) printf '%s' "${C_PART_EXFAT}"; return 0 ;;
    free) printf '%s' "${C_PART_FREE}"; return 0 ;;
    raw)  printf '%s' "${C_PART_RAW}";  return 0 ;;
  esac
  # Non elencato: primo colore di riserva non ancora usato in questa barra.
  for r in "${QUELO_PART_RESERVE[@]}"; do
    if ! quelo_part_color_used "${r}" "$@"; then
      printf '%s' "${r}"
      return 0
    fi
  done
  # Tutta la riserva esaurita (barra con molti tipi): ripiego sul grigio libero.
  printf '%s' "${C_PART_FREE}"
}

# ---------------------------------------------------------------------------
# Fase 2: elenco dischi + lettura tabella (sfdisk, SOLA LETTURA) + barra PRIMA
# ---------------------------------------------------------------------------

# Ripete un glifo n volte (come quelo_bk_rep, ma autosufficiente qui: questa
# libreria non deve dipendere dall'ordine di source di quelo-backup-tui.sh).
quelo_part_rep() {
  local n="${1:-0}" g="$2" sp
  ((n > 0)) || return 0
  sp="$(printf '%*s' "${n}" '')"
  printf '%s' "${sp// /${g}}"
}

# Byte -> dimensione umana (solo interi, come le legende delle barre).
quelo_part_human_bytes() {
  local b="${1:-0}" v u
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  if ((b >= 1099511627776)); then v=$((b / 1099511627776)); u="T"
  elif ((b >= 1073741824)); then v=$((b / 1073741824)); u="G"
  elif ((b >= 1048576)); then v=$((b / 1048576)); u="M"
  elif ((b >= 1024)); then v=$((b / 1024)); u="K"
  else v="${b}"; u="B"; fi
  printf '%s%s' "${v}" "${u}"
}

# Come quelo_part_human_bytes ma con una cifra decimale (es. "18,4G", "512,0M").
# Usata dove la dimensione deve risultare leggibile al volo (anteprima della
# partizione in creazione). Sotto 1 KiB resta intero ("512B").
quelo_part_human_bytes_dec() {
  local b="${1:-0}" n d u
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  if ((b >= 1099511627776)); then u="T"; n=$((b * 10 / 1099511627776))
  elif ((b >= 1073741824)); then u="G"; n=$((b * 10 / 1073741824))
  elif ((b >= 1048576)); then u="M"; n=$((b * 10 / 1048576))
  elif ((b >= 1024)); then u="K"; n=$((b * 10 / 1024))
  else printf '%sB' "${b}"; return 0; fi
  printf '%s,%s%s' "$((n / 10))" "$((n % 10))" "${u}"
}

# Come quelo_part_human_bytes_dec ma con DUE cifre decimali (es. "16,00G",
# "18,45G", "512,00M"). Usata nella pagina RESIZE, dove attuale/disponibile/
# desiderata devono combaciare col formato inserito dall'utente. Sotto 1 KiB
# resta intero ("512B").
quelo_part_human_bytes_dec2() {
  local b="${1:-0}" n u
  [[ "${b}" =~ ^[0-9]+$ ]] || b=0
  if ((b >= 1099511627776)); then u="T"; n=$((b * 100 / 1099511627776))
  elif ((b >= 1073741824)); then u="G"; n=$((b * 100 / 1073741824))
  elif ((b >= 1048576)); then u="M"; n=$((b * 100 / 1048576))
  elif ((b >= 1024)); then u="K"; n=$((b * 100 / 1024))
  else printf '%sB' "${b}"; return 0; fi
  printf '%s,%02d%s' "$((n / 100))" "$((n % 100))" "${u}"
}

# Settori totali del disco, coerenti con i numeri di sfdisk --dump (unit: sectors).
quelo_part_disk_sectors() {
  local disk="$1" bytes ls
  bytes=$(lsblk -bndo SIZE "${disk}" 2>/dev/null | head -1) || return 1
  ls=$(lsblk -dno LOG-SEC "${disk}" 2>/dev/null | head -1)
  [[ "${ls}" =~ ^[0-9]+$ ]] || ls=512
  [[ "${bytes}" =~ ^[0-9]+$ ]] || return 1
  ((ls > 0)) || ls=512
  printf '%s\n' "$((bytes / ls))"
}

# Elenca i dischi (TYPE=disk), esclusi loop/zram/sr/ram e il disco live.
# Il disco live va passato come $1 (il chiamante usa quelo_live_disk se serve):
# qui non lo cerchiamo, la libreria resta autosufficiente.
quelo_part_list_disks() {
  local live="${1:-}" name typ line
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    name="$(awk '{print $1}' <<<"${line}")"
    typ="$(awk '{print $2}' <<<"${line}")"
    [[ "${typ}" == "disk" ]] || continue
    case "${name}" in
      loop*|zram*|sr*|ram*|fd*) continue ;;
    esac
    [[ -n "${live}" && "${name}" == "${live#/dev/}" ]] && continue
    printf '%s\n' "/dev/${name}"
  done < <(lsblk -dno NAME,TYPE,RO,TRAN 2>/dev/null)
}

# Tipo tabella (dos|gpt) dalla riga "label:" di sfdisk --dump.
quelo_part_pttype() {
  local disk="$1" line label=""
  while IFS= read -r line; do
    case "${line}" in
      label:*) label="${line#label:}"; label="${label//[[:space:]]/}" ;;
    esac
  done < <(sfdisk --dump "${disk}" 2>/dev/null)
  [[ -n "${label}" ]] && printf '%s\n' "${label}"
}

# Campo blkid (TYPE/LABEL) con fallback lsblk.
# ATTENZIONE ai nomi delle colonne: blkid chiama "TYPE" il FILESYSTEM, lsblk
# chiama "FSTYPE" il filesystem e "TYPE" il TIPO DI DISPOSITIVO (disk/part).
# Chiedendo "TYPE" a lsblk il fallback restituiva "part": una partizione SENZA
# filesystem (tipica MSR dei dischi Windows) veniva scambiata per un filesystem
# chiamato "part" e finiva "non verificabile" (falso avviso).
quelo_part_blkid_field() {
  local node="$1" field="$2" val col
  col="${field}"
  [[ "${field}" == "TYPE" ]] && col="FSTYPE"
  val="$(blkid -o value -s "${field}" "${node}" 2>/dev/null || true)"
  [[ -n "${val}" ]] || val="$(lsblk -ndno "${col}" "${node}" 2>/dev/null | head -1 || true)"
  printf '%s' "${val}"
}

# Tabella partizioni: un record per riga, ordinato per start.
#   node|start|size|type|fstype|label|pttype
# start/size in settori (sfdisk "unit: sectors"); type = hex MBR o UUID GPT.
quelo_part_read_table() {
  local disk="$1" pttype line node start size typ fstype label
  local -a recs=()
  pttype="$(quelo_part_pttype "${disk}")"
  while IFS= read -r line; do
    [[ "${line}" == "/dev/"* ]] || continue
    node="${line%%[[:space:]]*}"
    start="$(sed -n 's/.*start=[[:space:]]*\([0-9][0-9]*\).*/\1/p' <<<"${line}")"
    size="$(sed -n 's/.*size=[[:space:]]*\([0-9][0-9]*\).*/\1/p' <<<"${line}")"
    typ="$(sed -n 's/.*type=[[:space:]]*\([^,]*\).*/\1/p' <<<"${line}")"
    [[ -n "${node}" && "${start}" =~ ^[0-9]+$ && "${size}" =~ ^[0-9]+$ ]] || continue
    fstype="$(quelo_part_blkid_field "${node}" TYPE)"
    label="$(quelo_part_blkid_field "${node}" LABEL)"
    recs+=("${node}|${start}|${size}|${typ}|${fstype}|${label}|${pttype}")
  done < <(sfdisk --dump "${disk}" 2>/dev/null)
  if ((${#recs[@]} > 0)); then
    printf '%s\n' "${recs[@]}" | sort -t'|' -k2,2n
  fi
}

# Spazi liberi (gap) del disco: un record per riga, ordinato per start.
#   start|size   (settori)
# Derivati dai settori ESATTI delle partizioni (sfdisk --dump), NON da
# "sfdisk --list-free": quest'ultimo allinea in su l'inizio del free al grain
# di 1 MiB (2048 settori) e lascia buchi di ~0.5 MiB tra partizioni contigue.
# Settore utile minimo = 2048 (prima partizione allineata, come fa sfdisk).
quelo_part_read_free() {
  local disk="$1" total node start size end prev_end
  local -a gaps=()
  local pttype reserve=0 last
  total="$(quelo_part_disk_sectors "${disk}")" || return 0
  [[ "${total}" =~ ^[0-9]+$ && "${total}" -gt 0 ]] || return 0
  pttype="$(quelo_part_pttype "${disk}")"
  # GPT riserva gli ultimi 33 settori (32 voci partizione di backup + 1 header
  # di backup): l'ultimo settore usabile e' total-34. Una partizione finale a
  # 100% su GPT altrimenti invaderebbe quell'area e sfdisk la rifiuta (visto sul
  # sulla macchina: la swap non veniva mai creata). MBR non riserva nulla.
  [[ "${pttype}" == "gpt" ]] && reserve=33
  prev_end=2047
  while IFS='|' read -r node start size _ _ _ _; do
    [[ "${node}" =~ ^/dev/ ]] || continue
    [[ "${start}" =~ ^[0-9]+$ && "${size}" =~ ^[0-9]+$ ]] || continue
    if (( prev_end + 1 < start )); then
      gaps+=("$((prev_end + 1))|$((start - prev_end - 1))")
    fi
    end=$((start + size - 1))
    prev_end="${end}"
  done < <(quelo_part_read_table "${disk}")
  last=$((total - reserve))
  if (( prev_end < last - 1 )); then
    gaps+=("$((prev_end + 1))|$((last - prev_end - 1))")
  fi
  if ((${#gaps[@]} > 0)); then
    printf '%s\n' "${gaps[@]}" | sort -t'|' -k1,1n
  fi
}

# Modello completo (partizioni + spazi liberi) ordinato per start.
#   part|node|start|size|fstype|label
#   free||start|size||
quelo_part_read_model() {
  local disk="$1"
  local node start size typ fstype label pttype
  local fstart fsize
  local -a all=()
  while IFS='|' read -r node start size typ fstype label pttype; do
    [[ -n "${node}" ]] || continue
    all+=("part|${node}|${start}|${size}|${fstype}|${label}")
  done < <(quelo_part_read_table "${disk}")
  while IFS='|' read -r fstart fsize; do
    [[ -n "${fstart}" ]] || continue
    all+=("free||${fstart}|${fsize}||")
  done < <(quelo_part_read_free "${disk}")
  if ((${#all[@]} == 0)); then return 1; fi
  printf '%s\n' "${all[@]}" | sort -t'|' -k3,3n
}

# Disegna la barra "PRIMA/DOPO": titolo, barra multi-colore (una printf), legenda
# con descrittore nel colore della partizione. Restituisce la riga libera dopo.
# $1 = riga iniziale, $2 = titolo, $3 = modello (output di quelo_part_read_model).
# Righe e colori dell'ultima lista costruita. GLOBALI e inizializzati: la TUI
# gira con `set -u`, quindi un array mai assegnato farebbe uscire il processo
# (systemd/quelo-session riavvia -> si rivede il menu principale).
QUELO_PART_ROWS=()
QUELO_PART_ROWS_C=()
QUELO_PART_KIND=()
QUELO_PART_SIZE=()
QUELO_PART_COLOR=()
QUELO_PART_BASE=()
QUELO_PART_LABEL=()

# Costruisce righe legenda e colori di un modello di partizioni.
# Va chiamata NEL GUSCIO DEL CHIAMANTE (niente subshell): riempie gli array
# globali qui sopra, che l'editor usa per la finestra a due colonne.
quelo_part_build_rows() {
  local model="$1"
  local kind node start size fstype label desc
  local -a used=() run_pal=()
  local run_pos=-1 prev_norm="" cur_norm="" base="" r i
  QUELO_PART_ROWS=(); QUELO_PART_ROWS_C=()
  QUELO_PART_KIND=(); QUELO_PART_SIZE=(); QUELO_PART_COLOR=()
  QUELO_PART_BASE=(); QUELO_PART_LABEL=()
  while IFS='|' read -r kind node start size fstype label; do
    [[ -n "${kind}" ]] || continue
    ((size > 0)) || continue
    i=${#QUELO_PART_KIND[@]}
    QUELO_PART_KIND+=("${kind}")
    QUELO_PART_SIZE+=("${size}")
    if [[ "${kind}" == "free" ]]; then
      QUELO_PART_COLOR+=("${C_PART_FREE}")
      run_pos=-1; run_pal=(); prev_norm=""
      continue
    fi
    cur_norm="$(quelo_part_fs_norm "${fstype}")"
    base="$(quelo_part_fs_color "${fstype}" "${used[@]}")"
    if (( i > 0 )) && [[ "${QUELO_PART_KIND[i-1]}" == "part" && "${prev_norm}" == "${cur_norm}" ]]; then
      run_pos=$((run_pos + 1))
      QUELO_PART_COLOR+=("${run_pal[$((run_pos % ${#run_pal[@]}))]}")
    else
      run_pos=0
      run_pal=("${base}")
      for r in "${QUELO_PART_RESERVE[@]}"; do
        [[ "${r}" == "${base}" ]] || run_pal+=("${r}")
      done
      QUELO_PART_COLOR+=("${run_pal[0]}")
    fi
    prev_norm="${cur_norm}"
    used+=("${QUELO_PART_COLOR[i]}")
    # Nome corto (sdc1): il disco intero e' gia' nel titolo "PARTIZIONA /dev/sdc".
    desc="${node#/dev/}"
    if [[ -n "${fstype}" ]]; then
      desc+=" ${fstype}"
    else
      desc+=" ${T_PT_SUM_FS_EMPTY:-vuota}"
    fi
    desc+=" $(quelo_part_human_bytes $(( size * 512 )))"
    # BASE = nome+fs+dimensione (mai troncata); LABEL a parte, perche' e' la
    # sola parte che si puo' tagliare quando le colonne sono strette.
    QUELO_PART_BASE+=("${desc}")
    QUELO_PART_LABEL+=("${label}")
    # UN solo spazio fra i campi; etichetta senza virgolette.
    [[ -n "${label}" ]] && desc+=" ${label}"
    QUELO_PART_ROWS+=("${desc}")
    QUELO_PART_ROWS_C+=("${QUELO_PART_COLOR[i]}")
  done <<<"${model}"
}

quelo_part_draw_bar() {
  local row="$1" title="$2" model="$3" legend="${4:-rows}"
  local width; width="$(quelo_menu_line_width)"
  local kind node start size fstype label total=0
  local -a K=() N=() S=() Z=() F=() L=() C=() W=()
  local -a used=()
  while IFS='|' read -r kind node start size fstype label; do
    [[ -n "${kind}" ]] || continue
    ((size > 0)) || continue
    K+=("${kind}"); N+=("${node}"); S+=("${start}"); Z+=("${size}"); F+=("${fstype}"); L+=("${label}")
    total=$((total + size))
  done <<<"${model}"
  ((total > 0)) || return 1

  local n=${#K[@]} i w usedcells=0
  local -a run_pal=()
  local run_pos=-1 prev_norm="" cur_norm="" base="" r
  # Colori assegnati UNA volta, nello stesso ordine, per barra e legenda:
  # il testo deve seguire il colore della partizione a cui si riferisce.
  # Fallback contigui: se due o piu' partizioni ADIACENTI normalizzano allo
  # stesso filesystem, la prima usa il colore stabilito e le successive usano
  # i colori di riserva (mai nero/scuri). Ext3+ext4 adiacenti normalizzano
  # entrambi a ext4 e vengono distinti.
  for ((i = 0; i < n; i++)); do
    if [[ "${K[i]}" == "free" ]]; then
      C[i]="${C_PART_FREE}"
      run_pos=-1; run_pal=(); prev_norm=""
      continue
    fi
    cur_norm="$(quelo_part_fs_norm "${F[i]}")"
    base="$(quelo_part_fs_color "${F[i]}" "${used[@]}")"
    if (( i > 0 )) && [[ "${K[i-1]}" == "part" && "${prev_norm}" == "${cur_norm}" ]]; then
      run_pos=$((run_pos + 1))
      C[i]="${run_pal[$((run_pos % ${#run_pal[@]}))]}"
    else
      run_pos=0
      run_pal=("${base}")
      for r in "${QUELO_PART_RESERVE[@]}"; do
        [[ "${r}" == "${base}" ]] || run_pal+=("${r}")
      done
      C[i]="${run_pal[0]}"
    fi
    prev_norm="${cur_norm}"
    used+=("${C[i]}")
  done
  # Larghezze proporzionali; ogni partizione almeno 1 cella (visibile anche
  # se piccolissima), poi il residuo va ridistribuito per tornare esattamente
  # a width (barra "piena" come le barre di progresso).
  for ((i = 0; i < n; i++)); do
    w=$(( Z[i] * width / total ))
    ((w < 0)) && w=0
    W[i]="${w}"
  done
  for ((i = 0; i < n; i++)); do
    [[ "${K[i]}" == "part" ]] && (( W[i] < 1 )) && W[i]=1
  done
  local sum=0 delta=0 j best
  for ((i = 0; i < n; i++)); do sum=$((sum + W[i])); done
  delta=$((width - sum))
  while ((delta > 0)); do
    # aggiunge 1 cella al segmento piu' grande (assorbe l'arrotondamento)
    best=0
    for ((j = 1; j < n; j++)); do
      (( Z[j] > Z[best] )) && best=$j
    done
    W[best]=$((W[best] + 1)); delta=$((delta - 1))
  done
  while ((delta < 0)); do
    # toglie 1 cella al segmento piu' largo che puo' ancora scendere
    # (mai sotto 1 per le partizioni, mai sotto 0 per il libero).
    local bi=-1 bv=0 mv=0
    for ((j = 0; j < n; j++)); do
      mv=0
      [[ "${K[j]}" == "part" ]] && mv=1
      (( W[j] > mv )) || continue
      if (( W[j] > bv )); then bv="${W[j]}"; bi="${j}"; fi
    done
    ((bi >= 0)) || break
    W[bi]=$((W[bi] - 1)); delta=$((delta + 1))
  done

  quelo_put_line_raw "${row}" "${C_TEXT}" "${title}"
  row=$((row + 1))

  # Barra: una sola printf multi-colore (scritture separate vengono interrotte
  # dall'indicatore busy e sporcano il logo). Partizione = '█', libero = '░'.
  local out=""
  for ((i = 0; i < n; i++)); do
    w="${W[i]}"; ((w > 0)) || continue
    if [[ "${K[i]}" == "free" ]]; then
      out+="${C[i]}$(quelo_part_rep "${w}" '░')"
    else
      out+="${C[i]}$(quelo_part_rep "${w}" '█')"
    fi
  done
  printf '\033[%s;%sH%s%s' "${row}" "${MENU_COL}" "${out}" "${C_RESET}" >"${OUT}"
  row=$((row + 1))

  # Righe legenda pronte (una per partizione, SENZA indent): le usa anche
  # l'editor a due colonne, che le disegna in una finestra a sinistra.
  # Righe legenda costruite dalla STESSA funzione che usa l'editor: formato
  # (nome corto, vuota/empty senza parentesi, etichetta senza virgolette) e
  # colori identici in tutta la pagina.
  local jleg
  quelo_part_build_rows "${model}"
  # Legenda a tutta larghezza. "norows" = non disegnarla: nella pagina a due
  # colonne ci pensa quelo_part_draw_rows_window, nella colonna di sinistra.
  if [[ "${legend}" != "norows" ]]; then
    for ((jleg = 0; jleg < ${#QUELO_PART_ROWS[@]}; jleg++)); do
      quelo_put_line_raw "${row}" "${QUELO_PART_ROWS_C[jleg]}" "  ${QUELO_PART_ROWS[jleg]}"
      row=$((row + 1))
    done
  fi
  printf '%s\n' "${row}"
}

# Disegna una FINESTRA delle righe legenda dell'ULTIMA barra disegnata
# (QUELO_PART_ROWS / _C), dentro una colonna di larghezza data.
# Serve all'editor a due colonne: lista a sinistra, menu a destra.
# $1=riga iniziale $2=primo indice (0-based) $3=quante righe $4=colonna
# $5=larghezza $6=riga selezionata (-1 = nessuna) $7=colore selezione
# Contatore di posizione della lista: "[3-9/12]", allineato a destra nella
# testata DOPO. Con 0 righe visibili mostra "[0/totale]".
# $1=riga $2=colonna di FINE (bordo destro colonna) $3=larghezza $4=primo
# visibile (0-based) $5=righe visibili $6=totale righe
quelo_part_draw_counter() {
  local row="$1" endcol="$2" w="${3:-14}" first="${4:-0}" vis="${5:-0}" tot="${6:-0}"
  local txt="" ccol
  [[ "${w}" =~ ^[0-9]+$ ]] || w=14
  ccol=$((endcol - w))
  ((ccol < MENU_COL)) && ccol=${MENU_COL}
  if ((tot <= 0)); then
    txt=""
  elif ((vis <= 0)); then
    txt="[0/${tot}]"
  else
    local s=$((first + 1)) e=$((first + vis))
    ((e > tot)) && e=${tot}
    txt="[${s}-${e}/${tot}]"
  fi
  quelo_put_at "${row}" "${ccol}" "${C_HINT}" "${txt}" "${w}"
}

# Menu operazioni nella colonna di destra (sempre intero: 8 righe).
# $1=riga $2=colonna $3=larghezza $4=voce selezionata (1-based)
# $5.. = testo di ogni voce
quelo_part_draw_menu_rows() {
  local row="$1" col="$2" w="$3" sel="$4"
  local -a lbl=("${@:5}")
  local i n=${#lbl[@]} r="${row}"
  for ((i = 0; i < n; i++)); do
    if (( sel == i + 1 )); then
      quelo_put_at "${r}" "${col}" "${C_MENU_SEL}" " > ${lbl[i]}" "${w}"
    else
      quelo_put_at "${r}" "${col}" "${C_MENU}" "   ${lbl[i]}" "${w}"
    fi
    r=$((r + 1))
  done
}

# Impagina le righe dell'elenco ATTUALE su piu' colonne (sola lettura).
# 7 righe per colonna: 1 colonna fino a 7 partizioni, 2 fino a 14, 3 da 15 in
# su. Larghezza di ogni colonna = spazio disponibile diviso il numero di
# colonne (a 74 -> 24, a 85 -> 27): cosi' si usa TUTTA la riga.
# Fra una colonna e l'altra un separatore "|" BIANCO, senza spazi intorno.
# Se una riga non entra si taglia SOLO l'etichetta (nome/fs/dimensione mai):
# sotto i 2 caratteri utili l'etichetta sparisce. Oltre la capienza (21) la
# cella 21 diventa "... +K".
# $1=riga iniziale $2=righe per colonna
quelo_part_draw_rows_columns() {
  local row="$1" per="${2:-7}"
  local n=${#QUELO_PART_ROWS[@]}
  local width; width="$(quelo_menu_line_width)"
  local i c k idx ncols capacity colw x base lbl txt room
  ((n > 0)) || { printf '%s\n' "${row}"; return 0; }
  ((per < 1)) && per=7
  if (( n <= per )); then
    ncols=1
  elif (( n <= per * 2 )); then
    ncols=2
  else
    ncols=3
  fi
  colw=$(( (width - (ncols - 1)) / ncols ))
  ((colw < 8)) && colw=8
  capacity=$((ncols * per))
  (( n > capacity )) && capacity=$((capacity - 1))
  for ((k = 0; k < per; k++)); do
    (( k >= n )) && break
    x=$((MENU_COL))
    for ((c = 0; c < ncols; c++)); do
      idx=$((c * per + k))
      if (( n > ncols * per )) && (( idx == ncols * per - 1 )); then
        quelo_put_at "$((row + k))" "${x}" "${C_HINT}" "... +$((n - idx))" "${colw}"
      elif (( idx < capacity && idx < n )); then
        base="${QUELO_PART_BASE[idx]}"
        lbl="${QUELO_PART_LABEL[idx]}"
        txt="${base}"
        if [[ -n "${lbl}" ]]; then
          room=$((colw - ${#base} - 1))
          if (( room >= ${#lbl} )); then
            txt="${base} ${lbl}"
          elif (( room >= 2 )); then
            txt="${base} ${lbl:0:room}"
          fi
        fi
        (( ${#txt} > colw )) && txt="${txt:0:colw}"
        quelo_put_at "$((row + k))" "${x}" "${QUELO_PART_ROWS_C[idx]}" "${txt}" "${colw}"
      else
        quelo_put_at "$((row + k))" "${x}" "${C_TEXT}" "" "${colw}"
      fi
      x=$((x + colw))
      # separatore BIANCO fra le colonne (non dopo l'ultima)
      if (( c < ncols - 1 )); then
        quelo_put_at "$((row + k))" "${x}" "${C_WHITE}" "|" 1
        x=$((x + 1))
      fi
    done
  done
  printf '%s\n' "$((row + (per < n ? per : n)))"
}

quelo_part_draw_rows_window() {
  local row="$1" start="$2" count="$3" col="$4" width="$5" hi="${6:--1}" hicol="${7:-}"
  local i n=${#QUELO_PART_ROWS[@]} r="${row}"
  for ((i = 0; i < count; i++)); do
    if (( start + i >= 0 && start + i < n )); then
      if (( start + i == hi )); then
        quelo_put_at "${r}" "${col}" "${hicol}" " > ${QUELO_PART_ROWS[start+i]}" "${width}"
      else
        quelo_put_at "${r}" "${col}" "${QUELO_PART_ROWS_C[start+i]}" "  ${QUELO_PART_ROWS[start+i]}" "${width}"
      fi
    else
      quelo_put_at "${r}" "${col}" "${C_TEXT}" "" "${width}"
    fi
    r=$((r + 1))
  done
}

# ---------------------------------------------------------------------------
# Fase 3: modello "DOPO" — operazioni pendenti in memoria (niente scrittura).
# ---------------------------------------------------------------------------

# Operazioni pendenti, una per riga (ordine = ordine di applicazione):
#   del    <chiave>                        cancella partizione esistente
#   new    <chiave> <start> <size> <fs> <label>   crea in spazio libero
#   set    <chiave> <fs> <label>           formatta/etichetta (fs e/o label nuovi)
#   resize <chiave> <nuova_size_settori>   ridimensiona (start fisso, dal lato destro)
#   move   <chiave> <nuovo_start_settori>  sposta (size identica, cambia solo l'inizio)
# <chiave> = nodo (/dev/sda1) per le esistenti, "@1","@2"... per le nuove.
# fs/label vuoti: nel formato usano il segnaposto "-" (un campo vuoto vero
# spaccherebbe il parsing per IFS='|').
QUELO_PART_NIL="-"

# Unisce i segmenti liberi adiacenti (dopo un "del" lo spazio si consolida).
# Input/output: modello part|... / free|... ordinato per start.
quelo_part_merge_free() {
  local model="$1" kind node start size fstype label
  local -a parts=() frees=()
  while IFS='|' read -r kind node start size fstype label; do
    [[ -n "${kind}" ]] || continue
    if [[ "${kind}" == "free" ]]; then
      frees+=("${start}|${size}")
    else
      parts+=("part|${node}|${start}|${size}|${fstype}|${label}")
    fi
  done <<<"${model}"
  # Unisci i free contigui (consecutivi e senza gap).
  local merged=() pstart psize end nxtstart
  IFS=$'\n' read -r -d '' -a sorted < <(printf '%s\n' "${frees[@]}" | sort -t'|' -k1,1n; printf '\0')
  local i
  for ((i = 0; i < ${#sorted[@]}; i++)); do
    IFS='|' read -r pstart psize <<<"${sorted[i]}"
    [[ -z "${pstart}" ]] && continue
    end=$((pstart + psize))
    while (( i + 1 < ${#sorted[@]} )); do
      IFS='|' read -r nxtstart _ <<<"${sorted[i+1]}"
      if (( nxtstart == end )); then
        IFS='|' read -r _ nsz <<<"${sorted[i+1]}"
        psize=$((psize + nsz))
        end=$((end + nsz))
        i=$((i + 1))
      else
        break
      fi
    done
    merged+=("free||${pstart}|${psize}||")
  done
  # Riemetti tutto, ordinato per start (campo 3 del part, 3 del free).
  { printf '%s\n' "${parts[@]}"; printf '%s\n' "${merged[@]}"; } \
    | sort -t'|' -k3,3n
}

# Applica le operazioni al modello (in memoria). Non tocca il disco.
# $1 = modello PRIMA, $2 = ops (una per riga). Stampa il modello DOPO.
quelo_part_apply_ops() {
  local model="$1" ops="$2"
  local -a M=() O=()
  local line
  mapfile -t M <<<"${model}"
  mapfile -t O <<<"${ops}"
  local op key kind node start size fs label newstart
  local i j
  local -a W=()
  for ((j = 0; j < ${#O[@]}; j++)); do
    line="${O[j]}"
    [[ -z "${line//[[:space:]]/}" || "${line}" == "#"* ]] && continue
    # Parsing per-tipo: il numero di campi cambia con l'operazione.
    W=()
    read -r -a W <<<"${line}"
    op="${W[0]:-}"; key=""; start=""; size=""; fs=""; label=""; newstart=""
    case "${op}" in
      del) key="${W[1]:-}" ;;
      new) key="${W[1]:-}"; start="${W[2]:-}"; size="${W[3]:-}"; fs="${W[4]:-}"; label="${W[5]:-}" ;;
      set) key="${W[1]:-}"; fs="${W[2]:-}"; label="${W[3]:-}" ;;
      resize) key="${W[1]:-}"; size="${W[2]:-}" ;;
      move) key="${W[1]:-}"; newstart="${W[2]:-}" ;;
    esac
    case "${op}" in
      del)
        local -a M2=()
        for ((i = 0; i < ${#M[@]}; i++)); do
          IFS='|' read -r kind node _ _ _ _ <<<"${M[i]}"
          if [[ "${kind}" == "part" && "${node}" == "${key}" ]]; then
            # cancella: al suo posto spazio libero (start/size della partizione)
            IFS='|' read -r _ _ s z _ _ <<<"${M[i]}"
            M2+=("free||${s}|${z}||")
          else
            M2+=("${M[i]}")
          fi
        done
        M=("${M2[@]}")
        model="$(printf '%s\n' "${M[@]}")"
        model="$(quelo_part_merge_free "${model}")"
        mapfile -t M <<<"${model}"
        ;;
      new)
        # trova un segmento libero che contenga (start,size) interamente.
        local ok=0 s z
        [[ "${size}" =~ ^[0-9]+$ && "${size}" -gt 0 ]] || continue
        local -a M2=()
        for ((i = 0; i < ${#M[@]}; i++)); do
          IFS='|' read -r kind node s z _ _ <<<"${M[i]}"
          if [[ "${kind}" == "free" && "${start}" -ge "${s}" && $((start + size)) -le $((s + z)) ]]; then
            [[ "${fs}" == "${QUELO_PART_NIL}" ]] && fs=""
            [[ "${label}" == "${QUELO_PART_NIL}" ]] && label=""
            M2+=("part|${key}|${start}|${size}|${fs}|${label}")
            # residuo prima e dopo
            (( start - s > 0 )) && M2+=("free||${s}|$((start - s))||")
            (( s + z - start - size > 0 )) && M2+=("free||$((start + size))|$((s + z - start - size))||")
            ok=1
          else
            M2+=("${M[i]}")
          fi
        done
        ((ok)) && M=("${M2[@]}")
        model="$(printf '%s\n' "${M[@]}")"
        mapfile -t M <<<"${model}"
        ;;
      set)
        local -a M2=()
        [[ "${fs}" == "${QUELO_PART_NIL}" ]] && fs=""
        [[ "${label}" == "${QUELO_PART_NIL}" ]] && label=""
        for ((i = 0; i < ${#M[@]}; i++)); do
          IFS='|' read -r kind node s z _ _ <<<"${M[i]}"
          if [[ "${kind}" == "part" && "${node}" == "${key}" ]]; then
            M2+=("part|${key}|${s}|${z}|${fs}|${label}")
          else
            M2+=("${M[i]}")
          fi
        done
        M=("${M2[@]}")
        model="$(printf '%s\n' "${M[@]}")"
        mapfile -t M <<<"${model}"
        ;;
      resize)
        local -a M2=()
        [[ "${size}" =~ ^[0-9]+$ && "${size}" -gt 0 ]] || continue
        local i kind node s z f l
        for ((i = 0; i < ${#M[@]}; i++)); do
          IFS='|' read -r kind node s z f l <<<"${M[i]}"
          if [[ "${kind}" == "part" && "${node}" == "${key}" ]]; then
            if (( size > z )); then
              # allarga: consuma lo spazio libero immediatamente a destra.
              local delta=$((size - z)) nkind nnode ns nz nf nl
              if (( i + 1 < ${#M[@]} )); then
                IFS='|' read -r nkind nnode ns nz nf nl <<<"${M[i+1]}"
                if [[ "${nkind}" == "free" && "${ns}" -eq $((s + z)) && "${nz}" -ge "${delta}" ]]; then
                  M2+=("part|${key}|${s}|${size}|${f}|${l}")
                  (( nz - delta > 0 )) && M2+=("free||$((ns + delta))|$((nz - delta))||")
                  i=$((i + 1))
                else
                  M2+=("${M[i]}")
                fi
              else
                M2+=("${M[i]}")
              fi
            elif (( size < z )); then
              # riduci: lo spazio sottratto diventa libero a destra.
              M2+=("part|${key}|${s}|${size}|${f}|${l}")
              M2+=("free||$((s + size))|$((z - size))||")
            else
              M2+=("${M[i]}")
            fi
          else
            M2+=("${M[i]}")
          fi
        done
        M=("${M2[@]}")
        model="$(printf '%s\n' "${M[@]}")"
        model="$(quelo_part_merge_free "${model}")"
        mapfile -t M <<<"${model}"
        ;;
      move)
        [[ "${newstart}" =~ ^[0-9]+$ && "${newstart}" -gt 0 ]] || continue
        local -a M_ORIG=("${M[@]}")
        local s="" z="" f="" l="" found=0 s2 z2 f2 l2
        # 1) togli la partizione dal suo posto attuale (diventa spazio libero).
        local -a M2=()
        for ((i = 0; i < ${#M[@]}; i++)); do
          IFS='|' read -r kind node s2 z2 f2 l2 <<<"${M[i]}"
          if [[ "${kind}" == "part" && "${node}" == "${key}" ]]; then
            s="${s2}"; z="${z2}"; f="${f2}"; l="${l2}"; found=1
            M2+=("free||${s2}|${z2}||")
          else
            M2+=("${M[i]}")
          fi
        done
        ((found)) || continue
        M=("${M2[@]}")
        model="$(printf '%s\n' "${M[@]}")"
        model="$(quelo_part_merge_free "${model}")"
        mapfile -t M <<<"${model}"
        # 2) piazza la partizione a newstart (stessa size, nuovo inizio). Il
        # nuovo posto deve stare interamente dentro uno spazio libero (che ora
        # include l'ex posizione, quindi sono ammessi anche spostamenti parziali
        # che si sovrappongono al vecchio posto).
        local ok=0
        local -a M3=()
        for ((i = 0; i < ${#M[@]}; i++)); do
          IFS='|' read -r kind node s2 z2 _ _ <<<"${M[i]}"
          if [[ "${kind}" == "free" && "${newstart}" -ge "${s2}" && $((newstart + z)) -le $((s2 + z2)) ]]; then
            M3+=("part|${key}|${newstart}|${z}|${f}|${l}")
            (( newstart - s2 > 0 )) && M3+=("free||${s2}|$((newstart - s2))||")
            (( s2 + z2 - newstart - z > 0 )) && M3+=("free||$((newstart + z))|$((s2 + z2 - newstart - z))||")
            ok=1
          else
            M3+=("${M[i]}")
          fi
        done
        if (( ok )); then
          M=("${M3[@]}")
          model="$(printf '%s\n' "${M[@]}")"
          model="$(quelo_part_merge_free "${model}")"
          mapfile -t M <<<"${model}"
        else
          # nuovo posto non valido: ripristina il modello originale.
          M=("${M_ORIG[@]}")
          model="$(printf '%s\n' "${M[@]}")"
        fi
        ;;
      *) ;;
    esac
  done
  printf '%s\n' "${M[@]}" | sort -t'|' -k3,3n
}

# Disegna PRIMA (live) e DOPO (live + ops) in colonna, separatore "->".
# $1 = riga iniziale, $2 = disco, $3 = ops. Stampa la riga libera successiva.
quelo_part_draw_before_after() {
  local row="$1" disk="$2" ops="$3" legend="${4:-rows}"
  local before after
  before="$(quelo_part_read_model "${disk}")" || { printf '%s\n' "${row}"; return 1; }
  after="$(quelo_part_apply_ops "${before}" "${ops}")"
  if [[ "${legend}" == "norows" ]]; then
    # Pagina a due colonne: ATTUALE su piu' colonne (sola lettura), poi DOPO
    # titolo+barra; le righe DOPO le disegna l'editor a sinistra.
    row="$(quelo_part_draw_bar "${row}" "${T_PT_BAR_NOW:-ATTUALE}" "${before}" norows)"
    quelo_part_build_rows "${before}"
    row="$(quelo_part_draw_rows_columns "${row}" 7)"
  else
    row="$(quelo_part_draw_bar "${row}" "${T_PT_BAR_NOW:-ATTUALE}" "${before}")"
  fi
  quelo_put_line_raw "${row}" "${C_HINT}" "  ->"
  row=$((row + 1))
  row="$(quelo_part_draw_bar "${row}" "${T_PT_BAR_AFTER:-DOPO}" "${after}" "${legend}")"
  # Riga del chiamante + modello DOPO: l'editor costruisce le righe della
  # colonna sinistra nel PROPRIO guscio (gli array persi in una subshell
  # ucciderebbero la TUI sotto set -u).
  printf '%s\n%s\n' "${row}" "${after}"
}

# ---------------------------------------------------------------------------
# Fase 4a: parsing dimensione (input umano -> settori).
# ---------------------------------------------------------------------------

# Converte una dimensione in settori. Formati accettati (con o senza spazi):
#   10G / 500M / 2T / 1024K / 100% / 50%   (percentuale = sullo spazio libero)
#   un numero nudo = gia' in settori
#   vuoto o "100%" = tutto lo spazio libero disponibile
# $1 = input, $2 = settori totali dello spazio libero di riferimento.
# Stampa i settori, oppure non stampa nulla (e return 1) se non valida.
quelo_part_size_parse() {
  local input="$1" free="${2:-0}"
  local n unit pct
  [[ "${free}" =~ ^[0-9]+$ ]] || free=0
  input="${input//[[:space:]]/}"
  [[ -n "${input}" ]] || input="100%"
  if [[ "${input}" == *"%" ]]; then
    pct="${input%\%}"
    [[ "${pct}" =~ ^[0-9]+$ ]] || return 1
    ((pct < 1 || pct > 100)) && return 1
    printf '%s\n' "$((free * pct / 100))"
    return 0
  fi
  # numero nudo = settori
  if [[ "${input}" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "${input}"
    return 0
  fi
  # numero + unita'
  n="${input%[KMGTPkmgtp]}"
  unit="${input#"${n}"}"
  [[ "${n}" =~ ^[0-9]+$ ]] || return 1
  case "${unit,,}" in
    k) printf '%s\n' "$((n * 1000 / 512))" ;;
    m) printf '%s\n' "$((n * 1000000 / 512))" ;;
    g) printf '%s\n' "$((n * 1000000000 / 512))" ;;
    t) printf '%s\n' "$((n * 1000000000000 / 512))" ;;
    p) printf '%s\n' "$((n * 1000000000000000 / 512))" ;;
    *) return 1 ;;
  esac
}

# Converte una dimensione "desiderata" in settori, con decimali e unita'
# indifferenti al maiuscolo/minuscolo. Accetta: "16", "16g", "16G", "16,5g",
# "16.5G", "500m", "2t" (virgola o punto come separatore decimale; k/M/G/T/P
# minuscoli o maiuscoli). Numero nudo = G (coerente con la visualizzazione a 2
# decimali: "16" e "16g" diventano entrambi 16,00G). Unita' BINARIE (1024),
# come quelo_part_human_bytes_dec2, cosi' l'inserito torna identico a video.
# Vuoto = return 2 (segnale "tutto lo spazio", gestito dal chiamante).
# Stampa i settori su stdout e return 0; return 1 se non valida.
quelo_part_size_parse_dec() {
  local input="$1" num unit mult sectors
  input="${input//[[:space:]]/}"
  [[ -n "${input}" ]] || return 2
  input="${input//,/.}"
  if [[ "${input}" =~ ^([0-9]+(\.[0-9]+)?)([kKmMgGtTpP]?)$ ]]; then
    num="${BASH_REMATCH[1]}"
    unit="${BASH_REMATCH[3]}"
  else
    return 1
  fi
  case "${unit,,}" in
    k) mult=1024 ;;
    m) mult=1048576 ;;
    g) mult=1073741824 ;;
    t) mult=1099511627776 ;;
    p) mult=1125899906842624 ;;
    *) mult=1073741824 ;;   # numero nudo = G
  esac
  sectors="$(awk -v n="${num}" -v m="${mult}" 'BEGIN{s=int(n*m/512); if(s<0) s=0; printf "%d", s}')"
  [[ "${sectors}" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "${sectors}"
  return 0
}

# ---------------------------------------------------------------------------
# Fase 5a: scrittura tabella (DORMIENTE — nessun collegamento al menu).
# Traduce il modello DOPO in un dump sfdisk completo e lo scrive sul disco.
# Testata SOLO su disco virtuale (loop device su file immagine), mai sulla macchina,
# finche' la tappa 5d non la collega alla voce APPLICA con quelo_safety_confirm.
# Il mkfs e' la tappa 5b; la creazione tabella dos/gpt e' la 5c.
# ---------------------------------------------------------------------------

# Type sfdisk della partizione dato il filesystem e il tipo di tabella.
# MBR: hex (7 ntfs/exfat, c fat32, 82 swap, 83 linux/raw). GPT: UUID.
# $1 = fs, $2 = pttype (dos|gpt). Stampa il type.
quelo_part_fs_to_type() {
  local fs="$1" pttype="${2:-dos}"
  fs="$(quelo_part_fs_norm "${fs}")"
  if [[ "${pttype}" == "gpt" ]]; then
    case "${fs}" in
      swap) printf '%s' '0657FD6D-A4AB-43C4-84E5-0933C84B4F4F' ;;
      ntfs|fat|exfat) printf '%s' 'EBD0A0A2-B9E5-4433-87C0-68B6B72699C7' ;;
      *) printf '%s' '0FC63DAF-8483-4772-8E79-3D69D8477DE4' ;;
    esac
  else
    case "${fs}" in
      swap) printf '%s' '82' ;;
      ntfs|exfat) printf '%s' '7' ;;
      fat) printf '%s' 'c' ;;
      *) printf '%s' '83' ;;
    esac
  fi
}

# Dal modello DOPO produce l'input sfdisk completo (label + righe partizione).
# Ignora i segmenti liberi (sfdisk scrive solo le partizioni); il modello e'
# gia' ordinato per start. $1 = modello, $2 = pttype.
quelo_part_model_to_sfdisk() {
  local model="$1" pttype="${2:-dos}"
  local kind node start size fstype label typ
  printf 'label: %s\n' "${pttype}"
  while IFS='|' read -r kind node start size fstype label; do
    [[ "${kind}" == "part" ]] || continue
    [[ "${start}" =~ ^[0-9]+$ && "${size}" =~ ^[0-9]+$ ]] || continue
    typ="$(quelo_part_fs_to_type "${fstype}" "${pttype}")"
    printf 'start=%s, size=%s, type=%s\n' "${start}" "${size}" "${typ}"
  done <<<"${model}"
}

# Fa vedere al kernel la tabella nuova (speculare a quelo_kernel_add_new_parts,
# ma autosufficiente: questa libreria non deve dipendere dall'ordine di source).
quelo_part_reread() {
  local disk="$1"
  partprobe "${disk}" 2>/dev/null || true
  if command -v partx >/dev/null 2>&1; then
    partx --update "${disk}" 2>/dev/null || true
    partx -a "${disk}" 2>/dev/null || true
  fi
}

# Scrive la tabella del modello DOPO sul disco (dump sfdisk completo). DORMIENTE.
# $1 = disk, $2 = modello DOPO, $3 = pttype opzionale (default: letta dal disco).
# Ritorna 0/1. Non fa mkfs (tappa 5b). Non scrive se il disco non e' un block
# device o la tabella non e' dos/gpt.
quelo_part_write_table() {
  local disk="$1" model="$2" pttype="${3:-}"
  local input ok=0 out
  [[ -b "${disk}" ]] || return 1
  [[ -z "${pttype}" ]] && pttype="$(quelo_part_pttype "${disk}")"
  [[ "${pttype}" == "dos" || "${pttype}" == "gpt" ]] || return 1
  input="$(quelo_part_model_to_sfdisk "${model}" "${pttype}")" || return 1
  # --no-reread: il disco puo' essere in uso; la tabella si rilegge dopo con
  # quelo_part_reread. Fallback --force (pattern quelo_sfdisk_append_exfat).
  # L'esito va SEMPRE a log: un fallimento silenzioso non e' piu' ammesso.
  if out="$(printf '%s\n' "${input}" | sfdisk --wipe always --no-reread "${disk}" 2>&1)"; then
    ok=1
  elif out="$(printf '%s\n' "${input}" | sfdisk --wipe always --no-reread --force "${disk}" 2>&1)"; then
    ok=1
  fi
  if (( ok )); then
    logger -t quelo-part "write_table ${disk} (${pttype}): OK"
    # Geometria reale scritta (start/size/type di ogni partizione): senza questi
    # settori la contiguita' (o i buchi) non e' diagnosticabile dal log.
    logger -t quelo-part "tabella ${disk}: $(printf '%s' "${input}" | tr '\n' ';')"
  else
    logger -t quelo-part "write_table ${disk} (${pttype}): FALLITO: ${out}"
    logger -t quelo-part "tabella ${disk} (tentata): $(printf '%s' "${input}" | tr '\n' ';')"
    return 1
  fi
  quelo_part_reread "${disk}"
  return 0
}

# ---------------------------------------------------------------------------
# Fase 5b: formattazione filesystem (DORMIENTE — nessun collegamento al menu).
# mkfs sul node; se il node e' busy (disco live montato intero) riprova su un
# loop device sul range della partizione (pattern quelo_mkfs_exfat_via_loop).
# ---------------------------------------------------------------------------

# mkfs diretto sul node. $1 = node, $2 = fs normalizzato, $3 = label (vuoto = nessuna).
# stdin rediretto da /dev/null: alcuni mkfs (ntfs/exfat) chiederebbero conferma
# interattiva e, dentro un while-read su process substitution, mangerebbero le
# righe della lista troncando il loop di formattazione multipla.
quelo_part_mkfs_direct() {
  local node="$1" fs="$2" label="$3"
  local -a args=()
  local out rc
  case "${fs}" in
    ext4)  args=(-q -F); [[ -n "${label}" ]] && args+=(-L "${label}"); out="$(mkfs.ext4 "${args[@]}" "${node}" 2>&1 </dev/null)"; rc=$? ;;
    ntfs)  args=(-f);    [[ -n "${label}" ]] && args+=(-L "${label}"); out="$(mkfs.ntfs "${args[@]}" "${node}" 2>&1 </dev/null)"; rc=$? ;;
    fat)                 [[ -n "${label}" ]] && args+=(-n "${label}"); out="$(mkfs.vfat "${args[@]}" "${node}" 2>&1 </dev/null)"; rc=$? ;;
    exfat)               [[ -n "${label}" ]] && args+=(-L "${label}"); out="$(mkfs.exfat "${args[@]}" "${node}" 2>&1 </dev/null)"; rc=$? ;;
    swap)  args=(-f);    [[ -n "${label}" ]] && args+=(-L "${label}"); out="$(mkswap "${args[@]}" "${node}" 2>&1 </dev/null)"; rc=$? ;;
    *) return 1 ;;
  esac
  if (( rc == 0 )); then
    logger -t quelo-part "mkfs ${node} (${fs}): OK"
  else
    logger -t quelo-part "mkfs ${node} (${fs}): FALLITO rc=${rc}: ${out}"
  fi
  return "${rc}"
}

# mkfs via loop device sul range della partizione (node busy). $1/$2/$3 = node/fs/label.
quelo_part_mkfs_loop() {
  local node="$1" fs="$2" label="$3"
  local disk name start secs loop rc
  disk=$(lsblk -ndno PKNAME "${node}" 2>/dev/null | head -1)
  [[ -n "${disk}" ]] || return 1
  name=$(basename "${node}")
  start=$(cat "/sys/block/${disk}/${name}/start" 2>/dev/null) || return 1
  secs=$(cat "/sys/block/${disk}/${name}/size" 2>/dev/null) || return 1
  [[ -n "${start}" && -n "${secs}" && "${secs}" -gt 0 ]] || return 1
  loop=$(losetup -f --show --offset $((start * 512)) --sizelimit $((secs * 512)) "/dev/${disk}") || return 1
  quelo_part_mkfs_direct "${loop}" "${fs}" "${label}"
  rc=$?
  losetup -d "${loop}" 2>/dev/null || true
  return "${rc}"
}

# Dopo un mkfs ext4, monta la radice e la rende 1777 (sticky + world-writable),
# cosi' la partizione e' usabile da utente normale come unita' esterna (come una
# penna USB condivisa). Best-effort: se il mount fallisce (disco occupato) non
# fa nulla e la partizione resta un ext4 valido (solo root-owned). Ritorna 0.
quelo_part_mkfs_post_ext4() {
  local node="$1"
  local mnt loop="" disk name start secs
  mnt="$(mktemp -d /tmp/quelo-ext4-mnt.XXXXXX 2>/dev/null)" || return 0
  # 1) mount diretto del node.
  if ! mount -t ext4 "${node}" "${mnt}" 2>/dev/null; then
    # 2) fallback via loop device sul range della partizione (node busy).
    disk=$(lsblk -ndno PKNAME "${node}" 2>/dev/null | head -1)
    name=$(basename "${node}")
    if [[ -n "${disk}" ]]; then
      start=$(cat "/sys/block/${disk}/${name}/start" 2>/dev/null || true)
      secs=$(cat "/sys/block/${disk}/${name}/size" 2>/dev/null || true)
      if [[ -n "${start}" && -n "${secs}" && "${secs}" -gt 0 ]]; then
        loop=$(losetup -f --show --offset $((start * 512)) --sizelimit $((secs * 512)) "/dev/${disk}" 2>/dev/null || true)
        [[ -n "${loop}" ]] && mount -t ext4 "${loop}" "${mnt}" 2>/dev/null || true
      fi
    fi
  fi
  if mountpoint -q "${mnt}" 2>/dev/null; then
    chmod 1777 "${mnt}" 2>/dev/null || true
    sync
    umount "${mnt}" 2>/dev/null || true
  fi
  [[ -n "${loop}" ]] && losetup -d "${loop}" 2>/dev/null || true
  rmdir "${mnt}" 2>/dev/null || true
  return 0
}

# Formatta una partizione con il suo filesystem + etichetta. DORMIENTE.
# $1 = node (/dev/sdXN), $2 = fs, $3 = label (vuoto = nessuna).
# Ritorna 0/1. raw/vuota -> salta (return 0, nessun mkfs).
quelo_part_mkfs() {
  local node="$1" fs="$2" label="${3:-}"
  local norm lbl rc=0
  [[ -b "${node}" ]] || return 1
  norm="$(quelo_part_fs_norm "${fs}")"
  case "${norm}" in
    ""|raw) return 0 ;;
    ext4) lbl="${label:0:16}" ;;
    ntfs) lbl="${label:0:128}" ;;
    fat|exfat) lbl="${label:0:11}" ;;
    swap) lbl="${label:0:15}" ;;
    *) return 1 ;;
  esac
  quelo_part_mkfs_direct "${node}" "${norm}" "${lbl}" || quelo_part_mkfs_loop "${node}" "${norm}" "${lbl}"
  rc=$?
  ((rc == 0)) || return "${rc}"
  # ext4 appena creato: radice root-only; rendila 1777 (sticky world-writable)
  # per usarla da utente normale. Best-effort: non fa fallire l'APPLICA.
  [[ "${norm}" == "ext4" ]] && quelo_part_mkfs_post_ext4 "${node}"
  return 0
}

# ---------------------------------------------------------------------------
# Fase 5d: verifica filesystem in SOLA LETTURA dopo la formattazione.
# Non ripara mai: serve solo a confermare che il mkfs e' andato a buon fine e
# che il tipo e' riconosciuto. NTFS non ha un fsck su Linux: si usa ntfsinfo
# (sonda in lettura); se il tool manca o da' esito ambiguo -> non bloccante.
# ---------------------------------------------------------------------------

# Verifica read-only un filesystem appena creato.
# $1 = node, $2 = fs (normalizzato), $3 = tag logger (default quelo-part).
# Ritorna 0 = ok, 1 = non ok, 2 = non verificabile (tool assente / esito ambiguo).
quelo_part_fsck() {
  local node="$1" fs="$2" tag="${3:-quelo-part}"
  local norm out rc
  [[ -b "${node}" ]] || return 1
  norm="$(quelo_part_fs_norm "${fs}")"
  case "${norm}" in
    ""|raw) return 0 ;;
    ext4)
      type -P e2fsck >/dev/null 2>&1 || return 2
      out="$(e2fsck -fn "${node}" 2>&1 </dev/null)"; rc=$?
      if (( rc <= 1 )); then
        logger -t "${tag}" "fsck ${node} (ext4): OK"
        return 0
      fi
      logger -t "${tag}" "fsck ${node} (ext4): NON OK rc=${rc}: ${out}"
      return 1
      ;;
    fat)
      type -P fsck.fat >/dev/null 2>&1 || return 2
      # -a auto-ripara: il "dirty bit" (FAT non smontato pulitamente, tipico
      # dell'ESP) viene corretto e la destinazione resta pulita per il boot.
      # rc=1 = "errori corretti" → da trattare come OK.
      out="$(fsck.fat -a "${node}" 2>&1 </dev/null)"; rc=$?
      if (( rc <= 1 )); then
        logger -t "${tag}" "fsck ${node} (fat): OK (rc=${rc})"
        return 0
      fi
      logger -t "${tag}" "fsck ${node} (fat): NON OK rc=${rc}: ${out}"
      return 1
      ;;
    exfat)
      type -P fsck.exfat >/dev/null 2>&1 || return 2
      out="$(fsck.exfat -n "${node}" 2>&1 </dev/null)"; rc=$?
      if (( rc == 0 )); then logger -t "${tag}" "fsck ${node} (exfat): OK"; else logger -t "${tag}" "fsck ${node} (exfat): NON OK rc=${rc}: ${out}"; fi
      return "${rc}"
      ;;
    ntfs)
      type -P ntfsinfo >/dev/null 2>&1 || return 2
      out="$(ntfsinfo -m "${node}" 2>&1 </dev/null || true)"
      # ntfsinfo va a buon fine solo se riesce a montare il volume in lettura.
      if [[ "${out}" == *"Volume Information"* ]]; then
        logger -t "${tag}" "fsck ${node} (ntfs): OK"
        return 0
      fi
      logger -t "${tag}" "fsck ${node} (ntfs): NON OK: ${out}"
      return 1
      ;;
    swap)
      type -P blkid >/dev/null 2>&1 || return 2
      out="$(blkid -o value -s TYPE "${node}" 2>/dev/null </dev/null || true)"
      if [[ "${out}" == "swap" ]]; then
        logger -t "${tag}" "fsck ${node} (swap): OK"
        return 0
      fi
      logger -t "${tag}" "fsck ${node} (swap): NON OK (tipo=${out:-vuoto})"
      return 1
      ;;
    *) return 2 ;;
  esac
}

# ---------------------------------------------------------------------------
# Fase 5c: crea tabella partizioni dos/gpt (DORMIENTE — nessun collegamento al
# menu). Distrugge la tabella esistente: la conferma distruttiva e il dialogo
# vuoto/non-vuoto vivono interamente nella tappa 5d, NON qui.
# ---------------------------------------------------------------------------

# Crea una tabella partizioni dos o gpt vuota sul disco. DORMIENTE.
# $1 = disk, $2 = tipo (dos|gpt). Ritorna 0/1.
quelo_part_create_table() {
  local disk="$1" type="${2:-dos}"
  local ok=0 out
  [[ -b "${disk}" ]] || return 1
  [[ "${type}" == "dos" || "${type}" == "gpt" ]] || return 1
  if out="$(printf 'label: %s\n' "${type}" | sfdisk --wipe always --no-reread --force "${disk}" 2>&1)"; then
    ok=1
  elif out="$(printf 'label: %s\n' "${type}" | sfdisk --wipe always --force "${disk}" 2>&1)"; then
    ok=1
  fi
  if (( ok )); then
    logger -t quelo-part "create_table ${disk} (${type}): OK"
  else
    logger -t quelo-part "create_table ${disk} (${type}): FALLITO: ${out}"
    return 1
  fi
  quelo_part_reread "${disk}"
  return 0
}

# ---------------------------------------------------------------------------
# Fase 5f: ridimensionamento filesystem (DORMIENTE — collegata alla voce [6]
# Resize). Ridimensiona il FILESYSTEM, non la tabella: quella la gestisce il
# chiamante (la scrive PRIMA per grow, DOPO per shrink). swap = ricrea la firma
# (nessun dato da preservare). exfat = solo ALLARGA (exfat-resize, vendored in
# /usr/local/sbin): la riduzione exFAT non e' supportata da alcun tool libero.
# stdin rediretto da /dev/null: ntfsfix/fatresize possono chiedere conferma
# interattiva (pattern gia' usato per mkfs/fsck).
# ---------------------------------------------------------------------------

# Ridimensiona il filesystem di una partizione. $1 = node, $2 = fs normalizzato,
# $3 = nuova dimensione in settori, $4 = grow|shrink, $5 = label (per swap).
# Ritorna 0 = ok, 1 = errore, 2 = tool assente, 3 = fs non supportato
# (exfat shrink; exfat grow e' supportato via exfat-resize).
quelo_part_fs_resize() {
  local node="$1" fs="$2" newsize="$3" dir="$4" label="${5:-}"
  local norm out rc=0 fx frc
  [[ -b "${node}" ]] || return 1
  norm="$(quelo_part_fs_norm "${fs}")"
  case "${norm}" in
    ext4)
      type -P resize2fs >/dev/null 2>&1 || return 2
      if [[ "${dir}" == "shrink" ]]; then
        out="$(resize2fs -f -p "${node}" "${newsize}s" 2>&1 </dev/null)"; rc=$?
      else
        out="$(resize2fs -f -p "${node}" 2>&1 </dev/null)"; rc=$?
      fi
      ;;
    ntfs)
      type -P ntfsresize >/dev/null 2>&1 || return 2
      if [[ "${dir}" == "shrink" ]]; then
        out="$(ntfsresize -f -P --size "$((newsize * 512))" "${node}" 2>&1 </dev/null)"; rc=$?
      else
        out="$(ntfsresize -f -P "${node}" 2>&1 </dev/null)"; rc=$?
      fi
      # ntfsresize lascia SEMPRE il volume "scheduled for check" (dirty): e'
      # voluto perche' Windows esegua chkdsk al primo avvio. Ma su un volume
      # appena creato e appena ridimensionato non c'e' nulla da verificare, e
      # il flag dirty fa si' che ntfs3/udisks (caja) rifiutino il mount con
      # "bad superblock". Si pulisce DOPO un resize riuscito, non prima.
      if (( rc == 0 )) && type -P ntfsfix >/dev/null 2>&1; then
        fx="$(ntfsfix -d "${node}" 2>&1 </dev/null)"; frc=$?
        logger -t quelo-part "ntfsfix -d ${node} (clear dirty): rc=${frc} ${fx}"
      fi
      ;;
    fat)
      type -P fatresize-quelo >/dev/null 2>&1 || return 2
      # fatresize-quelo (vendored in /usr/local/sbin, fork 1.0.4 patchato):
      # ridimensiona SOLO il filesystem, senza toccare la geometria della
      # partizione ne' la tabella (che gestisce Quelo con sfdisk). Il fatresize
      # Debian 1.1.x e' rotto (perde la cifra della partizione e riscriverebbe
      # la tabella con ped_disk_commit): non si usa.
      if [[ "${dir}" == "shrink" ]]; then
        out="$(fatresize-quelo -s "$((newsize * 512))" "${node}" 2>&1 </dev/null)"; rc=$?
      else
        out="$(fatresize-quelo -s max "${node}" 2>&1 </dev/null)"; rc=$?
      fi
      ;;
    swap)
      type -P mkswap >/dev/null 2>&1 || return 2
      if [[ -n "${label}" ]]; then
        out="$(mkswap -f -L "${label}" "${node}" 2>&1 </dev/null)"; rc=$?
      else
        out="$(mkswap -f "${node}" 2>&1 </dev/null)"; rc=$?
      fi
      ;;
    exfat)
      # exfat-resize e' vendored in /usr/local/sbin: se non e' nel PATH lo si
      # usa per percorso assoluto (il PATH dei servizi puo' non contenerlo).
      local exfat_bin="exfat-resize"
      if ! type -P exfat-resize >/dev/null 2>&1; then
        if [[ -x /usr/local/sbin/exfat-resize ]]; then
          exfat_bin="/usr/local/sbin/exfat-resize"
        else
          return 2
        fi
      fi
      if [[ "${dir}" == "shrink" ]]; then
        # La riduzione exFAT non e' supportata da alcun tool libero.
        return 3
      fi
      # Grow: exfat-resize riempie il filesystem fino alla nuova dimensione
      # (byte). La partizione e' gia' stata allargata dalla scrittura tabella.
      out="$("${exfat_bin}" "${node}" "$((newsize * 512))" 2>&1 </dev/null)"; rc=$?
      ;;
    ""|raw) return 0 ;;   # nessun filesystem: niente da ridimensionare
    *) return 2 ;;
  esac
  # Esito SEMPRE a log con rc + output (successo e fallimento): senza l'output
  # del comando non c'e' diagnosi se il resize "riesce" ma lascia qualcosa di
  # storto (es. dirty flag NTFS, size arrotondata).
  if (( rc == 0 )); then
    logger -t quelo-part "fs_resize ${node} (${norm} ${dir}): OK rc=0: ${out}"
  else
    logger -t quelo-part "fs_resize ${node} (${norm} ${dir}): FALLITO rc=${rc}: ${out}"
  fi
  return "${rc}"
}

# Byte occupati (dati) dal filesystem della partizione $1 (node). Sola lettura:
# non monta e non tocca il disco. Restituisce il numero su stdout, oppure niente
# se non misurabile (swap/exfat/raw/tool assenti o output illeggibile).
# ext4/3/2: dumpe2fs -h (Block count - Free blocks) * Block size.
# ntfs:     ntfsresize -i  ("You might resize at N bytes" = dati occupati).
# fat:      fatresize-quelo -i   ("Min size: N" = dimensione minima teorica ~ occupato).
quelo_part_fs_used() {
  local node="$1" fs out blocks free bsize used
  [[ -b "${node}" ]] || return 0
  fs="$(quelo_part_blkid_field "${node}" TYPE 2>/dev/null || true)"
  fs="$(quelo_part_fs_norm "${fs}")"
  case "${fs}" in
    ext4|ext3|ext2)
      type -P dumpe2fs >/dev/null 2>&1 || return 0
      out="$(dumpe2fs -h "${node}" 2>/dev/null)" || return 0
      blocks="$(awk '/^Block count:/{print $3}' <<<"${out}")"
      free="$(awk '/^Free blocks:/{print $3}' <<<"${out}")"
      bsize="$(awk '/^Block size:/{print $3}' <<<"${out}")"
      [[ "${blocks}" =~ ^[0-9]+$ && "${free}" =~ ^[0-9]+$ && "${bsize}" =~ ^[0-9]+$ ]] || return 0
      (( blocks > free )) || return 0
      used=$(( (blocks - free) * bsize ))
      (( used >= 0 )) || return 0
      printf '%s\n' "${used}"
      ;;
    ntfs)
      type -P ntfsresize >/dev/null 2>&1 || return 0
      out="$(ntfsresize -i "${node}" 2>/dev/null)" || return 0
      used="$(sed -n 's/.*[Yy]ou might resize at \([0-9][0-9]*\) bytes.*/\1/p' <<<"${out}" | head -1)"
      [[ "${used}" =~ ^[0-9]+$ ]] && printf '%s\n' "${used}"
      ;;
    fat)
      type -P fatresize-quelo >/dev/null 2>&1 || return 0
      out="$(fatresize-quelo -i "${node}" 2>/dev/null)" || return 0
      used="$(awk '/Min size:/{print $3}' <<<"${out}")"
      [[ "${used}" =~ ^[0-9]+$ ]] && printf '%s\n' "${used}"
      ;;
    *) return 0 ;;
  esac
  return 0
}

# Risolve le partizioni da ridimensionare per un APPLICA. Per ogni op "resize"
# stampa "key|finalnode|fs|newsize|direzione|label". key = nodo attuale (usato
# per lo shrink, PRIMA della scrittura tabella); finalnode = nodo dopo la
# scrittura (per grow); direzione = grow|shrink (swap -> sempre grow: si ricrea
# dopo). Solo partizioni gia' esistenti (chiave = nodo reale). $1=disk,
# $2=before, $3=after, $4=ops.
quelo_part_resolve_resize() {
  local disk="$1" before="$2" after="$3" ops="$4"
  local -a W=() A_START=()
  local line op key newsize kind node s z f l
  local k=0 i idx start oldsize fs label dir
  while IFS='|' read -r kind node s z f l; do
    [[ "${kind}" == "part" ]] || continue
    ((k++)); A_START+=("${s}")
  done <<<"${after}"
  while IFS= read -r line; do
    [[ -z "${line//[[:space:]]/}" || "${line}" == "#"* ]] && continue
    read -r -a W <<<"${line}"
    op="${W[0]:-}"
    [[ "${op}" == "resize" ]] || continue
    key="${W[1]:-}"; newsize="${W[2]:-}"
    [[ "${newsize}" =~ ^[0-9]+$ && "${newsize}" -gt 0 ]] || continue
    start=""; oldsize=""; fs=""; label=""
    while IFS='|' read -r kind node s z f l; do
      [[ "${kind}" == "part" && "${node}" == "${key}" ]] || continue
      start="${s}"; oldsize="${z}"; fs="${f}"; label="${l}"
      break
    done <<<"${before}"
    [[ -n "${start}" ]] || continue
    (( newsize == oldsize )) && continue
    if [[ "${fs}" == "swap" ]]; then
      dir="grow"
    elif (( newsize > oldsize )); then
      dir="grow"
    else
      dir="shrink"
    fi
    idx=-1
    for ((i = 0; i < ${#A_START[@]}; i++)); do
      [[ "${A_START[i]}" == "${start}" ]] && { idx=$((i + 1)); break; }
    done
    ((idx > 0)) || continue
    printf '%s|%s|%s|%s|%s|%s\n' "${key}" "${disk}${idx}" "${fs}" "${newsize}" "${dir}" "${label}"
  done <<<"${ops}"
}

# Sposta fisicamente i settori grezzi di una partizione a un nuovo inizio
# (sfdisk --move-data). Indipendente dal filesystem: funziona anche su exFAT e
# swap, dove il resize non esiste. $1 = disk, $2 = node attuale, $3 = nuovo
# start in settori. --move-use-fsync: fsync dopo ogni blocco (piu' sicuro, piu'
# lento; la dimensione resta identica per vincolo di sfdisk). Ritorna 0 ok /
# 1 errore / 2 tool assente.
quelo_part_move_data() {
  local disk="$1" node="$2" newstart="$3"
  local n out rc
  [[ -b "${node}" ]] || return 1
  type -P sfdisk >/dev/null 2>&1 || return 2
  n="${node##*[!0-9]}"
  [[ "${n}" =~ ^[0-9]+$ ]] || return 1
  [[ "${newstart}" =~ ^[0-9]+$ && "${newstart}" -gt 0 ]] || return 1
  # Il nuovo inizio arriva via stdin (un solo settore assoluto); la size non
  # cambia. --move-data richiede -N per operare su una sola partizione.
  # NIENTE </dev/null>: sovrascriverebbe la pipe e sfdisk non riceverebbe il
  # nuovo start (fallimento silenzioso). L'esito va
  # SEMPRE a log (logger -> journal -> bundle QUELO-DATA), successo o errore.
  out="$(printf '%s\n' "${newstart}" | \
    sfdisk --move-data --move-use-fsync -N "${n}" "${disk}" 2>&1)"
  rc=$?
  if (( rc == 0 )); then
    logger -t quelo-part "move ${node} -> settore ${newstart}: OK"
    return 0
  fi
  logger -t quelo-part "move ${node} -> settore ${newstart}: FALLITO rc=${rc}: ${out}"
  return 1
}

# Risolve le partizioni da spostare. Per ogni op "move" stampa "key|newstart".
# key = nodo attuale (usato PRIMA della scrittura tabella); newstart = nuovo
# inizio in settori. Solo partizioni gia' esistenti (chiave = nodo reale) e solo
# se l'inizio cambia davvero. $1=disk, $2=before, $3=after, $4=ops.
quelo_part_resolve_move() {
  local disk="$1" before="$2" after="$3" ops="$4"
  local -a W=()
  local line op key newstart kind node s z f l
  while IFS= read -r line; do
    [[ -z "${line//[[:space:]]/}" || "${line}" == "#"* ]] && continue
    read -r -a W <<<"${line}"
    op="${W[0]:-}"
    [[ "${op}" == "move" ]] || continue
    key="${W[1]:-}"; newstart="${W[2]:-}"
    [[ "${newstart}" =~ ^[0-9]+$ && "${newstart}" -gt 0 ]] || continue
    local found=0 oldstart=""
    while IFS='|' read -r kind node s z f l; do
      [[ "${kind}" == "part" && "${node}" == "${key}" ]] && { found=1; oldstart="${s}"; break; }
    done <<<"${before}"
    ((found)) || continue
    (( newstart == oldstart )) && continue
    printf '%s|%s\n' "${key}" "${newstart}"
  done <<<"${ops}"
}

# ---------------------------------------------------------------------------
# Report via email a fine APPLICA (facoltativo, best-effort).
# L'indirizzo si scrive nella pagina RESIZE/MOVE e vive in RAM (un file) da
# quando premi Invio fino all'APPLICA, che lo consuma e lo cancella: la volta
# dopo riparte vuoto. Il form gira dentro $( ),
# quindi una variabile impostata li' non arriverebbe al chiamante.
# ---------------------------------------------------------------------------
quelo_part_report_file() {
  local d=/run/quelo-du
  [[ -d "${d}" && -w "${d}" ]] || d=/tmp
  printf '%s/quelo-part-report-to' "${d}"
}

quelo_part_report_save() {
  local to="$1" f
  [[ -n "${to}" ]] || return 0
  f="$(quelo_part_report_file)"
  if printf '%s\n' "${to}" >"${f}" 2>/dev/null; then
    logger -t quelo-part "report: indirizzo impostato per la prossima APPLICA" 2>/dev/null || true
    return 0
  fi
  logger -t quelo-part "report: impossibile salvare l indirizzo in ${f}" 2>/dev/null || true
  return 1
}

# Legge e CANCELLA l'indirizzo (consumo: vale per una sola APPLICA).
quelo_part_report_take() {
  local f out
  f="$(quelo_part_report_file)"
  out="$(cat "${f}" 2>/dev/null || true)"
  [[ -n "${out}" ]] && rm -f "${f}" 2>/dev/null
  printf '%s' "${out}"
}

# Corpo comune del report: disco + ora di inizio.
quelo_part_report_body() {
  local disk="$1" t0="$2" ore
  ore="$(date -d "@${t0}" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date '+%Y-%m-%d %H:%M:%S')"
  printf '%s\n%s\n' \
    "$(quelo_fmt "${T_PT_MAIL_B_DISK:-Disco: @D@}" "D=${disk}")" \
    "$(quelo_fmt "${T_PT_MAIL_B_TIME:-Inizio: @S@}" "S=${ore}")"
}

# $1=esito  $2=disco  $3=epoch inizio  $4=indirizzo  $5=motivo (facoltativo)
# Scorciatoia per le uscite di APPLICA che hanno solo un motivo da aggiungere:
# corpo standard (disco + inizio) + motivo, poi la mail vera e propria.
quelo_part_report_send_note() {
  local esito="$1" disk="$2" t0="$3" to="$4" note="${5:-}"
  local body
  body="$(quelo_part_report_body "${disk}" "${t0}")"
  [[ -n "${note}" ]] && body+=$'\n'"${note}"
  quelo_part_send_report "${esito}" "${disk}" "${t0}" "${to}" "${body}"
}

# $1=esito  $2=disco  $3=epoch inizio  $4=indirizzo  $5=corpo
# Lascia in QUELO_PART_REPORT_NOTE la nota da mostrare (vuota se non c'e' nulla
# da dire). Non cambia MAI l'esito dell'operazione: la mail e' best-effort.
quelo_part_send_report() {
  local esito="$1" disk="$2" t0="$3" to="$4" body="$5"
  local subj_tpl="${6:-${T_PT_MAIL_SUBJ:-Quelo APPLICA @D@ - @E@}}"
  local subj logf msgfile html rc jlog
  QUELO_PART_REPORT_NOTE=""
  [[ -n "${to}" ]] || return 0
  if ! command -v msmtp >/dev/null 2>&1; then
    QUELO_PART_REPORT_NOTE="$(quelo_fmt "${T_PT_MAIL_ERR:-Report NON inviato: @R@.}" "R=${T_PT_MAIL_NO_MSMTP:-msmtp assente}")"
    logger -t quelo-part "report: NON inviato (msmtp assente)" 2>/dev/null || true
    return 1
  fi
  if ! declare -F quelo_email_load >/dev/null 2>&1; then
    QUELO_PART_REPORT_NOTE="$(quelo_fmt "${T_PT_MAIL_ERR:-Report NON inviato: @R@.}" "R=${T_PT_MAIL_NO_LIB:-libreria email assente}")"
    logger -t quelo-part "report: NON inviato (libreria email assente)" 2>/dev/null || true
    return 1
  fi
  quelo_email_load 2>/dev/null || true
  if ! quelo_email_is_configured 2>/dev/null; then
    QUELO_PART_REPORT_NOTE="$(quelo_fmt "${T_PT_MAIL_ERR:-Report NON inviato: @R@.}" "R=${T_PT_MAIL_NO_CFG:-email non configurata in RETE}")"
    logger -t quelo-part "report: NON inviato (email non configurata)" 2>/dev/null || true
    return 1
  fi
  quelo_email_write_msmtprc "$(quelo_profile_session_get 2>/dev/null || true)" 2>/dev/null || true
  subj="$(quelo_fmt "${subj_tpl}" "D=${disk}" "E=${esito}")"
  # Il motore partizioni scrive nel journal, non su file: si estrae qui.
  logf="$(mktemp "/tmp/quelo-applica-$(date '+%Y%m%d-%H%M')-XXXX.log" 2>/dev/null)" || logf=""
  if [[ -n "${logf}" ]]; then
    # Il motore scrive nel journal: prima si ESTRAE, poi si decide se allega.
    # (Un file con la sola intestazione non e' un log: non va allegato.)
    if [[ "${t0}" =~ ^[0-9]+$ ]]; then
      jlog="$(journalctl -t quelo-part --since "@${t0}" --no-pager 2>/dev/null || true)"
    else
      jlog="$(journalctl -t quelo-part -n 500 --no-pager 2>/dev/null || true)"
    fi
    if [[ -z "${jlog}" ]]; then
      jlog="$(journalctl -t quelo-part -n 200 --no-pager 2>/dev/null || true)"
    fi
    if [[ -n "${jlog}" ]]; then
      { printf '== %s ==\n' "${subj}"; printf '%s\n' "${jlog}"; } >"${logf}" 2>/dev/null || true
    fi
    if [[ -s "${logf}" ]]; then
      body+=$'\n\n'"$(quelo_fmt "${T_PT_MAIL_B_LOG:-Log del motore allegato: @F@}" "F=${logf##*/}")"
    else
      rm -f "${logf}"; logf=""
      body+=$'\n\n'"${T_PT_MAIL_B_NOLOG:-Log non allegato (journal non leggibile).}"
    fi
  fi
  msgfile="$(mktemp /tmp/quelo-applica-mail.XXXXXX 2>/dev/null)" || { [[ -n "${logf}" ]] && rm -f "${logf}"; return 1; }
  html="$(quelo_email_report_html "${T_PT_MAIL_PROC:-APPLICA}" "${disk##*/}" "${esito}" "${body}" 2>/dev/null || true)"
  if [[ -n "${logf}" ]]; then
    quelo_email_compose "${msgfile}" "${to}" "${subj}" "${body}" "${html}" "${logf}" 2>/dev/null || { rm -f "${msgfile}" "${logf}"; QUELO_PART_REPORT_NOTE="$(quelo_fmt "${T_PT_MAIL_ERR:-Report NON inviato: @R@.}" "R=${T_PT_MAIL_FAIL:-invio fallito}")"; return 1; }
  else
    quelo_email_compose "${msgfile}" "${to}" "${subj}" "${body}" "${html}" 2>/dev/null || { rm -f "${msgfile}"; QUELO_PART_REPORT_NOTE="$(quelo_fmt "${T_PT_MAIL_ERR:-Report NON inviato: @R@.}" "R=${T_PT_MAIL_FAIL:-invio fallito}")"; return 1; }
  fi
  msmtp --read-envelope-from -t <"${msgfile}" 2>/dev/null
  rc=$?
  rm -f "${msgfile}" "${logf}"
  if (( rc == 0 )); then
    QUELO_PART_REPORT_NOTE="$(quelo_fmt "${T_PT_MAIL_OK:-Report inviato a: @S@.}" "S=${to}")"
    logger -t quelo-part "report: inviato (${esito})" 2>/dev/null || true
    return 0
  fi
  QUELO_PART_REPORT_NOTE="$(quelo_fmt "${T_PT_MAIL_ERR:-Report NON inviato: @R@.}" "R=${T_PT_MAIL_FAIL:-invio fallito}")"
  logger -t quelo-part "report: invio fallito (msmtp rc=${rc})" 2>/dev/null || true
  return 1
}

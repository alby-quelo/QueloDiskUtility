#!/bin/bash
# Quelo Disk Utility — layer TUI della sezione "Partiziona Dischi".
#
# Scheletro (fase 4b): ingresso (scelta disco), ciclo editor con le due barre
# PRIMA/DOPO, e menu filesystem. Le operazioni (crea/cancella/formatta) sono
# stub "in arrivo" che verranno riempiti nelle fasi 4c/4d/4e.
#
# Dipende da quelo-partition-lib.sh (motore, fasi 1-4a) e dalle primitive di
# quelo-tui-common.sh. In fase 6 questo file verra' sorgente da quelo-tui e la
# voce 6 del menu principale chiamera' screen_partitions.

# Operazioni pendenti (stringa multi-linea, formato del motore):
#   del <chiave> / new <chiave> <start> <size> <fs> <label> / set <chiave> <fs> <label>
QUELO_PART_OPS=""

# ---------------------------------------------------------------------------
# Ingresso: scelta del disco, poi ciclo editor. Ritorna "menu"/"back" via echo.
# ---------------------------------------------------------------------------
screen_partitions() {
  local live disks disk pick rc nav dest
  live="$(quelo_live_disk 2>/dev/null || true)"
  while true; do
    mapfile -t disks < <(quelo_part_list_disks "${live}" 2>/dev/null)
    if ((${#disks[@]} == 0)); then
      quelo_pause_msg "${T_PT_TITLE:-PARTIZIONA DISCHI}" "${T_PT_NODISK:-Nessun disco modificabile (solo il live).}"
      dest="$(quelo_nav_pause $? || true)"
      echo "${dest:-back}"
      return 0
    fi
    pick="$(quelo_tui_list_pick "${T_PT_TITLE:-PARTIZIONA DISCHI}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" -- "${disks[@]}")"
    rc=$?
    nav="$(quelo_nav)"
    dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
    [[ -n "${dest}" ]] && { echo "${dest}"; return 0; }
    disk="${disks[$((pick - 1))]}"
    QUELO_PART_OPS=""
    quelo_part_editor_loop "${disk}"
    rc=$?
    case "${rc}" in
      3) echo menu; return 0 ;;
      2) echo intro; return 0 ;;   # tasto I/Help dall'editor -> INFORMAZIONI SISTEMA
      1|*) continue ;;   # ESC dall'editor -> torna alla scelta disco
    esac
  done
}

# ---------------------------------------------------------------------------
# Ciclo editor: disegna PRIMA/DOPO + lista operazioni, legge i tasti.
# Ritorna 3 = menu, 2 = tasto I (INFORMAZIONI SISTEMA), 1 = ESC (torna alla scelta disco).
# ---------------------------------------------------------------------------
quelo_part_editor_loop() {
  local disk="$1"
  local key sel=1 r i nops=6 op_rc hdest
  # full=1 = disegno completo (rilegge il disco per le barre); 0 = ridisegno
  # mirato. Due colonne: lista partizioni a SINISTRA, menu operazioni a DESTRA.
  local full=1 list_row0=0 prev_sel=0 last=0
  local ntot=8
  # Colonna attiva per le frecce: 1 = menu (default), 2 = lista partizioni.
  # TAB commuta.
  local col=1 lsel=0 lscroll=0 lvis=0 lcount=0 hisel=-1
  local leftw=36 rightcol=0 rightw=0 linew=0 ba=""
  local -a ops_lbl=("${T_PT_OP_NEW:-Crea partizione}" "${T_PT_OP_DEL:-Cancella partizione}" "${T_PT_OP_SET:-Formatta / etichetta}" "${T_PT_OP_NEWTABLE:-Nuova tabella (svuota disco)}" "${T_PT_OP_RESIZE:-Resize partizione}" "${T_PT_OP_MOVE:-Sposta partizione}")
  # Testo di ogni riga del menu (6 operazioni + Applica + Ripristina): cosi' il
  # disegno pieno e il ridisegno mirato usano la STESSA stringa.
  local -a row_lbl=()
  local _i
  for ((_i = 0; _i < nops; _i++)); do
    row_lbl+=("[$((_i + 1))]  ${ops_lbl[_i]}")
  done
  row_lbl+=("[A]  ${T_PT_L_APPLY:-Applica (scrive su disco)}" "[R]  ${T_PT_L_RESET:-Ripristina (annulla tutto)}")
  while true; do
    if (( full )); then
    # FORZA la pulizia della zona (contenuto + menu + legenda + riga vuota):
    # quelo_clear_menu_zone cancella davvero (ESC[K) ma solo se la geometria
    # cambia; tornando da una sottopagina (conferma, lista, form) la geometria
    # e' identica, quindi i suoi testi resterebbero a vista. Azzerando la chiave
    # la pulizia avviene a OGNI disegno pieno.
    QUELO_CLEAR_KEY=""
    quelo_submenu_frame
    r="$(quelo_draw_header_block "$(quelo_fmt "${T_PT_TITLE_DISK:-PARTIZIONA @DISK@}" "DISK=${disk}")")"
    r="${r//[^0-9]/}"
    [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
    # ATTUALE completo; DOPO solo titolo+barra: le righe della lista vanno
    # nella colonna di sinistra (norows = non disegnarle a tutta larghezza).
    ba="$(quelo_part_draw_before_after "${r}" "${disk}" "${QUELO_PART_OPS}" norows)"
    r="${ba%%$'\n'*}"
    # Righe della lista DOPO costruite QUI, non in subshell: gli array sono
    # globali e la TUI gira con set -u (un array mai assegnato la uccide).
    if [[ "${ba}" == *$'\n'* ]]; then
      quelo_part_build_rows "${ba#*$'\n'}"
    else
      quelo_part_build_rows ""
    fi
    # L'avviso "modifiche non ancora attive" NON sta piu' qui: e' una sola riga
    # in fondo alla zona (vedi sotto), cosi' non copre mai le colonne.
    # --- geometria a due colonne ---------------------------------------
    linew="$(quelo_menu_line_width)"
    [[ "${linew}" =~ ^[0-9]+$ ]] || linew=60
    leftw=36
    ((leftw > linew - 30)) && leftw=$((linew - 30))
    ((leftw < 20)) && leftw=20
    rightw=$((linew - leftw - 2))
    ((rightw < 20)) && rightw=20
    rightcol=$((MENU_COL + leftw + 2))
    list_row0="${r}"
    lcount=${#QUELO_PART_ROWS[@]}
    last="$(quelo_content_last_row 2>/dev/null || echo 0)"
    [[ "${last}" =~ ^[0-9]+$ ]] || last=0
    # Il menu (8 righe) deve stare SEMPRE tutto a schermo, altrimenti le voci in
    # basso diventano irraggiungibili. Se le liste
    # lunghe o il banner lo spingono sotto il bordo, lo si aggancia al fondo:
    # meglio il menu integro con la lista coperta in basso che un menu tagliato.
    if (( last >= ntot && list_row0 + ntot - 1 > last )); then
      list_row0=$((last - ntot + 1))
    fi
    lvis=$((last - list_row0 + 1))
    ((lvis < 0)) && lvis=0
    ((lvis > lcount)) && lvis=${lcount}
    # clamp di selezione e scorrimento
    ((lcount > 0)) || { lsel=0; lscroll=0; }
    ((lsel > lcount - 1)) && lsel=$((lcount - 1))
    ((lsel < 0)) && lsel=0
    ((lscroll > lcount - lvis)) && lscroll=$((lcount - lvis))
    ((lscroll < 0)) && lscroll=0
    # --- colonna sinistra: finestra lista + contatore nella testata DOPO --
    hisel=-1; [[ "${col}" == "2" ]] && hisel="${lsel}"
    quelo_part_draw_rows_window "${list_row0}" "${lscroll}" "${lvis}" "${MENU_COL}" "${leftw}" "${hisel}" "${C_MENU_SEL}"
    quelo_part_draw_counter "$((list_row0 - 2))" "$((MENU_COL + leftw))" 14 "${lscroll}" "${lvis}" "${lcount}"
    # --- colonna destra: menu operazioni SEMPRE intero -------------------
    quelo_part_draw_menu_rows "${list_row0}" "${rightcol}" "${rightw}" "${sel}" "${row_lbl[@]}"
    prev_sel="${sel}"
    quelo_status_set_after_content "$((list_row0 + ntot))"
    # Avviso "modifiche non ancora attive": UNA riga, come ultima riga della
    # zona (subito sopra la legenda), fuori dalle colonne.
    if [[ -n "${QUELO_PART_OPS//[[:space:]]/}" ]]; then
      quelo_put_line_raw "$(( $(quelo_legend_row) - 1 ))" "${C_ALARM}" \
        "${T_PT_BANNER_1:-*** MODIFICHE NON ANCORA ATTIVE - PREMI A PER ATTIVARLE ***}"
    fi
    quelo_put_legend "${T_PT_LEG_NAV:-↑↓ naviga  ·  [TAB] colonna  ·  [ESC] Indietro}"
    quelo_busy_stop
    # Esito dell'ultima APPLICA: DOPO busy_stop, che altrimenti cancella la riga
    # di stato (era quella dell'indicatore durante l'operazione).
    if [[ -n "${QUELO_PART_LAST_MSG:-}" ]]; then
      # Esito in fondo: riga vuota sopra il footer (legenda 37, vuota 38,
      # footer 39). Verde brillante = riuscito, giallo = avvisi, rosso = errore.
      quelo_put_line_raw "$(( $(quelo_legend_row) + 1 ))" "${QUELO_PART_LAST_COL:-${C_AZZURRO}}" "${QUELO_PART_LAST_MSG}"
      QUELO_PART_LAST_MSG=""
      QUELO_PART_LAST_COL=""
    fi
    full=0
    else
      # Ridisegno mirato: MAI la pagina intera, mai riletture del disco.
      last="$(quelo_content_last_row 2>/dev/null || echo 0)"
      [[ "${last}" =~ ^[0-9]+$ ]] || last=0
      if (( list_row0 > 0 && last > 0 )); then
        if [[ "${col}" == "2" ]]; then
          hisel="${lsel}"
          quelo_part_draw_rows_window "${list_row0}" "${lscroll}" "${lvis}" "${MENU_COL}" "${leftw}" "${hisel}" "${C_MENU_SEL}"
          quelo_part_draw_counter "$((list_row0 - 2))" "$((MENU_COL + leftw))" 14 "${lscroll}" "${lvis}" "${lcount}"
        else
          # Solo le due righe del menu che cambiano.
          if (( prev_sel >= 1 && prev_sel <= ntot )); then
            quelo_put_at "$((list_row0 + prev_sel - 1))" "${rightcol}" "${C_MENU}" "   ${row_lbl[prev_sel - 1]}" "${rightw}"
          fi
          quelo_put_at "$((list_row0 + sel - 1))" "${rightcol}" "${C_MENU_SEL}" " > ${row_lbl[sel - 1]}" "${rightw}"
        fi
        prev_sel="${sel}"
      else
        # Geometria non affidabile (layout cambiato, righe insufficienti).
        full=1
        continue
      fi
    fi
    key="$(quelo_read_key 2>/dev/null || true)"
    # --- colonna LISTA attiva: solo navigazione -------------------------
    # Invio e i tasti azione sono INERTI: un "4" per sbaglio sarebbe "Nuova
    # tabella" (svuota il disco). Si torna al menu con TAB.
    if [[ "${col}" == "2" ]]; then
      local lista_solo_nav=1
      case "${key}" in
        up)
          ((lsel > 0)) && lsel=$((lsel - 1))
          ((lsel < lscroll)) && lscroll="${lsel}"
          ;;
        down)
          ((lsel < lcount - 1)) && lsel=$((lsel + 1))
          ((lsel >= lscroll + lvis)) && lscroll=$((lsel - lvis + 1))
          ((lscroll < 0)) && lscroll=0
          ;;
        tab)
          col=1
          hisel=-1
          quelo_part_draw_rows_window "${list_row0}" "${lscroll}" "${lvis}" "${MENU_COL}" "${leftw}" "${hisel}" "${C_MENU_SEL}"
          quelo_part_draw_menu_rows "${list_row0}" "${rightcol}" "${rightw}" "${sel}" "${row_lbl[@]}"
          prev_sel="${sel}"
          continue
          ;;
        esc|m|M|i|I|h|H)
          lista_solo_nav=0
          ;;
        *) : ;;
      esac
      if ((lista_solo_nav)); then
        hisel="${lsel}"
        quelo_part_draw_rows_window "${list_row0}" "${lscroll}" "${lvis}" "${MENU_COL}" "${leftw}" "${hisel}" "${C_MENU_SEL}"
        quelo_part_draw_counter "$((list_row0 - 2))" "$((MENU_COL + leftw))" 14 "${lscroll}" "${lvis}" "${lcount}"
        continue
      fi
    fi
    case "${key}" in
      up)
        sel=$((sel - 1)); ((sel < 1)) && sel=${ntot}
        ;;
      down)
        sel=$((sel + 1)); ((sel > ntot)) && sel=1
        ;;
      tab)
        # Cambio colonna: le frecce passano alla lista partizioni.
        col=2
        ((lsel > lcount - 1)) && lsel=$((lcount - 1))
        ((lsel < 0)) && lsel=0
        hisel="${lsel}"
        quelo_part_draw_rows_window "${list_row0}" "${lscroll}" "${lvis}" "${MENU_COL}" "${leftw}" "${hisel}" "${C_MENU_SEL}"
        quelo_part_draw_menu_rows "${list_row0}" "${rightcol}" "${rightw}" "${sel}" "${row_lbl[@]}"
        prev_sel="${sel}"
        ;;
      enter|1|2|3|4|5|6|a|A)
        local choice="${key}"
        [[ "${choice}" == "enter" ]] && choice="${sel}"
        # Invio su Applica (7) e Ripristina (8) = gli stessi comandi di A e R.
        [[ "${choice}" == "7" ]] && choice="a"
        [[ "${choice}" == "8" ]] && choice="r"
        op_rc=0
        case "${choice}" in
          1) quelo_part_op_new "${disk}"; op_rc=$? ;;
          2) quelo_part_op_del "${disk}"; op_rc=$? ;;
          3) quelo_part_op_set "${disk}"; op_rc=$? ;;
          4) quelo_part_op_newtable "${disk}"; op_rc=$? ;;
          5) quelo_part_op_resize "${disk}"; op_rc=$? ;;
          6) quelo_part_op_move "${disk}"; op_rc=$? ;;
          a|A) quelo_part_apply "${disk}"; op_rc=$? ;;
          r|R) QUELO_PART_OPS=""; full=1 ;;
        esac
        [[ "${op_rc}" -eq 3 ]] && return 3
        # L'operazione puo' aver cambiato modello e barre: al giro dopo, disegno pieno.
        full=1
        ;;
      r|R)
        QUELO_PART_OPS=""
        full=1
        ;;
      esc)
        quelo_nav_busy
        return 1
        ;;
      m|M)
        quelo_nav_busy
        return 3
        ;;
      i|I)
        # Tasto I: INFO. Il chiamante (screen_partitions) lo propaga al menu
        # come "intro", che il ciclo principale converte in INFORMAZIONI SISTEMA.
        quelo_nav_busy
        return 2
        ;;
      h|H)
        # Help anche dall'editor partizioni; al ritorno si ridisegna la pagina.
        hdest="$(quelo_nav_help_page)"
        case "${hdest}" in
          menu) quelo_nav_busy; return 3 ;;
          intro) quelo_nav_busy; return 2 ;;
        esac
        full=1
        ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# Scelta filesystem. Stampa il valore (ext4|ntfs|fat32|exfat|swap|-),
# oppure ritorna 3 (menu) / 1 (back) senza stampare nulla.
# ---------------------------------------------------------------------------
quelo_part_menu_fs() {
  local pick rc nav dest
  pick="$(quelo_tui_menu_pick "FILESYSTEM" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" \
    1 "ext4" \
    2 "ntfs" \
    3 "fat32" \
    4 "exFAT" \
    5 "swap" \
    6 "${T_PT_FS_NONE:-nessuno (vuota)}")"
  rc=$?
  nav="$(quelo_nav)"
  dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
  if [[ -n "${dest}" ]]; then
    [[ "${dest}" == "menu" ]] && return 3
    return 1
  fi
  case "${pick}" in
    1) printf 'ext4\n' ;;
    2) printf 'ntfs\n' ;;
    3) printf 'fat32\n' ;;
    4) printf 'exfat\n' ;;
    5) printf 'swap\n' ;;
    *) printf '%s\n' '-' ;;
  esac
  return 0
}

# ---------------------------------------------------------------------------
# Operazioni: contratto 0 = fatto (resta nell'editor), 3 = menu (propaga),
# 1 = back (resta nell'editor). Le operazioni lavorano sul modello DOPO
# corrente (PRIMA + QUELO_PART_OPS), cosi' lo spazio/le partizioni riflettono
# le operazioni gia' accodate.
# ---------------------------------------------------------------------------

# Prossimo id sintetico @N per le partizioni nuove (max dei "new @N" + 1).
quelo_part_next_key() {
  local n=0 line k
  while IFS= read -r line; do
    [[ "${line}" == "new @"* ]] || continue
    k="${line#new @}"
    k="${k%% *}"
    [[ "${k}" =~ ^[0-9]+$ ]] && ((k > n)) && n="${k}"
  done <<<"${QUELO_PART_OPS}"
  printf '@%s\n' "$((n + 1))"
}

# Modello corrente (PRIMA + operazioni pendenti). Usato per elencare libero e
# partizioni nello stato "DOPO", non quello live.
quelo_part_current_model() {
  local disk="$1"
  quelo_part_apply_ops "$(quelo_part_read_model "${disk}")" "${QUELO_PART_OPS}"
}

# Legge un campo raw a carattere singolo (backspace \177/\b, Invio conferma,
# ESC annulla) partendo dal cursore corrente. Eco visibile. Stampa il valore su
# stdout; return 0 ok / 1 ESC. Raw come quelo_tui_input_password: su fbcon il
# backspace in cooked stampa il codice nudo invece di cancellare.
# $1/$2 facoltativi = riga/colonna del campo: se presenti, il cursore viene
# riposizionato a ogni tasto (il footer lo sposta sulla sua riga ogni 0,5 s).
quelo_part_form_field() {
  local row="${1:-}" col="${2:-}" input="" key rest reposition=0
  [[ "${row}" =~ ^[0-9]+$ && "${col}" =~ ^[0-9]+$ ]] && reposition=1
  quelo_tty_raw
  while true; do
    IFS= read -r -n1 -s key || break
    [[ -z "${key}" ]] && break
    if [[ "${key}" == $'\033' ]]; then
      IFS= read -r -n1 -s -t 0.05 rest || true
      [[ "${rest}" == "[" ]] && { IFS= read -r -n1 -s -t 0.05 rest || true; continue; }
      quelo_puts "${C_RESET}"
      quelo_nav_busy
      quelo_nav_write esc
      return 1
    fi
    if [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
      if [[ -n "${input}" ]]; then
        input="${input%?}"
        if (( reposition )); then
          quelo_cup "${row}" "$((col + ${#input}))"
          quelo_puts ' '
          quelo_cup "${row}" "$((col + ${#input}))"
        else
          quelo_puts $'\b \b'
        fi
      fi
      continue
    fi
    if [[ "${key}" == $'\n' || "${key}" == $'\r' ]]; then
      break
    fi
    if [[ "${#key}" -eq 1 && "${key}" =~ ^[[:print:]]$ ]]; then
      input+="${key}"
      if (( reposition )); then
        quelo_cup "${row}" "$((col + ${#input} - 1))"
      fi
      quelo_puts "${key}"
    fi
  done
  quelo_puts "${C_RESET}"
  printf '%s\n' "${input}"
  return 0
}

# Pagina unica di creazione: etichetta + dimensione (%) + anteprima decimale +
# conferma inline. $1=fs, $2=free_size (settori), $3=free_hum. Stampa
# "label\nsecs" su stdout; return 0 ok / 1 back / 3 menu.
quelo_part_new_form() {
  local fs="$1" free_size="$2" free_hum="$3"
  local r col label pct secs res_hum key dest
  quelo_submenu_frame
  r="$(quelo_draw_header_block "${T_PT_NEW_TITLE:-CREA --- ETICHETTA E DIMENSIONE}")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_PT_NEW_FS:-Filesystem: @FS@   ·   spazio libero: @FREE@}" "FS=${fs}" "FREE=${free_hum}")"
  r=$((r + 1))
  quelo_put_line_raw "${r}" "${C_HINT}" "${T_PT_NEW_PCTHINT:-Dimensione in % dello spazio libero (vuoto = 100).}"
  local lbl_row=$((r + 2))
  local pct_row=$((lbl_row + 1))
  local res_row=$((pct_row + 1))
  quelo_put_legend "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}"
  quelo_busy_stop
  # campo etichetta
  quelo_put_line_raw "${lbl_row}" "${C_MENU_SEL}" "${T_PT_FORM_LABEL:-Etichetta: }"
  col=$((MENU_COL + 11))
  quelo_cup "${lbl_row}" "${col}"
  quelo_puts "${C_TEXT}"
  label="$(quelo_part_form_field "${lbl_row}" "${col}")" || return 1
  # campo dimensione %
  quelo_put_line_raw "${pct_row}" "${C_MENU_SEL}" "${T_PT_NEW_PCT:-Dimensione (%): }"
  col=$((MENU_COL + 16))
  quelo_cup "${pct_row}" "${col}"
  quelo_puts "${C_TEXT}"
  pct="$(quelo_part_form_field "${pct_row}" "${col}")" || return 1
  pct="${pct//[[:space:]]/}"
  [[ -n "${pct}" ]] || pct="100"
  [[ "${pct}" =~ ^[0-9]+$ && "${pct}" -ge 1 && "${pct}" -le 100 ]] || {
    quelo_pause_msg "${T_PT_NEW_PAUSE:-CREA PARTIZIONE}" "$(quelo_fmt "${T_PT_NEW_PCTBAD:-Percentuale non valida: @PCT@.}" "PCT=${pct}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  }
  secs=$((free_size * pct / 100))
  (( secs > 0 && secs <= free_size )) || {
    quelo_pause_msg "${T_PT_NEW_PAUSE:-CREA PARTIZIONE}" "$(quelo_fmt "${T_PT_NEW_TOOBIG:-Dimensione fuori dallo spazio libero (max @MAX@).}" "MAX=${free_hum}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  }
  # anteprima numerica con una cifra decimale
  quelo_put_line_raw "${res_row}" "${C_YELLOW}" "$(quelo_fmt "${T_PT_NEW_PREVIEW:-Dimensione: @SIZE@  (@PCT@% di @FREE@)}" "SIZE=$(quelo_part_human_bytes_dec $((secs * 512)))" "PCT=${pct}" "FREE=${free_hum}")"
  # conferma inline sulla legenda
  quelo_put_legend "${T_PT_FORM_LEGEND:-[Invio] Conferma   ·   [ESC] Indietro   ·   [M] Menu principale}"
  while true; do
    key="$(quelo_read_key 2>/dev/null || true)"
    case "${key}" in
      enter) quelo_nav_busy; quelo_nav_write ok; break ;;
      esc) quelo_nav_busy; quelo_nav_write esc; return 1 ;;
      m|M) quelo_nav_busy; quelo_nav_write main; return 3 ;;
    esac
  done
  printf '%s\n%s\n' "${label}" "${secs}"
  return 0
}

# Pagina unica resize: "Dimensione attuale" (+ "Spazio disponibile" in grow),
# campo "Dimensione desiderata" con anteprima a 2 decimali e conferma inline.
# $1=titolo, $2=cur (settori), $3=free_right (settori, solo grow), $4=grow|shrink.
# Stampa i settori desiderati su stdout; return 0 ok / 1 back / 3 menu.
# Calcolo del resize: $1=testo (40 / 40g / 20%) $2=mode(grow|shrink) $3=cur $4=free_after
# Stampa "finale|delta" (delta con segno) oppure esce 1 se non valido.
quelo_part_resize_calc() {
  local t="$1" mode="$2" cur="$3" fa="$4" num pct delta
  t="${t//[[:space:]]/}"
  [[ -n "${t}" ]] || return 1
  if [[ "${t}" == *% ]]; then
    pct="${t%\%}"
    pct="${pct//,/.}"
    [[ "${pct}" =~ ^[0-9]+(\.[0-9]+)?$ ]] || return 1
    if [[ "${mode}" == "grow" ]]; then
      delta="$(awk -v p="${pct}" -v f="${fa}" 'BEGIN{printf "%d", int(f*p/100)}')"
    else
      delta="$(awk -v p="${pct}" -v c="${cur}" 'BEGIN{printf "%d", int(c*p/100)}')"
    fi
  else
    delta="$(quelo_part_size_parse_dec "${t}") " || return 1
    delta="${delta// /}"
  fi
  [[ "${delta}" =~ ^[0-9]+$ ]] || return 1
  (( delta > 0 )) || return 1
  if [[ "${mode}" == "grow" ]]; then
    printf '%d|%d' "$((cur + delta))" "${delta}"
  else
    (( delta < cur )) || return 1
    printf '%d|%d' "$((cur - delta))" "$((0 - delta))"
  fi
}

# Pagina RESIZE. $1=node $2=cur $3=free_before $4=free_after $5=used_bytes
# Stampa i settori FINALI (dimensione che avra' la partizione) e return 0.
# return 1 = indietro, 3 = menu principale.
quelo_part_resize_form() {
  local node="$1" cur="$2" fb="${3:-0}" fa="${4:-0}" used="${5:-}" no_shrink="${6:-0}"
  local mode sel=0 key input="" mail="" calc fin delta msg="" r col pr qrow qcol mrow mcol res_row msg_row rest esc_in hint_row over=0
  local cur_hum fb_hum fa_hum fin_hum dlt_hum
  cur_hum="$(quelo_part_human_bytes_dec2 $((cur * 512)))"
  fb_hum="$(quelo_part_human_bytes_dec2 $((fb * 512)))"
  fa_hum="$(quelo_part_human_bytes_dec2 $((fa * 512)))"
  # Default: AUMENTA se c'e' spazio libero dopo.
  if (( fa > 0 )) || (( no_shrink )); then mode="grow"; else mode="shrink"; fi
  input=""
  quelo_submenu_frame
  r="$(quelo_draw_header_block "$(quelo_fmt "${T_PT_RSZ2_TITLE:-RESIZE  @NODE@}" "NODE=${node}")")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  local nota_b nota_a
  if (( fb > 0 )); then nota_b="${T_PT_RSZ2_FB_NOTE:-(per usarlo prima sposta la partizione)}"; else nota_b="${T_PT_RSZ2_FB_NONE:-(nessuno)}"; fi
  if (( fa > 0 )); then nota_a="${T_PT_RSZ2_FA_NOTE:-(USABILE)}"; else nota_a="${T_PT_RSZ2_FA_NONE:-(nessuno)}"; fi
  quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_PT_RSZ2_FB:-Spazio libero PRIMA: @S@}" "S=${fb_hum}")  ${nota_b}"
  r=$((r + 1))
  quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_PT_RSZ2_FA:-Spazio libero DOPO: @S@}" "S=${fa_hum}")  ${nota_a}"
  r=$((r + 1))
  quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_PT_RSZ_CUR:-Dimensione attuale:    @SIZE@}" "SIZE=${cur_hum}")"
  r=$((r + 1))
  pr="${r}"
  qrow=$((pr + 1))
  qcol=$((MENU_COL + 17))
  res_row=$((qrow + 1))
  mrow=$((res_row + 1))
  mcol=$((MENU_COL + 19))
  hint_row=$((res_row + 2))
  msg_row=$((res_row + 4))
  # Righe vuote fisse sopra e sotto la riga verde (la 15 e il campo report).
  quelo_put_line_raw "$((hint_row + 1))" "${C_HINT}" ""
  quelo_put_line_raw "$((msg_row + 1))" "${C_HINT}" ""
  quelo_put_legend "${T_PT_RSZ2_LEG:-↑↓ riga  ·  ←→ cambia il modo  ·  Invio conferma}"
  quelo_busy_stop
  local mk mode_lbl recalc qty_lbl
  while true; do
    # --- riga Modo -------------------------------------------------------
    if (( fa > 0 )); then recalc="${T_PT_RSZ2_MODE_HINT:-(←→ cambia)}"; else recalc="${T_PT_RSZ2_MODE_NOHINT:-(nessuno spazio dopo)}"; fi
    if [[ "${mode}" == "grow" ]]; then mode_lbl="${T_PT_RSZ2_GROW:-AUMENTA}"; else mode_lbl="${T_PT_RSZ2_SHRINK:-RIDUCI}"; fi
    if (( sel == 0 )); then mk=">"; else mk=" "; fi
    quelo_put_line_raw "${pr}" "${C_MENU_SEL}" "$(printf ' %s %-13s %-8s %s' "${mk}" "${T_PT_RSZ2_MODE:-Modo:}" "${mode_lbl}" "${recalc}")"
    # --- riga Quantita' --------------------------------------------------
    if (( sel == 1 )); then mk=">"; else mk=" "; fi
    if [[ "${mode}" == "grow" ]]; then qty_lbl="${T_PT_RSZ2_QTY_GROW:-Aumenta di:}"; else qty_lbl="${T_PT_RSZ2_QTY_SHRINK:-Riduci di:}"; fi
    quelo_put_line_raw "${qrow}" "${C_MENU_SEL}" "$(printf ' %s %-13s %s' "${mk}" "${qty_lbl}" "${input}")"
    if (( sel == 2 )); then mk=">"; else mk=" "; fi
    quelo_put_line_raw "${mrow}" "${C_MENU_SEL}" "$(printf ' %s %-15s %s' "${mk}" "${T_PT_F_MAIL:-Invia report a:}" "${mail}")"
    # Istruzione DIPENDENTE DAL MODO (la % non significa la stessa cosa):
    # AUMENTA -> percentuale dello spazio libero DOPO; RIDUCI -> percentuale
    # della dimensione ATTUALE. Cambia subito col cambio di modo.
    if [[ "${mode}" == "grow" ]]; then
      quelo_put_line_raw "${hint_row}" "${C_HINT}" "${T_PT_RSZ2_HINT_GROW:-numeri=Gb / numero+% = percentuale del libero . vuoto=tutto}"
    else
      quelo_put_line_raw "${hint_row}" "${C_HINT}" "${T_PT_RSZ2_HINT_SHRINK:-numeri=Gb / numero+% = percentuale dall attuale}"
    fi
    # --- risultato (dimensione finale) -----------------------------------
    calc="$(quelo_part_resize_calc "${input}" "${mode}" "${cur}" "${fa}" 2>/dev/null)" || calc=""
    if [[ -n "${calc}" ]]; then
      fin="${calc%%|*}"; delta="${calc##*|}"
      fin_hum="$(quelo_part_human_bytes_dec2 $((fin * 512)))"
      if (( delta > 0 )); then
        dlt_hum="+$(quelo_part_human_bytes_dec2 $((delta * 512)))"
      else
        local ad=$((0 - delta))
        dlt_hum="-$(quelo_part_human_bytes_dec2 $((ad * 512)))"
      fi
      quelo_put_line_raw "${res_row}" "${C_AZZURRO}" "$(quelo_fmt "${T_PT_RSZ2_RES:-Risultato:  @S@   (@D@)}" "S=${fin_hum}" "D=${dlt_hum}")"
    else
      quelo_put_line_raw "${res_row}" "${C_HINT}" ""
    fi
    # Riga messaggi: se non c e un messaggio, mostra in VERDE la riga di avvio.
    if [[ -n "${msg}" ]]; then
      quelo_put_line_raw "${msg_row}" "${C_YELLOW}" "${msg:0:${MENU_WIDTH}}"
    else
      quelo_put_line_raw "${msg_row}" "${C_MENU_SEL}" "${T_PT_AVVIA:-PREMI INVIO PER AVVIARE}"
    fi
    # Cursore sulla riga della quantita' APPENA ci si arriva con le frecce:
    # si scrive subito, senza premere Invio.
    if (( sel == 1 )); then
      quelo_cup "${qrow}" "$((qcol + ${#input}))"
    elif (( sel == 2 )); then
      quelo_cup "${mrow}" "$((mcol + ${#mail}))"
    fi
    # --- tasto -----------------------------------------------------------
    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -n "${key}" ]] || continue
    case "${key}" in
      down)
        if (( sel == 0 )); then sel=1; elif (( sel == 1 )); then sel=2; else sel=0; fi
        msg=""
        continue
        ;;
      up)
        if (( sel == 2 )); then sel=1; elif (( sel == 1 )); then sel=0; else sel=2; fi
        msg=""
        continue
        ;;
      left|right)
        if (( sel == 0 )); then
          logger -t quelo-part "resize-toggle ${node}: fa=${fa} fb=${fb} no_shrink=${no_shrink} mode=${mode}" 2>/dev/null || true
          if (( fa > 0 && no_shrink == 0 )); then
            if [[ "${mode}" == "grow" ]]; then mode="shrink"; else mode="grow"; fi
            input=""
            msg=""
          elif (( no_shrink )); then
            msg="${T_PT_RSZ2_NOEXFAT:-exFAT: si puo solo aumentare (nessun tool riduce exFAT).}"
          else
            msg="${T_PT_RSZ2_NOFREE:-Nessuno spazio libero dopo: si puo solo ridurre.}"
          fi
        fi
        continue
        ;;
      esc)
        quelo_busy_stop
        quelo_nav_busy
        return 1
        ;;
      m|M)
        # Dentro il campo email 'm' e' una lettera, non il menu.
        if (( sel == 2 )); then
          (( ${#mail} < 60 )) && mail+="${key}"
          msg=""
          continue
        fi
        quelo_busy_stop
        quelo_nav_busy
        return 3
        ;;
      enter)
        # Invio: sulla riga Modo passa al campo; sul campo CONFERMA.
        if (( sel == 0 )); then
          sel=1
          msg=""
          continue
        fi
        # Riga del report: la @ e obbligatoria, vuoto = nessun report. Poi conferma.
        if (( sel == 2 )); then
          if [[ -n "${mail}" && "${mail}" != *@* ]]; then
            msg="${T_PT_MAIL_BAD:-Indirizzo non valido: serve la @.}"
            continue
          fi
          [[ -n "${mail}" ]] && quelo_part_report_save "${mail}"
          msg=""
        fi
        calc="$(quelo_part_resize_calc "${input}" "${mode}" "${cur}" "${fa}" 2>/dev/null)" || calc=""
        if [[ -z "${calc}" ]]; then
          msg="${T_PT_RSZ2_BAD:-Quantita non valida.}"
          continue
        fi
        fin="${calc%%|*}"; delta="${calc##*|}"
        if [[ "${mode}" == "grow" ]] && (( delta > fa )); then
          if (( over )); then
            # Secondo Invio: si procede ATTACCATA al libero (il massimo).
            quelo_busy_stop
            printf '%s\n' "$((cur + fa))"
            return 0
          fi
          over=1
          msg="$(quelo_fmt "${T_PT_RSZ2_OVER:-Oltre il libero (max @S@): Invio=attaccata, R=riscrivi.}" "S=$(quelo_part_human_bytes_dec2 $((fa * 512)))")"
          continue
        fi
        if [[ "${mode}" == "shrink" && -n "${used}" && "${used}" =~ ^[0-9]+$ ]] && (( fin * 512 < used )); then
          msg="$(quelo_fmt "${T_PT_RSZ2_SMALL:-Sotto i dati occupati (@S@).}" "S=$(quelo_part_human_bytes_dec2 "${used}")")"
          continue
        fi
        quelo_busy_stop
        printf '%s\n' "${fin}"
        return 0
        ;;
      *)
        # Scrittura diretta sulla riga della quantita' o su quella del report (senza Invio).
        if (( sel == 2 )); then
          if [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
            [[ -n "${mail}" ]] && mail="${mail%?}"
          elif [[ "${key}" =~ ^[A-Za-z0-9._@+-]$ ]]; then
            (( ${#mail} < 60 )) && mail+="${key}"
          fi
          msg=""
        elif (( sel == 1 )); then
          if [[ "${key}" == 'r' || "${key}" == 'R' ]] && (( over )); then
            input=""; over=0; msg=""
          elif [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
            [[ -n "${input}" ]] && input="${input%?}"
            over=0; msg=""
          elif [[ "${key}" =~ ^[0-9]$ || "${key}" =~ ^[kKmMgGtT]$ || "${key}" == "%" || "${key}" == "." || "${key}" == "," ]]; then
            (( ${#input} < 10 )) && input+="${key}"
            over=0; msg=""
          fi
        fi
        ;;
    esac
    continue
  done
}

quelo_part_op_new() {
  local disk="$1"
  local model free_start free_size free_hum pick rc nav dest fs label secs key form
  local -a segs=() starts=() sizes=() form_lines=()
  model="$(quelo_part_current_model "${disk}")" || return 0
  # Limite MBR (dos): massimo 4 partizioni primarie. Blocca qui, PRIMA di far
  # scegliere lo spazio libero, cosi' la 5a non viene scartata in silenzio da
  # sfdisk (il fallback --force la maschererebbe).
  if [[ "$(quelo_part_pttype "${disk}")" == "dos" ]]; then
    local nparts=0 kind
    while IFS='|' read -r kind _ _ _ _ _; do
      [[ "${kind}" == "part" ]] && ((nparts++))
    done <<<"${model}"
    if (( nparts >= 4 )); then
      quelo_pause_msg "${T_PT_NEW_PAUSE:-CREA PARTIZIONE}" "${T_PT_NEW_MBR:-MBR (dos) supporta al massimo 4 partizioni. Per crearne di piu: Nuova tabella -> gpt.}"
      dest="$(quelo_nav_pause $? || true)"
      [[ "${dest}" == "menu" ]] && return 3
      return 0
    fi
  fi
  while IFS='|' read -r kind _ start size _ _; do
    [[ "${kind}" == "free" && "${size}" =~ ^[0-9]+$ && "${size}" -gt 0 ]] || continue
    free_hum="$(quelo_part_human_bytes $((size * 512)))"
    segs+=("$(quelo_fmt "${T_PT_NEW_FREESEG:-@START@ --- libero @FREE@}" "START=${start}" "FREE=${free_hum}")")
    starts+=("${start}"); sizes+=("${size}")
  done <<<"${model}"
  if ((${#segs[@]} == 0)); then
    quelo_pause_msg "${T_PT_NEW_PAUSE:-CREA PARTIZIONE}" "$(quelo_fmt "${T_PT_NEW_NOFREE:-Nessuno spazio libero su @DISK@.}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  pick="$(quelo_tui_list_pick "${T_PT_NEW_FREETITLE:-CREA --- SPAZIO LIBERO}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" -- "${segs[@]}")"
  rc=$?; nav="$(quelo_nav)"; dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
  [[ -n "${dest}" ]] && { [[ "${dest}" == "menu" ]] && return 3; return 0; }
  free_start="${starts[$((pick - 1))]}"; free_size="${sizes[$((pick - 1))]}"
  free_hum="$(quelo_part_human_bytes $((free_size * 512)))"
  # filesystem
  fs="$(quelo_part_menu_fs)"; rc=$?
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${rc}" -ne 0 ]] && return 0
  # etichetta + dimensione (%) + anteprima decimale + conferma in una pagina
  form="$(quelo_part_new_form "${fs}" "${free_size}" "${free_hum}")"; rc=$?
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${rc}" -ne 0 ]] && return 0
  # quelo_part_new_form stampa "etichetta\nsettori": read -r con IFS=$'\n' legge
  # UNA sola riga (secs restava vuoto -> partizione scartata). mapfile prende
  # entrambe le righe. Bug visto sulla macchina (crea non scriveva nulla).
  mapfile -t form_lines <<<"${form}"
  label="${form_lines[0]:-}"
  secs="${form_lines[1]:-}"
  key="$(quelo_part_next_key)"
  [[ "${fs}" == "-" ]] && fs="${QUELO_PART_NIL}"
  [[ -z "${label}" ]] && label="${QUELO_PART_NIL}"
  QUELO_PART_OPS+="new ${key} ${free_start} ${secs} ${fs} ${label}"$'\n'
  return 0
}

quelo_part_op_del() {
  local disk="$1"
  local model line kind node start size fstype label fs_lbl pick rc nav dest
  local -a parts=() keys=()
  model="$(quelo_part_current_model "${disk}")" || return 0
  while IFS='|' read -r kind node start size fstype label; do
    [[ "${kind}" == "part" ]] || continue
    fs_lbl="${fstype:-raw}"
    if [[ -n "${label}" ]]; then
      parts+=("${node}  ${fs_lbl}  ${label}  ($(quelo_part_human_bytes $((size * 512))))")
    else
      parts+=("${node}  ${fs_lbl}  ($(quelo_part_human_bytes $((size * 512))))")
    fi
    keys+=("${node}")
  done <<<"${model}"
  if ((${#parts[@]} == 0)); then
    quelo_pause_msg "${T_PT_DEL_PAUSE:-CANCELLA PARTIZIONE}" "$(quelo_fmt "${T_PT_NOPART:-Nessuna partizione su @DISK@.}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  pick="$(quelo_tui_list_pick "${T_PT_DEL_TITLE:-CANCELLA --- PARTIZIONE}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" -- "${parts[@]}")"
  rc=$?; nav="$(quelo_nav)"; dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
  [[ -n "${dest}" ]] && { [[ "${dest}" == "menu" ]] && return 3; return 0; }
  node="${keys[$((pick - 1))]}"
  quelo_tui_yesno "${T_PT_DEL_PAUSE:-CANCELLA PARTIZIONE}" "$(quelo_fmt "${T_PT_DEL_ASK:-Cancellare @NODE@? I dati andranno persi.}" "NODE=${node}")" "" n
  rc=$?
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${rc}" -ne 0 ]] && return 0
  QUELO_PART_OPS+="del ${node}"$'\n'
  return 0
}

quelo_part_op_set() {
  local disk="$1"
  local model line kind node start size fstype label fs_lbl pick rc nav dest newfs newlabel
  local -a parts=() keys=() curlab=()
  model="$(quelo_part_current_model "${disk}")" || return 0
  while IFS='|' read -r kind node start size fstype label; do
    [[ "${kind}" == "part" ]] || continue
    fs_lbl="${fstype:-raw}"
    parts+=("${node}  ${fs_lbl}  ${label:-·}  ($(quelo_part_human_bytes $((size * 512))))")
    keys+=("${node}"); curlab+=("${label}")
  done <<<"${model}"
  if ((${#parts[@]} == 0)); then
    quelo_pause_msg "${T_PT_SET_TITLE:-FORMATTA / ETICHETTA}" "$(quelo_fmt "${T_PT_NOPART:-Nessuna partizione su @DISK@.}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  pick="$(quelo_tui_list_pick "${T_PT_SET_TITLE:-FORMATTA / ETICHETTA}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" -- "${parts[@]}")"
  rc=$?; nav="$(quelo_nav)"; dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
  [[ -n "${dest}" ]] && { [[ "${dest}" == "menu" ]] && return 3; return 0; }
  node="${keys[$((pick - 1))]}"
  # filesystem (menu fisso; "nessuno" per lasciare non formattata)
  newfs="$(quelo_part_menu_fs)"; rc=$?
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${rc}" -ne 0 ]] && return 0
  # etichetta (default = etichetta attuale)
  newlabel="$(quelo_tui_input_line "${T_PT_SET_TITLE:-FORMATTA / ETICHETTA}" "${T_PT_SET_LABEL:-Nuova etichetta (vuoto = nessuna)}" "${T_PT_FORM_LABEL:-Etichetta: }" "${curlab[$((pick - 1))]}")"; rc=$?
  [[ "${rc}" -eq 1 ]] && return 0
  [[ "${newfs}" == "-" ]] && newfs="${QUELO_PART_NIL}"
  [[ -z "${newlabel}" ]] && newlabel="${QUELO_PART_NIL}"
  QUELO_PART_OPS+="set ${node} ${newfs} ${newlabel}"$'\n'
  return 0
}

# Resize: sceglie una partizione esistente e la nuova dimensione. Solo i nodi
# reali (/dev/*), non le nuove @N (il resize preserva i dati e non ha senso su
# una partizione appena creata). exfat -> solo ALLARGA (se c'e' spazio libero a
# destra); la riduzione exfat e' bloccata con avviso. Riduzione -> avviso backup
# + conferma. Accoda l'op "resize <node> <settori>".
quelo_part_op_resize() {
  local disk="$1"
  local before model line kind node start size fstype label fs_lbl pick rc nav dest dir new_start
  local -a parts=() keys=() starts=() sizes=() fstypes=()
  before="$(quelo_part_read_model "${disk}")" || return 0
  while IFS='|' read -r kind node start size fstype label; do
    [[ "${kind}" == "part" ]] || continue
    [[ "${node}" == "/dev/"* ]] || continue
    fs_lbl="${fstype:-raw}"
    parts+=("${node}  ${fs_lbl}  ${label:-·}  ($(quelo_part_human_bytes $((size * 512))))")
    keys+=("${node}"); starts+=("${start}"); sizes+=("${size}"); fstypes+=("${fstype}")
  done <<<"${before}"
  if ((${#parts[@]} == 0)); then
    quelo_pause_msg "${T_PT_RSZ_PAUSE:-RESIZE PARTIZIONE}" "$(quelo_fmt "${T_PT_RSZ_NOPART:-Nessuna partizione da ridimensionare su @DISK@.}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  pick="$(quelo_tui_list_pick "${T_PT_RSZ_TITLE:-RESIZE --- PARTIZIONE}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" -- "${parts[@]}")"
  rc=$?; nav="$(quelo_nav)"; dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
  [[ -n "${dest}" ]] && { [[ "${dest}" == "menu" ]] && return 3; return 0; }
  node="${keys[$((pick - 1))]}"
  size="${sizes[$((pick - 1))]}"
  start="${starts[$((pick - 1))]}"
  fstype="${fstypes[$((pick - 1))]}"
  local exfat_fs=0
  [[ "$(quelo_part_fs_norm "${fstype}")" == "exfat" ]] && exfat_fs=1
  # Spazio libero a destra ESATTO (settori reali del vicino, non lo spazio
  # libero di sfdisk --list-free, che allinea in su al grain e dopo uno shrink
  # non allineato non coincideva con start+size -> grow bloccato).
  model="$(quelo_part_current_model "${disk}")"
  local next_start=0 free_right=0 k n s z
  while IFS='|' read -r k n s z _ _; do
    [[ "${k}" == "part" ]] || continue
    [[ "${n}" == "${node}" ]] && continue
    if (( s > start )); then
      (( next_start == 0 || s < next_start )) && next_start="${s}"
    fi
  done <<<"${model}"
  (( next_start > 0 )) && free_right=$((next_start - start - size))
  # Se NON c'e' una partizione dopo (ultima del disco) il vicino non esiste: lo
  # spazio libero e' quello che va da fine partizione a fine DISCO (meno la
  # riserva di coda GPT: 33 settori + 1). Il modello non riporta sempre la coda
  # libera, quindi si usa la dimensione reale del disco (lsblk).
  if (( next_start == 0 )); then
    local disk_bytes disk_sec tail_free disk_bytes_v
    disk_bytes_v="$(lsblk -bno SIZE "${disk}" 2>/dev/null | head -1)"
    if [[ "${disk_bytes_v}" =~ ^[0-9]+$ ]] && (( disk_bytes_v > 0 )); then
      disk_bytes="${disk_bytes_v}"
      disk_sec=$((disk_bytes / 512))
      tail_free=$(( disk_sec - 34 - (start + size) ))
      (( tail_free > free_right )) && free_right="${tail_free}"
      logger -t quelo-part "resize ${node}: spazio dopo=${free_right} settori (coda disco ${disk_bytes}B)" 2>/dev/null || true
    fi
  fi
  # Spazio libero a SINISTRA: si legge dal modello (segmento libero che finisce
  # esattamente dove inizia la partizione). Non e' usabile senza spostarla.
  local free_before=0 ff kk nn ss zz
  while IFS='|' read -r kk nn ss zz _ _; do
    [[ "${kk}" == "free" ]] || continue
    (( ss + zz == start )) && free_before="${zz}"
  done <<<"${model}"
  local new_size secs used_bytes=""
  used_bytes="$(quelo_part_fs_used "${node}")"
  [[ "${used_bytes}" =~ ^[0-9]+$ ]] || used_bytes=""
  # La pagina gestisce modo e quantita' (niente piu' menu modalita' separato).
  # exFAT non si puo ridurre (nessun tool libero) e senza spazio dopo non c e
  # nulla da aggiungere: bloccato con avviso.
  if (( exfat_fs )) && (( free_right == 0 )); then
    quelo_pause_msg "${T_PT_RSZ_PAUSE:-RESIZE PARTIZIONE}" "$(quelo_fmt "${T_PT_RSZ_EXFAT_NOFREE:-exFAT (@NODE@): resize possibile solo in AUMENTA, ma non c e spazio libero a destra.}" "NODE=${node}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  secs="$(quelo_part_resize_form "${node}" "${size}" "${free_before}" "${free_right}" "${used_bytes}" "${exfat_fs}")"
  rc=$?
  [[ "${rc}" -eq 1 ]] && return 0
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${secs}" =~ ^[0-9]+$ ]] || return 0
  # Riduzione: avviso backup + conferma. Aumento: nessun rischio per i dati.
  if (( secs < size )); then
    quelo_tui_yesno "${T_PT_RSZ_PAUSE:-RESIZE PARTIZIONE}" "$(quelo_fmt "${T_PT_RSZ_ASK:-Riduzione di @NODE@ a @SIZE@. Fai un BACKUP dei dati prima di procedere. Continuare?}" "NODE=${node}" "SIZE=$(quelo_part_human_bytes_dec2 $((secs * 512)))")" "" n
    rc=$?
    [[ "${rc}" -eq 3 ]] && return 3
    [[ "${rc}" -ne 0 ]] && return 0
  fi
  new_size="${secs}"
  QUELO_PART_OPS+="resize ${node} ${new_size}"$'\n'
  return 0
}

# Settori liberi subito PRIMA di una partizione. $1=modello  $2=start
# Stesso criterio del RESIZE (segmento free che finisce dove inizia la
# partizione); se il modello non lo riporta, dall inizio del disco (prima LBA
# usabile 2048). Serve al MOVE quando non c e nessuna partizione prima:
# senza questo dava "Free BEFORE: 0B" su una partizione a meta disco
# (sda1 start=113013744, libero prima 53,88G).
quelo_part_free_left() {
  local model="$1" start="$2" k n s z fl=0
  while IFS='|' read -r k n s z _ _; do
    [[ "${k}" == "free" ]] || continue
    (( s + z == start )) && fl="${z}"
  done <<<"${model}"
  (( fl == 0 )) && fl=$((start - 2048))
  (( fl < 0 )) && fl=0
  printf '%s' "${fl}"
}

# Sposta: sceglie una partizione esistente e la direzione (destra/sinistra).
# Spostamento ASSOLUTO: a destra la partizione finisce attaccata all'inizio della
# partizione a destra, a sinistra alla fine di quella a sinistra (nessun input di
# quantita'). Solo i nodi reali (/dev/*). La size resta identica (sfdisk
# --move-data). Operazione rischiosa -> avviso backup + conferma. Non si combina
# con un resize/move gia' in sospeso sulla STESSA partizione.
# Calcolo dello spostamento. $1=testo (40 / 40g / 60% / vuoto=attaccata)
# $2=dir (left|right) $3=max settori di quel lato $4=inizio attuale.
# Stampa "delta|nuovo_inizio" oppure esce 1 se non valido.
quelo_part_move_calc() {
  local t="$1" dir="$2" max="$3" start="$4" delta
  t="${t//[[:space:]]/}"
  if [[ -z "${t}" ]]; then
    delta="${max}"
  elif [[ "${t}" == *% ]]; then
    local pct="${t%\%}"
    pct="${pct//,/.}"
    [[ "${pct}" =~ ^[0-9]+(\.[0-9]+)?$ ]] || return 1
    delta="$(awk -v p="${pct}" -v m="${max}" 'BEGIN{printf "%d", int(m*p/100)}')"
  else
    delta="$(quelo_part_size_parse_dec "${t}")  " || return 1
    delta="${delta// /}"
  fi
  [[ "${delta}" =~ ^[0-9]+$ ]] || return 1
  (( delta > 0 )) || return 1
  if [[ "${dir}" == "right" ]]; then
    printf '%d|%d' "${delta}" "$((start + delta))"
  else
    printf '%d|%d' "${delta}" "$((start - delta))"
  fi
}

# Pagina MOVE. $1=node $2=start $3=size $4=free_left $5=free_right
# Stampa il NUOVO INIZIO (settori) e return 0; 1 = indietro; 3 = menu.
quelo_part_move_form() {
  local node="$1" start="$2" size="$3" fl="${4:-0}" fr="${5:-0}"
  local dir sel=0 key input="" mail="" msg="" r pr qrow qcol mrow mcol res_row hint_row msg_row mk max delta newstart over=0
  # Default: il lato che ha spazio (destra se entrambi).
  if (( fr > 0 )); then dir="right"; elif (( fl > 0 )); then dir="left"; else dir="right"; fi
  quelo_submenu_frame
  r="$(quelo_draw_header_block "$(quelo_fmt "${T_PT_MV2_TITLE:-MOVE  @NODE@}" "NODE=${node}")")"
  r="${r//[^0-9]/}"
  [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
  local fl_hum fr_hum nb na
  fl_hum="$(quelo_part_human_bytes_dec2 $((fl * 512)))"
  fr_hum="$(quelo_part_human_bytes_dec2 $((fr * 512)))"
  if (( fl > 0 )); then nb="${T_PT_MV2_LEFT:-SINISTRA}"; else nb="${T_PT_MV2_NONE:-(nessuno)}"; fi
  if (( fr > 0 )); then na="${T_PT_MV2_RIGHT:-DESTRA}"; else na="${T_PT_MV2_NONE:-(nessuno)}"; fi
  quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_PT_MV2_FL:-Spazio libero PRIMA: @S@}" "S=${fl_hum}")  ${nb}"
  r=$((r + 1))
  quelo_put_line_raw "${r}" "${C_HINT}" "$(quelo_fmt "${T_PT_MV2_FR:-Spazio libero DOPO: @S@}" "S=${fr_hum}")  ${na}"
  r=$((r + 1))
  quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_PT_MV2_START:-Inizio attuale: settore @S@}" "S=${start}")"
  r=$((r + 1))
  pr="${r}"
  qrow=$((pr + 1))
  qcol=$((MENU_COL + 17))
  res_row=$((qrow + 1))
  mrow=$((res_row + 1))
  mcol=$((MENU_COL + 19))
  hint_row=$((res_row + 2))
  msg_row=$((res_row + 4))
  # Righe vuote fisse sopra e sotto la riga verde (la 15 e il campo report).
  quelo_put_line_raw "$((hint_row + 1))" "${C_HINT}" ""
  quelo_put_line_raw "$((msg_row + 1))" "${C_HINT}" ""
  quelo_put_legend "${T_PT_MV2_LEG:-↑↓ riga  ·  ←→ direzione  ·  Invio conferma}"
  quelo_busy_stop
  local dir_lbl calc dh
  while true; do
    if [[ "${dir}" == "right" ]]; then max="${fr}"; dir_lbl="${T_PT_MV2_RIGHT:-DESTRA}"; else max="${fl}"; dir_lbl="${T_PT_MV2_LEFT:-SINISTRA}"; fi
    if (( sel == 0 )); then mk=">"; else mk=" "; fi
    quelo_put_line_raw "${pr}" "${C_MENU_SEL}" "$(printf ' %s %-13s %-9s %s' "${mk}" "${T_PT_MV2_DIR:-Direzione:}" "${dir_lbl}" "${T_PT_MV2_DIR_HINT:-(←→ cambia)}")"
    if (( sel == 1 )); then mk=">"; else mk=" "; fi
    quelo_put_line_raw "${qrow}" "${C_MENU_SEL}" "$(printf ' %s %-13s %s' "${mk}" "${T_PT_MV2_QTY:-Muovi di:}" "${input}")"
    if (( sel == 2 )); then mk=">"; else mk=" "; fi
    quelo_put_line_raw "${mrow}" "${C_MENU_SEL}" "$(printf ' %s %-15s %s' "${mk}" "${T_PT_F_MAIL:-Invia report a:}" "${mail}")"
    quelo_put_line_raw "${hint_row}" "${C_HINT}" "${T_PT_MV2_HINT:-numeri=Gb / numero+% = % del libero . vuoto=attaccata}"
    calc="$(quelo_part_move_calc "${input}" "${dir}" "${max}" "${start}" 2>/dev/null)" || calc=""
    if [[ -n "${calc}" ]]; then
      delta="${calc%%|*}"; newstart="${calc##*|}"
      dh="$(quelo_part_human_bytes_dec2 $((delta * 512)))"
      if [[ "${dir}" == "right" ]]; then dh="+${dh}"; else dh="-${dh}"; fi
      quelo_put_line_raw "${res_row}" "${C_AZZURRO}" "$(quelo_fmt "${T_PT_MV2_NEW:-Nuovo inizio: settore @S@  (@D@)}" "S=${newstart}" "D=${dh}")"
    else
      quelo_put_line_raw "${res_row}" "${C_HINT}" ""
    fi
    # Riga messaggi: se non c e un messaggio, mostra in VERDE la riga di avvio.
    if [[ -n "${msg}" ]]; then
      quelo_put_line_raw "${msg_row}" "${C_YELLOW}" "${msg:0:${MENU_WIDTH}}"
    else
      quelo_put_line_raw "${msg_row}" "${C_MENU_SEL}" "${T_PT_AVVIA:-PREMI INVIO PER AVVIARE}"
    fi
    if (( sel == 1 )); then quelo_cup "${qrow}" "$((qcol + ${#input}))"; elif (( sel == 2 )); then quelo_cup "${mrow}" "$((mcol + ${#mail}))"; fi
    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -n "${key}" ]] || continue
    case "${key}" in
      down)
        if (( sel == 0 )); then sel=1; elif (( sel == 1 )); then sel=2; else sel=0; fi
        over=0; msg=""
        continue
        ;;
      up)
        if (( sel == 2 )); then sel=1; elif (( sel == 1 )); then sel=0; else sel=2; fi
        over=0; msg=""
        continue
        ;;
      left|right)
        if (( sel == 0 )); then
          if [[ "${dir}" == "right" ]]; then
            if (( fl > 0 )); then dir="left"; input=""; over=0; msg=""; fi
          else
            if (( fr > 0 )); then dir="right"; input=""; over=0; msg=""; fi
          fi
          if [[ "${dir}" == "right" ]] && (( fr == 0 )); then
            msg="${T_PT_MV2_NOFREE:-Questo lato non ha spazio libero.}"
          elif [[ "${dir}" == "left" ]] && (( fl == 0 )); then
            msg="${T_PT_MV2_NOFREE:-Questo lato non ha spazio libero.}"
          fi
        fi
        continue
        ;;
      esc)
        quelo_busy_stop
        quelo_nav_busy
        return 1
        ;;
      m|M)
        # Dentro il campo email 'm' e' una lettera, non il menu.
        if (( sel == 2 )); then
          (( ${#mail} < 60 )) && mail+="${key}"
          msg=""
          continue
        fi
        quelo_busy_stop
        quelo_nav_busy
        return 3
        ;;
      enter)
        if (( sel == 0 )); then sel=1; msg=""; continue; fi
        # Riga del report: la @ e obbligatoria, vuoto = nessun report. Poi conferma.
        if (( sel == 2 )); then
          if [[ -n "${mail}" && "${mail}" != *@* ]]; then
            msg="${T_PT_MAIL_BAD:-Indirizzo non valido: serve la @.}"
            continue
          fi
          [[ -n "${mail}" ]] && quelo_part_report_save "${mail}"
          msg=""
        fi
        # Vuoto = attaccata al vicino (massimo del lato).
        if [[ -z "${input}" ]]; then
          if (( max <= 0 )); then
            msg="${T_PT_MV2_NOFREE:-Questo lato non ha spazio libero.}"
            continue
          fi
          quelo_busy_stop
          if [[ "${dir}" == "right" ]]; then printf '%s\n' "$((start + max))"; else printf '%s\n' "$((start - max))"; fi
          return 0
        fi
        calc="$(quelo_part_move_calc "${input}" "${dir}" "${max}" "${start}" 2>/dev/null)" || calc=""
        if [[ -z "${calc}" ]]; then
          msg="${T_PT_MV2_BAD:-Quantita non valida.}"
          continue
        fi
        delta="${calc%%|*}"; newstart="${calc##*|}"
        if (( delta > max )); then
          if (( over )); then
            # Secondo Invio: si procede ATTACCATA al vicino (il massimo).
            quelo_busy_stop
            if [[ "${dir}" == "right" ]]; then printf '%s\n' "$((start + max))"; else printf '%s\n' "$((start - max))"; fi
            return 0
          fi
          over=1
          msg="$(quelo_fmt "${T_PT_MV2_OVER:-Oltre il libero (max @S@): Invio=attaccata, R=riscrivi.}" "S=$(quelo_part_human_bytes_dec2 $((max * 512)))")"
          continue
        fi
        if (( newstart < 34 )); then
          msg="${T_PT_MV2_EDGE:-Troppo vicino all inizio del disco (min settore 34).}"
          continue
        fi
        quelo_busy_stop
        printf '%s\n' "${newstart}"
        return 0
        ;;
      *)
        if (( sel == 2 )); then
          if [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
            [[ -n "${mail}" ]] && mail="${mail%?}"
          elif [[ "${key}" =~ ^[A-Za-z0-9._@+-]$ ]]; then
            (( ${#mail} < 60 )) && mail+="${key}"
          fi
          msg=""
        elif (( sel == 1 )); then
          if [[ "${key}" == 'r' || "${key}" == 'R' ]] && (( over )); then
            input=""; over=0; msg=""
          elif [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
            [[ -n "${input}" ]] && input="${input%?}"
            over=0; msg=""
          elif [[ "${key}" =~ ^[0-9]$ || "${key}" =~ ^[kKmMgGtT]$ || "${key}" == "%" || "${key}" == "." || "${key}" == "," ]]; then
            (( ${#input} < 10 )) && input+="${key}"
            over=0; msg=""
          fi
        fi
        ;;
    esac
  done
}

quelo_part_op_move() {
  local disk="$1"
  local before model line kind node start size fstype label fs_lbl pick rc nav dest dir new_start
  local -a parts=() keys=() starts=() sizes=()
  before="$(quelo_part_read_model "${disk}")" || return 0
  while IFS='|' read -r kind node start size fstype label; do
    [[ "${kind}" == "part" ]] || continue
    [[ "${node}" == "/dev/"* ]] || continue
    fs_lbl="${fstype:-raw}"
    parts+=("${node}  ${fs_lbl}  ${label:-·}  ($(quelo_part_human_bytes $((size * 512))))")
    keys+=("${node}"); starts+=("${start}"); sizes+=("${size}")
  done <<<"${before}"
  if ((${#parts[@]} == 0)); then
    quelo_pause_msg "${T_PT_MV_PAUSE:-SPOSTA PARTIZIONE}" "$(quelo_fmt "${T_PT_MV_NOPART:-Nessuna partizione da spostare su @DISK@.}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  pick="$(quelo_tui_list_pick "${T_PT_MV_TITLE:-SPOSTA --- PARTIZIONE}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" -- "${parts[@]}")"
  rc=$?; nav="$(quelo_nav)"; dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
  [[ -n "${dest}" ]] && { [[ "${dest}" == "menu" ]] && return 3; return 0; }
  node="${keys[$((pick - 1))]}"
  start="${starts[$((pick - 1))]}"
  size="${sizes[$((pick - 1))]}"
  # Non combinare con un resize/move gia' in sospeso sulla STESSA partizione.
  local conflict=0
  while IFS= read -r line; do
    [[ "${line}" == "resize ${node} "* || "${line}" == "move ${node} "* ]] && conflict=1
  done <<<"${QUELO_PART_OPS}"
  if (( conflict )); then
    quelo_pause_msg "${T_PT_MV_PAUSE:-SPOSTA PARTIZIONE}" "$(quelo_fmt "${T_PT_MV_PENDING:-@NODE@ ha gia un resize/move in sospeso: applicalo prima di spostarla.}" "NODE=${node}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  # Vicini esatti (settori reali della tabella, non lo spazio libero allineato di
  # sfdisk --list-free): lo spostamento e' ASSOLUTO. A destra la partizione finisce
  # attaccata all'inizio della partizione a destra, a sinistra alla fine di quella
  # a sinistra. Nessun input di quantita'.
  model="$(quelo_part_current_model "${disk}")"
  local prev_end=0 next_start=0 k n s z
  while IFS='|' read -r k n s z _ _; do
    [[ "${k}" == "part" ]] || continue
    [[ "${n}" == "${node}" ]] && continue
    if (( s < start )); then
      (( s + z > prev_end )) && prev_end=$((s + z - 1))
    elif (( next_start == 0 || s < next_start )); then
      next_start="${s}"
    fi
  done <<<"${model}"
  local free_left=0 free_right=0
  if (( prev_end > 0 )); then
    free_left=$((start - prev_end - 1))
  else
    # Nessuna partizione prima: vale lo spazio dall inizio del disco.
    free_left="$(quelo_part_free_left "${model}" "${start}")"
  fi
  (( next_start > 0 )) && free_right=$((next_start - start - size))
  # Ultima partizione: il libero dopo arriva alla fine del disco (coda).
  if (( next_start == 0 )); then
    local dsz
    dsz="$(lsblk -bno SIZE "${disk}" 2>/dev/null | head -1 || true)"
    if [[ "${dsz}" =~ ^[0-9]+$ ]] && (( dsz > 0 )); then
      free_right=$(( (dsz / 512) - (start + size) ))
      (( free_right < 0 )) && free_right=0
    fi
  fi
  # Pagina MOVE: direzione con <-/->, quantita' libera (anche %), vuoto = attaccata.
  new_start="$(quelo_part_move_form "${node}" "${start}" "${size}" "${free_left}" "${free_right}")"
  rc=$?
  [[ "${rc}" -eq 1 ]] && return 0
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${new_start}" =~ ^[0-9]+$ ]] || return 0
  if (( new_start < start )); then dir=2; else dir=1; fi
  # Avviso backup + conferma (operazione rischiosa e non atomica). La direzione
  # va SEMPRE indicata in chiaro; la posizione esatta e' il nuovo inizio in
  # settori (la pagina MOVE permette anche spostamenti parziali e in %).
  local dir_desc
  if (( dir == 1 )); then dir_desc="${T_PT_MV2_RIGHT:-DESTRA}"; else dir_desc="${T_PT_MV2_LEFT:-SINISTRA}"; fi
  # Il dizionario e' una riga per chiave e vieta i backslash: il messaggio
  # multi-riga si compone qui da chiavi separate.
  local ask_txt
  ask_txt="$(quelo_fmt "${T_PT_MV_ASK_1:-Spostare @NODE@:}" "NODE=${node}")"$'\n'
  ask_txt+="$(quelo_fmt "${T_PT_MV_ASK_2:-  DIREZIONE: @DIR@}" "DIR=${dir_desc}")"$'\n'
  ask_txt+="$(quelo_fmt "${T_PT_MV_ASK_3:-  Nuovo inizio: settore @START@}" "START=${new_start}")"$'\n\n'
  ask_txt+="${T_PT_MV_ASK_5:-Operazione rischiosa: fai un BACKUP dei dati prima di procedere.}"$'\n'
  ask_txt+="${T_PT_MV_ASK_6:-Continuare?}"
  quelo_tui_yesno "${T_PT_MV_PAUSE:-SPOSTA PARTIZIONE}" "${ask_txt}" "" n
  rc=$?
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${rc}" -ne 0 ]] && return 0
  QUELO_PART_OPS+="move ${node} ${new_start}"$'\n'
  return 0
}

# ---------------------------------------------------------------------------
# Fase 5e: NUOVA TABELLA — azzera un disco (anche gia' partizionato) creando
# una tabella dos/gpt vuota. Chiama quelo_part_create_table (5c) dopo avviso
# distruttivo + conferma obbligatoria. Azzera anche le operazioni pendenti.
# ---------------------------------------------------------------------------
quelo_part_op_newtable() {
  local disk="$1"
  local live dest rc pick nav type rep t0

  live="$(quelo_live_disk 2>/dev/null || true)"
  if [[ -n "${live}" && "${disk}" == "${live}" ]]; then
    quelo_pause_msg "${T_PT_NT_TITLE:-NUOVA TABELLA}" "$(quelo_fmt "${T_PT_LIVE_REFUSE:-Rifiuto: @DISK@ e il disco live.}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi

  # Avviso distruttivo.
  quelo_tui_yesno "${T_PT_NT_TITLE:-NUOVA TABELLA}" "$(quelo_fmt "${T_PT_NT_ASK:-Cancellare TUTTA la tabella partizioni di @DISK@? Tutti i dati andranno persi.}" "DISK=${disk}")" "" n
  rc=$?
  [[ "${rc}" -eq 3 ]] && return 3
  [[ "${rc}" -ne 0 ]] && return 0

  # Tipo tabella.
  pick="$(quelo_tui_menu_pick "${T_PT_NT_TYPE:-NUOVA TABELLA --- TIPO}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" \
    1 "dos (MBR)" \
    2 "gpt (UEFI)")"
  rc=$?; nav="$(quelo_nav)"; dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
  [[ -n "${dest}" ]] && { [[ "${dest}" == "menu" ]] && return 3; return 0; }
  case "${pick}" in
    2) type="gpt" ;;
    *) type="dos" ;;
  esac

  # Report email (facoltativo): vuoto = nessun report; se scritto serve la @.
  # Si chiede PRIMA della conferma distruttiva, e vale per QUESTA operazione.
  while true; do
    rep="$(quelo_tui_input_line "${T_PT_NT_TITLE:-NUOVA TABELLA}" "${T_PT_MAIL_ASK:-Vuoi ricevere il report di questa operazione? Scrivi l indirizzo email (vuoto = nessun report).}" "${T_PT_F_MAIL:-Invia report a: }" "")"
    rc=$?
    [[ "${rc}" -eq 1 ]] && return 0
    [[ -z "${rep}" ]] && break
    if [[ "${rep}" != *@* ]]; then
      quelo_pause_msg "${T_PT_NT_TITLE:-NUOVA TABELLA}" "${T_PT_MAIL_BAD:-Indirizzo non valido: serve la @.}"
      dest="$(quelo_nav_pause $? || true)"
      [[ "${dest}" == "menu" ]] && return 3
      continue
    fi
    quelo_part_report_save "${rep}"
    break
  done

  # Conferma obbligatoria.
  if ! quelo_safety_confirm "${T_PT_NT_TITLE:-NUOVA TABELLA}" "${T_CF_W_WIPE:-SVUOTA}"; then
    return 0
  fi

  # Esecuzione.
  t0="$(date +%s)"
  quelo_busy_start "$(quelo_fmt "${T_PT_NT_BUSY:-Creazione tabella @TYPE@ @DISK@...}" "TYPE=${type}" "DISK=${disk}")"
  if ! quelo_part_create_table "${disk}" "${type}"; then
    quelo_busy_stop
    quelo_part_send_report "${T_PT_ES_NEWT_ERR:-TABELLA NON RICREATA}" "${disk}" "${t0}" "$(quelo_part_report_take)" "$(quelo_part_report_body "${disk}" "${t0}")"$'\n'"$(quelo_fmt "${T_PT_MAIL_B_NEWT:-Tipo tabella: @T@}" "T=${type}")" "${T_PT_MAIL_SUBJ_NT:-Quelo NUOVA TABELLA @D@ - @E@}"
    quelo_pause_msg "${T_PT_NT_TITLE:-NUOVA TABELLA}" "$(quelo_fmt "${T_PT_NT_KO:-ERRORE: creazione tabella @TYPE@ fallita su @DISK@.}" "TYPE=${type}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  quelo_busy_stop

  quelo_part_send_report "${T_PT_ES_NEWT_OK:-TABELLA RICREATA}" "${disk}" "${t0}" "$(quelo_part_report_take)" "$(quelo_part_report_body "${disk}" "${t0}")"$'\n'"$(quelo_fmt "${T_PT_MAIL_B_NEWT:-Tipo tabella: @T@}" "T=${type}")" "${T_PT_MAIL_SUBJ_NT:-Quelo NUOVA TABELLA @D@ - @E@}"
  QUELO_PART_OPS=""
  quelo_pause_msg "${T_PT_NT_TITLE:-NUOVA TABELLA}" "$(quelo_fmt "${T_PT_NT_OK:-Fatto: tabella @TYPE@ vuota creata su @DISK@.}" "TYPE=${type}" "DISK=${disk}")"
  dest="$(quelo_nav_pause $? || true)"
  [[ "${dest}" == "menu" ]] && return 3
  return 0
}

# ---------------------------------------------------------------------------
# Fase 5d: APPLICA — scrittura reale (collegamento alla voce [4] Applica).
# Riepilogo -> conferma "APPLICA" -> scrive tabella -> formatta le sole
# partizioni toccate (new/set con fs reale). Mai il disco live.
# ---------------------------------------------------------------------------

# Riepilogo leggibile delle operazioni pendenti (una riga per op).
quelo_part_apply_summary() {
  local ops="$1"
  local -a W=()
  local line op fs
  local -a out=()
  out+=("${T_PT_SUM_HDR:-Verranno applicate queste operazioni:}")
  while IFS= read -r line; do
    [[ -z "${line//[[:space:]]/}" || "${line}" == "#"* ]] && continue
    read -r -a W <<<"${line}"
    op="${W[0]:-}"
    case "${op}" in
      del) out+=("$(quelo_fmt "${T_PT_SUM_DEL:-  - Cancella    @NODE@}" "NODE=${W[1]}")") ;;
      new) fs="${W[4]:-}"; [[ "${fs}" == "-" ]] && fs="${T_PT_SUM_FS_EMPTY:-vuota}"; out+=("$(quelo_fmt "${T_PT_SUM_NEW:-  - Crea        @NODE@  fs=@FS@}" "NODE=${W[1]}" "FS=${fs}")") ;;
      set) fs="${W[2]:-}"; [[ "${fs}" == "-" ]] && fs="${T_PT_SUM_FS_NONE:-senza fs}"; out+=("$(quelo_fmt "${T_PT_SUM_SET:-  - Formatta    @NODE@  fs=@FS@}" "NODE=${W[1]}" "FS=${fs}")") ;;
      resize) out+=("$(quelo_fmt "${T_PT_SUM_RSZ:-  - Ridimensiona @NODE@  a @SIZE@}" "NODE=${W[1]}" "SIZE=$(quelo_part_human_bytes $(( ${W[2]:-0} * 512 )))")") ;;
      move) out+=("$(quelo_fmt "${T_PT_SUM_MV:-  - Sposta      @NODE@  a settore @START@}" "NODE=${W[1]}" "START=${W[2]}")") ;;
    esac
  done <<<"${ops}"
  printf '%s\n' "${out[@]}"
}

# Risolve le partizioni da formattare dopo la scrittura. Per ogni op "set"/"new"
# con filesystem reale individua la partizione finale (per start, stabile) e
# stampa "node|fs|label". $1=disk, $2=before, $3=after, $4=ops.
quelo_part_resolve_format() {
  local disk="$1" before="$2" after="$3" ops="$4"
  local -a A_START=() W=()
  local line op key fs label start
  local kind node s z f l k=0 i idx
  while IFS='|' read -r kind node s z f l; do
    [[ "${kind}" == "part" ]] || continue
    ((k++)); A_START+=("${s}")
  done <<<"${after}"
  while IFS= read -r line; do
    [[ -z "${line//[[:space:]]/}" || "${line}" == "#"* ]] && continue
    read -r -a W <<<"${line}"
    op="${W[0]:-}"; start=""
    case "${op}" in
      set)
        key="${W[1]:-}"; fs="${W[2]:-}"; label="${W[3]:-}"
        [[ "${fs}" == "-" || -z "${fs}" ]] && continue
        while IFS='|' read -r kind node s _ _ _; do
          [[ "${kind}" == "part" && "${node}" == "${key}" ]] && { start="${s}"; break; }
        done <<<"${before}"
        ;;
      new)
        start="${W[2]:-}"; fs="${W[4]:-}"; label="${W[5]:-}"
        [[ "${fs}" == "-" || -z "${fs}" ]] && continue
        ;;
      *) continue ;;
    esac
    [[ -n "${start}" ]] || continue
    [[ "${label}" == "-" ]] && label=""
    idx=-1
    for ((i = 0; i < ${#A_START[@]}; i++)); do
      [[ "${A_START[i]}" == "${start}" ]] && { idx=$((i + 1)); break; }
    done
    ((idx > 0)) || continue
    printf '%s|%s|%s\n' "${disk}${idx}" "${fs}" "${label}"
  done <<<"${ops}"
}

# Pagina unica APPLICA: mostra prima COSA verra' fatto (riepilogo + avvisi) e
# subito sotto la richiesta definitiva (digita APPLICA), senza pagina di
# riepilogo separata. Ritorna 0 = confermato, 1 = annulla (NO/vuoto), 3 = menu.
quelo_part_apply_confirm() {
  local title="$1" phrase="$2" body="$3"
  local input got want r pr label col line limit body_limit key rest
  local alarm_row=0 mail_ok=0 repin rrc repf repnow
  QUELO_GOTO_MAIN=0
  want="${phrase,,}"
  label="> "
  # --- report: se l'indirizzo manca e la mail e' configurata, lo si chiede ORA,
  # prima della parola di conferma. Vuoto = nessun report.
  if declare -F quelo_email_is_configured >/dev/null 2>&1; then
    quelo_email_load 2>/dev/null || true
    quelo_email_is_configured 2>/dev/null && mail_ok=1
  fi
  repf="$(quelo_part_report_file 2>/dev/null || true)"
  if (( mail_ok == 1 )) && [[ -n "${repf}" && ! -e "${repf}" ]]; then
    while true; do
      repin="$(quelo_tui_input_line "${title}" "${T_PT_MAIL_ASK:-Vuoi ricevere il report di questa operazione? Scrivi l indirizzo email (vuoto = nessun report).}" "${T_PT_F_MAIL:-Invia report a: }" "")"
      rrc=$?
      [[ "${rrc}" -eq 1 ]] && return 1
      [[ -z "${repin}" ]] && break
      if [[ "${repin}" != *@* ]]; then
        quelo_pause_msg "${title}" "${T_PT_MAIL_BAD:-Indirizzo non valido: serve la @.}"
        quelo_nav_pause >/dev/null 2>&1 || true
        continue
      fi
      quelo_part_report_save "${repin}" || true
      break
    done
  fi
  while true; do
    quelo_submenu_frame
    r="$(quelo_draw_header_block "${title}")"
    r="${r//[^0-9]/}"
    [[ -n "${r}" ]] || r=$((MENU_ROW + 2))
    limit="$(quelo_content_last_row)"
    # Riserva spazio sotto per il blocco di conferma (5 righe + vuoto).
    body_limit=$((limit - 6))
    ((body_limit < r)) && body_limit="${r}"
    while IFS= read -r line; do
      ((r > body_limit)) && break
      quelo_put_line_raw "${r}" "${C_TEXT}" "${line}"
      r=$((r + 1))
    done <<<"${body}"
    r=$((r + 1))
    # Riga del warning salvata: alla conferma valida si cancella SOLO questa:
    # le istruzioni e il campo restano dov'erano.
    alarm_row="${r}"
    quelo_put_line_raw "${r}" "${C_ALARM}" "${T_CF_ALARM:-ATTENZIONE — conferma obbligatoria.}"
    r=$((r + 1))
    quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_CF_TYPE:-Per confermare digita:  @WORD@}" "WORD=${phrase}")"
    r=$((r + 1))
    if [[ -n "${repf}" && -e "${repf}" ]]; then
      repnow="$(quelo_fmt "${T_PT_MAIL_STATE:-Report a: @S@}" "S=$(cat "${repf}" 2>/dev/null || true)")"
      quelo_put_line_raw "${r}" "${C_AZZURRO}" "${repnow}"
    elif (( mail_ok == 1 )); then
      quelo_put_line_raw "${r}" "${C_AZZURRO}" "${T_PT_MAIL_NONE:-Report: nessun report}"
    else
      quelo_put_line_raw "${r}" "${C_TEXT}" "$(quelo_fmt "${T_CF_CASE:-Va bene maiuscolo o minuscolo (es. @LOW@).}" "LOW=${want}")"
    fi
    r=$((r + 1))
    quelo_put_line_raw "${r}" "${C_HINT}" "${T_CF_CANCEL:-Per annullare digita:  NO   oppure lascia vuoto e Invio.}"
    r=$((r + 1))
    quelo_put_line_raw "${r}" "${C_HINT}" "${T_CF_ENTER:-Poi premi Invio.}"
    r=$((r + 1))
    # Campo di digitazione su una riga ESPLICITA. Prima si usava la riga di stato
    # (sulla macchina e' l'ultima, quella di Up/Down) e la lettura era in COOKED: l'eco
    # lo faceva la line discipline dove stava il cursore, quindi i caratteri
    # comparivano accanto a Up/Down. Ora: riga fissa + echo a mano in raw, come
    # quelo_safety_confirm.
    r=$((r + 1))
    pr="${r}"
    quelo_put_line_raw "${pr}" "${C_MENU_SEL}" "${label}"
    r=$((r + 1))
    quelo_status_set_after_content "${r}"
    quelo_put_legend "${QUELO_NAV_LEGEND}"
    quelo_busy_stop
    col=$((MENU_COL + ${#label}))
    quelo_cup "${pr}" "${col}"
    quelo_puts "${C_TEXT}"
    input=""
    quelo_tty_raw
    while true; do
      IFS= read -r -n1 -s key || break
      [[ -z "${key}" ]] && break
      if [[ "${key}" == $'' ]]; then
        IFS= read -r -n1 -s -t 0.05 rest || true
        if [[ "${rest}" == "[" ]]; then
          IFS= read -r -n1 -s -t 0.05 rest || true
          continue
        fi
        quelo_puts "${C_RESET}"
        quelo_nav_busy
        return 1
      fi
      if [[ "${key}" == $'' || "${key}" == $'' ]]; then
        if [[ -n "${input}" ]]; then
          input="${input%?}"
          quelo_cup "${pr}" "$((col + ${#input}))"
          quelo_puts ' '
          quelo_cup "${pr}" "$((col + ${#input}))"
        fi
        continue
      fi
      if [[ "${key}" == $'
' || "${key}" == $'
' ]]; then
        break
      fi
      if [[ "${#key}" -eq 1 && "${key}" =~ ^[[:print:]]$ ]]; then
        input+="${key}"
        quelo_cup "${pr}" "$((col + ${#input} - 1))"
        quelo_puts "${key}"
      fi
    done
    quelo_puts "${C_RESET}"
    input="${input#"${input%%[![:space:]]*}"}"
    input="${input%"${input##*[![:space:]]}"}"
    got="${input,,}"
    [[ "${got}" == "sì" || "${got}" == "sí" ]] && got="si"
    case "${got}" in
      "" | no | n | annulla | esc)
        quelo_nav_busy
        return 1
        ;;
    esac
    if [[ "${got}" == "${want}" ]]; then
      # Conferma valida: via la sola riga rossa.
      printf '\033[%s;%sH\033[K' "${alarm_row}" "${MENU_COL}" >"${OUT}"
      quelo_nav_busy
      return 0
    fi
    if [[ "${want}" == "si" && ( "${got}" == "s" || "${got}" == "yes" || "${got}" == "y" ) ]]; then
      printf '\033[%s;%sH\033[K' "${alarm_row}" "${MENU_COL}" >"${OUT}"
      quelo_nav_busy
      return 0
    fi
    quelo_put_line_raw "$(quelo_status_row)" "${C_ALARM}" "${T_CF_BAD:-Testo non corretto. Riprova oppure NO per annullare.}"
    sleep 1.2
  done
}

# Applica le operazioni pendenti: riepilogo, conferma, scrittura, formattazione.
# Contratto: 0 = resta nell'editor, 3 = menu. Mai il disco live.
quelo_part_apply() {
  local disk="$1"
  local before after pttype live dest pick rc nav type summary msg esito rep_to t0
  local node fs label fail=0 nfs=0 nok=0 nbad=0 nunk=0 vrc
  local fmt_row rsz_row rsz_key rsz_node rsz_fs rsz_size rsz_dir rsz_label
  local mov_row mov_key mov_new
  local nrsz=0 rsz_fail=0 shrink_any=0 nmov=0 move_any=0
  local -a fsck_bad=() fsck_unk=() fmt_list=() rsz_list=() mov_list=()

  # Report email: l indirizzo si consuma QUI, all inizio, cosi
  # OGNI uscita di APPLICA manda la mail: rifiuto, annullamento, errore, esito.
  rep_to="$(quelo_part_report_take)"
  t0="$(date +%s)"
  QUELO_PART_REPORT_NOTE=""
  logger -t quelo-part "APPLICA ${disk}: richiesta$([[ -n "${rep_to}" ]] && printf ' (report attivo)')"

  [[ -n "${QUELO_PART_OPS}" ]] || {
    quelo_part_report_send_note "${T_PT_ES_REFUSE:-RIFIUTATO}" "${disk}" "${t0}" "${rep_to}" "${T_PT_M_R_NONE:-Nessuna operazione da applicare.}"
    quelo_pause_msg "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "${T_PT_APPLY_NONE:-Nessuna operazione da applicare.}"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  }

  live="$(quelo_live_disk 2>/dev/null || true)"
  if [[ -n "${live}" && "${disk}" == "${live}" ]]; then
    quelo_part_report_send_note "${T_PT_ES_REFUSE:-RIFIUTATO}" "${disk}" "${t0}" "${rep_to}" "${T_PT_M_R_LIVE:-Rifiutato: e il disco live.}"
    quelo_pause_msg "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "$(quelo_fmt "${T_PT_LIVE_REFUSE:-Rifiuto: @DISK@ e il disco live.}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi

  before="$(quelo_part_read_model "${disk}")" || {
    quelo_part_report_send_note "${T_PT_ES_REFUSE:-RIFIUTATO}" "${disk}" "${t0}" "${rep_to}" "${T_PT_M_R_READ:-Rifiutato: disco non leggibile.}"
    quelo_pause_msg "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "$(quelo_fmt "${T_PT_READ_KO:-Impossibile leggere @DISK@.}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  }
  after="$(quelo_part_apply_ops "${before}" "${QUELO_PART_OPS}")"
  pttype="$(quelo_part_pttype "${disk}")"

  # Risolve i resize (key per shrink, finalnode per grow, direzione).
  mapfile -t rsz_list < <(quelo_part_resolve_resize "${disk}" "${before}" "${after}" "${QUELO_PART_OPS}")
  for rsz_row in "${rsz_list[@]}"; do
    IFS='|' read -r _ _ rsz_fs rsz_size rsz_dir _ <<<"${rsz_row}"
    [[ "${rsz_dir}" == "shrink" ]] && shrink_any=1
  done

  # Risolve i move (key attuale -> nuovo start). move-data richiede size
  # invariata: se la stessa partizione e' anche ridimensionata, blocca qui.
  mapfile -t mov_list < <(quelo_part_resolve_move "${disk}" "${before}" "${after}" "${QUELO_PART_OPS}")
  (( ${#mov_list[@]} > 0 )) && move_any=1
  if (( move_any )); then
    local rsz_k mov_k
    for rsz_row in "${rsz_list[@]}"; do
      rsz_k="${rsz_row%%|*}"
      for mov_row in "${mov_list[@]}"; do
        mov_k="${mov_row%%|*}"
        [[ -n "${rsz_k}" && "${rsz_k}" == "${mov_k}" ]] && {
          quelo_part_report_send_note "${T_PT_ES_REFUSE:-RIFIUTATO}" "${disk}" "${t0}" "${rep_to}" "$(quelo_fmt "${T_PT_M_R_CONFLICT:-Rifiutato: resize e move della stessa partizione.}" "KEY=${rsz_k}")"
          quelo_pause_msg "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "$(quelo_fmt "${T_PT_RSZMV_CONFLICT:-Spostare e ridimensionare la stessa partizione (@KEY@) in un solo APPLICA non e possibile: falli in due passate.}" "KEY=${rsz_k}")"
          dest="$(quelo_nav_pause $? || true)"
          [[ "${dest}" == "menu" ]] && return 3
          return 0
        }
      done
    done
  fi

  # Riepilogo.
  summary="$(quelo_part_apply_summary "${QUELO_PART_OPS}")"
  [[ "${QUELO_PART_OPS}" == *"del "* ]] && summary+=$'\n'"${T_PT_WARN_DEL:-ATTENZIONE: le partizioni cancellate perderanno i dati.}"
  (( shrink_any )) && summary+=$'\n'"${T_PT_WARN_SHRINK:-ATTENZIONE: e prevista una RIDUZIONE. Fai un backup dei dati prima di procedere.}"
  (( move_any )) && summary+=$'\n'"${T_PT_WARN_MOVE:-ATTENZIONE: e previsto uno SPOSTAMENTO. Operazione rischiosa: fai un backup dei dati prima di procedere.}"
  [[ -z "${pttype}" ]] && summary+=$'\n'"${T_PT_WARN_NOTABLE:-Il disco e senza tabella: ne verra creata una nuova.}"

  # Pagina unica: COSA verra' fatto + richiesta definitiva (digita APPLICA).
  quelo_part_apply_confirm "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "${T_CF_W_APPLY:-APPLICA}" "${summary}"
  rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    quelo_part_report_send_note "${T_PT_ES_CANCEL:-ANNULLATO}" "${disk}" "${t0}" "${rep_to}" "${T_PT_M_C_APPLY:-Annullato prima di eseguire.}"
    [[ "${rc}" -eq 3 ]] && return 3
    return 0
  fi

  # Tipo tabella (solo se il disco ne e' privo).
  type="${pttype}"
  if [[ -z "${type}" ]]; then
    pick="$(quelo_tui_menu_pick "${T_PT_TYPE_TITLE:-TIPO TABELLA PARTIZIONI}" "${T_NAV_LIST:-${QUELO_NAV_LEGEND}}" \
      1 "dos (MBR)" \
      2 "gpt (UEFI)")"
    rc=$?; nav="$(quelo_nav)"; dest="$(quelo_nav_pick "${rc}" "${nav}" || true)"
    if [[ -n "${dest}" ]]; then
      quelo_part_report_send_note "${T_PT_ES_CANCEL:-ANNULLATO}" "${disk}" "${t0}" "${rep_to}" "${T_PT_M_C_TYPE:-Annullato alla scelta del tipo tabella.}"
      [[ "${dest}" == "menu" ]] && return 3
      return 0
    fi
    case "${pick}" in
      2) type="gpt" ;;
      *) type="dos" ;;
    esac
  fi

  # Riduzioni: il filesystem va ridotto PRIMA di scrivere la tabella piu' piccola.
  # Se lo shrink fallisce qui, la tabella non viene toccata (nessun dato perso).
  for rsz_row in "${rsz_list[@]}"; do
    IFS='|' read -r rsz_key rsz_node rsz_fs rsz_size rsz_dir rsz_label <<<"${rsz_row}"
    [[ -n "${rsz_fs}" && "${rsz_dir}" == "shrink" ]] || continue
    quelo_busy_start "$(quelo_fmt "${T_PT_BUSY_SHRINK:-Riduzione @KEY@ (@FS@)...}" "KEY=${rsz_key}" "FS=${rsz_fs}")"
    if ! quelo_part_fs_resize "${rsz_key}" "${rsz_fs}" "${rsz_size}" shrink "${rsz_label}"; then
      quelo_busy_stop
      QUELO_PART_OPS=""
      logger -t quelo-part "APPLICA ${disk}: riduzione ${rsz_key} fallita — operazioni pendenti azzerate"
      quelo_part_send_report "${T_PT_ES_ERR:-ERRORE}" "${disk}" "${t0}" "${rep_to}" "$(quelo_part_report_body "${disk}" "${t0}")"
      quelo_pause_msg "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "$(quelo_fmt "${T_PT_ERR_SHRINK:-ERRORE: riduzione @KEY@ fallita. Operazioni azzerate (riparti da zero).}" "KEY=${rsz_key}")"
      dest="$(quelo_nav_pause $? || true)"
      [[ "${dest}" == "menu" ]] && return 3
      return 0
    fi
    quelo_busy_stop
  done

  # Spostamenti: i settori si muovono PRIMA della scrittura della tabella finale,
  # alla size attuale (move-data non cambia la dimensione). Non atomico.
  for mov_row in "${mov_list[@]}"; do
    IFS='|' read -r mov_key mov_new <<<"${mov_row}"
    # Guardia: il nuovo inizio non deve cadere dentro una partizione della
    # tabella ATTUALE (before). Se un move finisce nello spazio che uno shrink
    # sta per liberare, sfdisk --move-data fallisce ("Failed to resize
    # partition #N") perche' la tabella non e' ancora scritta. Blocca e invita
    # a due passate (prima lo shrink, poi lo spostamento). Caso: shrink sdb1 + move sdb2 -> target dentro sdb1.
    local mv_size=0 mv_kind mv_node mv_s mv_z mv_f mv_l
    while IFS='|' read -r mv_kind mv_node mv_s mv_z mv_f mv_l; do
      [[ "${mv_kind}" == "part" && "${mv_node}" == "${mov_key}" ]] && mv_size="${mv_z}"
    done <<<"${before}"
    (( mv_size > 0 )) || mv_size=0
    while IFS='|' read -r mv_kind mv_node mv_s mv_z mv_f mv_l; do
      [[ "${mv_kind}" == "part" ]] || continue
      [[ "${mv_node}" == "${mov_key}" ]] && continue
      if (( mov_new < mv_s + mv_z && mov_new + mv_size > mv_s )); then
        quelo_busy_stop
        QUELO_PART_OPS=""
        logger -t quelo-part "APPLICA ${disk}: spostamento ${mov_key} finisce nello spazio di ${mv_node} (tabella attuale) — annullato"
        quelo_part_send_report "${T_PT_ES_ERR:-ERRORE}" "${disk}" "${t0}" "${rep_to}" "$(quelo_part_report_body "${disk}" "${t0}")"
        quelo_pause_msg "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "$(quelo_fmt "${T_PT_ERR_MV_INSIDE:-Spostamento @KEY@ finisce nello spazio di @NODE@, ancora occupato nella tabella attuale. Fai prima la riduzione, poi lo spostamento.}" "KEY=${mov_key}" "NODE=${mv_node}")"
        dest="$(quelo_nav_pause $? || true)"
        [[ "${dest}" == "menu" ]] && return 3
        return 0
      fi
    done <<<"${before}"
    quelo_busy_start "$(quelo_fmt "${T_PT_BUSY_MOVE:-Spostamento @KEY@...}" "KEY=${mov_key}")"
    if ! quelo_part_move_data "${disk}" "${mov_key}" "${mov_new}"; then
      quelo_busy_stop
      QUELO_PART_OPS=""
      logger -t quelo-part "APPLICA ${disk}: spostamento ${mov_key} fallito — operazioni pendenti azzerate"
      quelo_part_send_report "${T_PT_ES_ERR:-ERRORE}" "${disk}" "${t0}" "${rep_to}" "$(quelo_part_report_body "${disk}" "${t0}")"
      quelo_pause_msg "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "$(quelo_fmt "${T_PT_ERR_MOVE:-ERRORE: spostamento @KEY@ fallito. Operazioni azzerate (riparti da zero).}" "KEY=${mov_key}")"
      dest="$(quelo_nav_pause $? || true)"
      [[ "${dest}" == "menu" ]] && return 3
      return 0
    fi
    quelo_busy_stop
    ((nmov++))
  done

  # Scrittura tabella.
  quelo_busy_start "$(quelo_fmt "${T_PT_BUSY_WRITE:-Scrittura tabella @DISK@...}" "DISK=${disk}")"
  if ! quelo_part_write_table "${disk}" "${after}" "${type}"; then
    quelo_busy_stop
    QUELO_PART_OPS=""
    logger -t quelo-part "APPLICA ${disk}: scrittura tabella fallita — operazioni pendenti azzerate"
    quelo_part_send_report "${T_PT_ES_ERR:-ERRORE}" "${disk}" "${t0}" "${rep_to}" "$(quelo_part_report_body "${disk}" "${t0}")"
    quelo_pause_msg "${T_PT_APPLY_TITLE:-APPLICA PARTIZIONI}" "$(quelo_fmt "${T_PT_ERR_WRITE:-ERRORE: scrittura tabella fallita su @DISK@. Operazioni azzerate (riparti da zero).}" "DISK=${disk}")"
    dest="$(quelo_nav_pause $? || true)"
    [[ "${dest}" == "menu" ]] && return 3
    return 0
  fi
  quelo_busy_stop

  # Allargamenti (e swap): il filesystem si cresce/ricrea DOPO la tabella.
  for rsz_row in "${rsz_list[@]}"; do
    IFS='|' read -r rsz_key rsz_node rsz_fs rsz_size rsz_dir rsz_label <<<"${rsz_row}"
    [[ -n "${rsz_fs}" && "${rsz_dir}" == "grow" ]] || continue
    quelo_busy_start "$(quelo_fmt "${T_PT_BUSY_GROW:-Ridimensionamento @NODE@ (@FS@)...}" "NODE=${rsz_node}" "FS=${rsz_fs}")"
    quelo_part_fs_resize "${rsz_node}" "${rsz_fs}" "${rsz_size}" grow "${rsz_label}" || rsz_fail=1
    quelo_busy_stop
    ((nrsz++))
  done

  # Formatta le sole partizioni toccate (new/set con fs reale).
  # Lista materializzata con mapfile: iterare su un while-read con process
  # substitution tronca il loop se un comando interno legge da stdin.
  mapfile -t fmt_list < <(quelo_part_resolve_format "${disk}" "${before}" "${after}" "${QUELO_PART_OPS}")
  for fmt_row in "${fmt_list[@]}"; do
    IFS='|' read -r node fs label <<<"${fmt_row}"
    [[ -n "${node}" && -n "${fs}" ]] || continue
    quelo_busy_start "$(quelo_fmt "${T_PT_BUSY_FMT:-Formattazione @NODE@ (@FS@)...}" "NODE=${node}" "FS=${fs}")"
    quelo_part_mkfs "${node}" "${fs}" "${label}" || fail=1
    quelo_busy_stop
    # Verifica read-only del fs appena creato (mai riparazione).
    ((nfs++))
    quelo_part_fsck "${node}" "${fs}"
    vrc=$?
    case "${vrc}" in
      0) ((nok++)) ;;
      1) fsck_bad+=("${node}"); ((nbad++)) ;;
      2) fsck_unk+=("${node}"); ((nunk++)) ;;   # non verificabile (tool assente / ambiguo)
    esac
  done

  # Refresh forzato: rilegge la tabella e invalida la cache blkid, cosi' la
  # barra DOPO e' subito allineata al disco (fs/etichette appena scritte).
  quelo_part_reread "${disk}"
  type -P blkid >/dev/null 2>&1 && blkid -g 2>/dev/null || true

  QUELO_PART_OPS=""
  msg="$(quelo_fmt "${T_PT_OK_TABLE:-Fatto: tabella scritta su @DISK@.}" "DISK=${disk}")"
  [[ "${fail}" -eq 1 ]] && msg+="${T_PT_AFTER_FMTWARN:- Attenzione: una formattazione potrebbe non essere riuscita.}"
  if (( nrsz > 0 )); then
    msg+="$(quelo_fmt "${T_PT_AFTER_RSZ:- Partizioni ridimensionate: @N@.}" "N=${nrsz}")"
    [[ "${rsz_fail}" -eq 1 ]] && msg+="${T_PT_AFTER_RSZWARN:- Attenzione: un ridimensionamento potrebbe non essere riuscito.}"
  fi
  if (( nmov > 0 )); then
    msg+="$(quelo_fmt "${T_PT_AFTER_MOV:- Partizioni spostate: @N@.}" "N=${nmov}")"
  fi
  if (( nfs > 0 )); then
    msg+="$(quelo_fmt "${T_PT_AFTER_FS:- Filesystem verificati: @OK@/@TOT@ ok.}" "OK=${nok}" "TOT=${nfs}")"
    [[ "${nbad}" -gt 0 ]] && msg+="$(quelo_fmt "${T_PT_AFTER_FSBAD:- Non ok: @LIST@.}" "LIST=${fsck_bad[*]}")"
    [[ "${nunk}" -gt 0 ]] && msg+="$(quelo_fmt "${T_PT_AFTER_FSUNK:- Non verificabili: @LIST@.}" "LIST=${fsck_unk[*]}")"
  fi
  # Niente pagina intermedia dopo l'APPLICA: il messaggio
  # d'esito va nella riga di stato della pagina partizioni, che riappare subito.
  # QUELO_PART_REPORT_NOTE la azzera send_report: init qui perche' se la
  # funzione mancasse (lib vecchia) il set -u NON deve uccidere il processo.
  QUELO_PART_REPORT_NOTE=""
  esito="${T_PT_ES_OK:-RIUSCITO}"
  (( fail || rsz_fail )) && esito="${T_PT_ES_WARN:-RIUSCITO CON ATTENZIONI}"
  (( ${#fsck_bad[@]} > 0 )) && esito="${T_PT_ES_WARN:-RIUSCITO CON ATTENZIONI}"
  quelo_part_send_report "${esito}" "${disk}" "${t0}" "${rep_to}" "$(quelo_part_report_body "${disk}" "${t0}")"$'\n'"${msg}"
  # A schermo messaggio BREVE (una riga, in fondo); la mail sopra porta il dettaglio.
  QUELO_PART_LAST_MSG="$(quelo_fmt "${T_PT_OK_TABLE:-Fatto: @DISK@ scritto.}" "DISK=${disk}")"
  [[ -n "${QUELO_PART_REPORT_NOTE}" ]] && QUELO_PART_LAST_MSG+=" - ${QUELO_PART_REPORT_NOTE}"
  if [[ "${esito}" == "${T_PT_ES_OK:-RIUSCITO}" ]]; then
    QUELO_PART_LAST_COL="${C_GREEN_B}"
  elif [[ "${esito}" == "${T_PT_ES_ERR:-ERRORE}" ]]; then
    QUELO_PART_LAST_COL="${C_RED_B}"
  else
    QUELO_PART_LAST_COL="${C_YELLOW}"
  fi
  logger -t quelo-part "APPLICA ${disk}: ${msg}"
  return 0
}

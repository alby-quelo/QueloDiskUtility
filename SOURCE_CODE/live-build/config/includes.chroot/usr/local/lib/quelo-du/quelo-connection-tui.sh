# Quelo Disk Utility — pagina SETTING «QUELO-CONNECTION».
# shellcheck shell=bash
#
# Dipende da quelo-connection-lib.sh (conf/stato/log) e dalle primitive TUI.
# Struttura: una sola pagina, campi modificabili in linea (stessa tecnica di
# quelo_cl_read_inline), azioni SALVA, ATTIVA/DISATTIVA e CANCELLA, blocco stato con
# codice agente, ultimo errore e percorso del LOG DEDICATO.
# ESC = indietro di un livello (return 0: si torna al menu SETTING).
# M = menu principale (return 3) · I = informazioni (return 2), come ovunque.

# Validazione dei campi. Torna 0 se va tutto bene; se no torna 1 e lascia il
# messaggio in QUELO_QC_VMSG. Si chiama DIRETTAMENTE (non in $(...)): normalizza
# l'invito e calcola lo slug, e quei valori devono restare nel guscio chiamante.
quelo_qc_ui_validate() {
  QUELO_QC_VMSG=""
  if [[ -z "${QUELO_QC_HOST}" ]]; then QUELO_QC_VMSG="${T_QC_M_NEEDHOST:-Server obbligatorio.}"; return 1; fi
  if ! quelo_qc_valid_host "${QUELO_QC_HOST}"; then QUELO_QC_VMSG="${T_QC_M_BADHOST:-Server non valido.}"; return 1; fi
  if [[ -z "${QUELO_QC_PORT}" ]]; then QUELO_QC_VMSG="${T_QC_M_NEEDPORT:-Porta obbligatoria (1-65535).}"; return 1; fi
  if ! quelo_qc_valid_port "${QUELO_QC_PORT}"; then QUELO_QC_VMSG="${T_QC_M_BADPORT:-Porta non valida (1-65535).}"; return 1; fi
  if [[ -z "${QUELO_QC_INVITE}" ]]; then QUELO_QC_VMSG="${T_QC_M_NEEDINVITE:-Codice Attivazione obbligatorio: 8 caratteri.}"; return 1; fi
  local inv
  if ! inv="$(quelo_qc_normalize_invite "${QUELO_QC_INVITE}")"; then
    QUELO_QC_VMSG="${T_QC_M_BADINVITE:-Codice non valido: 8 caratteri senza 0, O, 1, I, L.}"
    return 1
  fi
  QUELO_QC_INVITE="${inv}"
  if ! quelo_qc_valid_name "${QUELO_QC_NAME}"; then QUELO_QC_VMSG="${T_QC_M_NEEDNAME:-Nome agente obbligatorio.}"; return 1; fi
  # shellcheck disable=SC2034  # usato da quelo_qc_save
  QUELO_QC_NAME_SLUG="$(quelo_qc_slug "${QUELO_QC_NAME}")"
  return 0
}

# Etichetta dello stato per la pagina.
quelo_qc_ui_state_label() {
  case "$(quelo_qc_state)" in
    noagent) printf '%s' "${T_QC_ST_NOAGENT:-agente non installato}" ;;
    on)      printf '%s' "${T_QC_ST_ON:-attivo}" ;;
    failed)  printf '%s' "${T_QC_ST_FAILED:-errore di avvio}" ;;
    *)       printf '%s' "${T_QC_ST_OFF:-spento}" ;;
  esac
}

# Profilo in uso (sessione): la configurazione di QUELO-CONNECTION vive nel
# profilo, come rete ed email. Senza un profilo non si salva.
quelo_qc_ui_profile() {
  local p
  p="$(quelo_profile_session_get 2>/dev/null || true)"
  [[ -n "${p}" ]] || return 1
  QUELO_QC_PROFILE="${p}"
  return 0
}

screen_quelo_connection() {
  local sel=1 key msg="" msg_ok=1 row row_base i act_label val state_lbl err logline yn
  local drawn=0 prev msg_row=0
  local -a qc_labels=() qc_vals=()
  local re_host='^[A-Za-z0-9.-]$' re_port='^[0-9]$' re_inv='^[A-Za-z0-9-]$' re_name='^[A-Za-z0-9 ._-]$'

  if [[ ! -d "${QUELO_QC_CONF_DIR}" ]]; then
    quelo_pause_err "${T_QC_TITLE:-QUELO-CONNECTION}" "${T_QC_M_NODATA:-QUELO-DATA non montata.}"
    return 0
  fi
  quelo_qc_load || true
  [[ -n "${QUELO_QC_NAME}" ]] || QUELO_QC_NAME="${T_QC_NAME_DEFAULT:-quelo disk utility}"
  [[ -n "${QUELO_QC_PORT}" ]] || QUELO_QC_PORT="${QUELO_QC_DEF_PORT}"

  # --- una riga alla volta: la stessa funzione la compone e la ridisegna ----
  # Su/Giu' ridisegnano SOLO le due righe coinvolte (niente pagina intera a
  # ogni freccia, come in [L] e in SETTING). Disegno pieno solo all'ingresso,
  # dopo le azioni e quando cambia il messaggio.
  quelo_qc_sync_vals() {
    qc_vals=(
      "${QUELO_QC_HOST}"
      "${QUELO_QC_PORT}"
      "${QUELO_QC_INVITE}"
      "${QUELO_QC_NAME}"
    )
  }
  quelo_qc_row_color() {
    if (( $1 == sel )); then printf '%s' "${C_MENU_SEL}"; else printf '%s' "${C_MENU}"; fi
  }
  quelo_qc_row_text() {
    local k="$1" v lbl mk
    if (( k == sel )); then mk=">"; else mk=" "; fi
    if (( k <= 4 )); then
      v="${qc_vals[k - 1]}"
      lbl="${qc_labels[k - 1]}"
      # Campo selezionato: valore (anche vuoto) e cursore in fondo alla riga:
      # si scrive subito, senza Invio (come nel resto della distro).
      if (( k != sel )); then
        [[ -n "${v}" ]] || v="${T_COMMON_EMPTY:-(vuoto)}"
      fi
      printf ' %s %s %s' "${mk}" "${lbl}" "${v}"
    else
      case "${k}" in
        5) lbl="${T_QC_ACT_SAVE:-SALVA}" ;;
        6) lbl="${act_label}" ;;
        *) lbl="${T_QC_ACT_CANCEL:-CANCELLA}" ;;
      esac
      printf ' %s [%s]' "${mk}" "${lbl}"
    fi
  }
  # Voce k (1-4 campi, 5-7 azioni): riga row_base + k - 1.
  quelo_qc_paint_row() {
    local k="$1"
    quelo_qc_sync_vals
    quelo_put_line_raw "$((row_base + k - 1))" "$(quelo_qc_row_color "${k}")" "$(quelo_qc_row_text "${k}")"
  }
  quelo_qc_cursor() {
    if (( sel >= 1 && sel <= 4 )); then
      quelo_cup "$((row_base + sel - 1))" "$((MENU_COL + 3 + ${#qc_labels[sel - 1]} + 1 + ${#qc_vals[sel - 1]}))"
    fi
  }
  # Il messaggio sparisce appena si digita: si spegne SOLO la sua riga.
  quelo_qc_msg_clear() {
    if [[ -n "${msg}" ]] || (( msg_row > 0 )); then
      msg=""
      if (( msg_row > 0 )); then
        quelo_put_line_raw "${msg_row}" "${C_RESET}" ""
        msg_row=0
      fi
    fi
  }

  while true; do
    if (( ! drawn )); then
      qc_labels=(
        "${T_QC_L_HOST:-Server:}"
        "${T_QC_L_PORT:-Porta:}"
        "${T_QC_L_INVITE:-Codice Attivazione:}"
        "${T_QC_L_NAME:-Nome agente:}"
      )
      quelo_qc_sync_vals
      if [[ "${QUELO_QC_ENABLED}" == "1" ]]; then
        act_label="${T_QC_ACT_OFF:-DISATTIVA}"
      else
        act_label="${T_QC_ACT_ON:-ATTIVA}"
      fi
      state_lbl="$(quelo_qc_ui_state_label)"
      err="$(quelo_qc_last_error 2>/dev/null || true)"

      quelo_submenu_frame
      row="$(quelo_draw_header_block "${T_QC_TITLE:-QUELO-CONNECTION}")"
      row="${row//[^0-9]/}"
      [[ -n "${row}" ]] || row=$((MENU_ROW + 2))
      row_base="${row}"

      # --- voci 1-4 (campi) e 5-7 (azioni), una riga ciascuna ---
      for i in 1 2 3 4 5 6 7; do
        quelo_put_line_raw "$((row_base + i - 1))" "$(quelo_qc_row_color "${i}")" "$(quelo_qc_row_text "${i}")"
      done
      row=$((row_base + 8))

      # --- blocco stato ---
      if [[ -n "${QUELO_QC_CODE}" ]]; then
        quelo_put_line_raw "${row}" "${C_TEXT}" " ${T_QC_L_AGENTCODE:-Codice agente:} ${QUELO_QC_CODE}"
        row=$((row + 1))
      fi
      quelo_put_line_raw "${row}" "${C_TEXT}" " ${T_QC_L_STATUS:-Stato:} ${state_lbl}"
      row=$((row + 1))
      if [[ -n "${err}" ]]; then
        quelo_put_line_raw "${row}" "${C_ALARM}" " ${T_QC_L_LASTERR:-Ultimo errore:} ${err:0:120}"
        row=$((row + 1))
      fi
      logline="${QUELO_QC_LOG}"
      quelo_put_line_raw "${row}" "${C_HINT}" " ${T_QC_L_LOG:-Log:} ${logline:0:120}"
      row=$((row + 1))
      msg_row=0
      if [[ -n "${msg}" ]]; then
        if (( msg_ok )); then
          quelo_put_line_raw "${row}" "${C_HINT}" " ${msg}"
        else
          quelo_put_line_raw "${row}" "${C_ALARM}" " ${msg}"
        fi
        msg_row="${row}"
        row=$((row + 1))
      fi
      # Riga di stato (giallo busy, Screenshot, …) SUBITO SOTTO il contenuto,
      # come nelle altre pagine. Senza questa chiamata restava
      # quella dell'ultima schermata (es. 15 dopo il Sì/No: in mezzo ai campi,
      # il messaggio copriva «Codice Attivazione»).
      quelo_status_set_after_content "${row}"

      # Legenda con il solo [ESC], niente [M]: dentro i campi la m si scrive
      # nel campo, non si salta al menu. @nom@ = il
      # prefisso che dice a quelo_put_legend di non aggiungere [M].
      quelo_put_legend "@nom@${T_QC_LEGEND:-↑↓ campi · digita · [ESC] Indietro}"
      quelo_qc_cursor
      drawn=1
    fi

    key="$(quelo_read_key 2>/dev/null || true)"
    [[ -n "${key}" ]] || continue
    # ESC = indietro (sempre). Su/Giu' spostano la selezione.
    if [[ "${key}" == "esc" ]]; then
      return 0
    fi
    case "${key}" in
      up)
        prev="${sel}"
        sel=$((sel - 1)); (( sel < 1 )) && sel=7
        quelo_qc_paint_row "${prev}"
        quelo_qc_paint_row "${sel}"
        quelo_qc_cursor
        continue
        ;;
      down)
        prev="${sel}"
        sel=$((sel + 1)); (( sel > 7 )) && sel=1
        quelo_qc_paint_row "${prev}"
        quelo_qc_paint_row "${sel}"
        quelo_qc_cursor
        continue
        ;;
    esac
    # Campi (1-4): scrittura diretta sulla riga selezionata, senza Invio.
    # Dentro un campo m/i/h sono testo (come nel CLONE); si esce con frecce/ESC.
    if (( sel >= 1 && sel <= 4 )); then
      if [[ "${key}" == $'\177' || "${key}" == $'\b' ]]; then
        case "${sel}" in
          1) QUELO_QC_HOST="${QUELO_QC_HOST%?}" ;;
          2) QUELO_QC_PORT="${QUELO_QC_PORT%?}" ;;
          3) QUELO_QC_INVITE="${QUELO_QC_INVITE%?}" ;;
          4) QUELO_QC_NAME="${QUELO_QC_NAME%?}" ;;
        esac
        quelo_qc_msg_clear
        quelo_qc_paint_row "${sel}"
        quelo_qc_cursor
        continue
      fi
      if [[ "${key}" == "enter" ]]; then
        # Invio su un campo: passa al successivo (non serve per scrivere).
        prev="${sel}"
        sel=$((sel + 1))
        quelo_qc_msg_clear
        quelo_qc_paint_row "${prev}"
        quelo_qc_paint_row "${sel}"
        quelo_qc_cursor
        continue
      fi
      if (( ${#key} == 1 )); then
        case "${sel}" in
          1) if [[ "${key}" =~ ${re_host} ]] && (( ${#QUELO_QC_HOST} < 253 )); then QUELO_QC_HOST+="${key}"; quelo_qc_msg_clear; fi ;;
          2) if [[ "${key}" =~ ${re_port} ]] && (( ${#QUELO_QC_PORT} < 5 )); then QUELO_QC_PORT+="${key}"; quelo_qc_msg_clear; fi ;;
          3) if [[ "${key}" =~ ${re_inv} ]] && (( ${#QUELO_QC_INVITE} < 9 )); then QUELO_QC_INVITE+="${key}"; quelo_qc_msg_clear; fi ;;
          4) if [[ "${key}" =~ ${re_name} ]] && (( ${#QUELO_QC_NAME} < 40 )); then QUELO_QC_NAME+="${key}"; quelo_qc_msg_clear; fi ;;
        esac
        quelo_qc_paint_row "${sel}"
        quelo_qc_cursor
      fi
      continue
    fi
    # Azioni (5=SALVA, 6=ATTIVA/DISATTIVA, 7=CANCELLA): M menu, I info, Invio esegue.
    case "${key}" in
      m|M) quelo_nav_busy; return 3 ;;
      i|I) quelo_nav_busy; return 2 ;;
      enter)
        case "${sel}" in
          5)
            if quelo_qc_ui_validate; then
              if ! quelo_qc_ui_profile; then
                msg="${T_QC_M_NOPROF:-Nessun profilo in uso: scegli o crea un profilo in SETTING prima di salvare.}"
                msg_ok=0
              else
                quelo_qc_ensure_identity
                if quelo_qc_save && quelo_qc_write_profile "${QUELO_QC_PROFILE}"; then
                  quelo_qc_log "configurazione salvata dalla pagina (host=${QUELO_QC_HOST} porta=${QUELO_QC_PORT} profilo=${QUELO_QC_PROFILE})"
                  msg="$(quelo_fmt "${T_QC_M_SAVEDPROF:-Configurazione salvata nel profilo «@P@».}" "P=${QUELO_QC_PROFILE}")"
                  msg_ok=1
                else
                  msg="${T_QC_M_NODATA:-QUELO-DATA non montata.}"
                  msg_ok=0
                fi
              fi
            else
              msg="${QUELO_QC_VMSG}"
              msg_ok=0
            fi
            ;;
          6)
            if [[ "${QUELO_QC_ENABLED}" == "1" ]]; then
              if ! quelo_qc_ui_profile; then
                msg="${T_QC_M_NOPROF:-Nessun profilo in uso: scegli o crea un profilo in SETTING prima di salvare.}"
                msg_ok=0
              else
                QUELO_QC_ENABLED=0
                quelo_qc_save >/dev/null 2>&1 || true
                quelo_qc_write_profile "${QUELO_QC_PROFILE}" >/dev/null 2>&1 || true
                if command -v systemctl >/dev/null 2>&1; then
                  systemctl stop "${QUELO_QC_UNIT}" >/dev/null 2>&1 || true
                fi
                quelo_qc_log "agente disattivato dalla pagina (profilo=${QUELO_QC_PROFILE})"
                msg="${T_QC_M_SAVED_OFF:-Salvato: agente fermato.}"
                msg_ok=1
              fi
            else
              if quelo_qc_ui_validate; then
                if ! quelo_qc_ui_profile; then
                  msg="${T_QC_M_NOPROF:-Nessun profilo in uso: scegli o crea un profilo in SETTING prima di salvare.}"
                  msg_ok=0
                elif [[ ! -x "${QUELO_QC_AGENT_BIN}" ]]; then
                  msg="${T_QC_M_NOAGENT:-Agente non installato in questa ISO.}"
                  msg_ok=0
                else
                  quelo_qc_ensure_identity
                  QUELO_QC_ENABLED=1
                  if quelo_qc_save && quelo_qc_write_profile "${QUELO_QC_PROFILE}"; then
                    quelo_qc_log "agente attivato dalla pagina (host=${QUELO_QC_HOST} porta=${QUELO_QC_PORT} profilo=${QUELO_QC_PROFILE})"
                    if command -v systemctl >/dev/null 2>&1 \
                      && systemctl start "${QUELO_QC_UNIT}" >/dev/null 2>&1; then
                      msg="${T_QC_M_SAVED_ON:-Salvato: agente attivato.}"
                      msg_ok=1
                    else
                      msg="${T_QC_M_ONFAIL:-Avvio agente non riuscito.}"
                      msg_ok=0
                    fi
                  else
                    msg="${T_QC_M_NODATA:-QUELO-DATA non montata.}"
                    msg_ok=0
                  fi
                fi
              else
                msg="${QUELO_QC_VMSG}"
                msg_ok=0
              fi
            fi
            ;;
          7)
            if ! quelo_qc_ui_profile; then
              msg="${T_QC_M_NOPROF:-Nessun profilo in uso: scegli o crea un profilo in SETTING prima di salvare.}"
              msg_ok=0
            else
              yn=0
              quelo_tui_yesno "${T_QC_TITLE:-QUELO-CONNECTION}" "$(quelo_fmt "${T_QC_Q_CANCEL:-Eliminare la configurazione di QUELO-CONNECTION dal profilo «@P@»?}" "P=${QUELO_QC_PROFILE}")" "" n || yn=$?
              # Il dialogo ha coperto la pagina: al ritorno si rifa' il disegno pieno.
              drawn=0
              if [[ "${yn}" -eq 3 ]]; then
                quelo_nav_busy
                return 3
              fi
              if [[ "${yn}" -ne 0 ]]; then
                continue
              fi
              # Confermato: ferma l'agente, azzera la config (resta l'identita), via
              # il connection.conf dal profilo.
              if command -v systemctl >/dev/null 2>&1; then
                systemctl stop "${QUELO_QC_UNIT}" >/dev/null 2>&1 || true
              fi
              QUELO_QC_HOST=""
              QUELO_QC_PORT="${QUELO_QC_DEF_PORT}"
              QUELO_QC_INVITE=""
              QUELO_QC_NAME="${T_QC_NAME_DEFAULT:-quelo disk utility}"
              QUELO_QC_NAME_SLUG="$(quelo_qc_slug "${QUELO_QC_NAME}")"
              QUELO_QC_ENABLED="0"
              quelo_qc_save >/dev/null 2>&1 || true
              if quelo_qc_clear_profile "${QUELO_QC_PROFILE}"; then
                quelo_qc_log "configurazione eliminata dalla pagina (profilo=${QUELO_QC_PROFILE})"
                msg="$(quelo_fmt "${T_QC_M_CANCELED:-Configurazione eliminata dal profilo «@P@».}" "P=${QUELO_QC_PROFILE}")"
                msg_ok=1
              else
                msg="${T_QC_M_NODATA:-QUELO-DATA non montata.}"
                msg_ok=0
              fi
            fi
            ;;
        esac
        drawn=0
        ;;
    esac
  done
}

# -*- coding: utf-8 -*-
"""Quelo Remote — testi dell'interfaccia in italiano e inglese.

Solo TESI VISIBILI: la logica, i comandi ssh, il motore e i messaggi che la
GUI scrive *solo* nel file di log restano come sono (italiano).

Uso dalla GUI:
    import testi_gui
    testi_gui.T("btn_connetti", "it")          -> "Connetti"
    testi_gui.T("st_sonda_ok", "en", 170, 54, 10)
    testi_gui.lingua_da_locale()               -> "it" se la locale e' italiana
    testi_gui.traduci_remoto(testo, "en")      -> traduce le frasi note del ferro
"""
import os

# --- testi dell'interfaccia -------------------------------------------------
IT = {
    # riquadri ed etichette
    "riquadro_computer": "Computer Remoto",
    "riquadro_finestra": "Finestra del Computer Remoto",
    "riquadro_log": "Log della sessione",
    "lab_indirizzo": "Indirizzo",
    "lab_porta": "Porta",
    "lab_utente": "Utente",
    "lab_password": "Password",
    "lab_terminale": "Terminale",
    "lab_colonne": "Colonne",
    "lab_righe": "Righe",
    "lab_font": "Font",
    "lab_corpo": "Corpo",
    "nota_terminale": "kitty = sfondo vero · xterm = solo testo",

    # pulsanti (le frecce sono aggiunte dal codice)
    "btn_sonda": "Sonda il Computer Remoto",
    "btn_adatta": "Adatta alla mia schermata",
    "btn_pers": "Personalizza misura",
    "btn_connetti": "Connetti",
    "btn_disconnetti": "Disconnetti",
    "btn_log_mostra": "Mostra log",
    "btn_log_nascondi": "Nascondi log",

    # riga della console
    "console_iniziale": ("console del Computer Remoto: non ancora letta "
                         "(premi «Sonda il Computer Remoto»)"),
    "console_ok": "console del Computer Remoto: %dx%d (schermo %s)",

    # riga di stato
    "st_pronto": "pronto",
    "st_sonda_corso": "sonda del Computer Remoto...",
    "st_sonda_ok": "pronto: %dx%d, corpo %d",
    "st_sonda_fallita": "sonda fallita: indirizzo, password o rete",
    "st_sonda_no_griglia": "sonda: griglia non leggibile (TUI attiva?)",
    "st_misuro": "misuro la finestra (qualche secondo)...",
    "st_dim_pronta": "dimensione pronta: %dx%d, corpo %d",
    "st_sessione_aperta": "sessione aperta (xterm pid %d)",
    "st_disconnessione": "disconnessione in corso...",
    "st_disconnesso": "disconnesso",
    "st_errore": "errore: %s",

    # dialoghi (il titolo delle finestre resta "Quelo remote")
    "dlg_manca_indirizzo": "Manca l'indirizzo del Computer Remoto.",
    "dlg_sessione_aperta": ("La sessione e' gia' aperta.\n"
                            "Per cambiare dimensione: «Disconnetti», "
                            "poi «Connetti» di nuovo."),
    "dlg_numeri_col_righe": "Colonne e righe devono essere numeri.",
    "dlg_numeri": "Colonne, righe e corpo devono essere numeri.",
    "dlg_finestra_piccola": ("La finestra %dx%d e' piu' piccola della console "
                             "del Computer Remoto (%dx%d):\n"
                             "il Computer Remoto rifiuterebbe la connessione."),
    "dlg_non_ci_sta": ("Con corpo %d la finestra diventerebbe %dx%d invece di "
                       "%dx%d:\nnon ci sta nello schermo.\n"
                       "Premi «Adatta alla mia schermata» e riprova."),
    "dlg_xterm": "Non riesco ad aprire xterm:\n%s",
    "dlg_chiudi": ("C'e' una sessione aperta.\n"
                   "Vuoi disconnettere e chiudere la finestra?"),

    # messaggi del pannello log (nel file di log resta l'italiano)
    "log_errore": "ERRORE: %s",
    "log_comando": "$ %s",
    "log_chiave_pulizia": "chiave host: pulizia di %s non riuscita (%s)",
    "log_chiave_uscita": "chiave host: %s",
    "log_chiave_dimenticata": "chiave host di %s dimenticata (rc=%d)",
    "log_sonda_fallita": "sonda FALLITA (rc=%d): %s",
    "log_sonda_layout": "sonda: layout non leggibile (%r / %r)",
    "log_sonda_ok": "sonda ok: griglia %dx%d, schermo %s, corpo consigliato %d",
    "log_misura_no_xterm": "misura: xterm non misurabile (%s)",
    "log_misura_lettura": "misura: lettura misura fallita",
    "log_misura_ci_sta": "misura reale: %dx%d con corpo %d -> ci sta",
    "log_misura_troppo": ("misura reale: %dx%d con corpo %d -> troppo piccolo, "
                          "scendo"),
    "log_adatta": "adatta: %dx%d con corpo %d (misurato sullo schermo vero)",
    "log_wrapper": "wrapper non scrivibile (%s): uso ssh diretto",
    "log_aggancio_annullato": ("aggancio ANNULLATO: la finestra reale sarebbe "
                               "%dx%d invece di %dx%d (corpo %d)"),
    "log_aggancio": "aggancio: %s",
    "log_aggancio_fallito": "aggancio fallito: %s",
    "log_finestra_chiusa": ("la finestra xterm si e' chiusa (rc=%s): socket "
                            "chiuso, tastiera restituita al Computer Remoto"),
    "log_finestra_subito": ("se si e' chiusa subito: password errata, Computer "
                            "Remoto irraggiungibile, oppure il Computer Remoto "
                            "ha rifiutato (guarda il log qui sopra e il journal "
                            "del Computer Remoto)"),
    "log_stop_remote": "stop-remote (rc=%d): %s",
    "log_finestra_xterm_chiusa": "finestra xterm chiusa",
}

EN = {
    # frames and labels
    "riquadro_computer": "Remote Computer",
    "riquadro_finestra": "Remote computer window",
    "riquadro_log": "Session log",
    "lab_indirizzo": "Address",
    "lab_porta": "Port",
    "lab_utente": "User",
    "lab_password": "Password",
    "lab_terminale": "Terminal",
    "lab_colonne": "Columns",
    "lab_righe": "Rows",
    "lab_font": "Font",
    "lab_corpo": "Size",
    "nota_terminale": "kitty = real background · xterm = text only",

    # buttons (arrows are added by the code)
    "btn_sonda": "Probe the remote computer",
    "btn_adatta": "Fit to my screen",
    "btn_pers": "Custom size",
    "btn_connetti": "Connect",
    "btn_disconnetti": "Disconnect",
    "btn_log_mostra": "Show log",
    "btn_log_nascondi": "Hide log",

    # console line
    "console_iniziale": ("remote computer console: not read yet "
                         "(press «Probe the remote computer»)"),
    "console_ok": "remote computer console: %dx%d (screen %s)",

    # status line
    "st_pronto": "ready",
    "st_sonda_corso": "probing the remote computer...",
    "st_sonda_ok": "ready: %dx%d, size %d",
    "st_sonda_fallita": "probe failed: address, password or network",
    "st_sonda_no_griglia": "probe: cannot read the grid (TUI running?)",
    "st_misuro": "measuring the window (a few seconds)...",
    "st_dim_pronta": "size ready: %dx%d, size %d",
    "st_sessione_aperta": "session open (xterm pid %d)",
    "st_disconnessione": "disconnecting...",
    "st_disconnesso": "disconnected",
    "st_errore": "error: %s",

    # dialogs (window title stays "Quelo remote")
    "dlg_manca_indirizzo": "The remote computer address is missing.",
    "dlg_sessione_aperta": ("The session is already open.\n"
                            "To change the size: «Disconnect», "
                            "then «Connect» again."),
    "dlg_numeri_col_righe": "Columns and rows must be numbers.",
    "dlg_numeri": "Columns, rows and size must be numbers.",
    "dlg_finestra_piccola": ("The %dx%d window is smaller than the remote "
                             "computer console (%dx%d):\n"
                             "the remote computer would refuse the connection."),
    "dlg_non_ci_sta": ("With size %d the window would become %dx%d instead of "
                       "%dx%d:\nit does not fit on the screen.\n"
                       "Press «Fit to my screen» and try again."),
    "dlg_xterm": "Cannot open xterm:\n%s",
    "dlg_chiudi": ("There is an open session.\n"
                   "Do you want to disconnect and close the window?"),

    # log panel messages
    "log_errore": "ERROR: %s",
    "log_comando": "$ %s",
    "log_chiave_pulizia": "host key: cleanup of %s failed (%s)",
    "log_chiave_uscita": "host key: %s",
    "log_chiave_dimenticata": "host key of %s forgotten (rc=%d)",
    "log_sonda_fallita": "probe FAILED (rc=%d): %s",
    "log_sonda_layout": "probe: layout not readable (%r / %r)",
    "log_sonda_ok": "probe ok: grid %dx%d, screen %s, suggested size %d",
    "log_misura_no_xterm": "measure: xterm not measurable (%s)",
    "log_misura_lettura": "measure: reading the measure failed",
    "log_misura_ci_sta": "real measure: %dx%d with size %d -> fits",
    "log_misura_troppo": ("real measure: %dx%d with size %d -> too small, "
                          "going down"),
    "log_adatta": "fit: %dx%d with size %d (measured on the real screen)",
    "log_wrapper": "wrapper not writable (%s): using ssh directly",
    "log_aggancio_annullato": ("connection CANCELLED: the real window would be "
                               "%dx%d instead of %dx%d (size %d)"),
    "log_aggancio": "connecting: %s",
    "log_aggancio_fallito": "connection failed: %s",
    "log_finestra_chiusa": ("the xterm window closed (rc=%s): socket closed, "
                            "keyboard given back to the remote computer"),
    "log_finestra_subito": ("if it closed at once: wrong password, remote "
                            "computer unreachable, or the remote computer "
                            "refused (see the log above and the remote "
                            "computer journal)"),
    "log_stop_remote": "stop-remote (rc=%d): %s",
    "log_finestra_xterm_chiusa": "xterm window closed",
}

TESTI = {"it": IT, "en": EN}
LINGUE = ("it", "en")

# Frasi che NON vanno tradotte: portano un dettaglio variabile (rc, errore,
# risposta del supervisore). Si mostrano come arrivano.
VERBATIM = ("errore di comunicazione", "risposta inattesa")

# Frasi che arrivano dal Computer Remoto: chiave distintiva -> traduzione.
# Se una frase non e' in elenco, si mostra com'e' (niente traduzioni inventate).
FRASI_REMOTO = (
    ("tastiera restituita", {
        "it": "stop-remote: remote staccato · tastiera restituita all'utente "
              "(TUI dov'e')",
        "en": "stop-remote: remote detached · keyboard given back to the user "
              "(TUI left in place)"}),
    ("niente da staccare", {
        "it": "stop-remote: nessun client agganciato — niente da staccare",
        "en": "stop-remote: no client attached — nothing to detach"}),
    ("il supervisore e' attivo", {
        "it": "stop-remote: socket assente — il supervisore e' attivo?",
        "en": "stop-remote: socket missing — is the supervisor running?"}),
    # NB: le frasi che portano un dettaglio dopo i due punti non sono in
    # elenco di proposito («errore di comunicazione: …», «risposta inattesa: …»):
    # si mostrano verbatim, cosi' il dettaglio non va perso.
    ("permission denied", {
        "it": "ssh: permesso negato",
        "en": "ssh: Permission denied"}),
    ("host key verification failed", {
        "it": "ssh: verifica della chiave host fallita",
        "en": "ssh: Host key verification failed"}),
    ("connection refused", {
        "it": "ssh: connessione rifiutata",
        "en": "ssh: Connection refused"}),
    ("no route to host", {
        "it": "ssh: nessuna rotta verso l'host",
        "en": "ssh: No route to host"}),
    ("connection timed out", {
        "it": "ssh: connessione scaduta",
        "en": "ssh: Connection timed out"}),
    ("could not resolve", {
        "it": "ssh: impossibile risolvere il nome dell'host",
        "en": "ssh: Could not resolve hostname"}),
    ("too many authentication failures", {
        "it": "ssh: troppi tentativi di autenticazione falliti",
        "en": "ssh: Too many authentication failures"}),
)


def T(chiave, lingua, *args):
    """Testo tradotto. Se manca la chiave o la lingua, ripiega sull'italiano."""
    mappa = TESTI.get(lingua) or IT
    testo = mappa.get(chiave) or IT.get(chiave) or chiave
    return testo % args if args else testo


def lingua_da_locale():
    """'it' se la locale del PC e' italiana, altrimenti 'en'."""
    for var in ("LC_ALL", "LC_MESSAGES", "LANG"):
        valore = os.environ.get(var, "")
        if valore:
            return "it" if valore.lower().startswith("it") else "en"
    return "en"


def traduci_remoto(testo, lingua):
    """Traduce le frasi note che arrivano dal Computer Remoto.

    Se la frase non e' in elenco restituisce il testo originale.
    Le frasi con un dettaglio variabile (VERBATIM) restano sempre intatte:
    tradurle farebbe perdere il dettaglio o lo farebbe scambiare per altro.
    """
    basso = (testo or "").lower()
    for chiave in VERBATIM:
        if chiave in basso:
            return testo
    for chiave, mappa in FRASI_REMOTO:
        if chiave in basso:
            return mappa.get(lingua) or mappa["it"]
    return testo


def chiavi_mancanti():
    """Chiavi presenti in una lingua e assenti nell'altra (per il controllo)."""
    return {"it": sorted(set(IT) - set(EN)), "en": sorted(set(EN) - set(IT))}

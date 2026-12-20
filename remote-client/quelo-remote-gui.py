#!/usr/bin/env python3
"""Quelo remote — finestra di assistenza (client dell'assistente).

NON fa parte della ISO: vive sul computer dell'assistente.
Fa in un colpo solo quello che serve, senza passare due volte dal terminale:
  - chiede indirizzo e password del ferro (la password resta in memoria);
  - legge dal ferro la griglia della console (/run/quelo-menu-layout);
  - apre xterm con SIXEL (-ti vt340), geometria e font adatti al TUO schermo;
  - resta aperta: puoi cambiare dimensione e riagganciare, oppure staccare
    (stop-remote) senza toccare il terminale.

Dipendenze: python3-tk (tkinter) e xterm con SIXEL. Nessun altro pacchetto.
Log:  ~/.cache/quelo-remote-client.log
Conf: ~/.config/quelo-remote-client/client.conf (la stessa del client da shell)
"""
import os
import queue
import re
import shutil
import subprocess
import sys
import testi_gui
import traceback
import threading
import time
import tkinter as tk
from tkinter import messagebox, ttk

HOME = os.path.expanduser("~")
CONF_DIR = os.path.join(
    os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config"),
    "quelo-remote-client")
CONF = os.path.join(CONF_DIR, "client.conf")
CACHE = os.environ.get("XDG_CACHE_HOME") or os.path.join(HOME, ".cache")
LOG_FILE = os.path.join(CACHE, "quelo-remote-client.log")
ASKPASS = os.path.join(CONF_DIR, "askpass.sh")
QUI = os.path.dirname(os.path.abspath(__file__))
ICONA = os.path.join(QUI, "quelo-mascot.png")
OCCHIO_APERTO = os.path.join(QUI, "occhio.png")
OCCHIO_BARRATO = os.path.join(QUI, "occhio-barrato.png")
BANDIERA = {"it": os.path.join(QUI, "bandiera-it.png"),
            "en": os.path.join(QUI, "bandiera-gb.png")}

# Cella di DejaVu Sans Mono in funzione del corpo (pixel stimati, misurati su
# xterm 398: 0,62 in larghezza e 1,28 in altezza).
CELL_W = 0.62
CELL_H = 1.28
MIN_SIZE, MAX_SIZE = 6, 28
REMOTE_CMD = "remote"      # comando lanciato sul ferro: standard, non modificabile dalla GUI

# Percorsi risolti a runtime (niente /usr/bin fissi): fallback sul PATH.
SSH_BIN = shutil.which("ssh") or "ssh"
SSH_KEYGEN_BIN = shutil.which("ssh-keygen") or "ssh-keygen"
KITTY_BIN = shutil.which("kitty") or "kitty"
XTERM_BIN = shutil.which("xterm") or "xterm"
STTY_BIN = shutil.which("stty") or "stty"
BASH_BIN = shutil.which("bash") or "bash"


def log(msg):
    """Una riga per volta, su file (per dopo) e a video (per adesso)."""
    riga = "%s\t%s" % (time.strftime("%Y-%m-%dT%H:%M:%S"), msg)
    try:
        os.makedirs(CACHE, exist_ok=True)
        with open(LOG_FILE, "a", encoding="utf-8") as fp:
            fp.write(riga + "\n")
    except OSError:
        pass
    return riga


def load_conf():
    dati = {}
    try:
        with open(CONF, "r", encoding="utf-8", errors="replace") as fp:
            for line in fp:
                if "=" in line:
                    chiave, valore = line.strip().split("=", 1)
                    dati[chiave] = valore
    except OSError:
        pass
    return dati


def save_conf(dati):
    try:
        os.makedirs(CONF_DIR, exist_ok=True)
        with open(CONF, "w", encoding="utf-8") as fp:
            for chiave in ("host", "port", "user", "font", "size",
                           "geom", "fullscreen", "terminale", "ferro_res",
                           "lingua"):
                fp.write("%s=%s\n" % (chiave, dati.get(chiave, "")))
    except OSError as exc:
        log("config non salvata: %s" % exc)


def askpass_write():
    """Helper askpass: la password NON finisce su disco, la passa l'ambiente."""
    try:
        os.makedirs(CONF_DIR, exist_ok=True)
        with open(ASKPASS, "w", encoding="utf-8") as fp:
            fp.write('#!/bin/sh\nprintf "%s\\n" "${QUELO_SSH_PW:-}"\n')
        os.chmod(ASKPASS, 0o700)
        return ASKPASS
    except OSError as exc:
        log("askpass non scrivibile: %s" % exc)
        return None
class Remoto(str):
    """Testo che arriva dal Computer Remoto: si traduce se la frase e' nota."""


class App(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Quelo remote")
        try:                        # icona della finestra (title bar e taskbar)
            self._icona = tk.PhotoImage(file=ICONA)
            self.iconphoto(True, self._icona)
        except tk.TclError as exc:
            log("icona non caricata (%s): %s" % (ICONA, exc))
        # 880 di larghezza: e' il minimo che fa stare la riga dei campi in italiano
        # (873 px misurati); 240 = altezza con il log nascosto.
        self.minsize(880, 240)
        self.geometry("880x620")
        self.q = queue.Queue()
        self.xterm = None
        self.busy = False
        self.console = (170, 54)          # griglia della console del ferro
        self.ferro_res = ""
        self.screen_w = self.winfo_screenwidth()
        self.screen_h = self.winfo_screenheight()

        cfg = load_conf()
        # Lingua: quella scelta con la bandierina (salvata nel conf), altrimenti
        # quella del PC; se la locale non e' italiana si parte in inglese.
        _lingua = (cfg.get("lingua", "") or "").strip().lower()
        self.lingua = (_lingua if _lingua in testi_gui.LINGUE
                       else testi_gui.lingua_da_locale())
        # L'indirizzo del ferro NON si ricorda: va scritto a mano a ogni avvio
        # (chiesto da Alby, 9 nov 2026). Gli altri parametri sì.
        self.v_host = tk.StringVar(value="")
        self.v_port = tk.StringVar(value=cfg.get("port", "22"))
        self.v_user = tk.StringVar(value=cfg.get("user", "root"))
        self.v_font = tk.StringVar(value=cfg.get("font", "DejaVu Sans Mono"))
        self.v_term = tk.StringVar(
            value=cfg.get("terminale")
            or ("kitty" if shutil.which("kitty") else "xterm"))
        self.v_pw = tk.StringVar(value="")
        try:
            dim = int(cfg.get("size") or 10)
        except ValueError:
            dim = 10
        self.v_size = tk.IntVar(value=dim)
        geo = re.match(r"^(\d+)x(\d+)$", cfg.get("geom", "") or "")
        self.v_cols = tk.IntVar(value=int(geo.group(1)) if geo else 170)
        self.v_rows = tk.IntVar(value=int(geo.group(2)) if geo else 54)
        self._stato_corrente = ("st_pronto", ())
        self.v_status = tk.StringVar(
            value=testi_gui.T("st_pronto", self.lingua))
        self._console_stato = ("iniziale", None)
        self.v_console = tk.StringVar(
            value=testi_gui.T("console_iniziale", self.lingua))

        self._build()
        self.after(150, self._drain)
        self.protocol("WM_DELETE_WINDOW", self.on_close)
        log("GUI avviata (schermo %dx%d)" % (self.screen_w, self.screen_h))

    # ---------- costruzione della finestra ----------
    def _build(self):
        pad = {"padx": 4, "pady": 3}

        self._pw_visibile = False       # pulsante occhio: parte nascosta
        try:                            # due icone: occhio aperto / barrato
            self._img_occhio = tk.PhotoImage(file=OCCHIO_APERTO)
            self._img_occhio_b = tk.PhotoImage(file=OCCHIO_BARRATO)
        except tk.TclError as exc:
            self._img_occhio = self._img_occhio_b = None
            log("icone occhio non caricate: %s" % exc)
        try:                            # bandierine it / gb (24x16)
            self._img_bandiera = {
                "it": tk.PhotoImage(file=BANDIERA["it"]),
                "en": tk.PhotoImage(file=BANDIERA["en"])}
        except tk.TclError as exc:
            self._img_bandiera = None
            log("bandiere non caricate: %s" % exc)
        self._widget_testi = {}                    # chiave del testo -> widget

        def testo(chiave):
            return testi_gui.T(chiave, self.lingua)

        def et(parent, chiave):
            w = ttk.Label(parent, text=testo(chiave))
            self._widget_testi[chiave] = w
            return w

        def puls(parent, chiave, comando):
            w = ttk.Button(parent, text=testo(chiave), command=comando)
            self._widget_testi[chiave] = w
            return w

        ferro = ttk.LabelFrame(self, text=testo("riquadro_computer"))
        self._widget_testi["riquadro_computer"] = ferro
        ferro.pack(fill="x", padx=10, pady=(10, 4))
        et(ferro, "lab_indirizzo").grid(row=0, column=0, sticky="w", **pad)
        ttk.Entry(ferro, textvariable=self.v_host, width=22).grid(
            row=0, column=1, sticky="we", **pad)
        et(ferro, "lab_porta").grid(row=0, column=2, sticky="w", **pad)
        ttk.Entry(ferro, textvariable=self.v_port, width=6).grid(
            row=0, column=3, sticky="w", **pad)
        et(ferro, "lab_utente").grid(row=0, column=4, sticky="w", **pad)
        ttk.Entry(ferro, textvariable=self.v_user, width=15).grid(
            row=0, column=5, sticky="w", **pad)
        et(ferro, "lab_password").grid(row=0, column=6, sticky="w", **pad)
        self._entry_pw = ttk.Entry(ferro, textvariable=self.v_pw,
                                   show="\u2022", width=19)
        self._entry_pw.grid(row=0, column=7, sticky="we", **pad)
        self.b_occhio = ttk.Button(ferro, command=self.toggle_pw)
        if self._img_occhio_b is not None:
            self.b_occhio.configure(image=self._img_occhio_b)   # nascosta
        else:                                                   # ripiego: glifo
            self.b_occhio.configure(text="\U0001F441", width=2)
        self.b_occhio.grid(row=0, column=8, sticky="w", **pad)
        # Riga giustificata: lo spazio in piu' va ai due campi lunghi, cosi'
        # l'italiano e l'inglese occupano la stessa larghezza.
        ferro.columnconfigure(1, weight=1)
        ferro.columnconfigure(7, weight=1)
        puls(ferro, "btn_sonda", self.sonda).grid(
            row=1, column=0, columnspan=2, sticky="w", **pad)
        ttk.Label(ferro, textvariable=self.v_console).grid(
            row=1, column=2, columnspan=6, sticky="w", **pad)

        fin = ttk.LabelFrame(self, text=testo("riquadro_finestra"))
        self._widget_testi["riquadro_finestra"] = fin
        fin.pack(fill="x", padx=10, pady=4)
        puls(fin, "btn_adatta", self.adatta).grid(
            row=0, column=0, columnspan=3, sticky="w", **pad)
        self.b_pers = ttk.Button(fin, command=self.toggle_personalizza)
        self.b_pers.grid(row=0, column=3, columnspan=3, sticky="w", **pad)
        # Riga dei numeri: creata qui, nascondibile con «Personalizza misura».
        riga_pers = [
            (et(fin, "lab_colonne"), 0),
            (ttk.Spinbox(fin, from_=40, to=500, textvariable=self.v_cols,
                         width=6), 1),
            (et(fin, "lab_righe"), 2),
            (ttk.Spinbox(fin, from_=15, to=200, textvariable=self.v_rows,
                         width=6), 3),
            (et(fin, "lab_font"), 4),
            (ttk.Entry(fin, textvariable=self.v_font, width=20), 5),
            (et(fin, "lab_corpo"), 6),
            (ttk.Spinbox(fin, from_=MIN_SIZE, to=MAX_SIZE,
                         textvariable=self.v_size, width=4), 7),
        ]
        self._riga_pers = []
        for w, colonna in riga_pers:
            w.grid(row=1, column=colonna, sticky="w", **pad)
            self._riga_pers.append(w)
        self._pers_visibile = True
        self.toggle_personalizza()          # parte nascosta
        et(fin, "lab_terminale").grid(row=0, column=6, sticky="w", **pad)
        combo_term = ttk.Combobox(fin, textvariable=self.v_term, width=10,
                                  state="readonly", values=("kitty", "xterm"))
        combo_term.grid(row=0, column=7, sticky="w", **pad)
        nota = et(fin, "nota_terminale")
        nota.configure(foreground="#666")
        nota.grid(row=0, column=8, columnspan=2, sticky="w", **pad)

        az = ttk.Frame(self)
        az.pack(fill="x", padx=10, pady=6)
        self.b_aggancia = puls(az, "btn_connetti", self.aggancia)
        self.b_aggancia.pack(side="left", padx=3)
        self.b_stacca = puls(az, "btn_disconnetti", self.stacca)
        self.b_stacca.pack(side="left", padx=3)
        # La bandiera e' una Label cliccabile: un Button aggiungerebbe 2 px di
        # bordo interno e la bandiera non coprirebbe tutto il pulsante.
        # Sfondo preso dal tema, cosi' i pixel trasparenti della bandiera
        # si vedono come il riquadro (e non come un rettangolo scuro).
        sfondo = ttk.Style().lookup("TFrame", "background") or "#d9d9d9"
        self.b_lingua = tk.Label(az, bd=0, highlightthickness=0,
                                 padx=0, pady=0, cursor="hand2",
                                 background=sfondo)
        self.b_lingua.bind("<Button-1>", lambda _e: self.cambia_lingua())
        self.b_lingua.pack(side="right", padx=3)
        self.b_log = ttk.Button(az, command=self.toggle_log)
        self.b_log.pack(side="right", padx=3)

        riquadro = ttk.LabelFrame(self, text=testo("riquadro_log"))
        self._widget_testi["riquadro_log"] = riquadro
        riquadro.pack(fill="both", expand=True, padx=10, pady=(0, 4))
        self._riquadro_log = riquadro
        self._log_visibile = True
        self.txt = tk.Text(riquadro, height=14, wrap="word", state="disabled",
                           background="#111", foreground="#ddd",
                           insertbackground="#ddd")
        barra = ttk.Scrollbar(riquadro, command=self.txt.yview)
        self.txt.configure(yscrollcommand=barra.set)
        self.txt.pack(side="left", fill="both", expand=True)
        barra.pack(side="right", fill="y")

        ttk.Label(self, textvariable=self.v_status, anchor="w").pack(
            fill="x", padx=10, pady=(0, 8))
        self.toggle_log()          # il log parte nascosto (e la finestra si adatta)
        self._applica_lingua()     # testi nella lingua corrente
    # ---------- infrastruttura (thread + coda: i widget si toccano solo qui) ----------
    def _log(self, msg):
        riga = log(msg)
        self.txt.configure(state="normal")
        self.txt.insert("end", riga + "\n")
        self.txt.see("end")
        self.txt.configure(state="disabled")

    def _log_t(self, chiave, *args):
        """Riga di log nella lingua corrente (pannello e file).

        Gli argomenti di tipo Remoto vengono tradotti se la frase e' nota.
        """
        pezzi = [testi_gui.traduci_remoto(a, self.lingua)
                 if isinstance(a, Remoto) else a for a in args]
        self._log(testi_gui.T(chiave, self.lingua, *pezzi))

    def report_callback_exception(self, exc, val, tb):
        """Eccezione dentro un callback della GUI: finisce nel log.

        Senza questo, un errore in un gestore (o in un after) sparisce: e' quello
        che e' successo con `_wrapper()` rinominato per sbaglio, quando la TUI
        non si apriva piu' e nel log non c'era nulla.
        """
        try:
            testo = "".join(traceback.format_exception(exc, val, tb)).strip()
            log("ECCEZIONE GUI: " + testo.replace("\n", " | "))
        except Exception:            # il log non deve mai far danno
            pass
        super().report_callback_exception(exc, val, tb)

    def _post(self, tipo, testo=""):
        self.q.put((tipo, testo))

    def _drain(self):
        try:
            while True:
                tipo, testo = self.q.get_nowait()
                if tipo == "log":
                    self._log(testo)
                elif tipo == "status":      # vecchio stile, tenuto per sicurezza
                    self.v_status.set(testo)
                elif tipo == "log_t":
                    self._log_t(testo[0], *testo[1])
                elif tipo == "stato":
                    self._set_stato(testo[0], *testo[1])
                elif tipo == "set":
                    for chiave, valore in testo.items():
                        if chiave == "cols":
                            self.v_cols.set(valore)
                        elif chiave == "rows":
                            self.v_rows.set(valore)
                        elif chiave == "size":
                            self.v_size.set(valore)
                        elif chiave == "console":
                            self._console_stato = valore
                            self._mostra_console()
                elif tipo == "busy":
                    self.busy = (testo == "1")
                    stato = "disabled" if self.busy else "normal"
                    self.b_aggancia.configure(state=stato)
                    self.b_stacca.configure(state=stato)
        except queue.Empty:
            pass
        self._xterm_poll()
        self.after(200, self._drain)

    def _thread(self, fn, *args):
        def giro():
            try:
                fn(*args)
            except Exception as exc:          # un thread non deve morire in silenzio
                self._post("log_t", ("log_errore", (exc,)))
                self._post("stato", ("st_errore", (exc,)))
            finally:
                self._post("busy", "0")
        self._post("busy", "1")
        threading.Thread(target=giro, daemon=True).start()

    def _host_target(self):
        return "%s@%s" % (self.v_user.get().strip() or "root",
                          self.v_host.get().strip())

    def _ssh(self, extra, password):
        args = [SSH_BIN,
                "-p", self.v_port.get().strip() or "22",
                "-o", "ConnectTimeout=8",
                "-o", "StrictHostKeyChecking=accept-new",
                "-o", "NumberOfPasswordPrompts=1",
                # Se la rete cade (Wi-Fi o cavo) il FIN non arriva e l'ssh locale
                # resterebbe appeso: con questi due l'ssh si accorge in ~10 s e
                # chiude il terminale, restituendoti la shell. Alby, 9 dic 2026.
                "-o", "ServerAliveInterval=5",
                "-o", "ServerAliveCountMax=2"]
        env = os.environ.copy()
        if password:
            ap = askpass_write()
            if ap:
                env.update({"SSH_ASKPASS": ap, "SSH_ASKPASS_REQUIRE": "force",
                            "QUELO_SSH_PW": password})
                args += ["-o", "PubkeyAuthentication=no",
                         "-o", "PreferredAuthentications=password"]
            else:
                args += ["-o", "BatchMode=yes"]
        else:
            args += ["-o", "BatchMode=yes"]
        args += extra
        return args, env

    def _run_remote(self, comando, password, timeout=25):
        """Comando sul ferro, senza tty. Ritorna (rc, output)."""
        args, env = self._ssh([self._host_target(), comando], password)
        self._post("log_t", ("log_comando", (" ".join(args),)))
        try:
            res = subprocess.run(args, env=env, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, timeout=timeout)
        except subprocess.TimeoutExpired:
            return 124, "timeout dopo %d s" % timeout
        except OSError as exc:
            return 127, str(exc)
        return res.returncode, res.stdout.decode("utf-8", "replace").strip()
    # ---------- chiave host ----------
    def _dimentica_chiave_host(self):
        """Toglie il fingerprint del ferro da known_hosts prima di collegarsi.

        La live cambia chiave a ogni avvio (ed e' giusto cosi'): senza questa
        pulizia ssh si fermerebbe con "REMOTE HOST IDENTIFICATION HAS CHANGED".
        Chiamata come primo passo di SONDA e AGGANCIA (Alby, 10 nov 2026).
        """
        host = self.v_host.get().strip()
        if not host:
            return
        porta = self.v_port.get().strip() or "22"
        # Con porta diversa da 22 ssh memorizza la voce come "[host]:porta".
        bersaglio = host if porta == "22" else "[%s]:%s" % (host, porta)
        try:
            esito = subprocess.run([SSH_KEYGEN_BIN, "-R", bersaglio],
                                   stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, timeout=10)
        except (OSError, subprocess.TimeoutExpired) as exc:
            self._post("log_t", ("log_chiave_pulizia",
                                  (bersaglio, exc)))
            return
        uscita = esito.stdout.decode("utf-8", "replace").strip()
        if uscita:
            self._post("log_t", ("log_chiave_uscita",
                                  (Remoto(uscita.replace("\n", " | ")),)))
        self._post("log_t", ("log_chiave_dimenticata",
                             (bersaglio, esito.returncode)))

    # ---------- sonda del ferro ----------
    def sonda(self):
        if not self.v_host.get().strip():
            messagebox.showerror("Quelo remote",
                                 testi_gui.T("dlg_manca_indirizzo",
                                             self.lingua))
            return
        self._post("stato", ("st_sonda_corso", ()))
        self._thread(self._sonda_lavoro)

    def _sonda_lavoro(self):
        # Prima di tutto: la live cambia fingerprint a ogni avvio, quindi la
        # chiave vecchia va buttata o ssh rifiuta la connessione (Alby, 10 nov 2026).
        self._dimentica_chiave_host()
        cmd = ("cat /run/quelo-menu-layout 2>/dev/null; echo ---; "
               "cat /sys/class/graphics/fb0/virtual_size 2>/dev/null")
        rc, out = self._run_remote(cmd, self.v_pw.get())
        if rc != 0:
            self._post("log_t", ("log_sonda_fallita",
                                 (rc, Remoto(out[:400]))))
            self._post("stato", ("st_sonda_fallita", ()))
            return
        layout, _, vires = out.partition("---")
        cols = rows = xres = yres = 0
        for riga in layout.splitlines():
            if "=" not in riga:
                continue
            chiave, valore = riga.split("=", 1)
            valore = valore.strip()
            if not valore.isdigit():
                continue
            if chiave == "COLS":
                cols = int(valore)
            elif chiave == "ROWS":
                rows = int(valore)
            elif chiave == "XRES":
                xres = int(valore)
            elif chiave == "YRES":
                yres = int(valore)
        if not (cols and rows):
            vires = vires.strip()
            if re.match(r"^\d+,\d+$", vires):
                px, py = vires.split(",")
                xres, yres = int(px), int(py)
                cols, rows = xres // 8, yres // 14
        if not (cols and rows):
            self._post("log_t", ("log_sonda_layout",
                                 (layout.strip()[:200], vires.strip()[:80])))
            self._post("stato", ("st_sonda_no_griglia", ()))
            return
        self.console = (cols, rows)
        self.ferro_res = "%dx%d" % (xres, yres) if (xres and yres) else ""
        corpo = self._fit_font(cols, rows)
        self._post("set", {"cols": cols, "rows": rows, "size": corpo,
                           "console": ("ok", (cols, rows, self.ferro_res or "?"))})
        self._post("log_t", ("log_sonda_ok",
                             (cols, rows, self.ferro_res or "?", corpo)))
        self._post("stato", ("st_sonda_ok", (cols, rows, corpo)))
    # ---------- dimensioni ----------
    def _fit_font(self, cols, rows):
        # Margini larghi: pannello MATE + barra del titolo + bordi. Con 96 px
        # la finestra veniva ridotta dal window manager (170x45 invece di
        # 170x54) e il ferro la rifiutava (8 nov 2026).
        larg = self.screen_w - 48
        alt = self.screen_h - 160
        for corpo in range(MAX_SIZE, MIN_SIZE - 1, -1):
            if cols * CELL_W * corpo <= larg and rows * CELL_H * corpo <= alt:
                return corpo
        return MIN_SIZE

    def _measure(self, cols, rows, corpo):
        """Righe/colonne VERE di un xterm con questa geometria e questo corpo.

        Apre una finestra iconica (non dà fastidio), fa scrivere `stty size` su
        un file, la chiude. Se il window manager riduce la finestra perché non
        ci sta nello schermo, qui si legge la misura reale.
        """
        tmp = os.path.join(CACHE, "misura.txt")
        try:
            os.unlink(tmp)
        except OSError:
            pass
        args = self._term_args(cols, rows, corpo, "Quelo remote - misura",
                               [BASH_BIN, "-c",
                                "%s size > %s" % (STTY_BIN, tmp)], iconic=True)
        try:
            subprocess.run(args, timeout=20, check=False)
        except (OSError, subprocess.TimeoutExpired) as exc:
            self._log_t("log_misura_no_xterm", exc)
            return None
        try:
            with open(tmp, encoding="utf-8") as fp:
                righe, colonne = fp.read().split()
            return int(righe), int(colonne)
        except (OSError, ValueError):
            self._log_t("log_misura_lettura")
            return None

    def _adatta_reale(self, cols, rows):
        """Corpo font più grande che fa stare davvero cols x rows nello schermo."""
        corpo = self._fit_font(cols, rows)
        while corpo > MIN_SIZE:
            misura = self._measure(cols, rows, corpo)
            if misura is None:
                return corpo                      # non misurabile: tengo la stima
            righe, colonne = misura
            if righe >= rows and colonne >= cols:
                self._log_t("log_misura_ci_sta", colonne, righe, corpo)
                return corpo
            self._log_t("log_misura_troppo", colonne, righe, corpo)
            corpo -= 1
        return corpo

    def toggle_pw(self):
        """Mostra/nasconde la password (icona occhio aperto / occhio barrato)."""
        self._pw_visibile = not self._pw_visibile
        self._entry_pw.configure(show="" if self._pw_visibile else "\u2022")
        if self._img_occhio is not None:
            self.b_occhio.configure(
                image=self._img_occhio if self._pw_visibile
                else self._img_occhio_b)

    # ---------- lingua e testi ----------
    def _applica_lingua(self):
        """Riscrive tutti i testi visibili nella lingua corrente."""
        for chiave, w in self._widget_testi.items():
            w.configure(text=testi_gui.T(chiave, self.lingua))
        self._aggiorna_frecce()
        self._aggiorna_bandiera()
        self._mostra_console()
        self._mostra_stato()

    def _aggiorna_frecce(self):
        """Testo dei pulsanti con freccia, secondo lo stato (aperto/chiuso)."""
        if getattr(self, "b_pers", None) is not None:
            self.b_pers.configure(text="%s %s" % (
                testi_gui.T("btn_pers", self.lingua),
                "\u25be" if self._pers_visibile else "\u25b8"))
        if getattr(self, "b_log", None) is not None:
            # senza freccia: il testo basta e la freccia non piaceva
            self.b_log.configure(text=testi_gui.T(
                "btn_log_nascondi" if self._log_visibile
                else "btn_log_mostra", self.lingua))

    def _aggiorna_bandiera(self):
        """Mostra la bandiera della lingua in cui si passa cliccando."""
        if getattr(self, "b_lingua", None) is None:
            return
        if self._img_bandiera is None:      # ripiego senza immagini
            self.b_lingua.configure(text=self.lingua.upper(), width=3)
            return
        self.b_lingua.configure(
            image=self._img_bandiera["en" if self.lingua == "it" else "it"])

    def cambia_lingua(self):
        """Passa italiano <-> inglese e salva subito la scelta.

        La bandiera mostra la lingua in cui si passa: in italiano vedi la GB,
        in inglese vedi l'italiana.
        """
        self.lingua = "en" if self.lingua == "it" else "it"
        self._applica_lingua()
        self._salva()          # cosi' la scelta resta al prossimo avvio
        log("lingua: %s" % self.lingua)

    def _mostra_console(self):
        """Riga della console: testo iniziale o ultimo esito della sonda."""
        stato, dati = self._console_stato
        if stato == "ok" and dati:
            self.v_console.set(testi_gui.T("console_ok", self.lingua,
                                           dati[0], dati[1], dati[2]))
        else:
            self.v_console.set(testi_gui.T("console_iniziale", self.lingua))

    def _mostra_stato(self):
        chiave, args = self._stato_corrente
        self.v_status.set(testi_gui.T(chiave, self.lingua, *args))

    def _set_stato(self, chiave, *args):
        """Imposta la riga di stato ricordando chiave e argomenti."""
        self._stato_corrente = (chiave, args)
        self._mostra_stato()

    def toggle_log(self):
        """Mostra/nasconde il riquadro del log e adatta l'altezza della finestra."""
        self._log_visibile = not self._log_visibile
        if self._log_visibile:
            self._riquadro_log.pack(fill="both", expand=True, padx=10,
                                    pady=(0, 4))
        else:
            self._riquadro_log.pack_forget()
        self._aggiorna_frecce()
        self.after(10, self._fit_altezza)

    def _fit_altezza(self):
        """Altezza: +log quando lo apri, -log quando lo chiudi (larghezza ferma)."""
        if self.state() != "normal":
            return
        self.update_idletasks()
        if self.winfo_width() <= 1 or self.winfo_height() <= 1:
            self.after(100, self._fit_altezza)      # finestra non ancora mappata
            return
        alto = self._riquadro_log.winfo_reqheight() + 8      # + pady (0, 4)
        attuale = self.winfo_height()
        richiesta = self.winfo_reqheight()
        h = richiesta
        if h < 200:                     # misura del contenuto inaffidabile
            h = attuale + (alto if self._log_visibile else -alto)
        h = max(240, h)
        # Solo su file: a video questi numeri confonderebbero l'utente.
        log("fit: log=%s alto=%d finestra=%d richiesta=%d -> altezza %d"
            % (self._log_visibile, alto, attuale, richiesta, h))
        self.geometry("%dx%d" % (self.winfo_width(), h))

    def toggle_personalizza(self):
        """Mostra/nasconde la riga Colonne/Righe/Font/Corpo (parte nascosta)."""
        self._pers_visibile = not self._pers_visibile
        for w in self._riga_pers:
            if self._pers_visibile:
                w.grid()
            else:
                w.grid_remove()
        self._aggiorna_frecce()
        self.after(10, self._fit_altezza)

    def adatta(self):
        try:
            cols = int(self.v_cols.get())
            rows = int(self.v_rows.get())
        except (tk.TclError, ValueError):
            messagebox.showerror("Quelo remote",
                                 testi_gui.T("dlg_numeri_col_righe",
                                             self.lingua))
            return
        self._post("stato", ("st_misuro", ()))
        self._thread(self._adatta_lavoro, cols, rows)

    def _adatta_lavoro(self, cols, rows):
        corpo = self._adatta_reale(cols, rows)
        self._post("set", {"size": corpo})
        self._post("log_t", ("log_adatta", (cols, rows, corpo)))
        self._post("stato", ("st_dim_pronta", (cols, rows, corpo)))

    def _term_args(self, cols, rows, corpo, titolo, comando, iconic=False):
        """Argomenti del terminale scelto, fino a -e <comando...>.

        kitty: disegna immagini DIETRO al testo -> sfondo vero.
        xterm: ripiego, solo testo (+ foto con Alt+G).
        """
        if self.v_term.get() == "kitty" and shutil.which("kitty"):
            return [KITTY_BIN,
                    "-o", "font_size=%d" % corpo,
                    "-o", "initial_window_width=%dc" % cols,
                    "-o", "initial_window_height=%dc" % rows,
                    "-o", "remember_window_size=no",
                    # Niente barra del titolo (quindi niente X): la finestra si
                    # chiude con Alt+F4 o con Ctrl+Shift+W.
                    "-o", "hide_window_decorations=yes",
                    # La finestra si chiude da sola quando il comando finisce
                    # (ferro spento, sessione chiusa): nessun "premi Invio".
                    "-o", "close_on_child_death=yes",
                    "-T", titolo, "-e"] + comando
        base = [XTERM_BIN, "-ti", "vt340",
                "-xrm", "XTerm*maxGraphicSize: 3840x2160",
                # Senza questo Alt+G arriva come carattere a 8 bit (0xE7).
                "-xrm", "XTerm*metaSendsEscape: true",
                # Senza questo il terminale non dice la misura in pixel.
                "-xrm", "XTerm*allowWindowOps: true",
                "-fa", self.v_font.get() or "DejaVu Sans Mono",
                "-fs", str(corpo),
                "-geometry", "%dx%d" % (cols, rows),
                "-T", titolo]
        if iconic:
            base.insert(1, "-iconic")
        return base + ["-e"] + comando

    def _xterm_base(self):
        return [XTERM_BIN, "-ti", "vt340",
                "-xrm", "XTerm*maxGraphicSize: 3840x2160",
                # Senza questo Alt+G arriva come carattere a 8 bit (0xE7) e non
                # come ESC g: la foto non si potrebbe chiedere.
                "-xrm", "XTerm*metaSendsEscape: true",
                # Senza questo il terminale non dice la sua misura in pixel
                # (CSI 14 t) e la foto viene disegnata troppo grande.
                "-xrm", "XTerm*allowWindowOps: true",
                "-fa", self.v_font.get() or "DejaVu Sans Mono",
                "-fs", str(int(self.v_size.get())),
                "-geometry", "%dx%d" % (int(self.v_cols.get()), int(self.v_rows.get())),
                "-T", "Quelo remote - %s" % (self.v_host.get() or "?")]

    def _wrapper(self):
        """Script che lancia il comando e, se fallisce, tiene la finestra aperta.

        Senza, un errore di ssh (password, host key, ferro spento) fa sparire la
        finestra in un secondo e non si legge niente: successo l'8 nov 2026 con
        «la finestra xterm si e' chiusa (rc=0)» e nessuna spiegazione.
        """
        percorso = os.path.join(CACHE, "sessione.sh")
        try:
            os.makedirs(CACHE, exist_ok=True)
            with open(percorso, "w", encoding="utf-8") as fp:
                fp.write("#!/usr/bin/env bash\n"
                         'err="$(mktemp)"\n'
                         '"$@" 2>"$err"\n'
                         'rc=$?\n'
                         'if (( rc != 0 )); then\n'
                         "  # Solo gli errori di CONNESSIONE meritano la pausa\n"
                         "  if grep -qiE 'permission denied|host key verification|"
                         "connection refused|no route to host|connection timed out|"
                         "could not resolve|too many authentication failures' "
                         '"$err"; then\n'
                         '    cat "$err"\n'
                         "  printf '\\n[comando uscito con rc=%s] premi Invio "
                         "per chiudere...\\n' \"$rc\"\n"
                         '    read -r _\n'
                         '  fi\n'
                         'fi\n'
                         'rm -f "$err"\n')
            os.chmod(percorso, 0o700)
        except OSError as exc:
            self._log_t("log_wrapper", exc)
            return None
        return percorso

    # ---------- sessione ----------
    def aggancia(self):
        if self.xterm is not None and self.xterm.poll() is None:
            messagebox.showinfo(
                "Quelo remote",
                testi_gui.T("dlg_sessione_aperta", self.lingua))
            return
        if not self.v_host.get().strip():
            messagebox.showerror("Quelo remote",
                                 testi_gui.T("dlg_manca_indirizzo",
                                             self.lingua))
            return
        try:
            cols = int(self.v_cols.get())
            rows = int(self.v_rows.get())
            corpo = (int(self.v_size.get()) if str(self.v_size.get()).strip()
                     else self._fit_font(cols, rows))
        except (tk.TclError, ValueError):
            messagebox.showerror("Quelo remote",
                                 testi_gui.T("dlg_numeri", self.lingua))
            return
        ccols, crows = self.console
        if cols < ccols or rows < crows:
            messagebox.showerror(
                "Quelo remote",
                testi_gui.T("dlg_finestra_piccola", self.lingua,
                            cols, rows, ccols, crows))
            return
        # Verifica REALE prima di aprire: il window manager puo' ridurre la
        # finestra se non ci sta nello schermo, e il ferro la rifiuterebbe.
        try:
            corpo = int(self.v_size.get())
        except (tk.TclError, ValueError):
            corpo = self._fit_font(cols, rows)
            self.v_size.set(corpo)
        misura = self._measure(cols, rows, corpo)
        if misura is not None and (misura[0] < rows or misura[1] < cols):
            self._log_t("log_aggancio_annullato", misura[1], misura[0],
                        cols, rows, corpo)
            messagebox.showerror(
                "Quelo remote",
                testi_gui.T("dlg_non_ci_sta", self.lingua,
                            corpo, misura[1], misura[0], cols, rows))
            return
        # Stessa pulizia della sonda: a ogni avvio la live cambia fingerprint,
        # quindi la chiave vecchia va buttata prima di aprire la sessione.
        self._dimentica_chiave_host()
        ssh_args = [SSH_BIN,
                    "-o", "ConnectTimeout=8",
                    "-o", "StrictHostKeyChecking=accept-new",
                    # Se la rete cade il FIN non arriva e l'ssh resterebbe appeso:
                    # kitty non si chiuderebbe finche' la rete non torna (misurato
                    # la notte del 9 dic 2026). Con questi due l'ssh esce in ~15 s
                    # anche a rete giu', e close_on_child_death chiude la finestra.
                    "-o", "ServerAliveInterval=5",
                    "-o", "ServerAliveCountMax=2",
                    "-p", self.v_port.get().strip() or "22",
                    "-t", self._host_target(),
                    REMOTE_CMD]
        wrap = self._wrapper()
        args = self._term_args(
            cols, rows, corpo, "Quelo remote - %s" % (self.v_host.get() or "?"),
            ([wrap] + ssh_args) if wrap else ssh_args)
        env = os.environ.copy()
        if self.v_pw.get():
            ap = askpass_write()
            if ap:
                env.update({"SSH_ASKPASS": ap, "SSH_ASKPASS_REQUIRE": "force",
                            "QUELO_SSH_PW": self.v_pw.get()})
        self._log_t("log_aggancio", " ".join(args))
        try:
            self.xterm = subprocess.Popen(args, env=env)
        except OSError as exc:
            self._log_t("log_aggancio_fallito", exc)
            messagebox.showerror("Quelo remote",
                                 testi_gui.T("dlg_xterm", self.lingua, exc))
            return
        self._salva()
        self._set_stato("st_sessione_aperta", self.xterm.pid)

    def _xterm_poll(self):
        if self.xterm is None:
            return
        if self.xterm.poll() is not None:
            rc = self.xterm.returncode
            self._log_t("log_finestra_chiusa", rc)
            if rc != 0:
                self._log_t("log_finestra_subito")
            self.xterm = None
            self._set_stato("st_disconnesso")

    def stacca(self):
        self._post("stato", ("st_disconnessione", ()))
        self._thread(self._stacca_lavoro)

    def _stacca_lavoro(self):
        if self.v_host.get().strip():
            rc, out = self._run_remote(
                "/usr/local/bin/stop-remote 2>/dev/null || "
                "printf 'stop-remote assente sul Computer Remoto\\n'", self.v_pw.get())
            self._post("log_t", ("log_stop_remote",
                                 (rc, Remoto(out[:300]))))
        if self.xterm is not None and self.xterm.poll() is None:
            self.xterm.terminate()
            self._post("log_t", ("log_finestra_xterm_chiusa", ()))
        self._post("stato", ("st_disconnesso", ()))

    # ---------- chiusura ----------
    def _salva(self):
        try:
            geom = "%dx%d" % (int(self.v_cols.get()), int(self.v_rows.get()))
            corpo = str(int(self.v_size.get()))
        except (tk.TclError, ValueError):
            geom, corpo = "", ""
        save_conf({"host": "",
                   "port": self.v_port.get().strip(),
                   "user": self.v_user.get().strip(),
                   "font": self.v_font.get(),
                   "size": corpo,
                   "geom": geom,
                   "fullscreen": "n",
                   "terminale": self.v_term.get(),
                   "ferro_res": self.ferro_res,
                   "lingua": self.lingua})

    def on_close(self):
        if self.xterm is not None and self.xterm.poll() is None:
            if not messagebox.askyesno(
                    "Quelo remote",
                    testi_gui.T("dlg_chiudi", self.lingua)):
                return
            try:
                self.xterm.terminate()
            except OSError:
                pass
        self._salva()
        log("GUI chiusa")
        self.destroy()


def main():
    if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
        print("Serve un ambiente grafico. Da terminale usa remote-client.sh.",
              file=sys.stderr)
        return 2
    App().mainloop()
    return 0


if __name__ == "__main__":
    sys.exit(main())






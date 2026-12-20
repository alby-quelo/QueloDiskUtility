# Quelo Remote Client (lato assistente / assistant side)

[Italiano](#italiano) · [English](#english) · [Pagina Remote client](https://alby-quelo.github.io/QueloDiskUtility/remote-client.html) · [Repository](https://github.com/alby-quelo/QueloDiskUtility)

![Quelo Remote Client](../docs/images/quelo_remote.png)

Client desktop per l'assistenza remota a **Quelo Disk Utility**: si collega via **SSH** alla macchina live e apre la TUI nel terminale. **Non fa parte della ISO**: si usa sul PC dell'assistente.

<a id="italiano"></a>
## Italiano

### Cos'è e quando si usa

Quelo Remote Client è l'interfaccia grafica (Python + Tkinter) con cui l'assistente si collega a una macchina **Quelo Disk Utility** raggiungibile via **SSH** e prende in mano la TUI tramite il comando `remote` presente sulla distro. Sulla macchina Quelo Disk Utility restano attivi `remote`, `stop-remote` e il supervisore della sessione.

La connessione ha **gli stessi limiti di una connessione SSH**: funziona in LAN oppure da rete esterna **solo se il sistema è raggiungibile** (IP pubblico, port forwarding, VPN o rete instradata; porte/firewall aperti). Non aggira NAT o firewall. Per i sistemi **non raggiungibili direttamente** si usa **[Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html)**. Usare il client solo su sistemi propri o autorizzati e su reti fidate.

### Requisiti minimi (PC dell'assistente)

- Linux desktop con sessione grafica (X11 o Wayland) per la GUI
- **Python ≥ 3.6**
- **Tkinter / Tk ≥ 8.6**
- **OpenSSH client** (`ssh`, `ssh-keygen`)
- `bash`, `coreutils` (`mktemp`, `stty`), `grep`
- Un terminale tra **kitty** e **xterm**: **kitty è fortemente consigliato**. Con kitty si vede il framebuffer/immagine di sfondo; senza kitty (ripiego su xterm) si vede solo la TUI testuale. La GUI sceglie kitty se presente, altrimenti xterm.
- (Opzionale) font `DejaVu Sans Mono`
- Nessun `sudo` richiesto per il client; nessun `pip`; nessuna libreria compilata.

Il vecchio `remote-client.sh` (fallback da terminale) richiede `xterm`; `zenity` è opzionale.

### Verificare le dipendenze

```bash
python3 --version
python3 -c 'import sys, tkinter; print("Python", sys.version.split()[0], "Tk", tkinter.TkVersion); assert sys.version_info >= (3, 6) and tkinter.TkVersion >= 8.6'
for t in ssh ssh-keygen bash mktemp stty grep; do command -v "$t" >/dev/null || echo "MANCA: $t"; done
command -v kitty || echo "kitty assente: installalo (fortemente consigliato); fallback xterm: $(command -v xterm || echo assente)"
```

Se un comando stampa `MANCA`, installare i pacchetti indicati sotto per la propria distribuzione e ripetere la verifica.

### Installare le dipendenze per distribuzione

| Distribuzione / gestore | Comando |
|---|---|
| Debian / Ubuntu (`apt`) | `sudo apt-get install -y python3 python3-tk openssh-client kitty` |
| Fedora / RHEL / Rocky (`dnf`/`yum`) | `sudo dnf install -y python3 python3-tkinter openssh-clients kitty` |
| Arch / Manjaro (`pacman`) | `sudo pacman -S --needed python tk openssh kitty` |
| openSUSE (`zypper`) | `sudo zypper install -y python3 python3-tk openssh kitty` |
| Alpine (`apk`) | `sudo apk add python3 tk openssh-client kitty` |
| Slackware ≥ 15 (`slackpkg`) | `sudo slackpkg install python3 tk openssh xterm` |
| Gentoo (`emerge`) | `sudo emerge net-misc/openssh x11-terms/kitty dev-lang/python dev-lang/tk` (per tkinter serve USE `tk` su `dev-lang/python`) |
| Void Linux (`xbps`) | `sudo xbps-install -Sy python3 python3-tkinter openssh kitty` |

Se `kitty` non è disponibile nella propria distribuzione, installare `xterm` come ripiego (solo TUI testuale, senza immagine di sfondo).

Sistemi immutable / particolari:
- **Fedora Silverblue / Kinoite**: `rpm-ostree install python3 python3-tkinter openssh-clients kitty` poi riavviare.
- **openSUSE MicroOS**: `sudo transactional-update pkg install python3 python3-tk openssh kitty` poi riavviare.
- **NixOS**: aggiungere in `configuration.nix` `python3` con `tkinter` (`python3.withPackages (ps: [ ps.tkinter ])`), `openssh` e `kitty`, poi `nixos-rebuild switch`.

I nomi dei pacchetti possono variare tra release: in caso di dubbio usare i comandi di verifica sopra.

### Installare il client

Non serve installazione di sistema né root: è sufficiente copiare la cartella `remote-client/` sul PC dell'assistente.

```bash
git clone https://github.com/alby-quelo/QueloDiskUtility.git
cd QueloDiskUtility/remote-client
chmod +x avvia-quelo-remote.sh remote-client.sh
./avvia-quelo-remote.sh
# oppure direttamente:
python3 quelo-remote-gui.py
```

Lanciatore desktop (opzionale):

```bash
sed "s|__REMOTE_CLIENT__|$(pwd)|g" quelo-remote.desktop > ~/.local/share/applications/quelo-remote.desktop
```

La voce **Quelo remote** compare nel menu applicazioni. Per usare il vecchio client da terminale: `./remote-client.sh`.

### Come si usa

1. Avviare `quelo-remote-gui.py` (o `avvia-quelo-remote.sh`).
2. Inserire **indirizzo** (IP/hostname della macchina Quelo Disk Utility), **porta** (default 22), **utente** (default `root`) e **password**; l'indirizzo non viene ricordato tra un avvio e l'altro.
3. Scegliere il terminale (kitty fortemente consigliato) e, se serve, font/dimensione.
4. **Aggancia**: apre la sessione SSH ed esegue `remote` sulla macchina remota.
5. **Stacca**: chiude la sessione remota; **Sonda il ferro**: legge la griglia della console; **Adatta alla mia schermata**: adatta la finestra.

La password non viene salvata su disco (helper askpass in memoria). Configurazione: `~/.config/quelo-remote-client/client.conf`; log: `~/.cache/quelo-remote-client.log`.

### Test e altre distribuzioni

La GUI è **testata su Debian GNU/Linux trixie**. Per altre distribuzioni/sistemi le istruzioni sono fornite, ma la verifica spetta a chi li usa: gli altri sistemi vanno testati dagli utilizzatori.

### Licenza e crediti

Progetto originale Quelo Disk Utility: **CC BY-NC 4.0** — © Alberto Frosio (Alby). Vedi [LICENSE](../LICENSE) e [CREDITS.md](../CREDITS.md).

<a id="english"></a>
## English

### What it is and when to use it

Quelo Remote Client is the desktop GUI (Python + Tkinter) used by the assistant to connect via **SSH** to a reachable **Quelo Disk Utility** machine and take over the TUI through the `remote` command available on the distro. On the Quelo Disk Utility machine, `remote`, `stop-remote` and the session supervisor remain active.

The connection has **the same limits as an SSH connection**: it works on a LAN, or from an external network **only if the system is reachable** (public IP, port forwarding, VPN or routed network; firewall/ports open). It does not bypass NAT or firewalls. For systems **not directly reachable**, use **[Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html)**. Use the client only on systems you own or are authorized to access, on trusted networks.

### Minimum requirements (assistant PC)

- Linux desktop with a graphical session (X11 or Wayland) for the GUI
- **Python ≥ 3.6**
- **Tkinter / Tk ≥ 8.6**
- **OpenSSH client** (`ssh`, `ssh-keygen`)
- `bash`, `coreutils` (`mktemp`, `stty`), `grep`
- A terminal among **kitty** and **xterm**: **kitty is strongly recommended**. With kitty the framebuffer/background image is visible; without kitty (xterm fallback) only the text TUI is shown. The GUI picks kitty if present, otherwise xterm.
- (Optional) `DejaVu Sans Mono` font
- No `sudo` required for the client; no `pip`; no compiled libraries.

The legacy `remote-client.sh` fallback requires `xterm`; `zenity` is optional.

### Check dependencies

```bash
python3 --version
python3 -c 'import sys, tkinter; print("Python", sys.version.split()[0], "Tk", tkinter.TkVersion); assert sys.version_info >= (3, 6) and tkinter.TkVersion >= 8.6'
for t in ssh ssh-keygen bash mktemp stty grep; do command -v "$t" >/dev/null || echo "MISSING: $t"; done
command -v kitty || echo "kitty missing: install it (strongly recommended); xterm fallback: $(command -v xterm || echo missing)"
```

If a command reports `MISSING`, install the packages listed below for your distribution and run the check again.

### Install dependencies per distribution

| Distribution / manager | Command |
|---|---|
| Debian / Ubuntu (`apt`) | `sudo apt-get install -y python3 python3-tk openssh-client kitty` |
| Fedora / RHEL / Rocky (`dnf`/`yum`) | `sudo dnf install -y python3 python3-tkinter openssh-clients kitty` |
| Arch / Manjaro (`pacman`) | `sudo pacman -S --needed python tk openssh kitty` |
| openSUSE (`zypper`) | `sudo zypper install -y python3 python3-tk openssh kitty` |
| Alpine (`apk`) | `sudo apk add python3 tk openssh-client kitty` |
| Slackware ≥ 15 (`slackpkg`) | `sudo slackpkg install python3 tk openssh xterm` |
| Gentoo (`emerge`) | `sudo emerge net-misc/openssh x11-terms/kitty dev-lang/python dev-lang/tk` (tkinter needs USE `tk` on `dev-lang/python`) |
| Void Linux (`xbps`) | `sudo xbps-install -Sy python3 python3-tkinter openssh kitty` |

If `kitty` is not available in your distribution, install `xterm` as fallback (text TUI only, no background image).

Immutable / special systems:
- **Fedora Silverblue / Kinoite**: `rpm-ostree install python3 python3-tkinter openssh-clients kitty` then reboot.
- **openSUSE MicroOS**: `sudo transactional-update pkg install python3 python3-tk openssh kitty` then reboot.
- **NixOS**: add `python3` with `tkinter` (`python3.withPackages (ps: [ ps.tkinter ])`), `openssh` and `kitty` to `configuration.nix`, then `nixos-rebuild switch`.

Package names may vary across releases: when in doubt use the check commands above.

### Installing the client

No system installation or root is required: just copy the `remote-client/` folder to the assistant PC.

```bash
git clone https://github.com/alby-quelo/QueloDiskUtility.git
cd QueloDiskUtility/remote-client
chmod +x avvia-quelo-remote.sh remote-client.sh
./avvia-quelo-remote.sh
# or directly:
python3 quelo-remote-gui.py
```

Optional desktop launcher:

```bash
sed "s|__REMOTE_CLIENT__|$(pwd)|g" quelo-remote.desktop > ~/.local/share/applications/quelo-remote.desktop
```

The **Quelo remote** entry appears in the applications menu. To use the legacy terminal client: `./remote-client.sh`.

### How to use it

1. Start `quelo-remote-gui.py` (or `avvia-quelo-remote.sh`).
2. Enter **address** (IP/hostname of the Quelo Disk Utility machine), **port** (default 22), **user** (default `root`) and **password**; the address is not remembered between starts.
3. Choose the terminal (kitty strongly recommended) and, if needed, font/size.
4. **Aggancia** (connect): opens the SSH session and runs `remote` on the remote machine.
5. **Stacca** (disconnect): closes the remote session; **Sonda il ferro** probes the console layout; **Adatta alla mia schermata** fits the window.

The password is not saved to disk (in-memory askpass helper). Configuration: `~/.config/quelo-remote-client/client.conf`; log: `~/.cache/quelo-remote-client.log`.

### Testing and other distributions

The GUI is **tested on Debian GNU/Linux trixie**. For other distributions/systems the instructions are provided, but verification is up to their users: other systems must be tested by the people using them.

### License and credits

Original Quelo Disk Utility project: **CC BY-NC 4.0** — © Alberto Frosio (Alby). See [LICENSE](../LICENSE) and [CREDITS.md](../CREDITS.md).

# Quelo Disk Utility

**Utility per dischi e rete da console: partizionamento, clonazione, backup e ripristino. Live da chiavetta USB, senza desktop.**

[Italiano](#italiano) · [English](#english) · [Manuale utente](https://alby-quelo.github.io/QueloDiskUtility/manuale/) · [Remote client](https://alby-quelo.github.io/QueloDiskUtility/remote-client.html) · [Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html) · [Screenshot](docs/images/) · [Navigazione TUI](docs/tui-navigation.md) · [Crediti](CREDITS.md) · [Licenza](LICENSE)

<a id="italiano"></a>
## Italiano

### Che cos'è

Quelo Disk Utility è una distribuzione **live** basata su **Debian GNU/Linux (trixie)**, avviabile da chiavetta USB su PC x86-64 (UEFI o BIOS). Offre un'interfaccia a schermo intero (TUI) in italiano e inglese per lavorare su dischi, partizioni, backup e clonazioni senza desktop e senza installare nulla sul disco fisso.

### Funzioni

- **RETE e MAIL** — configurazione di rete (Wi-Fi, ethernet, modem/wwan) e profili di posta.
- **Dischi: monta/smonta** — elenco dischi con modello, capacità, stato di mount e dettagli.
- **BACKUP** — backup con motori rsync, restic, zip e altri; controllo di integrità opzionale; avviso via email.
- **RESTORE** — ripristino da backup (restic, rsync, zip).
- **CLONA DISCO** — clonazione disco→disco, disco→immagine e immagine→disco.
- **Partiziona Dischi** — creazione, eliminazione, formattazione, ridimensionamento, spostamento e nuova tabella partizioni (vista PRIMA/DOPO).
- **File Manager** — Midnight Commander (`mc`) per gestire file e cartelle.
- **Vai alla shell** — console di sistema.
- **Setting / Carica Setting** — lingua, tastiera, fuso orario e profili salvati.
- **Help / lista comandi** e **About** (`H` → `A`) — guida ai tasti, crediti e licenze.
- **QUELO-DATA** — area dati sulla chiavetta live per log e configurazione (`logs/`, `config/`); la TUI propone di crearla al primo avvio.
- **Firmware hardware** — tutti i firmware possibili per l'hardware (Wi-Fi, rete ethernet, storage/HBA, connettività, microcode CPU): [elenco completo](https://alby-quelo.github.io/QueloDiskUtility/firmware.html).
- **Assistenza remota (SSH)** — collegamento via SSH se il sistema è raggiungibile (anche da reti esterne con IP pubblico, port forwarding o VPN); client desktop per l'assistente in [remote-client/](remote-client/README.md) (**solo per sistemi Linux**); per l'assistenza remota da qualsiasi sistema operativo, o per i sistemi non raggiungibili direttamente, si usa **[Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html)** (ponte in uscita con TUI nel browser, **cross-platform**: usabile da qualsiasi sistema operativo con un browser).

### Requisiti minimi

- Un computer che si accenda (PC **x86-64** con avvio **UEFI** o **BIOS legacy**).
- **1 GB di RAM**.
- Chiavetta USB (la ISO è di circa 776 MB; consigliata almeno 2 GB).
- Per l'area **QUELO-DATA**: spazio libero residuo sulla chiavetta.
- Nessuna installazione: il sistema gira interamente in live.

### Download

Le ISO sono nella pagina **Releases**:

<https://github.com/alby-quelo/QueloDiskUtility/releases>

File: `quelodiskutility-1.0-rc1.iso` (776.329.216 byte)

| Checksum | Valore |
|----------|--------|
| md5 | `f8b6c4c053f1a44d7574c804bcc90a45` |
| sha256 | `a489e015bb5cc4c8a3952133d1f179c9913fba8be8f4834ddbfd0ca8888b9eec` |

### Creare la chiavetta USB

Scrivere la ISO sulla chiavetta (tutti i dati sulla chiavetta vengono cancellati):

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Sostituire `/dev/sdX` con il dispositivo della tua chiavetta (controllare con `lsblk` prima di scrivere). In alternativa si può usare **[balenaEtcher](https://etcher.io/) (testato)** o un software simile.

### Primo avvio

1. Avviare il PC dalla chiavetta USB.
2. Nel menu GRUB scegliere **Quelo Disk Utility 1.0-rc1** (oppure **FAILSAFE** in caso di problemi di avvio).
3. Alla prima schermata scegliere la lingua; la TUI parte sul menu principale.

Tasti principali (vedi [docs/tui-navigation.md](docs/tui-navigation.md)):

| Tasto | Azione |
|-------|--------|
| **Su / Giù** | Naviga liste e menu |
| **Sinistra / Destra** | Cambia valore/opzione |
| **Invio** | Conferma |
| **ESC** | Indietro di un livello |
| **M** | Menu principale |
| **I** | Informazioni di sistema |
| **H** | Help / lista comandi (`A` per About, crediti e licenze) |

### Note e limiti noti

- **Disco USB aggiuntivo all'avvio:** se all'avvio è collegato un secondo disco USB oltre alla chiavetta live, il boot può rallentare parecchio prima di arrivare alla TUI. Attendere: poi parte. Per un avvio più rapido, collegare il disco dopo l'avvio.
- **Backup su supporto USB esterno:** consigliato quando serve velocità; il controllo completo con restic rilegge davvero i dati dal disco.
- **Sessione live:** senza area QUELO-DATA i log e le configurazioni restano solo in RAM e si perdono al riavvio.
- **Release candidate:** la `1.0-rc1` è una versione candidata alla 1.0; possono esserci limiti noti.

### Build dai sorgenti

Requisiti: host Debian GNU/Linux (trixie) amd64, privilegi di root, connessione a Internet per i pacchetti Debian. `build.sh` installa automaticamente gli strumenti mancanti (`live-build`, `debootstrap`, `squashfs-tools`, `xorriso`, `rsync`) se non presenti.

```bash
cd SOURCE_CODE
sudo ./build.sh
```

- Log: `.build/build.log`
- ISO prodotta: `SOURCE_CODE/ISO/quelodiskutility-<VERSION>.iso`
- Cache live-build: `/var/tmp/quelodiskutility-live-build` e `/var/tmp/quelodiskutility-lb-cache`

### Struttura del repository

- `SOURCE_CODE/` — sorgenti: `build.sh`, `VERSION`, `assets/branding/`, `live-build/{auto,config,scripts}/`
- `docs/` — documentazione, screenshot e sito GitHub Pages (`docs/index.md`)

### Segnalazioni

Aprire una **Issue** su GitHub: <https://github.com/alby-quelo/QueloDiskUtility/issues>

Indicare versione (`Help` → `About` oppure `SOURCE_CODE/VERSION`), passi per riprodurre, risultato atteso e ottenuto. Se possibile allegare il bundle di log da QUELO-DATA rimuovendo prima dati sensibili (seriali, MAC, IP, email, password, nomi di file personali).

### Disclaimer

> **Uso a proprio rischio e pericolo — nessuna garanzia — scopo didattico-sperimentale.** Quelo Disk Utility è fornito **così com'è**, senza garanzie di alcun tipo, esplicite o implicite. L'uso è a proprio rischio e pericolo: le operazioni su dischi, partizioni, backup e ripristino possono causare **perdita irreversibile di dati** e l'utente è l'unico responsabile delle proprie azioni. Il progetto ha scopo didattico-sperimentale, senza alcun impegno di supporto o disponibilità. Autori e contributori non rispondono di danni diretti, indiretti o consequenziali derivanti dall'uso o dall'impossibilità di usare il software. Fare sempre backup dei dati importanti prima di ogni operazione. Vedere [LICENSE](LICENSE).

### Licenza e crediti

- **Quelo Disk Utility** (menu, script, motori, documentazione, branding): **Creative Commons Attribution-NonCommercial 4.0 International (CC BY-NC 4.0)** — © Alberto Frosio (Alby). Testo completo in [LICENSE](LICENSE).
- **Software di terze parti** (Debian, exfat-resize, fatresize-quelo, Quelo Connect/nossh-agent, firmware, ecc.): ciascuno con la propria licenza; elenco e attribuzioni in [CREDITS.md](CREDITS.md).
- Uso commerciale non consentito senza autorizzazione.
- **Segnalazione di errori in crediti e licenze:** se per errore manca una citazione o una licenza è riportata in modo errato, segnalalo aprendo una [Issue](https://github.com/alby-quelo/QueloDiskUtility/issues): si provvederà a correggere o integrare.

### Screenshot

| Menu principale | Rete e mail | Backup |
|---|---|---|
| ![Menu principale](docs/images/4-menu_principale.png) | ![Rete e mail](docs/images/5-configura_network.png) | ![Backup](docs/images/7-backup.png) |
| **Clone disco** | **Partiziona dischi** | **Help** |
| ![Clone disco](docs/images/9-clone-scelta_iniziale.png) | ![Partiziona dischi](docs/images/10b-partiziona-dischi-disco.png) | ![Help](docs/images/14-HELP.png) |

Altri screenshot in [docs/images/](docs/images/).

<a id="english"></a>
## English

### What it is

Quelo Disk Utility is a **live** distribution based on **Debian GNU/Linux (trixie)**, bootable from a USB stick on x86-64 PCs (UEFI or BIOS). It provides a full-screen text interface (TUI) in Italian and English to work with disks, partitions, backups and cloning, with no desktop and no installation on the internal disk.

### Features

- **NETWORK and MAIL** — network configuration (Wi-Fi, ethernet, modem/wwan) and email profiles.
- **Disks: mount/unmount** — disk list with model, size, mount status and details.
- **BACKUP** — backup with rsync, restic, zip and other engines; optional integrity check; email alert.
- **RESTORE** — restore from backups (restic, rsync, zip).
- **CLONE DISK** — disk→disk, disk→image and image→disk cloning.
- **Partition disks** — create, delete, format, resize, move and create a new partition table (BEFORE/AFTER view).
- **File Manager** — Midnight Commander (`mc`) to manage files and folders.
- **Go to shell** — system console.
- **Settings / Load settings** — language, keyboard, timezone and saved profiles.
- **Help / command list** and **About** (`H` → `A`) — key guide, credits and licenses.
- **QUELO-DATA** — data area on the live USB stick for logs and configuration (`logs/`, `config/`); the TUI offers to create it on first boot.
- **Hardware firmware** — all available firmware for the hardware (Wi-Fi, ethernet, storage/HBA, connectivity, CPU microcode): [full list](https://alby-quelo.github.io/QueloDiskUtility/firmware.html).
- **Remote access (SSH)** — SSH connection when the system is reachable (also from external networks with public IP, port forwarding or VPN); desktop client for the assistant in [remote-client/](remote-client/README.md) (**Linux systems only**); for remote assistance from any operating system, or for systems not directly reachable, **[Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html)** is used (outbound bridge with TUI in the browser, **cross-platform**: usable from any operating system with a browser).

### Minimum requirements

- A computer that turns on (an **x86-64** PC with **UEFI** or **legacy BIOS** boot).
- **1 GB of RAM**.
- USB stick (ISO is about 776 MB; 2 GB or more recommended).
- For the **QUELO-DATA** area: free space left on the stick.
- No installation: the system runs entirely live.

### Download

ISOs are published on the **Releases** page:

<https://github.com/alby-quelo/QueloDiskUtility/releases>

File: `quelodiskutility-1.0-rc1.iso` (776,329,216 bytes)

| Checksum | Value |
|----------|-------|
| md5 | `f8b6c4c053f1a44d7574c804bcc90a45` |
| sha256 | `a489e015bb5cc4c8a3952133d1f179c9913fba8be8f4834ddbfd0ca8888b9eec` |

### Creating the USB stick

Write the ISO to the USB stick (all data on the stick will be erased):

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Replace `/dev/sdX` with your USB device (check with `lsblk` before writing). Alternatively, **[balenaEtcher](https://etcher.io/) (tested)** or similar software can be used.

### First boot

1. Boot the PC from the USB stick.
2. In the GRUB menu choose **Quelo Disk Utility 1.0-rc1** (or **FAILSAFE** if you have boot problems).
3. On the first screen choose the language; the TUI starts on the main menu.

Main keys (see [docs/tui-navigation.md](docs/tui-navigation.md)):

| Key | Action |
|-----|--------|
| **Up / Down** | Navigate lists and menus |
| **Left / Right** | Change value/option |
| **Enter** | Confirm |
| **ESC** | Back one level |
| **M** | Main menu |
| **I** | System information |
| **H** | Help / command list (`A` for About, credits and licenses) |

### Known notes and limits

- **Extra USB disk at boot:** if a second USB disk is connected at boot in addition to the live stick, boot may be much slower before reaching the TUI. Wait: it will start. For faster boot, connect the disk after boot.
- **Backup to an external USB drive:** recommended when speed matters; the full restic check really reads the data back from the disk.
- **Live session:** without the QUELO-DATA area, logs and configurations stay in RAM only and are lost on reboot.
- **Release candidate:** `1.0-rc1` is a candidate for 1.0; known limitations may exist.

### Building from source

Requirements: Debian GNU/Linux (trixie) amd64 host, root privileges, Internet access for Debian packages. `build.sh` automatically installs missing tools (`live-build`, `debootstrap`, `squashfs-tools`, `xorriso`, `rsync`) if needed.

```bash
cd SOURCE_CODE
sudo ./build.sh
```

- Log: `.build/build.log`
- Output ISO: `SOURCE_CODE/ISO/quelodiskutility-<VERSION>.iso`
- live-build cache: `/var/tmp/quelodiskutility-live-build` and `/var/tmp/quelodiskutility-lb-cache`

### Repository layout

- `SOURCE_CODE/` — sources: `build.sh`, `VERSION`, `assets/branding/`, `live-build/{auto,config,scripts}/`
- `docs/` — documentation, screenshots and the GitHub Pages site (`docs/index.md`)

### Reporting issues

Open a **GitHub Issue**: <https://github.com/alby-quelo/QueloDiskUtility/issues>

Include the version (`Help` → `About` or `SOURCE_CODE/VERSION`), steps to reproduce, expected and actual result. If possible attach the log bundle from QUELO-DATA after removing sensitive data (serials, MAC addresses, IPs, emails, passwords, personal file names).

### Disclaimer

> **Use at your own risk — no warranty — educational and experimental purpose.** Quelo Disk Utility is provided **as is**, without warranties of any kind, express or implied. Use is at your own risk: disk, partition, backup and restore operations can cause **irreversible data loss** and the user is solely responsible for their actions. The project is educational and experimental, with no support or availability commitment. Authors and contributors are not liable for direct, indirect or consequential damages arising from the use of or inability to use the software. Always back up important data before any operation. See [LICENSE](LICENSE).

### License and credits

- **Quelo Disk Utility** (menus, scripts, engines, documentation, branding): **Creative Commons Attribution-NonCommercial 4.0 International (CC BY-NC 4.0)** — © Alberto Frosio (Alby). Full text in [LICENSE](LICENSE).
- **Third-party software** (Debian, exfat-resize, fatresize-quelo, Quelo Connect/nossh-agent, firmware, etc.): each under its own license; see [CREDITS.md](CREDITS.md).
- Commercial use is not allowed without authorization.
- **Reporting errors in credits and licenses:** if a citation is missing or a license is incorrectly reported by mistake, please report it by opening an [Issue](https://github.com/alby-quelo/QueloDiskUtility/issues): it will be corrected or added.

### Screenshots

| Main menu | Network and mail | Backup |
|---|---|---|
| ![Main menu](docs/images/4-menu_principale.png) | ![Network and mail](docs/images/5-configura_network.png) | ![Backup](docs/images/7-backup.png) |
| **Clone disk** | **Partition disks** | **Help** |
| ![Clone disk](docs/images/9-clone-scelta_iniziale.png) | ![Partition disks](docs/images/10b-partiziona-dischi-disco.png) | ![Help](docs/images/14-HELP.png) |

More screenshots in [docs/images/](docs/images/).

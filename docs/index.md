---
layout: default
title: Quelo Disk Utility
---

# Quelo Disk Utility

<div class="q-actions">
  <a class="q-btn q-btn-main" href="https://github.com/alby-quelo/QueloDiskUtility/releases">[ Download ISO — Releases ]</a>
  <a class="q-btn" href="https://github.com/alby-quelo/QueloDiskUtility">[ GitHub — sorgenti ]</a>
  <a class="q-btn" href="{{ '/manuale/' | relative_url }}">[ Manuale utente ]</a>
  <a class="q-btn" href="{{ '/remote-client.html' | relative_url }}">[ Remote client ]</a>
  <a class="q-btn" href="{{ '/quelo-connection-du.html' | relative_url }}">[ Quelo Connection DU ]</a>
  <a class="q-btn" href="#screenshots">[ Screenshot ]</a>
</div>

<div class="q-lang-panel" data-lang-panel="it" lang="it" markdown="1">
## Italiano

**Utility per dischi e rete da console: partizionamento, clonazione, backup e ripristino. Live da chiavetta USB, senza desktop.**

Quelo Disk Utility è una distribuzione **live** basata su **Debian GNU/Linux (trixie)**, avviabile da chiavetta USB su PC x86-64 (UEFI o BIOS). Offre un'interfaccia a schermo intero (TUI) in italiano e inglese per lavorare su dischi, partizioni, backup e clonazioni, senza desktop e senza installazione sul disco fisso.

### Requisiti minimi

- Un computer che si accenda (PC **x86-64**, avvio **UEFI** o **BIOS legacy**).
- **1 GB di RAM**.
- Una chiavetta USB (la ISO è di circa 776 MB; consigliata almeno 2 GB).

### Download diretti

- [quelodiskutility-1.0-rc1.iso](https://github.com/alby-quelo/QueloDiskUtility/releases/download/v1.0-rc1/quelodiskutility-1.0-rc1.iso) — ISO (776.329.216 byte)
- [quelodiskutility-1.0-rc1.iso.md5](https://github.com/alby-quelo/QueloDiskUtility/releases/download/v1.0-rc1/quelodiskutility-1.0-rc1.iso.md5)
- [quelodiskutility-1.0-rc1.iso.sha256](https://github.com/alby-quelo/QueloDiskUtility/releases/download/v1.0-rc1/quelodiskutility-1.0-rc1.iso.sha256)

### Disclaimer

> **Uso a proprio rischio e pericolo — nessuna garanzia — scopo didattico-sperimentale.** Quelo Disk Utility è fornito **così com'è**, senza garanzie di alcun tipo, esplicite o implicite. L'uso è a proprio rischio e pericolo: le operazioni su dischi, partizioni, backup e ripristino possono causare **perdita irreversibile di dati** e l'utente è l'unico responsabile delle proprie azioni. Il progetto ha scopo didattico-sperimentale, senza alcun impegno di supporto o disponibilità. Autori e contributori non rispondono di danni diretti, indiretti o consequenziali derivanti dall'uso o dall'impossibilità di usare il software. Fare sempre backup dei dati importanti prima di ogni operazione.

### Funzioni principali

- **RETE e MAIL** — Wi-Fi, ethernet, modem/wwan e profili di posta
- **Dischi: monta/smonta** — elenco dischi, modello, capacità, stato e dettagli
- **BACKUP** e **RESTORE** — rsync, restic, zip e altri motori, controllo di integrità, avviso email
- **CLONA DISCO** — disco→disco, disco→immagine, immagine→disco
- **Partiziona Dischi** — crea, elimina, formatta, ridimensiona, sposta, nuova tabella (vista PRIMA/DOPO)
- **File Manager** (Midnight Commander), **Shell**, **Setting**, **Help/About**
- **QUELO-DATA** — area dati sulla chiavetta per log e configurazione (`logs/`, `config/`)

### Firmware hardware

La distro include **tutti i firmware possibili per l'hardware** disponibili nei repository Debian: Wi-Fi, rete ethernet, storage/HBA, connettività e microcode CPU. Vedi l'[elenco completo dei firmware](https://alby-quelo.github.io/QueloDiskUtility/firmware.html). I firmware grafici/GPU sono esclusi di proposito (nessun desktop).

### Assistenza remota (SSH), Remote client e Quelo Connection DU

Quelo Disk Utility può essere raggiunta via **SSH** (sulla distro sono presenti il server SSH e il comando `remote`): funziona in LAN oppure da **reti esterne solo se il sistema è raggiungibile** (IP pubblico, port forwarding, VPN o rete instradata; porte/firewall aperti), con gli stessi limiti di una connessione SSH. Per l'assistente c'è il **[Remote client](https://alby-quelo.github.io/QueloDiskUtility/remote-client.html)**, client desktop con GUI **solo per sistemi Linux** (cartella `remote-client/` del repo). Per l'assistenza remota da qualsiasi sistema operativo, o per i sistemi non raggiungibili direttamente, si usa **[Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html)**: ponte in uscita con TUI nel browser, **cross-platform** (usabile da qualsiasi sistema operativo con un browser).

### Download e avvio

La ISO `quelodiskutility-1.0-rc1.iso` (776.329.216 byte) è nella pagina [Releases](https://github.com/alby-quelo/QueloDiskUtility/releases).

- md5: `f8b6c4c053f1a44d7574c804bcc90a45`
- sha256: `a489e015bb5cc4c8a3952133d1f179c9913fba8be8f4834ddbfd0ca8888b9eec`

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Sostituire `/dev/sdX` con il dispositivo della chiavetta (`lsblk` per verificare). In alternativa si può usare **[balenaEtcher](https://etcher.io/) (testato)** o un software simile.

Avviare il PC dalla chiavetta: eseguirà GRUB con timeout di 3 secondi.

Tasti principali: **Su/Giù** naviga, **Sinistra/Destra** cambia valore, **Invio** conferma, **ESC** indietro, **M** menu principale, **I** informazioni di sistema, **H** help. Dettagli in [docs/tui-navigation.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/docs/tui-navigation.md).

> **Note:** disco USB aggiuntivo collegato all'avvio può rallentare il boot (attendere, oppure collegarlo dopo l'avvio); senza area QUELO-DATA log e configurazione restano in RAM; `1.0-rc1` è una release candidate.

### Licenza e crediti

Quelo Disk Utility (progetto originale) è distribuito con **CC BY-NC 4.0** — © Alberto Frosio (Alby). Il software di terze parti segue le proprie licenze: vedi [LICENSE](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE) e [CREDITS.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md).

**Segnalazione di errori in crediti e licenze:** se per errore manca una citazione o una licenza è riportata in modo errato, segnalalo aprendo una [Issue](https://github.com/alby-quelo/QueloDiskUtility/issues): si provvederà a correggere o integrare.

</div>
<div class="q-lang-panel" data-lang-panel="en" lang="en" hidden markdown="1">
## English

**Console disk and network utility: partitioning, cloning, backup and restore. Live from a USB stick, no desktop.**

Quelo Disk Utility is a **live** distribution based on **Debian GNU/Linux (trixie)**, bootable from a USB stick on x86-64 PCs (UEFI or BIOS). It provides a full-screen text interface (TUI) in Italian and English to work with disks, partitions, backups and cloning, with no desktop and no installation on the internal disk.

### Minimum requirements

- A computer that turns on (an **x86-64** PC, **UEFI** or **legacy BIOS** boot).
- **1 GB of RAM**.
- A USB stick (the ISO is about 776 MB; 2 GB or more recommended).

### Direct downloads

- [quelodiskutility-1.0-rc1.iso](https://github.com/alby-quelo/QueloDiskUtility/releases/download/v1.0-rc1/quelodiskutility-1.0-rc1.iso) — ISO (776,329,216 bytes)
- [quelodiskutility-1.0-rc1.iso.md5](https://github.com/alby-quelo/QueloDiskUtility/releases/download/v1.0-rc1/quelodiskutility-1.0-rc1.iso.md5)
- [quelodiskutility-1.0-rc1.iso.sha256](https://github.com/alby-quelo/QueloDiskUtility/releases/download/v1.0-rc1/quelodiskutility-1.0-rc1.iso.sha256)

### Disclaimer

> **Use at your own risk — no warranty — educational and experimental purpose.** Quelo Disk Utility is provided **as is**, without warranties of any kind, express or implied. Use is at your own risk: disk, partition, backup and restore operations can cause **irreversible data loss** and the user is solely responsible for their actions. The project is educational and experimental, with no support or availability commitment. Authors and contributors are not liable for direct, indirect or consequential damages arising from the use of or inability to use the software. Always back up important data before any operation.

### Main features

- **NETWORK and MAIL** — Wi-Fi, ethernet, modem/wwan and email profiles
- **Disks: mount/unmount** — disk list, model, size, status and details
- **BACKUP** and **RESTORE** — rsync, restic, zip and other engines, integrity check, email alert
- **CLONE DISK** — disk→disk, disk→image, image→disk
- **Partition disks** — create, delete, format, resize, move, new table (BEFORE/AFTER view)
- **File Manager** (Midnight Commander), **Shell**, **Settings**, **Help/About**
- **QUELO-DATA** — data area on the stick for logs and configuration (`logs/`, `config/`)

### Hardware firmware

The distro includes **all available firmware for the hardware** from the Debian repositories: Wi-Fi, ethernet, storage/HBA, connectivity and CPU microcode. See the [full firmware list](https://alby-quelo.github.io/QueloDiskUtility/firmware.html). Graphics/GPU firmware is intentionally excluded (no desktop).

### Remote access (SSH), Remote client and Quelo Connection DU

Quelo Disk Utility can be reached over **SSH** (the distro includes the SSH server and the `remote` command): it works on a LAN, or from **external networks only if the system is reachable** (public IP, port forwarding, VPN or routed network; firewall/ports open), with the same limits as an SSH connection. For the assistant there is the **[Remote client](https://alby-quelo.github.io/QueloDiskUtility/remote-client.html)**, a desktop GUI client **for Linux systems only** (`remote-client/` folder of the repo). For remote assistance from any operating system, or for systems not directly reachable, use **[Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html)**: outbound bridge with TUI in the browser, **cross-platform** (usable from any operating system with a browser).

### Download and boot

The `quelodiskutility-1.0-rc1.iso` image (776,329,216 bytes) is on the [Releases](https://github.com/alby-quelo/QueloDiskUtility/releases) page.

- md5: `f8b6c4c053f1a44d7574c804bcc90a45`
- sha256: `a489e015bb5cc4c8a3952133d1f179c9913fba8be8f4834ddbfd0ca8888b9eec`

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Replace `/dev/sdX` with your USB device (check with `lsblk`). Alternatively, **[balenaEtcher](https://etcher.io/) (tested)** or similar software can be used.

Boot the PC from the stick: GRUB will run with a 3-second timeout.

Main keys: **Up/Down** navigate, **Left/Right** change value, **Enter** confirm, **ESC** back, **M** main menu, **I** system information, **H** help. Details in [docs/tui-navigation.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/docs/tui-navigation.md).

> **Notes:** an extra USB disk connected at boot may slow boot down (wait, or connect it after boot); without the QUELO-DATA area logs and configuration stay in RAM; `1.0-rc1` is a release candidate.

### License and credits

Quelo Disk Utility (original project) is released under **CC BY-NC 4.0** — © Alberto Frosio (Alby). Third-party software keeps its own licenses: see [LICENSE](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE) and [CREDITS.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md).

**Reporting errors in credits and licenses:** if a citation is missing or a license is incorrectly reported by mistake, please report it by opening an [Issue](https://github.com/alby-quelo/QueloDiskUtility/issues): it will be corrected or added.

</div>

<a id="screenshots"></a>
## Screenshot

<div class="gallery">
  <figure><a href="images/1-scelta_lingua_avvio.png"><img src="images/1-scelta_lingua_avvio.png" alt="Scelta lingua all'avvio" loading="lazy"></a><figcaption>Scelta lingua / Language selection</figcaption></figure>
  <figure><a href="images/4-menu_principale.png"><img src="images/4-menu_principale.png" alt="Menu principale" loading="lazy"></a><figcaption>Menu principale / Main menu</figcaption></figure>
  <figure><a href="images/13-quelo-connection.png"><img src="images/13-quelo-connection.png" alt="Quelo Connection" loading="lazy"></a><figcaption>Quelo Connection</figcaption></figure>
  <figure><a href="images/5-configura_network.png"><img src="images/5-configura_network.png" alt="Rete e mail" loading="lazy"></a><figcaption>Rete e mail / Network and mail</figcaption></figure>
  <figure><a href="images/6-lista_dischi.png"><img src="images/6-lista_dischi.png" alt="Elenco dischi" loading="lazy"></a><figcaption>Elenco dischi / Disk list</figcaption></figure>
  <figure><a href="images/7-backup.png"><img src="images/7-backup.png" alt="Backup" loading="lazy"></a><figcaption>Backup</figcaption></figure>
  <figure><a href="images/8-restore.png"><img src="images/8-restore.png" alt="Restore" loading="lazy"></a><figcaption>Restore</figcaption></figure>
  <figure><a href="images/9-clone-scelta_iniziale.png"><img src="images/9-clone-scelta_iniziale.png" alt="Clone disco" loading="lazy"></a><figcaption>Clone disco / Clone disk</figcaption></figure>
  <figure><a href="images/10b-partiziona-dischi-disco.png"><img src="images/10b-partiziona-dischi-disco.png" alt="Partiziona dischi" loading="lazy"></a><figcaption>Partiziona dischi / Partition disks</figcaption></figure>
  <figure><a href="images/14-HELP.png"><img src="images/14-HELP.png" alt="Help" loading="lazy"></a><figcaption>Help</figcaption></figure>
  <figure><a href="images/12-SETTING.png"><img src="images/12-SETTING.png" alt="Setting" loading="lazy"></a><figcaption>Setting</figcaption></figure>
  <figure><a href="images/15-LINGUA-e-locale.png"><img src="images/15-LINGUA-e-locale.png" alt="Lingua e locale" loading="lazy"></a><figcaption>Lingua e locale / Language and locale</figcaption></figure>
</div>

<p class="q-gallery-note">Tutti i 28 screenshot sono in <a href="https://github.com/alby-quelo/QueloDiskUtility/tree/main/docs/images">docs/images</a> · All 28 screenshots are in <a href="https://github.com/alby-quelo/QueloDiskUtility/tree/main/docs/images">docs/images</a>.</p>

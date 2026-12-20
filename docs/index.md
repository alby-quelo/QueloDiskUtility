---
layout: default
title: Quelo Disk Utility
---

# Quelo Disk Utility

**Utility per dischi e rete da console: partizionamento, clonazione, backup e ripristino, diagnostica. Live da chiavetta USB, senza desktop.**

<div class="q-actions">
  <a class="q-btn q-btn-main" href="https://github.com/alby-quelo/QueloDiskUtility/releases">[ Download ISO — Releases ]</a>
  <a class="q-btn" href="https://github.com/alby-quelo/QueloDiskUtility">[ GitHub — sorgenti ]</a>
  <a class="q-btn" href="#screenshots">[ Screenshot ]</a>
</div>

<a id="italiano"></a>
## Italiano

Quelo Disk Utility è una distribuzione **live** basata su **Debian GNU/Linux (trixie)**, avviabile da chiavetta USB su PC x86-64 (UEFI o BIOS). Offre un'interfaccia a schermo intero (TUI) in italiano e inglese per lavorare su dischi, partizioni, backup, clonazioni e diagnostica, senza desktop e senza installazione sul disco fisso.

### Funzioni principali

- **RETE e MAIL** — Wi-Fi, ethernet, modem/wwan e profili di posta
- **Dischi: monta/smonta** — elenco dischi, modello, capacità, stato e dettagli
- **BACKUP** e **RESTORE** — rsync, restic, zip e altri motori, controllo di integrità, avviso email
- **CLONA DISCO** — disco→disco, disco→immagine, immagine→disco
- **Partiziona Dischi** — crea, elimina, formatta, ridimensiona, sposta, nuova tabella (vista PRIMA/DOPO)
- **File Manager** (Midnight Commander), **Shell**, **Setting**, **Help/About**
- **QUELO-DATA** — area dati sulla chiavetta per log e configurazione (`logs/`, `config/`)

### Download e avvio

La ISO `quelodiskutility-1.0-rc1.iso` (776.329.216 byte) è nella pagina [Releases](https://github.com/alby-quelo/QueloDiskUtility/releases).

- md5: `f3b5ef236754e00c9093a886aa8801f4`
- sha256: `a388efed9fcfd2aac29f7360ba1cd14376ef6c6cc73d4690b427483dee027150`

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Sostituire `/dev/sdX` con il dispositivo della chiavetta (`lsblk` per verificare). Avviare il PC dalla chiavetta e scegliere **Quelo Disk Utility 1.0-rc1** (o **FAILSAFE**) nel menu GRUB.

Tasti principali: **Su/Giù** naviga, **Sinistra/Destra** cambia valore, **Invio** conferma, **ESC** indietro, **M** menu principale, **I** informazioni di sistema, **H** help. Dettagli in [docs/tui-navigation.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/docs/tui-navigation.md).

> **Note:** disco USB aggiuntivo collegato all'avvio può rallentare il boot (attendere, oppure collegarlo dopo l'avvio); senza area QUELO-DATA log e configurazione restano in RAM; `1.0-rc1` è una release candidate.

### Licenza

Quelo Disk Utility (progetto originale) è distribuito con **CC BY-NC 4.0** — © Alberto Frosio (Alby). Il software di terze parti segue le proprie licenze: vedi [LICENSE](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE) e [CREDITS.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md).

<a id="english"></a>
## English

Quelo Disk Utility is a **live** distribution based on **Debian GNU/Linux (trixie)**, bootable from a USB stick on x86-64 PCs (UEFI or BIOS). It provides a full-screen text interface (TUI) in Italian and English for disks, partitions, backups, cloning and diagnostics, with no desktop and no installation on the internal disk.

### Main features

- **NETWORK and MAIL** — Wi-Fi, ethernet, modem/wwan and email profiles
- **Disks: mount/unmount** — disk list, model, size, status and details
- **BACKUP** and **RESTORE** — rsync, restic, zip and other engines, integrity check, email alert
- **CLONE DISK** — disk→disk, disk→image, image→disk
- **Partition disks** — create, delete, format, resize, move, new table (BEFORE/AFTER view)
- **File Manager** (Midnight Commander), **Shell**, **Settings**, **Help/About**
- **QUELO-DATA** — data area on the stick for logs and configuration (`logs/`, `config/`)

### Download and boot

The `quelodiskutility-1.0-rc1.iso` image (776,329,216 bytes) is on the [Releases](https://github.com/alby-quelo/QueloDiskUtility/releases) page.

- md5: `f3b5ef236754e00c9093a886aa8801f4`
- sha256: `a388efed9fcfd2aac29f7360ba1cd14376ef6c6cc73d4690b427483dee027150`

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Replace `/dev/sdX` with your USB device (check with `lsblk`). Boot the PC from the stick and choose **Quelo Disk Utility 1.0-rc1** (or **FAILSAFE**) in the GRUB menu.

Main keys: **Up/Down** navigate, **Left/Right** change value, **Enter** confirm, **ESC** back, **M** main menu, **I** system information, **H** help. Details in [docs/tui-navigation.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/docs/tui-navigation.md).

> **Notes:** an extra USB disk connected at boot may slow boot down (wait, or connect it after boot); without the QUELO-DATA area logs and configuration stay in RAM; `1.0-rc1` is a release candidate.

### License

Quelo Disk Utility (original project) is released under **CC BY-NC 4.0** — © Alberto Frosio (Alby). Third-party software keeps its own licenses: see [LICENSE](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE) and [CREDITS.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md).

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

---
layout: default
title: Quelo Disk Utility
---

# Quelo Disk Utility 1.0-rc1

**Utility per dischi e rete da console: partizionamento, clonazione, backup e ripristino, diagnostica.<br>Live da chiavetta USB, senza desktop.**

[Repository GitHub](https://github.com/alby-quelo/QueloDiskUtility) · [Releases](https://github.com/alby-quelo/QueloDiskUtility/releases) · [README](https://github.com/alby-quelo/QueloDiskUtility/blob/main/README.md) · [Crediti](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md) · [Licenza](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE)

---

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

La ISO `quelodiskutility-1.0-rc1.iso` è nella pagina [Releases](https://github.com/alby-quelo/QueloDiskUtility/releases).

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Sostituire `/dev/sdX` con il dispositivo della chiavetta (`lsblk` per verificare). Avviare il PC dalla chiavetta e scegliere **Quelo Disk Utility 1.0-rc1** (o **FAILSAFE**) nel menu GRUB.

Tasti principali: **Su/Giù** naviga, **Sinistra/Destra** cambia valore, **Invio** conferma, **ESC** indietro, **M** menu principale, **I** informazioni di sistema, **H** help. Dettagli in [docs/tui-navigation.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/docs/tui-navigation.md).

### Screenshot

| Menu principale | Rete e mail | Dischi |
|---|---|---|
| ![Menu principale](images/4-menu_principale.png) | ![Rete e mail](images/5-configura_network.png) | ![Dischi](images/6-lista_dischi.png) |
| **Backup** | **Restore** | **Clone disco** |
| ![Backup](images/7-backup.png) | ![Restore](images/8-restore.png) | ![Clone disco](images/9-clone-scelta_iniziale.png) |
| **Partiziona dischi** | **Help** | **About / crediti** |
| ![Partiziona dischi](images/10b-partiziona-dischi-disco.png) | ![Help](images/14-HELP.png) | ![Quelo Connection](images/13-quelo-connection.png) |

Tutti gli screenshot sono in [docs/images/](https://github.com/alby-quelo/QueloDiskUtility/tree/main/docs/images).

### Licenza

Quelo Disk Utility (progetto originale) è distribuito con **CC BY-NC 4.0** — © Alberto Frosio (Alby). Il software di terze parti segue le proprie licenze: vedi [LICENSE](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE) e [CREDITS.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md).

---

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

The `quelodiskutility-1.0-rc1.iso` image is on the [Releases](https://github.com/alby-quelo/QueloDiskUtility/releases) page.

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Replace `/dev/sdX` with your USB device (check with `lsblk`). Boot the PC from the stick and choose **Quelo Disk Utility 1.0-rc1** (or **FAILSAFE**) in the GRUB menu.

Main keys: **Up/Down** navigate, **Left/Right** change value, **Enter** confirm, **ESC** back, **M** main menu, **I** system information, **H** help. Details in [docs/tui-navigation.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/docs/tui-navigation.md).

### License

Quelo Disk Utility (original project) is released under **CC BY-NC 4.0** — © Alberto Frosio (Alby). Third-party software keeps its own licenses: see [LICENSE](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE) and [CREDITS.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md).

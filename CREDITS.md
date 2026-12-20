# Credits — Quelo Disk Utility 1.0-rc1

Questo progetto comprende il software originale **Quelo Disk Utility** e software di terze parti.
Le licenze del software di terze parti sono quelle dei rispettivi autori/upstream; i testi delle licenze
incluse nel repository sono indicati qui sotto.

> **Segnalazione di errori in crediti e licenze:** se per errore manca una citazione o una licenza è riportata in modo errato, segnalalo aprendo una [Issue](https://github.com/alby-quelo/QueloDiskUtility/issues): si provvederà a correggere o integrare.

## Progetto originale — Quelo Disk Utility

- **Autore / Copyright:** Alberto Frosio (Alby)
- **Licenza:** Creative Commons Attribution-NonCommercial 4.0 International (CC BY-NC 4.0) — vedi [LICENSE](LICENSE)
- **Componenti originali:** menu, interfaccia TUI, script, motori (partizioni, clonazione, backup e ripristino),
  documentazione e branding.

## Ringraziamenti

**CORRADO GUZZANTI** — creatore del personaggio "Quelo", che ha ispirato il nome e il logo di questa distribuzione.

## Software di terze parti (oltre al nucleo Debian)

Formato: NOME — uso in Quelo Disk Utility

- **Debian GNU/Linux (trixie)** — sistema operativo di base, kernel, systemd, live-boot/live-config —
  <https://www.debian.org/>
- **exfat-resize 2.0.1** — allargamento filesystem exFAT (MIT) — Richard Huveneers —
  <https://github.com/huven/exfat-resize> — testo: `SOURCE_CODE/live-build/config/includes.chroot/usr/local/sbin/exfat-resize.LICENSE`
- **fatresize-quelo** — ridimensionamento filesystem FAT (GPLv3), fork modificato di fatresize 1.0.4 di
  Anton D. Kachalov — <https://github.com/ya-mouse/fatresize> — testo:
  `SOURCE_CODE/live-build/config/includes.chroot/usr/local/sbin/fatresize-quelo.LICENSE`
- **Quelo Connect (nossh-agent)** — assistenza remota in uscita — Alberto Frosio — licenza d'uso libera
  non commerciale — testo: `SOURCE_CODE/live-build/config/includes.chroot/usr/local/bin/nossh-agent.LICENSE`

**Strumenti dischi, filesystem, backup (pacchetti Debian):** parted, gdisk, fdisk, testdisk,
e2fsprogs, ntfs-3g, dosfstools, exfatprogs, btrfs-progs, xfsprogs, lvm2, mdadm, cryptsetup, dislocker,
chntpw, rsync, restic, partclone, partimage, gddrescue, nwipe, zerofree, smartmontools, nvme-cli, hdparm, ...

**Rete e connettività:** NetworkManager, ModemManager, wpa_supplicant, usb_modeswitch, ppp, nftables, msmtp, OpenSSH.

**Firmware hardware (pacchetti Debian firmware-* e microcode):** Intel, AMD, Broadcom, Realtek, Qualcomm/Atheros,
MediaTek, ... I blob Broadcom b43/b43legacy sono scaricati in build dai pacchetti Debian `firmware-b43*-installer`.

**Interfaccia:** Python 3, Pillow (`python3-pil`), pyte — <https://www.python.org/> — <https://python-pillow.org/>

**Boot e ISO:** GRUB, ISOLINUX, xorriso, Debian live-build — <https://www.gnu.org/software/grub/>

Gli elenchi completi dei pacchetti sono in `/usr/share/doc` (file copyright di ogni pacchetto) sul sistema live.

## Licenze — riepilogo

- **Sistema operativo (Debian):** Quelo Disk Utility è basato su Debian GNU/Linux (trixie). Il sistema operativo e i
  pacchetti seguono le Debian Free Software Guidelines (DFSG); la licenza di ciascun pacchetto è in
  `/usr/share/doc/<pacchetto>/copyright`. <https://www.debian.org/social_contract>
- **Software di terze parti:** exfat-resize → MIT; fatresize-quelo → GPLv3; nossh-agent (Quelo Connect) → licenza
  d'uso non commerciale; pacchetti Debian → licenze varie (GPL, LGPL, BSD, MIT, Apache, Artistic...);
  firmware e microcode → licenze dei produttori (sezione non-free-firmware / contrib di Debian).
- **Quelo Disk Utility — progetto originale:** Creative Commons Attribution-NonCommercial 4.0 International
  (CC BY-NC 4.0) — <https://creativecommons.org/licenses/by-nc/4.0/>. Consentito: uso, modifica e condivisione
  con attribuzione. Non consentito: uso commerciale senza autorizzazione.
  Copyright progetto Quelo Disk Utility — Alberto Frosio (Alby).

---

## English

This project includes the original **Quelo Disk Utility** software and third-party software. Third-party
licenses belong to their respective authors/upstream; license texts included in the repository are listed below.

- **Original project — Quelo Disk Utility:** menus, TUI, scripts, engines (partitioning, cloning, backup and
  restore), documentation and branding. Copyright Alberto Frosio (Alby). Licensed under Creative Commons
  Attribution-NonCommercial 4.0 International (CC BY-NC 4.0) — see [LICENSE](LICENSE).
- **Acknowledgement:** CORRADO GUZZANTI, creator of the "Quelo" character that inspired the name and logo.
- **Reporting errors in credits and licenses:** if a citation is missing or a license is incorrectly reported by mistake, please report it by opening an [Issue](https://github.com/alby-quelo/QueloDiskUtility/issues): it will be corrected or added.
- **Third-party software (beyond the Debian core):**
  - Debian GNU/Linux (trixie) — base operating system, kernel, systemd, live-boot/live-config — <https://www.debian.org/>
  - exfat-resize 2.0.1 — exFAT filesystem growth (MIT) — Richard Huveneers — <https://github.com/huven/exfat-resize>
  - fatresize-quelo — FAT filesystem resize (GPLv3), patched fork of fatresize 1.0.4 by Anton D. Kachalov — <https://github.com/ya-mouse/fatresize>
  - Quelo Connect (nossh-agent) — outbound remote assistance — Alberto Frosio — free non-commercial use license
  - Disk, filesystem and backup tools (Debian packages): parted, gdisk, fdisk, testdisk, e2fsprogs,
    ntfs-3g, dosfstools, exfatprogs, btrfs-progs, xfsprogs, lvm2, mdadm, cryptsetup, dislocker, chntpw, rsync,
    restic, partclone, partimage, gddrescue, nwipe, zerofree, smartmontools, nvme-cli, hdparm, ...
  - Network and connectivity: NetworkManager, ModemManager, wpa_supplicant, usb_modeswitch, ppp, nftables, msmtp, OpenSSH.
  - Hardware firmware (Debian firmware-* packages and microcode): Intel, AMD, Broadcom, Realtek,
    Qualcomm/Atheros, MediaTek, ... Broadcom b43/b43legacy blobs are downloaded at build time by the Debian
    packages firmware-b43*-installer.
  - Interface: Python 3, Pillow (python3-pil), pyte — <https://www.python.org/> — <https://python-pillow.org/>
  - Boot and ISO: GRUB, ISOLINUX, xorriso, Debian live-build — <https://www.gnu.org/software/grub/>
- Full package lists are in `/usr/share/doc` (each package copyright file) on the live system.
- **Licenses:** Debian OS and packages follow the Debian Free Software Guidelines (DFSG); each package license is
  in `/usr/share/doc/<package>/copyright` — <https://www.debian.org/social_contract>. Third-party licenses:
  exfat-resize → MIT; fatresize-quelo → GPLv3; nossh-agent (Quelo Connect) → non-commercial use license;
  Debian packages → various licenses (GPL, LGPL, BSD, MIT, Apache, Artistic...); firmware and microcode → vendor
  licenses. Original Quelo Disk Utility project: CC BY-NC 4.0 — <https://creativecommons.org/licenses/by-nc/4.0/>.
  Allowed: use, modification and sharing with attribution. Not allowed: commercial use without authorization.
  Quelo Disk Utility project Copyright — Alberto Frosio (Alby).

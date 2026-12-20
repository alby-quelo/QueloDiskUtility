---
layout: default
title: Firmware inclusi
---

# Firmware inclusi

[← Torna a Quelo Disk Utility](https://alby-quelo.github.io/QueloDiskUtility/)

Quelo Disk Utility include **tutti i firmware possibili per l'hardware** disponibili nei repository Debian: Wi-Fi, rete ethernet, storage/HBA, connettività e microcode CPU. I firmware grafici/GPU sono esclusi di proposito: la distro non ha desktop (solo framebuffer e logo).

## Italiano

### Microcode CPU

`intel-microcode`, `amd64-microcode`

### Wi-Fi e wireless

`firmware-linux-free`, `wireless-regdb`, `firmware-atheros`, `firmware-ath9k-htc`, `firmware-carl9170`, `firmware-brcm80211`, `firmware-iwlwifi`, `firmware-ipw2x00`, `firmware-libertas`, `firmware-zd1211`, `firmware-ti-connectivity`, `firmware-mediatek`, `firmware-realtek`, `b43-fwcutter`, `firmware-b43-installer`, `firmware-b43legacy-installer`

I blob Broadcom b43/b43legacy sono scaricati in fase di build dai pacchetti Debian `firmware-b43-installer` e `firmware-b43legacy-installer` e restano inclusi nella ISO.

### Ethernet / NIC

`firmware-bnx2`, `firmware-bnx2x`, `firmware-cavium`, `firmware-myricom`, `firmware-netronome`, `firmware-netxen`, `firmware-marvell-prestera`

### Storage / HBA (IDE, PATA, SATA, SAS, SCSI, USB)

`firmware-linux-free`, `firmware-qlogic`, `firmware-bnx2`, `firmware-bnx2x`, `firmware-misc-nonfree`, `firmware-intel-misc`

Alcuni pacchetti (`firmware-linux-free`, `firmware-bnx2`, `firmware-bnx2x`) compaiono in più liste per chiarezza, ma vengono installati una sola volta.

### Esclusi di proposito (video/GPU)

`firmware-linux`, `firmware-linux-nonfree`, `firmware-amd-graphics`, `firmware-intel-graphics`, `firmware-nvidia-graphics`, `firmware-nvidia-gsp`, `firmware-nvidia-tesla-535-gsp`, `firmware-ast`, `firmware-qcom-media`, `firmware-samsung`, `firmware-ivtv`, `firmware-siano`

Motivo: la distro non ha desktop (solo framebuffer + logo); i firmware grafici/GPU non sono necessari.

Fonte: [00-kernel.list.chroot](https://github.com/alby-quelo/QueloDiskUtility/blob/main/SOURCE_CODE/live-build/config/package-lists/00-kernel.list.chroot), [10-network-firmware.list.chroot](https://github.com/alby-quelo/QueloDiskUtility/blob/main/SOURCE_CODE/live-build/config/package-lists/10-network-firmware.list.chroot), [20-storage-firmware.list.chroot](https://github.com/alby-quelo/QueloDiskUtility/blob/main/SOURCE_CODE/live-build/config/package-lists/20-storage-firmware.list.chroot), [99-EXCLUDED-VIDEO.txt](https://github.com/alby-quelo/QueloDiskUtility/blob/main/SOURCE_CODE/live-build/config/package-lists/99-EXCLUDED-VIDEO.txt).

---

## English

### CPU microcode

`intel-microcode`, `amd64-microcode`

### Wi-Fi and wireless

`firmware-linux-free`, `wireless-regdb`, `firmware-atheros`, `firmware-ath9k-htc`, `firmware-carl9170`, `firmware-brcm80211`, `firmware-iwlwifi`, `firmware-ipw2x00`, `firmware-libertas`, `firmware-zd1211`, `firmware-ti-connectivity`, `firmware-mediatek`, `firmware-realtek`, `b43-fwcutter`, `firmware-b43-installer`, `firmware-b43legacy-installer`

Broadcom b43/b43legacy blobs are downloaded at build time by the Debian packages `firmware-b43-installer` and `firmware-b43legacy-installer` and remain included in the ISO.

### Ethernet / NIC

`firmware-bnx2`, `firmware-bnx2x`, `firmware-cavium`, `firmware-myricom`, `firmware-netronome`, `firmware-netxen`, `firmware-marvell-prestera`

### Storage / HBA (IDE, PATA, SATA, SAS, SCSI, USB)

`firmware-linux-free`, `firmware-qlogic`, `firmware-bnx2`, `firmware-bnx2x`, `firmware-misc-nonfree`, `firmware-intel-misc`

Some packages (`firmware-linux-free`, `firmware-bnx2`, `firmware-bnx2x`) appear in more than one list for clarity, but are installed only once.

### Intentionally excluded (video/GPU)

`firmware-linux`, `firmware-linux-nonfree`, `firmware-amd-graphics`, `firmware-intel-graphics`, `firmware-nvidia-graphics`, `firmware-nvidia-gsp`, `firmware-nvidia-tesla-535-gsp`, `firmware-ast`, `firmware-qcom-media`, `firmware-samsung`, `firmware-ivtv`, `firmware-siano`

Reason: the distro has no desktop (framebuffer + logo only); graphics/GPU firmware is not needed.

Source: see the package-list files linked in the Italian section above.

---
layout: default
title: "1. Primo avvio"
---

{% include manuale-nav.html %}

# 1. Primo avvio

<div class="q-lang-panel" data-lang-panel="it" lang="it" markdown="1">
## Italiano

### Requisiti minimi

- Un computer che si accenda (PC **x86-64**, avvio **UEFI** o **BIOS legacy**).
- **1 GB di RAM**.
- Una chiavetta USB (ISO ~776 MB; almeno 2 GB consigliati).

### Creare la chiavetta USB

Scrivere la ISO sulla chiavetta (tutti i dati sulla chiavetta vengono cancellati):

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Sostituire `/dev/sdX` con il dispositivo della chiavetta (`lsblk` per verificare). In alternativa si può usare **[balenaEtcher](https://etcher.io/) (testato)** o un software simile.

### Avvio

Inserire la chiavetta e avviare il PC. GRUB eseguirà con timeout di 3 secondi; scegliere **Quelo Disk Utility 1.0-rc1** (oppure **FAILSAFE** in caso di problemi di avvio).

<figure class="q-shot">
  <a href="../images/1-scelta_lingua_avvio.png"><img src="../images/1-scelta_lingua_avvio.png" alt="Scelta lingua all'avvio" loading="lazy"></a>
  <figcaption>Scelta lingua all'avvio / Language selection at boot</figcaption>
</figure>

Alla prima schermata scegliere la lingua e confermare con Invio.

### Area dati QUELO-DATA

Al primo avvio la TUI propone di creare sulla chiavetta l'area **QUELO-DATA** (partizione per log e configurazione).

<figure class="q-shot">
  <a href="../images/2-scelta_creazione_exfat.png"><img src="../images/2-scelta_creazione_exfat.png" alt="Creazione area QUELO-DATA" loading="lazy"></a>
  <figcaption>Creazione area QUELO-DATA / QUELO-DATA area creation</figcaption>
</figure>

Scegliere **[1] CREATE QUELO-DATA partition** (consigliato). Con **[2] SKIP** i log e le configurazioni restano solo in RAM e si perdono al riavvio.

<figure class="q-shot">
  <a href="../images/3-esito_creazione_exfat.png"><img src="../images/3-esito_creazione_exfat.png" alt="Esito creazione QUELO-DATA" loading="lazy"></a>
  <figcaption>Esito creazione area dati / Data area creation result</figcaption>
</figure>

L'area QUELO-DATA contiene `logs/` e `config/`; da quel momento la TUI prosegue verso il menu principale.
</div>

<div class="q-lang-panel" data-lang-panel="en" lang="en" hidden markdown="1">
## English

### Minimum requirements

- A computer that turns on (an **x86-64** PC, **UEFI** or **legacy BIOS** boot).
- **1 GB of RAM**.
- A USB stick (ISO ~776 MB; 2 GB or more recommended).

### Creating the USB stick

Write the ISO to the stick (all data on it will be erased):

```bash
sudo dd if=quelodiskutility-1.0-rc1.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Replace `/dev/sdX` with your USB device (check with `lsblk`). Alternatively, **[balenaEtcher](https://etcher.io/) (tested)** or similar software can be used.

### Boot

Insert the stick and boot the PC. GRUB will run with a 3-second timeout; choose **Quelo Disk Utility 1.0-rc1** (or **FAILSAFE** if you have boot problems).

<figure class="q-shot">
  <a href="../images/1-scelta_lingua_avvio.png"><img src="../images/1-scelta_lingua_avvio.png" alt="Language selection at boot" loading="lazy"></a>
  <figcaption>Scelta lingua all'avvio / Language selection at boot</figcaption>
</figure>

On the first screen choose the language and press Enter.

### QUELO-DATA area

On first boot the TUI offers to create the **QUELO-DATA** area on the stick (partition for logs and configuration).

<figure class="q-shot">
  <a href="../images/2-scelta_creazione_exfat.png"><img src="../images/2-scelta_creazione_exfat.png" alt="QUELO-DATA area creation" loading="lazy"></a>
  <figcaption>Creazione area QUELO-DATA / QUELO-DATA area creation</figcaption>
</figure>

Choose **[1] CREATE QUELO-DATA partition** (recommended). With **[2] SKIP** logs and configuration stay in RAM only and are lost on reboot.

<figure class="q-shot">
  <a href="../images/3-esito_creazione_exfat.png"><img src="../images/3-esito_creazione_exfat.png" alt="QUELO-DATA creation result" loading="lazy"></a>
  <figcaption>Esito creazione area dati / Data area creation result</figcaption>
</figure>

The QUELO-DATA area contains `logs/` and `config/`; the TUI then continues to the main menu.
</div>

<div class="q-pager">
  <a href="{{ '/manuale/' | relative_url }}">[0] Indice manuale</a>
  <a href="{{ '/manuale/02-menu-navigazione.html' | relative_url }}">[2] Menu e navigazione →</a>
</div>

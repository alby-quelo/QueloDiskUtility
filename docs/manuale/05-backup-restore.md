---
layout: default
title: "5. Backup e Restore"
---

{% include manuale-nav.html %}

# 5. Backup e Restore

<div class="q-lang-panel" data-lang-panel="it" lang="it" markdown="1">
## Italiano

### BACKUP

Dal menu principale scegliere `3` **BACKUP**.

<figure class="q-shot">
  <a href="../images/7-backup.png"><img src="../images/7-backup.png" alt="Schermata BACKUP" loading="lazy"></a>
  <figcaption>BACKUP: motore, sorgente, destinazione, controllo, avviso / Backup form</figcaption>
</figure>

Campi principali:

- **ENGINE** — motore di backup (es. rsync, restic, zip; si cambia con Sinistra/Destra)
- **SOURCE** — sorgente da salvare
- **DESTINATION** — destinazione del backup
- **CHECK** — controllo di integrità (per restic rilegge davvero i dati dal disco)
- **MAIL ALERT** — eventuale avviso via email
- **START** — avvia il backup

Con una nuova destinazione si esegue una copia completa; su una copia già presente vengono copiati solo i dati nuovi. Per maggiore velocità è consigliato un supporto USB esterno (es. ext4).

### RESTORE

Dal menu principale scegliere `4` **RESTORE**.

<figure class="q-shot">
  <a href="../images/8-restore.png"><img src="../images/8-restore.png" alt="Schermata RESTORE" loading="lazy"></a>
  <figcaption>RESTORE: motore, backup da usare, destinazione, controllo / Restore form</figcaption>
</figure>

Campi principali: **ENGINE** (restic predefinito), **BACKUP TO USE**, **RESTORE TARGET**, **CHECK**, **MAIL ALERT**, **START**. Selezionare il backup e la cartella di destinazione, poi avviare.

> Non interrompere un backup/restore in corso se non necessario e non scollegare i dischi. Le operazioni su disco possono causare perdita di dati: verificare sempre sorgente e destinazione.
</div>

<div class="q-lang-panel" data-lang-panel="en" lang="en" hidden markdown="1">
## English

### BACKUP

From the main menu choose `3` **BACKUP**.

<figure class="q-shot">
  <a href="../images/7-backup.png"><img src="../images/7-backup.png" alt="BACKUP screen" loading="lazy"></a>
  <figcaption>BACKUP: motore, sorgente, destinazione, controllo, avviso / Backup form</figcaption>
</figure>

Main fields:

- **ENGINE** — backup engine (e.g. rsync, restic, zip; change with Left/Right)
- **SOURCE** — source to save
- **DESTINATION** — backup destination
- **CHECK** — integrity check (for restic it really reads data back from the disk)
- **MAIL ALERT** — optional email alert
- **START** — start the backup

With a new destination a full copy is made; on an existing copy only new data is copied. For best speed an external USB drive (e.g. ext4) is recommended.

### RESTORE

From the main menu choose `4` **RESTORE**.

<figure class="q-shot">
  <a href="../images/8-restore.png"><img src="../images/8-restore.png" alt="RESTORE screen" loading="lazy"></a>
  <figcaption>RESTORE: motore, backup da usare, destinazione, controllo / Restore form</figcaption>
</figure>

Main fields: **ENGINE** (restic default), **BACKUP TO USE**, **RESTORE TARGET**, **CHECK**, **MAIL ALERT**, **START**. Select the backup and the target folder, then start.

> Do not interrupt a running backup/restore unless necessary and do not unplug disks. Disk operations can cause data loss: always check source and destination.
</div>

<div class="q-pager">
  <a href="{{ '/manuale/04-dischi.html' | relative_url }}">← [4] Dischi</a>
  <a href="{{ '/manuale/06-clone.html' | relative_url }}">[6] Clona disco →</a>
</div>

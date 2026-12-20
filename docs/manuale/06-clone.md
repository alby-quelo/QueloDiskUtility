---
layout: default
title: "6. Clona disco"
---

{% include manuale-nav.html %}

# 6. Clona disco

<div class="q-lang-panel" data-lang-panel="it" lang="it" markdown="1">
## Italiano

Dal menu principale scegliere `5` **CLONA DISCO**.

<figure class="q-shot">
  <a href="../images/9-clone-scelta_iniziale.png"><img src="../images/9-clone-scelta_iniziale.png" alt="Scelta modalità di clonazione" loading="lazy"></a>
  <figcaption>Scelta modalità: disco→disco, disco→immagine, immagine→disco / Clone mode selection</figcaption>
</figure>

### Disco → disco

<figure class="q-shot">
  <a href="../images/9a-clone-disco-disco.png"><img src="../images/9a-clone-disco-disco.png" alt="Clone disco → disco" loading="lazy"></a>
  <figcaption>Clone disco → disco / Disk-to-disk clone</figcaption>
</figure>

### Disco → immagine

<figure class="q-shot">
  <a href="../images/9b-clone-disco-immagine.png"><img src="../images/9b-clone-disco-immagine.png" alt="Clone disco → immagine" loading="lazy"></a>
  <figcaption>Clone disco → immagine / Disk-to-image clone</figcaption>
</figure>

### Immagine → disco

<figure class="q-shot">
  <a href="../images/9c-clone-immagine-disco.png"><img src="../images/9c-clone-immagine-disco.png" alt="Clone immagine → disco" loading="lazy"></a>
  <figcaption>Clone immagine → disco / Image-to-disk clone</figcaption>
</figure>

Nei moduli si scelgono disco/immagine di origine e destinazione; i campi di testo (es. nome immagine, invio avvisi a) si modificano direttamente: **Su/Giù** cambia campo mantenendo il valore, digitare per scrivere, **Backspace** cancella, **Invio** passa al campo successivo. Per immagine → disco va scelta la cartella dell'immagine creata con il clone (deve contenere anche i dati di partizionamento, es. `sfdisk.dump`), altrimenti il salvataggio viene rifiutato.

> La clonazione **sovrascrive** la destinazione: controllare sempre sorgente e destinazione prima di confermare. Se si preme **ESC** durante un salvataggio, il job viene fermato e i processi figli vengono chiusi; attendere l'esito a schermo senza scollegare i dischi.
</div>

<div class="q-lang-panel" data-lang-panel="en" lang="en" hidden markdown="1">
## English

From the main menu choose `5` **CLONE DISK**.

<figure class="q-shot">
  <a href="../images/9-clone-scelta_iniziale.png"><img src="../images/9-clone-scelta_iniziale.png" alt="Clone mode selection" loading="lazy"></a>
  <figcaption>Scelta modalità: disco→disco, disco→immagine, immagine→disco / Clone mode selection</figcaption>
</figure>

### Disk → disk

<figure class="q-shot">
  <a href="../images/9a-clone-disco-disco.png"><img src="../images/9a-clone-disco-disco.png" alt="Disk-to-disk clone" loading="lazy"></a>
  <figcaption>Clone disco → disco / Disk-to-disk clone</figcaption>
</figure>

### Disk → image

<figure class="q-shot">
  <a href="../images/9b-clone-disco-immagine.png"><img src="../images/9b-clone-disco-immagine.png" alt="Disk-to-image clone" loading="lazy"></a>
  <figcaption>Clone disco → immagine / Disk-to-image clone</figcaption>
</figure>

### Image → disk

<figure class="q-shot">
  <a href="../images/9c-clone-immagine-disco.png"><img src="../images/9c-clone-immagine-disco.png" alt="Image-to-disk clone" loading="lazy"></a>
  <figcaption>Clone immagine → disco / Image-to-disk clone</figcaption>
</figure>

In the forms choose source disk/image and destination; text fields (e.g. image name, alert recipient) are edited inline: **Up/Down** change field keeping the value, type to write, **Backspace** deletes, **Enter** moves to the next field. For image → disk select the image folder created by the clone (it must also contain partitioning data, e.g. `sfdisk.dump`), otherwise saving is refused.

> Cloning **overwrites** the destination: always check source and destination before confirming. If **ESC** is pressed during a save, the job is stopped and child processes are closed; wait for the on-screen result without unplugging disks.
</div>

<div class="q-pager">
  <a href="{{ '/manuale/05-backup-restore.html' | relative_url }}">← [5] Backup e Restore</a>
  <a href="{{ '/manuale/07-partizioni.html' | relative_url }}">[7] Partiziona dischi →</a>
</div>

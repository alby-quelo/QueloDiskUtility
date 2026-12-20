---
layout: default
title: "7. Partiziona dischi"
---

{% include manuale-nav.html %}

# 7. Partiziona dischi

<div class="q-lang-panel" data-lang-panel="it" lang="it" markdown="1">
## Italiano

Dal menu principale scegliere `6` **Partiziona Dischi**.

<figure class="q-shot">
  <a href="../images/10-partiziona-dischi-scelta-disco.png"><img src="../images/10-partiziona-dischi-scelta-disco.png" alt="Scelta del disco da partizionare" loading="lazy"></a>
  <figcaption>Scelta del disco da partizionare / Choose the disk to partition</figcaption>
</figure>

Scegliere con attenzione il disco su cui lavorare (la partizione live della chiavetta non va modificata).

<figure class="q-shot">
  <a href="../images/10b-partiziona-dischi-disco.png"><img src="../images/10b-partiziona-dischi-disco.png" alt="Editor partizioni" loading="lazy"></a>
  <figcaption>Editor partizioni: situazione attuale e risultato dopo le modifiche / Partition editor: current and after view</figcaption>
</figure>

L'editor mostra due viste: **CURRENT** (situazione attuale) e **AFTER** (risultato delle modifiche). Operazioni disponibili:

- `[1] Create partition` — crea una partizione
- `[2] Delete partition` — elimina una partizione
- `[3] Format / label` — formatta/imposta etichetta
- `[4] New table (wipes the disk)` — nuova tabella partizioni (**cancella il disco**)
- `[5] Resize partition` — ridimensiona
- `[6] Move partition` — sposta
- `[A] Apply (writes to disk)` — applica le modifiche al disco
- `[R] Reset (undo changes)` — annulla le modifiche non applicate

Tasti: **Su/Giù** naviga, **Sinistra/Destra** cambia valore/opzione, **Invio** conferma, **TAB** cambia colonna, **ESC** indietro, **M** menu principale.

> **Attenzione:** `Apply` scrive davvero sul disco e `New table` cancella la tabella partizioni. Controllare sempre la vista AFTER prima di applicare e fare backup dei dati importanti.
</div>

<div class="q-lang-panel" data-lang-panel="en" lang="en" hidden markdown="1">
## English

From the main menu choose `6` **Partition disks**.

<figure class="q-shot">
  <a href="../images/10-partiziona-dischi-scelta-disco.png"><img src="../images/10-partiziona-dischi-scelta-disco.png" alt="Choose the disk to partition" loading="lazy"></a>
  <figcaption>Scelta del disco da partizionare / Choose the disk to partition</figcaption>
</figure>

Choose the disk to work on carefully (do not modify the live USB partition).

<figure class="q-shot">
  <a href="../images/10b-partiziona-dischi-disco.png"><img src="../images/10b-partiziona-dischi-disco.png" alt="Partition editor" loading="lazy"></a>
  <figcaption>Editor partizioni: situazione attuale e risultato dopo le modifiche / Partition editor: current and after view</figcaption>
</figure>

The editor shows two views: **CURRENT** (current layout) and **AFTER** (result of changes). Available operations:

- `[1] Create partition` — create a partition
- `[2] Delete partition` — delete a partition
- `[3] Format / label` — format/set label
- `[4] New table (wipes the disk)` — new partition table (**wipes the disk**)
- `[5] Resize partition` — resize
- `[6] Move partition` — move
- `[A] Apply (writes to disk)` — apply changes to disk
- `[R] Reset (undo changes)` — undo unapplied changes

Keys: **Up/Down** navigate, **Left/Right** change value/option, **Enter** confirm, **TAB** switch column, **ESC** back, **M** main menu.

> **Warning:** `Apply` really writes to the disk and `New table` wipes the partition table. Always check the AFTER view before applying and back up important data.
</div>

<div class="q-pager">
  <a href="{{ '/manuale/06-clone.html' | relative_url }}">← [6] Clona disco</a>
  <a href="{{ '/manuale/08-file-manager-shell.html' | relative_url }}">[8] File Manager e Shell →</a>
</div>

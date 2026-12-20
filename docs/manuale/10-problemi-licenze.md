---
layout: default
title: "10. Problemi e licenze"
---

{% include manuale-nav.html %}

# 10. Problemi e licenze

<div class="q-lang-panel" data-lang-panel="it" lang="it" markdown="1">
## Italiano

### QUELO-DATA e log

L'area **QUELO-DATA** sulla chiavetta live contiene `logs/` e `config/`. Se al primo avvio si sceglie **SKIP**, log e configurazioni restano solo in RAM e si perdono al riavvio. Per segnalare un problema è utile allegare il bundle di log da QUELO-DATA, dopo aver rimosso dati sensibili (seriali, MAC, IP, email, password, nomi di file personali).

### Problemi comuni

- **Avvio lento con un secondo disco USB:** se all'avvio è collegato un altro disco USB oltre alla chiavetta live, il boot può rallentare. Attendere: poi parte. Per un avvio più rapido collegare il disco dopo l'avvio.
- **Sessione live:** senza QUELO-DATA log e configurazioni non vengono salvati.
- **Release candidate:** la `1.0-rc1` è una versione candidata alla 1.0; potrebbero esserci limiti e bug ancora da scoprire: se si presentano, segnalateli con una [Issue su GitHub](https://github.com/alby-quelo/QueloDiskUtility/issues).
- **Segnalazioni:** aprire una [Issue su GitHub](https://github.com/alby-quelo/QueloDiskUtility/issues) indicando versione, passi per riprodurre e risultato atteso/ottenuto.

### Disclaimer

> **Uso a proprio rischio e pericolo — nessuna garanzia — scopo didattico-sperimentale.** Quelo Disk Utility è fornito **così com'è**, senza garanzie di alcun tipo. Le operazioni su dischi, partizioni, backup e ripristino possono causare **perdita irreversibile di dati**: l'utente è l'unico responsabile delle proprie azioni. Fare sempre backup dei dati importanti prima di ogni operazione.

### Licenza, crediti e firmware

- **Quelo Disk Utility** (progetto originale): **CC BY-NC 4.0** — © Alberto Frosio (Alby). Vedi [LICENSE](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE).
- **Software di terze parti:** ciascuno con la propria licenza — vedi [CREDITS.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md).
- **Firmware hardware:** la distro include tutti i firmware possibili per l'hardware disponibili nei repository Debian (Wi-Fi, ethernet, storage/HBA, connettività, microcode CPU); elenco completo in [Firmware inclusi](https://alby-quelo.github.io/QueloDiskUtility/firmware.html). I firmware grafici/GPU sono esclusi di proposito (nessun desktop).
- **Errori in crediti/licenze:** se manca una citazione o una licenza è errata, segnalalo con una Issue: si provvederà a correggere o integrare.
</div>

<div class="q-lang-panel" data-lang-panel="en" lang="en" hidden markdown="1">
## English

### QUELO-DATA and logs

The **QUELO-DATA** area on the live USB stick contains `logs/` and `config/`. If **SKIP** is chosen on first boot, logs and configuration stay in RAM only and are lost on reboot. To report a problem, attach the log bundle from QUELO-DATA after removing sensitive data (serials, MAC addresses, IPs, emails, passwords, personal file names).

### Common issues

- **Slow boot with a second USB disk:** if another USB disk is connected at boot in addition to the live stick, boot may be slower. Wait: it will start. For faster boot connect the disk after boot.
- **Live session:** without QUELO-DATA, logs and configuration are not saved.
- **Release candidate:** `1.0-rc1` is a candidate for 1.0; there may be limitations and bugs still to be discovered: if they occur, please report them with a [GitHub Issue](https://github.com/alby-quelo/QueloDiskUtility/issues).
- **Reporting:** open a [GitHub Issue](https://github.com/alby-quelo/QueloDiskUtility/issues) with version, steps to reproduce and expected/actual result.

### Disclaimer

> **Use at your own risk — no warranty — educational and experimental purpose.** Quelo Disk Utility is provided **as is**, without warranties of any kind. Disk, partition, backup and restore operations can cause **irreversible data loss**: the user is solely responsible for their actions. Always back up important data before any operation.

### License, credits and firmware

- **Quelo Disk Utility** (original project): **CC BY-NC 4.0** — © Alberto Frosio (Alby). See [LICENSE](https://github.com/alby-quelo/QueloDiskUtility/blob/main/LICENSE).
- **Third-party software:** each with its own license — see [CREDITS.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/CREDITS.md).
- **Hardware firmware:** the distro includes all available firmware for the hardware from the Debian repositories (Wi-Fi, ethernet, storage/HBA, connectivity, CPU microcode); full list in [Included firmware](https://alby-quelo.github.io/QueloDiskUtility/firmware.html). Graphics/GPU firmware is intentionally excluded (no desktop).
- **Errors in credits/licenses:** if a citation is missing or a license is wrong, please report it with an Issue: it will be corrected or added.
</div>

<div class="q-pager">
  <a href="{{ '/manuale/09-impostazioni-connection.html' | relative_url }}">← [9] Impostazioni, Connection, Help</a>
  <a href="{{ '/manuale/' | relative_url }}">[0] Indice manuale</a>
</div>

---
layout: default
title: Remote client
---

# Remote client

<div class="q-lang-panel" data-lang-panel="it" lang="it" markdown="1">
## Italiano

**Quelo Remote Client** è il client desktop (Python + Tkinter) con cui l'assistente si collega via **SSH** a una macchina **Quelo Disk Utility** e prende in mano la TUI tramite il comando `remote`. **Non fa parte della ISO**: si usa sul PC dell'assistente.

<figure class="q-shot">
  <a href="images/quelo_remote.png"><img src="images/quelo_remote.png" alt="Quelo Remote Client" loading="lazy"></a>
  <figcaption>Quelo Remote Client — GUI lato assistente / assistant-side GUI</figcaption>
</figure>

### Collegamento SSH e raggiungibilità

Quelo Disk Utility può essere raggiunta via **SSH** (sulla distro sono presenti il server SSH e il comando `remote`): funziona in LAN oppure da **reti esterne solo se il sistema è raggiungibile** (IP pubblico, port forwarding, VPN o rete instradata; porte/firewall aperti). La connessione ha **gli stessi limiti di una connessione SSH** e non aggira NAT o firewall. Per i sistemi **non raggiungibili direttamente** si usa **[Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html)**.

### Requisiti e installazione

- Linux desktop con sessione grafica (X11/Wayland), Python ≥ 3.6, Tkinter/Tk ≥ 8.6
- OpenSSH client (`ssh`, `ssh-keygen`), `bash`, `coreutils`, `grep`
- **kitty fortemente consigliato**: senza kitty (ripiego su xterm) si vede solo la TUI testuale, senza framebuffer/immagine di sfondo
- Nessun root né `pip` richiesti

I comandi di verifica delle dipendenze, l'installazione per tutte le famiglie Linux (apt, dnf/yum, pacman, zypper, apk, slackpkg, emerge, xbps, immutable, NixOS), l'installazione del client e l'uso completo sono nel **[README del remote client](https://github.com/alby-quelo/QueloDiskUtility/blob/main/remote-client/README.md)**.

La GUI è **testata su Debian GNU/Linux trixie**; per le altre distribuzioni/sistemi le istruzioni sono fornite ma la verifica spetta a chi li usa.

</div>

<div class="q-lang-panel" data-lang-panel="en" lang="en" hidden markdown="1">
## English

**Quelo Remote Client** is the desktop client (Python + Tkinter) used by the assistant to connect via **SSH** to a **Quelo Disk Utility** machine and take over the TUI through the `remote` command. **It is not part of the ISO**: it runs on the assistant's PC.

<figure class="q-shot">
  <a href="images/quelo_remote.png"><img src="images/quelo_remote.png" alt="Quelo Remote Client" loading="lazy"></a>
  <figcaption>Quelo Remote Client — GUI lato assistente / assistant-side GUI</figcaption>
</figure>

### SSH connection and reachability

Quelo Disk Utility can be reached over **SSH** (the distro includes the SSH server and the `remote` command): it works on a LAN, or from **external networks only if the system is reachable** (public IP, port forwarding, VPN or routed network; firewall/ports open). The connection has **the same limits as an SSH connection** and does not bypass NAT or firewalls. For systems **not directly reachable**, use **[Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html)**.

### Requirements and installation

- Linux desktop with a graphical session (X11/Wayland), Python ≥ 3.6, Tkinter/Tk ≥ 8.6
- OpenSSH client (`ssh`, `ssh-keygen`), `bash`, `coreutils`, `grep`
- **kitty strongly recommended**: without kitty (xterm fallback) only the text TUI is shown, without the framebuffer/background image
- No root or `pip` required

Dependency check commands, installation for all Linux distributions (apt, dnf/yum, pacman, zypper, apk, slackpkg, emerge, xbps, immutable, NixOS), client installation and full usage are in the **[remote client README](https://github.com/alby-quelo/QueloDiskUtility/blob/main/remote-client/README.md)**.

The GUI is **tested on Debian GNU/Linux trixie**; for other distributions/systems the instructions are provided but verification is up to their users.

</div>

<div class="q-pager">
  <a href="{{ '/' | relative_url }}">[M] Home</a>
  <a href="https://github.com/alby-quelo/QueloDiskUtility/blob/main/remote-client/README.md">[ Remote client README → ]</a>
</div>

---
layout: default
title: Quelo Connection DU
---

# Quelo Connection DU

<div class="q-lang-panel" data-lang-panel="it" lang="it" markdown="1">
## Italiano

**Quelo Connection DU** permette di usare la TUI di **Quelo Disk Utility** dal browser attraverso un **ponte in uscita**: la macchina Quelo Disk Utility si collega al server ponte senza bisogno di IP pubblico o port forwarding, e l'utente apre la TUI in una pagina web via HTTPS. È l'alternativa al **Remote client** per i sistemi **non raggiungibili direttamente via SSH**.

### Come funziona

- **Quelo Disk Utility** (agente) si connette in uscita al ponte sulla porta **4444**.
- Il **motore ponte** `nossh-server-qdu` (Go) gestisce agenti, inviti e API admin.
- Il **pannello web** PHP gestisce inviti, approvazione agenti e apertura della TUI nel browser (WebSocket + `ntwebterm`/xterm.js).
- **Porte:** `4444/tcp` pubblica (agenti), `7001/tcp` solo interna (non esporre), `8082/tcp` solo `127.0.0.1` (API/WebSocket), `443/tcp` (80) per il pannello HTTPS.

### Requisiti e installazione

- **Server ponte (VPS):** Linux amd64/arm64, systemd, 512 MB RAM sufficienti per pochi agenti, Apache2 con `ssl`, `rewrite`, `proxy`, `proxy_http`, `proxy_wstunnel`, `php`, PHP 8.1+ con `curl`, `json`, `mbstring`, `openssl`, `session`, `msmtp`/`sendmail`, OpenSSH client, `nossh`, Go 1.22+ solo per compilare, dominio con HTTPS.
- **Quelo Disk Utility:** live con attivazione QDU (SETTING `[Q]` / Quelo Connection) e uscita Internet verso la porta 4444.
- **Utente:** solo browser moderno via HTTPS, nessuna installazione.

Il **README completo** con verifica dipendenze, installazione passo-passo sul server (motore, `nossh`, pannello web, Apache/WebSocket, posta), uso e risoluzione problemi è in **[quelo-connection-du/README.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/quelo-connection-du/README.md)**.

### Testato su

VPS KVM x86-64, **Debian GNU/Linux 13 (trixie)**, kernel 6.12.73+deb13-amd64, 4 vCPU AMD EPYC-Milan, 3,8 GiB RAM; **Apache 2.4.72** (moduli proxy/proxy_http/proxy_wstunnel/rewrite/ssl/php), **PHP 8.4.29** (curl, json, mbstring, openssl, session), OpenSSH 10.0p2, msmtp 1.8.28. Altre distribuzioni/sistemi vanno verificati da chi li usa.

> ⚠️ **Sicurezza:** aprire nel firewall solo **4444** (agenti) e **443/80** (pannello); **7001** e **8082** non vanno mai esposte. Usare sempre HTTPS e token robusti; non condividere né committare `config.php`, `server.yaml` o `auth.json`.

</div>

<div class="q-lang-panel" data-lang-panel="en" lang="en" hidden markdown="1">
## English

**Quelo Connection DU** lets you use the **Quelo Disk Utility** TUI from a browser through an **outbound bridge**: the Quelo Disk Utility machine connects to the bridge server without a public IP or port forwarding, and the user opens the TUI on a web page over HTTPS. It is the alternative to the **Remote client** for systems **not directly reachable via SSH**.

### How it works

- **Quelo Disk Utility** (agent) connects outbound to the bridge on port **4444**.
- The **bridge engine** `nossh-server-qdu` (Go) manages agents, invites and the admin API.
- The **PHP web panel** manages invites, agent approval and opening the TUI in the browser (WebSocket + `ntwebterm`/xterm.js).
- **Ports:** `4444/tcp` public (agents), `7001/tcp` internal only (do not expose), `8082/tcp` `127.0.0.1` only (API/WebSocket), `443/tcp` (80) for the HTTPS panel.

### Requirements and installation

- **Bridge server (VPS):** Linux amd64/arm64, systemd, 512 MB RAM enough for a few agents, Apache2 with `ssl`, `rewrite`, `proxy`, `proxy_http`, `proxy_wstunnel`, `php`, PHP 8.1+ with `curl`, `json`, `mbstring`, `openssl`, `session`, `msmtp`/`sendmail`, OpenSSH client, `nossh`, Go 1.22+ only to build, domain with HTTPS.
- **Quelo Disk Utility:** live with QDU activation (SETTING `[Q]` / Quelo Connection) and outbound Internet to port 4444.
- **User:** modern browser over HTTPS only, no installation.

The **full README** with dependency checks, step-by-step server installation (engine, `nossh`, web panel, Apache/WebSocket, mail), usage and troubleshooting is in **[quelo-connection-du/README.md](https://github.com/alby-quelo/QueloDiskUtility/blob/main/quelo-connection-du/README.md)**.

### Tested on

KVM VPS x86-64, **Debian GNU/Linux 13 (trixie)**, kernel 6.12.73+deb13-amd64, 4 vCPU AMD EPYC-Milan, 3.8 GiB RAM; **Apache 2.4.72** (proxy/proxy_http/proxy_wstunnel/rewrite/ssl/php modules), **PHP 8.4.29** (curl, json, mbstring, openssl, session), OpenSSH 10.0p2, msmtp 1.8.28. Other distributions/systems must be verified by their users.

> ⚠️ **Security:** open in the firewall only **4444** (agents) and **443/80** (panel); **7001** and **8082** must never be exposed. Always use HTTPS and strong tokens; do not share or commit `config.php`, `server.yaml` or `auth.json`.

</div>

<a id="screenshots"></a>
## Screenshot

<div class="gallery">
  <figure><a href="images/connection-invito.png"><img src="images/connection-invito.png" alt="Invito QDU" loading="lazy"></a><figcaption>Invito / Invite</figcaption></figure>
  <figure><a href="images/connection-approva.png"><img src="images/connection-approva.png" alt="Approvazione agente QDU" loading="lazy"></a><figcaption>Approvazione agente / Agent approval</figcaption></figure>
  <figure><a href="images/connection-approvato.png"><img src="images/connection-approvato.png" alt="Agente approvato" loading="lazy"></a><figcaption>Agente approvato / Agent approved</figcaption></figure>
  <figure><a href="images/connection-connesso.png"><img src="images/connection-connesso.png" alt="TUI connessa nel browser" loading="lazy"></a><figcaption>TUI connessa nel browser / TUI connected in the browser</figcaption></figure>
</div>

<div class="q-pager">
  <a href="{{ '/' | relative_url }}">[M] Home</a>
  <a href="https://github.com/alby-quelo/QueloDiskUtility/blob/main/quelo-connection-du/README.md">[ Quelo Connection DU README → ]</a>
</div>

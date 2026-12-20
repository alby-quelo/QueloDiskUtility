# Quelo Connection DU

[Italiano](#italiano) · [English](#english) · [Pagina Quelo Connection DU](https://alby-quelo.github.io/QueloDiskUtility/quelo-connection-du.html) · [Repository](https://github.com/alby-quelo/QueloDiskUtility)

**Ponte in uscita con TUI nel browser per Quelo Disk Utility.** Permette di raggiungere macchine **senza IP pubblico e senza port forwarding** tramite un server ponte: l'agente si collega in uscita, il pannello web apre la TUI nel browser. È l'alternativa a Remote client per i sistemi **non raggiungibili direttamente via SSH**.

<a id="italiano"></a>
## Italiano

### Cos'è e come funziona

Quelo Connection DU collega tre componenti:

```
[Quelo Disk Utility / agente] --uscita:4444--> [Server ponte] <--HTTPS/WebSocket-- [Browser]
```

1. **Quelo Disk Utility** (lato macchina remota) si collega **in uscita** al ponte sulla porta **4444**; non servono IP pubblico né port forwarding.
2. Il **motore ponte** `nossh-server-qdu` (Go) gestisce agenti, inviti e API admin.
3. Il **pannello web** PHP (`web/`) permette di creare inviti, approvare gli agenti e aprire la **TUI nel browser** (WebSocket + `ntwebterm`/xterm.js con asset locali).
4. L'**utente** usa solo un browser moderno via **HTTPS**: nessuna installazione sul proprio PC.

Rispetto al **Remote client** (che richiede una connessione SSH raggiungibile in ingresso): QDU è pensato per i sistemi dietro NAT o senza IP pubblico. Per il collegamento SSH diretto, quando il sistema è raggiungibile, si usa invece il Remote client.

### Porte

| Porta | Uso | Esposizione |
|---|---|---|
| **4444/tcp** | Agenti Quelo Disk Utility (in uscita verso il ponte) | **pubblica** (firewall aperto) |
| **7001/tcp** | Client interno usato dal pannello/terminale web | **solo locale**: NON aprire nel firewall |
| **8082/tcp** | API admin + WebSocket del ponte QDU | **solo 127.0.0.1**: NON esporre |
| **443/tcp** (80) | Pannello web HTTPS (Apache) | pubblica (HTTPS) |

> ⚠️ **Attenzione:** nella versione testata il motore risultava in ascolto sulla 7001 su tutte le interfacce (`*:7001`). Nel firewall va aperta **solo la 4444** (più 443/80 per il pannello); **7001 e 8082 non vanno mai esposte** su Internet.

### Requisiti minimi

**Server ponte (VPS con IP pubblico o raggiungibile)**
- Linux **amd64/arm64** (testato su x86-64), systemd consigliato, root/sudo
- RAM: **512 MB** sufficienti per pochi agenti (testato con 3,8 GiB); spazio disco sufficiente per log/dati
- **Apache2** con moduli `ssl`, `rewrite`, `proxy`, `proxy_http`, `proxy_wstunnel`, `php`
- **PHP 8.1+** con estensioni `curl`, `json`, `mbstring`, `openssl`, `session` (testato PHP 8.4.29)
- **msmtp** o `sendmail` funzionante per l'invio del codice di conferma via email (testato msmtp 1.8.28)
- **OpenSSH client** (`ssh`, `ssh-keygen`) e **`nossh`** in `/usr/local/bin/nossh` (serve al terminale web)
- **Go 1.22+** solo per compilare `nossh-server-qdu` (e `nossh` da `SOURCE_CODE/`); non serve a runtime
- Nome dominio + certificato **HTTPS** valido; porta 4444 raggiungibile dall'esterno

**Quelo Disk Utility (macchina da assistere)**
- Quelo Disk Utility live con funzione di attivazione QDU (SETTING `[Q]` / Quelo Connection)
- Connessione Internet in uscita verso il ponte sulla porta **4444**
- Nessun port forwarding né IP pubblico richiesti

**Browser dell'utente**
- Browser moderno con supporto WebAssembly e WebGL/WebGPU/Canvas2D (per `ntwebterm`/xterm.js), connessione HTTPS al pannello; nessuna installazione.

### Verificare le dipendenze (sul server ponte)

```bash
php -v; php -m | grep -iE '^(curl|json|mbstring|openssl|session)$'
PATH="$PATH:/usr/sbin" apache2 -v 2>&1 | head -2
PATH="$PATH:/usr/sbin" apache2ctl -M 2>/dev/null | grep -iE 'ssl|rewrite|proxy|proxy_http|proxy_wstunnel|php'
for t in ssh ssh-keygen nossh msmtp openssl curl; do command -v "$t" >/dev/null || echo "MANCA: $t"; done
go version 2>/dev/null || echo 'go assente (serve solo per compilare)'
sudo ss -lntp | grep -E ':(4444|7001|8082|80|443)\b' || true
```

### Installazione sul server ponte

#### 1. Firewall e HTTPS

Aprire nel firewall del VPS **solo**: `443/tcp` e `80/tcp` (redirect/HTTPS) per il pannello, `4444/tcp` per gli agenti. **Non aprire** `7001` e `8082`.
Predisporre un dominio con HTTPS valido (es. Let's Encrypt) e un VirtualHost Apache per il pannello.

#### 2. Motore `nossh-server-qdu`

Dalla cartella `quelo-connection-du/engine` (serve Go 1.22+ per la compilazione; in alternativa copiare un binario già compilato per la propria architettura):

```bash
CGO_ENABLED=0 go build -trimpath -ldflags '-s -w' -o nossh-server-qdu .
sudo install -m 0755 nossh-server-qdu /usr/local/bin/nossh-server-qdu
sudo mkdir -p /etc/nossh-qdu
sudo install -m 0600 deploy/server.yaml.example /etc/nossh-qdu/server.yaml
```

Modificare `/etc/nossh-qdu/server.yaml` (segnaposto da sostituire):

```yaml
listen_addr: 0.0.0.0
agent_port: 4444
client_port: 7001
admin_port: 8082
admin_token: "GENERA_CON_openssl_rand_hex_32"
install_token: ""
enroll_ttl_minutes: 1440
data_dir: /var/lib/nossh-qdu
```

Generare il token con `openssl rand -hex 32` e usare lo **stesso valore** in `qdu_admin_token` del pannello. Installare il servizio:

```bash
sudo install -m 0644 deploy/nossh-server-qdu.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now nossh-server-qdu
sudo systemctl status nossh-server-qdu --no-pager
```

Controlli:

```bash
sudo ss -lntp | grep -E ':(4444|7001|8082)\b'
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8082/api/qdu/agents   # atteso 401
curl -s -H 'Authorization: Bearer IL_TUO_ADMIN_TOKEN' http://127.0.0.1:8082/api/qdu/agents  # atteso []
```

#### 3. Client `nossh` sul ponte

Il terminale web del pannello usa il comando `nossh` presente nel PATH:

```bash
sudo install -m 0755 bin/nossh /usr/local/bin/nossh   # binario linux amd64 fornito
nossh -h 2>&1 | head -2
```

Su altre architetture ricompilare `nossh` dai sorgenti in `SOURCE_CODE/` (Go 1.22+):

```bash
cd SOURCE_CODE && make build && sudo install -m 0755 bin/nossh /usr/local/bin/nossh
```

Installare anche OpenSSH client (`ssh`, `ssh-keygen`) se mancante.

#### 4. Pannello web PHP

Copiare il contenuto di `web/` sul server, in una cartella sotto il DocumentRoot (es. `/var/www/TUO-SITO/CARTELLA/`):

```bash
sudo mkdir -p /var/www/TUO-SITO/CARTELLA
sudo cp -r web/. /var/www/TUO-SITO/CARTELLA/
```

Permessi (adattare `UTENTE` e `www-data`):

```bash
sudo chown -R UTENTE:www-data /var/www/TUO-SITO/CARTELLA
sudo find /var/www/TUO-SITO/CARTELLA -type d -exec chmod 2750 {} \;
sudo find /var/www/TUO-SITO/CARTELLA -type f -exec chmod 640 {} \;
sudo chmod 2770 /var/www/TUO-SITO/CARTELLA/logs
sudo chmod 2770 /var/www/TUO-SITO/CARTELLA/queloconnection-qdu/auth/data
```

Creare `config.php` da `config.example.php` e impostare i segnaposto:

```php
'qdu_api_url' => 'http://127.0.0.1:8082',
'qdu_admin_token' => 'STESSO_TOKEN_DI_server.yaml',
'base_path' => '/CARTELLA',
'mail_from' => 'tuo-indirizzo@example.org',
'debug' => false,   // false in produzione
```

`config.php` deve avere permessi `640` ed essere protetto da `.htaccess`. In produzione mettere `QDU_FULL_DEBUG = false` in `web/index.php`.

#### 5. Apache: HTTPS e WebSocket

Abilitare i moduli e aggiungere il proxy WebSocket nel VirtualHost **HTTPS (443)**:

```bash
sudo a2enmod ssl rewrite proxy proxy_http proxy_wstunnel
sudo systemctl reload apache2
```

Nel VirtualHost 443, prima di `</VirtualHost>`:

```apache
ProxyPreserveHost On
ProxyPass        "/CARTELLA/ws/qdu" "ws://127.0.0.1:8082/ws/terminal"
ProxyPassReverse "/CARTELLA/ws/qdu" "ws://127.0.0.1:8082/ws/terminal"
```

Verificare `sudo apache2ctl configtest` e ricaricare Apache; `https://TUO-DOMINIO/CARTELLA/` deve rispondere 200.

#### 6. Posta per il codice di conferma

Il primo accesso e il recupero password inviano un codice via email con `mail()` di PHP. Configurare `msmtp` (o `sendmail`) per l'utente web e un mittente accettato dal server SMTP in `mail_from`. Per una prova senza inviare email si può impostare `QDU_MAIL_DEBUG_FILE=/tmp/qdu-mail.txt` nell'ambiente PHP.

#### 7. Primo accesso

Aprire `https://TUO-DOMINIO/CARTELLA/`, impostare password (minimo 10 caratteri) ed email, inserire il codice ricevuto. La password dimenticata si recupera cancellando `web/queloconnection-qdu/auth/data/auth.json` (si rifà il setup).

### Uso con Quelo Disk Utility

1. Nel pannello QDU cliccare **INVITA** e ottenere un codice `XXXX-XXXX` (monouso).
2. Su **Quelo Disk Utility**: SETTING `[Q]` → **Codice Attivazione** → inserire il codice → **ATTIVA**.
3. Nel pannello l'agente compare `pending`: cliccare **APPROVA** e assegnare un nome (es. `macchina-1`).
4. Cliccare **CONNETTI**: si apre la TUI di Quelo Disk Utility nel browser (griglia 170×54).
5. **DISCONNETTI** chiude la sessione; **REVOCA**/**CANCELLA** gestiscono l'agente.

L'agente si riconnette automaticamente ai riavvii tramite device token. Il keepalive WebSocket (ping 20 s, timeout 50 s) chiude la sessione se il browser sparisce (rete persa/sospensione) liberando la macchina.

Screenshot: [invito](../docs/images/connection-invito.png) · [approvazione](../docs/images/connection-approva.png) · [approvato](../docs/images/connection-approvato.png) · [connesso](../docs/images/connection-connesso.png).

### Sicurezza

- Non condividere `admin_token`, `qdu_admin_token` e i codici invito; non committare `config.php`, `server.yaml` o `auth.json`.
- Usare sempre **HTTPS** per il pannello; non esporre 7001/8082; aprire solo 4444 e 443/80.
- `config.php` con permessi 640; `debug`/`QDU_FULL_DEBUG` a `false` in produzione.
- Fare backup di `/etc/nossh-qdu/server.yaml`, `/var/lib/nossh-qdu/` e di `auth.json`.

### Testato su

- VPS **KVM** x86-64 — **Debian GNU/Linux 13 (trixie)**, kernel **6.12.73+deb13-amd64**
- **4 vCPU** AMD EPYC-Milan, **3,8 GiB RAM**, disco 118 GB (91 GB liberi)
- **Apache/2.4.72 (Debian)** con moduli `php_module`, `proxy_module`, `proxy_http_module`, `proxy_wstunnel_module`, `rewrite_module`, `ssl_module`
- **PHP 8.4.29** con `curl`, `json`, `mbstring`, `openssl`, `session`
- **OpenSSH 10.0p2**, OpenSSL 3.5.10, curl 8.14.1, **msmtp 1.8.28**; **Go assente** sul VPS (motore compilato a parte)
- `nossh-server-qdu` attivo via systemd; porte `*:4444`, `*:7001`, `127.0.0.1:8082`, Apache `*:80`/`*:443`

La configurazione è testata su questo server; altre distribuzioni/sistemi vanno verificati da chi li usa.

### Risoluzione problemi

- **API 401 / token rifiutato:** `qdu_admin_token` in `config.php` deve essere uguale ad `admin_token` di `/etc/nossh-qdu/server.yaml`; controllare con `curl -H 'Authorization: Bearer …' http://127.0.0.1:8082/api/qdu/agents`.
- **CONNETTI: errore WebSocket:** verificare i moduli Apache `proxy_wstunnel`, il `ProxyPass` nel VirtualHost 443, `base_path` in `config.php` e `sudo tail -20 /var/log/apache2/error.log`.
- **CONNETTI si apre ma chiude subito:** verificare `command -v nossh`, `systemctl status nossh-server-qdu`, agente `active` + `online`.
- **Agente non compare / offline:** controllare uscita verso `4444`, firewall del VPS e log dell'agente sulla distro.
- **Email non inviata:** verificare `msmtp` / `mail_from`; usare `QDU_MAIL_DEBUG_FILE` per una prova.

### Licenza e crediti

Quelo Connection DU è distribuito con **licenza custom non commerciale** — vedi [LICENSE](LICENSE) (uso libero personale/educativo/non commerciale; uso commerciale solo con autorizzazione scritta dell'autore). `ntwebterm` e `xterm.js` inclusi in `web/queloconnection-qdu/vendor/` hanno licenza **MIT** (vedi i rispettivi `LICENSE`).

<a id="english"></a>
## English

### What it is and how it works

Quelo Connection DU connects three components:

```
[Quelo Disk Utility / agent] --outbound:4444--> [Bridge server] <--HTTPS/WebSocket-- [Browser]
```

1. **Quelo Disk Utility** (remote machine side) connects **outbound** to the bridge on port **4444**; no public IP or port forwarding is needed.
2. The **bridge engine** `nossh-server-qdu` (Go) manages agents, invites and the admin API.
3. The **PHP web panel** (`web/`) lets you create invites, approve agents and open the **TUI in the browser** (WebSocket + `ntwebterm`/xterm.js with local assets).
4. The **user** only needs a modern browser over **HTTPS**: no installation on the user PC.

Compared to the **Remote client** (which requires a reachable inbound SSH connection), QDU is meant for systems behind NAT or without a public IP. For direct SSH access, when the system is reachable, use the Remote client instead.

### Ports

| Port | Use | Exposure |
|---|---|---|
| **4444/tcp** | Quelo Disk Utility agents (outbound to the bridge) | **public** (firewall open) |
| **7001/tcp** | Internal client used by panel/web terminal | **local only**: do NOT open in firewall |
| **8082/tcp** | QDU bridge admin API + WebSocket | **127.0.0.1 only**: do NOT expose |
| **443/tcp** (80) | HTTPS web panel (Apache) | public (HTTPS) |

> ⚠️ **Warning:** in the tested version the engine listened on port 7001 on all interfaces (`*:7001`). In the firewall open **only 4444** (plus 443/80 for the panel); **never expose 7001 and 8082** to the Internet.

### Minimum requirements

**Bridge server (VPS with a public or reachable IP)**
- Linux **amd64/arm64** (tested on x86-64), systemd recommended, root/sudo
- RAM: **512 MB** enough for a few agents (tested with 3.8 GiB); enough disk for logs/data
- **Apache2** with modules `ssl`, `rewrite`, `proxy`, `proxy_http`, `proxy_wstunnel`, `php`
- **PHP 8.1+** with extensions `curl`, `json`, `mbstring`, `openssl`, `session` (tested PHP 8.4.29)
- **msmtp** or working `sendmail` for the email confirmation code (tested msmtp 1.8.28)
- **OpenSSH client** (`ssh`, `ssh-keygen`) and **`nossh`** in `/usr/local/bin/nossh` (used by the web terminal)
- **Go 1.22+** only to build `nossh-server-qdu` (and `nossh` from `SOURCE_CODE/`); not needed at runtime
- Domain name + valid **HTTPS** certificate; port 4444 reachable from outside

**Quelo Disk Utility (machine to assist)**
- Quelo Disk Utility live with QDU activation (SETTING `[Q]` / Quelo Connection)
- Outbound Internet connection to the bridge on port **4444**
- No port forwarding and no public IP required

**User browser**
- Modern browser with WebAssembly and WebGL/WebGPU/Canvas2D support (for `ntwebterm`/xterm.js), HTTPS connection to the panel; no installation.

### Check dependencies (on the bridge server)

```bash
php -v; php -m | grep -iE '^(curl|json|mbstring|openssl|session)$'
PATH="$PATH:/usr/sbin" apache2 -v 2>&1 | head -2
PATH="$PATH:/usr/sbin" apache2ctl -M 2>/dev/null | grep -iE 'ssl|rewrite|proxy|proxy_http|proxy_wstunnel|php'
for t in ssh ssh-keygen nossh msmtp openssl curl; do command -v "$t" >/dev/null || echo "MISSING: $t"; done
go version 2>/dev/null || echo 'go missing (only needed to build)'
sudo ss -lntp | grep -E ':(4444|7001|8082|80|443)\b' || true
```

### Installing on the bridge server

#### 1. Firewall and HTTPS

Open on the VPS firewall **only**: `443/tcp` and `80/tcp` (redirect/HTTPS) for the panel, `4444/tcp` for agents. **Do not open** `7001` and `8082`.
Set up a domain with valid HTTPS (e.g. Let's Encrypt) and an Apache VirtualHost for the panel.

#### 2. Engine `nossh-server-qdu`

From the `quelo-connection-du/engine` folder (Go 1.22+ needed to build; alternatively copy a binary built for your architecture):

```bash
CGO_ENABLED=0 go build -trimpath -ldflags '-s -w' -o nossh-server-qdu .
sudo install -m 0755 nossh-server-qdu /usr/local/bin/nossh-server-qdu
sudo mkdir -p /etc/nossh-qdu
sudo install -m 0600 deploy/server.yaml.example /etc/nossh-qdu/server.yaml
```

Edit `/etc/nossh-qdu/server.yaml` (replace placeholders):

```yaml
listen_addr: 0.0.0.0
agent_port: 4444
client_port: 7001
admin_port: 8082
admin_token: "GENERATE_WITH_openssl_rand_hex_32"
install_token: ""
enroll_ttl_minutes: 1440
data_dir: /var/lib/nossh-qdu
```

Generate the token with `openssl rand -hex 32` and use the **same value** in the panel `qdu_admin_token`. Install the service:

```bash
sudo install -m 0644 deploy/nossh-server-qdu.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now nossh-server-qdu
sudo systemctl status nossh-server-qdu --no-pager
```

Checks:

```bash
sudo ss -lntp | grep -E ':(4444|7001|8082)\b'
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8082/api/qdu/agents   # expected 401
curl -s -H 'Authorization: Bearer YOUR_ADMIN_TOKEN' http://127.0.0.1:8082/api/qdu/agents  # expected []
```

#### 3. `nossh` client on the bridge

The web terminal needs the `nossh` command in PATH:

```bash
sudo install -m 0755 bin/nossh /usr/local/bin/nossh   # provided linux amd64 binary
nossh -h 2>&1 | head -2
```

On other architectures rebuild `nossh` from the sources in `SOURCE_CODE/` (Go 1.22+):

```bash
cd SOURCE_CODE && make build && sudo install -m 0755 bin/nossh /usr/local/bin/nossh
```

Also install OpenSSH client (`ssh`, `ssh-keygen`) if missing.

#### 4. PHP web panel

Copy the contents of `web/` to the server, into a folder under the DocumentRoot (e.g. `/var/www/YOUR-SITE/FOLDER/`):

```bash
sudo mkdir -p /var/www/YOUR-SITE/FOLDER
sudo cp -r web/. /var/www/YOUR-SITE/FOLDER/
```

Permissions (adapt `USER` and `www-data`):

```bash
sudo chown -R USER:www-data /var/www/YOUR-SITE/FOLDER
sudo find /var/www/YOUR-SITE/FOLDER -type d -exec chmod 2750 {} \;
sudo find /var/www/YOUR-SITE/FOLDER -type f -exec chmod 640 {} \;
sudo chmod 2770 /var/www/YOUR-SITE/FOLDER/logs
sudo chmod 2770 /var/www/YOUR-SITE/FOLDER/queloconnection-qdu/auth/data
```

Create `config.php` from `config.example.php` and set the placeholders:

```php
'qdu_api_url' => 'http://127.0.0.1:8082',
'qdu_admin_token' => 'SAME_TOKEN_AS_server.yaml',
'base_path' => '/FOLDER',
'mail_from' => 'your-address@example.org',
'debug' => false,   // false in production
```

`config.php` must be mode `640` and protected by `.htaccess`. In production set `QDU_FULL_DEBUG = false` in `web/index.php`.

#### 5. Apache: HTTPS and WebSocket

Enable modules and add the WebSocket proxy in the **HTTPS (443) VirtualHost**:

```bash
sudo a2enmod ssl rewrite proxy proxy_http proxy_wstunnel
sudo systemctl reload apache2
```

In the 443 VirtualHost, before `</VirtualHost>`:

```apache
ProxyPreserveHost On
ProxyPass        "/FOLDER/ws/qdu" "ws://127.0.0.1:8082/ws/terminal"
ProxyPassReverse "/FOLDER/ws/qdu" "ws://127.0.0.1:8082/ws/terminal"
```

Run `sudo apache2ctl configtest` and reload Apache; `https://YOUR-DOMAIN/FOLDER/` must return 200.

#### 6. Mail for the confirmation code

First access and password recovery send a code by email using PHP `mail()`. Configure `msmtp` (or `sendmail`) for the web user and a sender accepted by the SMTP server in `mail_from`. For a test without sending email set `QDU_MAIL_DEBUG_FILE=/tmp/qdu-mail.txt` in the PHP environment.

#### 7. First access

Open `https://YOUR-DOMAIN/FOLDER/`, set a password (at least 10 characters) and an email address, then enter the received code. Forgotten password: delete `web/queloconnection-qdu/auth/data/auth.json` to run the initial setup again.

### Using it with Quelo Disk Utility

1. In the QDU panel click **INVITA** to get a `XXXX-XXXX` one-time code.
2. On **Quelo Disk Utility**: SETTING `[Q]` → **Activation code** → enter the code → **ATTIVA**.
3. The agent appears as `pending` in the panel: click **APPROVA** and assign a name (e.g. `machine-1`).
4. Click **CONNECT** (CONNETTI): the Quelo Disk Utility TUI opens in the browser (170×54 grid).
5. **DISCONNECT** (DISCONNETTI) closes the session; **REVOKE**/**DELETE** manage the agent.

The agent reconnects automatically after reboot using its device token. The WebSocket keepalive (ping 20 s, timeout 50 s) closes the session if the browser disappears (network loss/sleep), freeing the machine.

Screenshots: [invite](../docs/images/connection-invito.png) · [approval](../docs/images/connection-approva.png) · [approved](../docs/images/connection-approvato.png) · [connected](../docs/images/connection-connesso.png).

### Security

- Do not share `admin_token`, `qdu_admin_token` or invite codes; never commit `config.php`, `server.yaml` or `auth.json`.
- Always use **HTTPS** for the panel; do not expose 7001/8082; open only 4444 and 443/80.
- `config.php` mode 640; `debug`/`QDU_FULL_DEBUG` set to `false` in production.
- Back up `/etc/nossh-qdu/server.yaml`, `/var/lib/nossh-qdu/` and `auth.json`.

### Tested on

- **KVM** VPS x86-64 — **Debian GNU/Linux 13 (trixie)**, kernel **6.12.73+deb13-amd64**
- **4 vCPU** AMD EPYC-Milan, **3.8 GiB RAM**, 118 GB disk (91 GB free)
- **Apache/2.4.72 (Debian)** with modules `php_module`, `proxy_module`, `proxy_http_module`, `proxy_wstunnel_module`, `rewrite_module`, `ssl_module`
- **PHP 8.4.29** with `curl`, `json`, `mbstring`, `openssl`, `session`
- **OpenSSH 10.0p2**, OpenSSL 3.5.10, curl 8.14.1, **msmtp 1.8.28**; **Go not installed** on the VPS (engine built elsewhere)
- `nossh-server-qdu` active via systemd; ports `*:4444`, `*:7001`, `127.0.0.1:8082`, Apache `*:80`/`*:443`

This configuration is tested on the server above; other distributions/systems must be verified by their users.

### Troubleshooting

- **API 401 / token rejected:** `qdu_admin_token` in `config.php` must match `admin_token` in `/etc/nossh-qdu/server.yaml`; test with `curl -H 'Authorization: Bearer …' http://127.0.0.1:8082/api/qdu/agents`.
- **CONNECT: WebSocket error:** check Apache `proxy_wstunnel`, the `ProxyPass` in the 443 VirtualHost, `base_path` in `config.php` and `sudo tail -20 /var/log/apache2/error.log`.
- **CONNECT opens then closes:** check `command -v nossh`, `systemctl status nossh-server-qdu`, agent `active` + `online`.
- **Agent missing / offline:** check outbound connectivity to `4444`, VPS firewall and agent logs on the distro.
- **Email not sent:** check `msmtp` / `mail_from`; use `QDU_MAIL_DEBUG_FILE` for a test.

### License and credits

Quelo Connection DU is released under a **custom non-commercial license** — see [LICENSE](LICENSE) (free use for personal/educational/non-commercial purposes; commercial use only with written permission from the author). `ntwebterm` and `xterm.js` included in `web/queloconnection-qdu/vendor/` are **MIT** licensed (see their `LICENSE` files).

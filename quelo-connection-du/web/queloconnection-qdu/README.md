# queloconnection-qdu

Moduli del pannello Quelo Connection DU. Il pannello esistente NON viene toccato:
questa cartella e i file nuovi vivono solo in questa installazione.

## Passo 1 - accesso al pannello

- `web/index.php`: ingresso sottile (bootstrap + sessione + include di `auth/auth.php`).
- `web/queloconnection-qdu/auth/auth.php`: setup iniziale, codice via email, login.
- `web/queloconnection-qdu/auth/auth_store.php`: credenziali in `auth/data/auth.json`
  (`password_hash`, file 0600, scrittura atomica).
- `web/queloconnection-qdu/auth/auth_mail.php`: invio del codice con `mail()` e
  mittente passato anche a msmtp con `-f`.
- `web/queloconnection-qdu/auth/auth_views.php`: form HTML.
- `web/queloconnection-qdu/auth/auth_guard.php`: guardia per le pagine interne.
- `web/qduconnect.php`: pagina interna (segnaposto del Passo 1).

### Impostazioni opzionali (in `web/config.php`)

| chiave | default | significato |
|---|---|---|
| `mail_from` | `noreply@example.org` | mittente delle email (deve essere un mittente accettato dal server SMTP) |
| `qdu_code_ttl` | `900` | validita del codice di conferma, in secondi (15 minuti) |
| `qdu_code_tries` | `3` | tentativi massimi sul codice, poi viene annullato |
| `qdu_auth_file` | `auth/data/auth.json` | percorso alternativo delle credenziali |

### Password dimenticata

Cancellare `web/queloconnection-qdu/auth/data/auth.json`: al riavvio la pagina
rifa il setup iniziale (password + email + codice).

### Passo 2 - pagina QDU (connessioni, inviti, azioni)

- `web/qduconnect.php`: elenco delle **sole** connessioni QDU, INVITA, APPROVA,
  CONNETTI (nuova finestra), DISCONNETTI (chiude la sessione aperta sul ponte),
  REVOCA, CANCELLA. Moduli: `qdu_bridge.php` (API), `qdu_page.php` (HTML),
  `web/qdu_tui.php` (finestra TUI 170x54), `API-QDU.md` (contratto).
- La TUI usa **ntwebterm** (`vendor/ntwebterm/`, core Ghostty in WASM, MIT):
  rispetta lo z-index kitty, quindi `remote` disegna il logo del ferro DIETRO
  al testo (z=-1) e le foto sopra (z=0), come nel client nativo kitty. Il
  motore apre ssh con `TERM=xterm-kitty` per attivare questo percorso.
  Renderer WebGPU/WebGL/Canvas2D, griglia 170x54, font auto-fit.
- Impostazioni in `web/config.php`:

| chiave | default | |
|---|---|---|
| `qdu_api_url` | `http://127.0.0.1:8082` | API admin del ponte QDU |
| `qdu_admin_token` | vuoto -> usa `admin_token` | token del ponte QDU |
| `qdu_tui_cols` / `qdu_tui_rows` | `170` / `54` | griglia della TUI remota |

- Lingua: in alto ci sono i collegamenti IT | EN. La scelta sta in **sessione**
  e in un cookie di 30 giorni, quindi resta anche dopo il logout (le schermate
  di accesso sono tradotte). Il dizionario sta in `qdu_lang.php`.

- Il WebSocket della TUI passa da Apache: servono `proxy`, `proxy_http`,
  `proxy_wstunnel` e questo inoltro nel vhost (percorso = cartella di install):

```apache
ProxyPass        "/queloduremote/ws/qdu" "ws://127.0.0.1:8082/ws/terminal"
ProxyPassReverse "/queloduremote/ws/qdu" "ws://127.0.0.1:8082/ws/terminal"
```

### Full debug (installazione nuova)

In cima a `web/index.php` c e `const QDU_FULL_DEBUG = true;`: errori e warning
sono mostrati a schermo e scritti in `web/logs/` (`debug.log`, `php-errors.log`).
Con il debug attivo anche un warning diventa una pagina d errore con i dettagli:
serve a vedere subito cosa sistemare. A pannello stabile: mettere `false`.
La cartella `web/logs/` deve essere scrivibile dal web user.

### Prove senza spedire email

Con la variabile d'ambiente `QDU_MAIL_DEBUG_FILE=/percorso/file` il messaggio
(col codice) viene scritto in quel file invece di essere spedito.

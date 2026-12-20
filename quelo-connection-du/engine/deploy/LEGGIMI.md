# Ponte QDU (gemello) - build e deploy

Binario: `nossh-server-qdu` (modulo Go autonomo in questa cartella).
Non tocca il ponte attuale: porte e dati separati.

## Porte

| | porta | esposta |
|---|---|---|
| agenti | 4444 | si (firewall) |
| client | 7001 | no (solo 127.0.0.1, la usa il pannello) |
| API admin | 8082 | no (il codice la espone solo su 127.0.0.1) |

## Build (sul PC, Go 1.22+)

```bash
cd /percorso/QueloDiskUtility/quelo-connection-du/engine
CGO_ENABLED=0 go build -trimpath -ldflags '-s -w' -o nossh-server-qdu .
```

## Config sul VPS

`/etc/nossh-qdu/server.yaml` (parti da `server.yaml.example`):
- `admin_token`: **<genera con `openssl rand -hex 32`>** (va anche nel pannello, `qdu_admin_token`)
- `install_token`: **<genera con `openssl rand -hex 32`> (puo' restare vuoto)** (solo percorso legacy; puo' restare vuoto)

## Installazione

```bash
sudo install -m 0755 nossh-server-qdu /usr/local/bin/nossh-server-qdu
sudo mkdir -p /etc/nossh-qdu
sudo install -m 0600 server.yaml /etc/nossh-qdu/server.yaml
sudo install -m 0644 nossh-server-qdu.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now nossh-server-qdu
systemctl status nossh-server-qdu --no-pager
```

## Controlli

```bash
ss -lntp | grep -E ':(4444|7001|8082)\b'
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8082/api/qdu/agents        # 401
curl -s -H 'Authorization: Bearer <admin_token>' http://127.0.0.1:8082/api/qdu/agents   # []
```

## Prova completa (dopo il build della distro)

1. pannello QDU -> INVITA -> codice `XXXX-XXXX`;
2. distro -> SETTING `[Q]` -> Codice Attivazione -> ATTIVA;
3. pannello: l'agente compare `pending`; APPROVA con un nome -> `active`;
4. CONNETTI apre la TUI; l'agente si riconnette da solo (device token) ai riavvii.

## Note

- Webterm: keepalive WebSocket in `internal/webterm/bridge.go` (Ping ogni 20 s, timeout 50 s).
  Se il client sparisce senza chiudere (cambio rete, sospensione), la sessione SSH viene chiusa
  entro ~50 s: la macchina torna libera (tastiera locale e nuovo aggancio) senza riavvio.
- Log del motore: tecnici in inglese (per il sysadmin), tag/journal di sistema.
- Dati: `/var/lib/nossh-qdu/registry.db` (SQLite).
- Testo per l'utente: sempre nel pannello PHP (`qdu_lang.php`, IT/EN).

# API del ponte QDU (contratto)

Tutte le chiamate richiedono `Authorization: Bearer <qdu_admin_token>`.
Errori: status >= 300 con corpo JSON `{"error": "..."}` quando possibile.

| metodo | percorso | risposta |
|---|---|---|
| GET | `/api/qdu/agents` | `[{uuid, code, hostname, name, status, online, last_seen}]` — solo agenti iscritti via invito |
| POST | `/api/qdu/invites` | `{code, expires_at}` — invito monouso (XXXX-XXXX) |
| GET | `/api/qdu/invites` | `[{code, created_at, expires_at, used}]` |
| DELETE | `/api/qdu/invites/{code}` | 204 |
| POST | `/api/agents/{code}/name` | approva/rinomina (endpoint esistente) |
| POST | `/api/revoke` | revoca per nome (solo active) |
| DELETE | `/api/agents/{code}` | cancella |
| POST | `/api/qdu/agents/{code}/detach` | `{code, machine, killed}` — chiude le sessioni terminale aperte (DISCONNETTI) |

`status`: `pending` · `active` · `revoked`.

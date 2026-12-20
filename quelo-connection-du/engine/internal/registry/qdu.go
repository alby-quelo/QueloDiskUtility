package registry

import (
	"database/sql"
	"fmt"
	"time"

	"github.com/nossh/nossh/internal/protocol"
)

// Invite e' un invito monouso per l'iscrizione di un agente QDU.
type Invite struct {
	Code      string `json:"code"`
	CreatedAt string `json:"created_at"`
	ExpiresAt string `json:"expires_at"`
	Used      bool   `json:"used"`
}

// migrateQDU: tabella inviti + colonne device_token/qdu. Solo aggiunte, con
// guardia: un database gia' esistente continua a funzionare.
func (r *Registry) migrateQDU() error {
	if _, err := r.db.Exec(`CREATE TABLE IF NOT EXISTS qdu_invites (
code TEXT PRIMARY KEY,
created_at TEXT NOT NULL,
expires_at TEXT NOT NULL,
used_uuid TEXT NOT NULL DEFAULT '',
used_at TEXT NOT NULL DEFAULT ''
);`); err != nil {
		return fmt.Errorf("create qdu_invites: %w", err)
	}
	if !r.hasColumn("agents", "device_token") {
		if _, err := r.db.Exec(`ALTER TABLE agents ADD COLUMN device_token TEXT NOT NULL DEFAULT ''`); err != nil {
			return fmt.Errorf("add device_token: %w", err)
		}
	}
	if !r.hasColumn("agents", "qdu") {
		if _, err := r.db.Exec(`ALTER TABLE agents ADD COLUMN qdu INTEGER NOT NULL DEFAULT 0`); err != nil {
			return fmt.Errorf("add qdu: %w", err)
		}
	}
	return nil
}

func (r *Registry) hasColumn(table, column string) bool {
	rows, err := r.db.Query(`PRAGMA table_info(` + table + `)`)
	if err != nil {
		return false
	}
	defer rows.Close()
	for rows.Next() {
		var cid, notnull, pk int
		var name, ctype string
		var dflt sql.NullString
		if err := rows.Scan(&cid, &name, &ctype, &notnull, &dflt, &pk); err != nil {
			return false
		}
		if name == column {
			return true
		}
	}
	return false
}

func (r *Registry) CreateInvite(code string, ttl time.Duration) (*Invite, error) {
	now := time.Now().UTC()
	exp := now.Add(ttl)
	_, err := r.db.Exec(`INSERT INTO qdu_invites (code, created_at, expires_at) VALUES (?, ?, ?)`,
		code, now.Format(time.RFC3339), exp.Format(time.RFC3339))
	if err != nil {
		return nil, fmt.Errorf("create invite: %w", err)
	}
	return &Invite{Code: code, CreatedAt: now.Format(time.RFC3339), ExpiresAt: exp.Format(time.RFC3339)}, nil
}

func (r *Registry) ListInvites() ([]Invite, error) {
	rows, err := r.db.Query(`SELECT code, created_at, expires_at, used_uuid FROM qdu_invites ORDER BY created_at DESC`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Invite{}
	for rows.Next() {
		var inv Invite
		var usedBy string
		if err := rows.Scan(&inv.Code, &inv.CreatedAt, &inv.ExpiresAt, &usedBy); err != nil {
			return nil, err
		}
		inv.Used = usedBy != ""
		out = append(out, inv)
	}
	return out, rows.Err()
}

func (r *Registry) ConsumeInvite(code, uuid string) (bool, error) {
	now := time.Now().UTC().Format(time.RFC3339)
	res, err := r.db.Exec(`UPDATE qdu_invites SET used_uuid = ?, used_at = ?
WHERE code = ? AND used_uuid = '' AND expires_at > ?`, uuid, now, code, now)
	if err != nil {
		return false, err
	}
	n, _ := res.RowsAffected()
	return n == 1, nil
}

func (r *Registry) DeleteInvite(code string) error {
	res, err := r.db.Exec(`DELETE FROM qdu_invites WHERE code = ?`, code)
	if err != nil {
		return err
	}
	n, _ := res.RowsAffected()
	if n == 0 {
		return fmt.Errorf("invite %q not found", code)
	}
	return nil
}

func (r *Registry) MarkQDU(uuid string) error {
	_, err := r.db.Exec(`UPDATE agents SET qdu = 1 WHERE uuid = ?`, uuid)
	return err
}

func (r *Registry) SetDeviceToken(uuid, token string) error {
	_, err := r.db.Exec(`UPDATE agents SET device_token = ? WHERE uuid = ?`, token, uuid)
	return err
}

func (r *Registry) ValidateDeviceToken(uuid, token string) bool {
	if token == "" {
		return false
	}
	var found string
	err := r.db.QueryRow(`SELECT uuid FROM agents WHERE uuid = ? AND device_token = ?`, uuid, token).Scan(&found)
	return err == nil && found != ""
}

// ListQDU: solo gli agenti iscritti via invito (qdu = 1).
func (r *Registry) ListQDU() ([]AgentRecord, error) {
	rows, err := r.db.Query(`
SELECT uuid, code, hostname, COALESCE(name, ''), status, created_at, last_seen
FROM agents WHERE qdu = 1 ORDER BY last_seen DESC
`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []AgentRecord{}
	for rows.Next() {
		rec, err := scanAgent(rows, false)
		if err != nil {
			return nil, err
		}
		out = append(out, *rec)
	}
	return out, rows.Err()
}

// Uso di protocol per il tipo di stato, come il resto del pacchetto.
var _ = protocol.StatusActive

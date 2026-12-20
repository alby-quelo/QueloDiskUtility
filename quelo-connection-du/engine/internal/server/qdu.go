package server

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"log"
	"net/http"
	"strings"
	"time"

	"github.com/nossh/nossh/internal/codes"
	"github.com/nossh/nossh/internal/protocol"
)

func randomDeviceToken() (string, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return hex.EncodeToString(b), nil
}

// qduAdmit valuta il percorso invito / token di dispositivo.
// ok=false -> rifiuto come oggi (invalid install token).
// Se e' una NUOVA iscrizione restituisce anche il codice agente e il token di
// dispositivo da consegnare all'agente (poi salvati sulla QUELO-DATA).
func (s *Server) qduAdmit(req *protocol.RegisterRequest) (ok bool, newCode, newDevice string) {
	if req.DeviceToken != "" && s.reg.ValidateDeviceToken(req.UUID, req.DeviceToken) {
		return true, "", ""
	}
	if req.EnrollCode != "" {
		used, err := s.reg.ConsumeInvite(codes.Normalize(req.EnrollCode), req.UUID)
		if err == nil && used {
			code := req.Code
			if code == "" {
				if c, gerr := codes.Generate(); gerr == nil {
					code = c
				}
			}
			dev, derr := randomDeviceToken()
			if derr != nil {
				return false, "", ""
			}
			req.Code = code
			return true, code, dev
		}
	}
	return false, "", ""
}

// handleQDUAgents: elenco dei SOLI agenti iscritti via invito.
func (s *Server) handleQDUAgents(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	records, err := s.reg.ListQDU()
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	online := map[string]bool{}
	s.sessions.Range(func(key, value any) bool {
		online[key.(string)] = true
		return true
	})
	for i := range records {
		records[i].Online = online[records[i].UUID]
	}
	writeJSON(w, records)
}

// handleQDUInvites: POST crea un invito monouso; GET elenca gli inviti.
func (s *Server) handleQDUInvites(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		list, err := s.reg.ListInvites()
		if err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		writeJSON(w, list)
	case http.MethodPost:
		code, err := codes.Generate()
		if err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		ttl := time.Duration(s.cfg.EnrollTTLMinutes) * time.Minute
		if ttl <= 0 {
			ttl = 20 * time.Minute
		}
		inv, err := s.reg.CreateInvite(code, ttl)
		if err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		writeJSON(w, map[string]string{"code": inv.Code, "expires_at": inv.ExpiresAt})
	default:
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
	}
}

// handleQDUInviteByCode: DELETE annulla un invito non usato.
func (s *Server) handleQDUInviteByCode(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodDelete {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	code := codes.Normalize(strings.TrimPrefix(r.URL.Path, "/api/qdu/invites/"))
	if code == "" {
		http.NotFound(w, r)
		return
	}
	if err := s.reg.DeleteInvite(code); err != nil {
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// handleQDUAgentByCode: azioni su un singolo agente QDU (oggi: detach).
// POST /api/qdu/agents/{code}/detach chiude le sessioni terminale aperte,
// come chiudere la finestra TUI da un altro browser.
func (s *Server) handleQDUAgentByCode(w http.ResponseWriter, r *http.Request) {
	rest := strings.TrimPrefix(r.URL.Path, "/api/qdu/agents/")
	code, action := rest, ""
	if i := strings.IndexByte(rest, '/'); i >= 0 {
		code, action = rest[:i], rest[i+1:]
	}
	code = strings.ToUpper(strings.TrimSpace(code))
	switch {
	case code == "" || action == "":
		http.NotFound(w, r)
	case action == "password":
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		rec, err := s.reg.GetByCode(code)
		if err != nil {
			http.Error(w, err.Error(), http.StatusNotFound)
			return
		}
		var body struct {
			Password string `json:"password"`
		}
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&body); err != nil || body.Password == "" {
			http.Error(w, "password missing", http.StatusBadRequest)
			return
		}
		target := strings.ToLower(rec.Name)
		if target == "" {
			target = strings.ToLower(rec.Code)
		}
		s.secrets.put(target, body.Password, 60*time.Second)
		log.Printf("qdu: password impostata per %s (ttl 60s)", rec.Code)
		writeJSON(w, map[string]any{"code": rec.Code, "machine": target, "ok": true})
	case action == "detach":
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		rec, err := s.reg.GetByCode(code)
		if err != nil {
			http.Error(w, err.Error(), http.StatusNotFound)
			return
		}
		target := strings.ToLower(rec.Name)
		if target == "" {
			target = strings.ToLower(rec.Code)
		}
		killed := s.terms.killAll(target)
		if alt := strings.ToLower(rec.Code); alt != target {
			killed += s.terms.killAll(alt)
		}
		log.Printf("qdu: detach %s (%s): %d sessioni chiuse", rec.Code, target, killed)
		writeJSON(w, map[string]any{"code": rec.Code, "machine": target, "killed": killed})
	default:
		http.NotFound(w, r)
	}
}

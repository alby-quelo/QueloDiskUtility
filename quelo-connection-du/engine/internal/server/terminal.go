package server

import (
	"fmt"
	"log"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"

	"github.com/gorilla/websocket"
	"github.com/nossh/nossh/internal/webterm"
)

var machineNameRe = regexp.MustCompile(`^[a-z0-9]([a-z0-9-]*[a-z0-9])?$`)

var terminalUpgrader = websocket.Upgrader{
	ReadBufferSize:  4096,
	WriteBufferSize: 4096,
	CheckOrigin: func(r *http.Request) bool {
		return true
	},
}

func (s *Server) handleTerminalWS(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	machine := r.URL.Query().Get("machine")
	token := r.URL.Query().Get("token")
	if machine == "" || !machineNameRe.MatchString(machine) {
		http.Error(w, "invalid machine", http.StatusBadRequest)
		return
	}
	if err := webterm.ValidateToken(token, machine, s.cfg.AdminToken); err != nil {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}

	if _, err := s.reg.GetActiveByNameOrCode(machine); err != nil {
		http.Error(w, "machine not available", http.StatusBadRequest)
		return
	}

	nosshBin, err := exec.LookPath("nossh")
	if err != nil {
		http.Error(w, "nossh client not installed on bridge server", http.StatusServiceUnavailable)
		return
	}
	sshBin, err := exec.LookPath("ssh")
	if err != nil {
		http.Error(w, "ssh client not installed on bridge server", http.StatusServiceUnavailable)
		return
	}

	serverAddr := fmt.Sprintf("127.0.0.1:%d", s.cfg.ClientPort)
	conn, err := terminalUpgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("webterm upgrade: %v", err)
		return
	}
	defer conn.Close()

	// Login come root (niente username da digitare) e comando `remote` subito
	// dopo la password: la TUI parte da sola. Il trasporto e' quello di nossh:
	// ProxyCommand con il sottocomando `proxy`, esattamente come `nossh connect`.
	proxy := nosshBin + " -server " + serverAddr + " proxy " + machine
	knownHosts := filepath.Join(s.cfg.DataDir, "known_hosts")
	// La live del dispositivo rigenera le chiavi host a ogni boot (ssh-keygen -A):
	// se in known_hosts c'e' la chiave vecchia, ssh con accept-new rifiuta.
	if _, err := os.Stat(knownHosts); err == nil {
		if out, err := exec.Command("ssh-keygen", "-R", machine, "-f", knownHosts).CombinedOutput(); err != nil {
			log.Printf("webterm: pulizia known_hosts machine=%s fallita: %v (%s)", machine, err, out)
		}
	}
	cmd := exec.Command(sshBin,
		"-tt",
		"-o", "StrictHostKeyChecking=accept-new",
		"-o", "NumberOfPasswordPrompts=1",
		"-o", "UserKnownHostsFile="+knownHosts,
		"-o", "HostName="+machine,
		"-o", "ProxyCommand="+proxy,
		"root@"+machine,
		"remote",
	)
	cmd.Dir = s.cfg.DataDir
	env := os.Environ()
	if home, err := os.UserHomeDir(); err == nil {
		env = append(env, "HOME="+home)
	}
	// Password dal pannello (una volta sola, TTL 60s): ssh la usa via
	// SSH_ASKPASS, cosi' nel terminale non compare il prompt.
	if pass := s.secrets.take(machine); pass != "" {
		askpass := filepath.Join(s.cfg.DataDir, "askpass.sh")
		script := "#!/bin/sh\nprintf '%s\\n' \"$QDU_SSH_PASS\"\n"
		if err := os.WriteFile(askpass, []byte(script), 0o700); err == nil {
			env = append(env, "QDU_SSH_PASS="+pass,
				"SSH_ASKPASS="+askpass, "SSH_ASKPASS_REQUIRE=force")
			log.Printf("webterm: password del pannello in uso per machine=%s", machine)
		}
	}
	cmd.Env = env

	s.terms.add(machine, cmd)
	defer s.terms.remove(machine, cmd)
	log.Printf("webterm: session start machine=%s", machine)
	if err := webterm.RunPTY(conn, cmd); err != nil {
		log.Printf("webterm: machine=%s err=%v", machine, err)
		_ = conn.WriteMessage(websocket.TextMessage, []byte("\r\n[sessione terminale terminata]\r\n"))
	}
}

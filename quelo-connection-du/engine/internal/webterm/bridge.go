package webterm

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"os"
	"os/exec"
	"strings"
	"sync"
	"time"

	"github.com/creack/pty"
	"github.com/gorilla/websocket"
)

type resizeMsg struct {
	Type string `json:"type"`
	Cols uint16 `json:"cols"`
	Rows uint16 `json:"rows"`
}

// Keepalive del WebSocket del webterm. Il browser risponde da solo ai Ping:
// se la rete del client cade senza FIN/RST (cambio Wi-Fi, sospensione, ...)
// la ReadMessage resterebbe bloccata per sempre e la sessione SSH verso
// l'agente resterebbe aperta (tastiera della macchina bloccata e nuovo
// client rifiutato con "sessione gia' agganciata"). Con il deadline la
// sessione viene chiusa entro pongWait.
var (
	pongWait   = 50 * time.Second
	pingPeriod = 20 * time.Second
	writeWait  = 10 * time.Second
)

// RunPTY bridges a WebSocket to cmd's PTY (raw terminal I/O).
func RunPTY(conn *websocket.Conn, cmd *exec.Cmd) error {
	// Rispetta l'ambiente gia' impostato dal chiamante (QDU_SSH_PASS e
	// SSH_ASKPASS per la password): aggiunge solo TERM, sostituendo quello vecchio.
	env := cmd.Env
	if env == nil {
		env = os.Environ()
	}
	out := make([]string, 0, len(env)+1)
	for _, kv := range env {
		if strings.HasPrefix(kv, "TERM=") {
			continue
		}
		out = append(out, kv)
	}
	out = append(out, "TERM=xterm-256color")
	cmd.Env = out
	ptmx, err := pty.Start(cmd)
	if err != nil {
		return err
	}
	defer func() { _ = ptmx.Close() }()

	// Gorilla non ammette WriteMessage concorrenti: dati e Ping passano da qui.
	var writeMu sync.Mutex
	writeWS := func(mt int, data []byte) error {
		writeMu.Lock()
		defer writeMu.Unlock()
		_ = conn.SetWriteDeadline(time.Now().Add(writeWait))
		return conn.WriteMessage(mt, data)
	}

	_ = conn.SetReadDeadline(time.Now().Add(pongWait))
	conn.SetPongHandler(func(string) error {
		return conn.SetReadDeadline(time.Now().Add(pongWait))
	})

	var wg sync.WaitGroup
	done := make(chan struct{})

	wg.Add(1)
	go func() {
		defer wg.Done()
		buf := make([]byte, 32*1024)
		for {
			n, err := ptmx.Read(buf)
			if n > 0 {
				if werr := writeWS(websocket.BinaryMessage, buf[:n]); werr != nil {
					killChild(cmd)
					_ = conn.Close()
					return
				}
			}
			if err != nil {
				// Sessione finita (o pty chiusa): sblocca anche il lettore del WS.
				_ = conn.Close()
				return
			}
		}
	}()

	wg.Add(1)
	go func() {
		defer wg.Done()
		ticker := time.NewTicker(pingPeriod)
		defer ticker.Stop()
		for {
			select {
			case <-done:
				return
			case <-ticker.C:
				if err := writeWS(websocket.PingMessage, nil); err != nil {
					killChild(cmd)
					_ = conn.Close()
					return
				}
			}
		}
	}()

	wg.Add(1)
	go func() {
		defer wg.Done()
		defer close(done)
		for {
			mt, data, err := conn.ReadMessage()
			if err != nil {
				var ne net.Error
				if errors.As(err, &ne) && ne.Timeout() {
					log.Printf("webterm: client non risponde (timeout %v): chiudo la sessione", pongWait)
				}
				// Finestra chiusa dal client o rete caduta: chiude la pty e uccide il processo.
				// Senza questo la sessione SSH resta agganciata (remote: "sessione
				// gia' agganciata da un altro client").
				killChild(cmd)
				_ = ptmx.Close()
				return
			}
			_ = conn.SetReadDeadline(time.Now().Add(pongWait))
			switch mt {
			case websocket.BinaryMessage, websocket.TextMessage:
				if len(data) > 0 && data[0] == '{' {
					var msg resizeMsg
					if json.Unmarshal(data, &msg) == nil && msg.Type == "resize" && msg.Cols > 0 && msg.Rows > 0 {
						_ = pty.Setsize(ptmx, &pty.Winsize{Cols: msg.Cols, Rows: msg.Rows})
						continue
					}
				}
				if _, werr := ptmx.Write(data); werr != nil {
					return
				}
			}
		}
	}()

	wg.Wait()
	killChild(cmd)
	if err := cmd.Wait(); err != nil {
		log.Printf("webterm: session ended: %v", err)
	}
	return nil
}

// DiscardReader drains and closes r (used when cmd fails to start).
func DiscardReader(r io.ReadCloser) {
	if r == nil {
		return
	}
	_, _ = io.Copy(io.Discard, r)
	_ = r.Close()
}

// killChild termina il processo della sessione (idempotente).
func killChild(cmd *exec.Cmd) {
	if cmd != nil && cmd.Process != nil {
		_ = cmd.Process.Kill()
	}
}

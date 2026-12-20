package server

import (
	"os/exec"
	"sync"
)

// termsRegistry tiene le sessioni terminale aperte, per nome macchina.
type termsRegistry struct {
	mu sync.Mutex
	m  map[string][]*exec.Cmd
}

func newTermsRegistry() *termsRegistry {
	return &termsRegistry{m: map[string][]*exec.Cmd{}}
}

func (t *termsRegistry) add(machine string, cmd *exec.Cmd) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.m[machine] = append(t.m[machine], cmd)
}

func (t *termsRegistry) remove(machine string, cmd *exec.Cmd) {
	t.mu.Lock()
	defer t.mu.Unlock()
	list := t.m[machine]
	out := list[:0]
	for _, c := range list {
		if c != cmd {
			out = append(out, c)
		}
	}
	if len(out) == 0 {
		delete(t.m, machine)
		return
	}
	t.m[machine] = out
}

// killAll termina tutte le sessioni aperte per quella macchina.
func (t *termsRegistry) killAll(machine string) int {
	t.mu.Lock()
	defer t.mu.Unlock()
	list := t.m[machine]
	for _, c := range list {
		if c.Process != nil {
			_ = c.Process.Kill()
		}
	}
	delete(t.m, machine)
	return len(list)
}

package server

import (
	"sync"
	"time"
)

// secretStore tiene le password fornite dal pannello, una volta sola e con
// scadenza: mai su disco, mai nei log.
type secretStore struct {
	mu sync.Mutex
	m  map[string]secretEntry
}

type secretEntry struct {
	password string
	expires  time.Time
}

func newSecretStore() *secretStore {
	return &secretStore{m: map[string]secretEntry{}}
}

func (s *secretStore) put(key, password string, ttl time.Duration) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now()
	for k, v := range s.m {
		if now.After(v.expires) {
			delete(s.m, k)
		}
	}
	s.m[key] = secretEntry{password: password, expires: now.Add(ttl)}
}

// take restituisce la password (se presente e non scaduta) e la cancella.
func (s *secretStore) take(key string) string {
	s.mu.Lock()
	defer s.mu.Unlock()
	v, ok := s.m[key]
	if !ok {
		return ""
	}
	delete(s.m, key)
	if time.Now().After(v.expires) {
		return ""
	}
	return v.password
}

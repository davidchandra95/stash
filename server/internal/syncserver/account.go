package syncserver

import (
	"context"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
)

const (
	passwordIterations = 600_000
	minPasswordLength  = 10
	maxPasswordBytes   = 1024
	loginBurst         = 10
	loginRefill        = time.Minute
)

// loginLimiter slows password guessing. It is shared by all callers because the API sits behind
// a reverse proxy, so the peer address is not the client's. Signed-in devices are unaffected.
type loginLimiter struct {
	mu    sync.Mutex
	used  int
	since time.Time
}

func (l *loginLimiter) take(now time.Time) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.used == 0 {
		l.since = now
	} else if refilled := int(now.Sub(l.since) / loginRefill); refilled > 0 {
		l.used = max(0, l.used-refilled)
		l.since = l.since.Add(time.Duration(refilled) * loginRefill)
	}
	if l.used >= loginBurst {
		return false
	}
	l.used++
	return true
}

// restore returns an attempt that turned out not to be a wrong guess.
func (l *loginLimiter) restore() {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.used = max(0, l.used-1)
}

func derivePassword(password string, salt []byte, iterations int) ([]byte, error) {
	return pbkdf2.Key(sha256.New, password, salt, iterations, sha256.Size)
}

// SetPassword creates or replaces the library's only sign-in. Devices already connected stay so.
func (s *Server) SetPassword(ctx context.Context, username, password string) error {
	username = strings.TrimSpace(username)
	if username == "" || len(username) > 200 {
		return errors.New("enter a username of up to 200 bytes")
	}
	if !utf8.ValidString(password) || utf8.RuneCountInString(password) < minPasswordLength || len(password) > maxPasswordBytes {
		return errors.New("the password must have at least 10 characters")
	}
	salt := make([]byte, 16)
	if _, err := rand.Read(salt); err != nil {
		return err
	}
	key, err := derivePassword(password, salt, passwordIterations)
	if err != nil {
		return err
	}
	_, err = s.DB.Exec(ctx, `INSERT INTO account(id,username,salt,iterations,password_hash) VALUES(1,$1,$2,$3,$4)
		ON CONFLICT(id) DO UPDATE SET username=excluded.username,salt=excluded.salt,iterations=excluded.iterations,password_hash=excluded.password_hash`,
		username, hex.EncodeToString(salt), passwordIterations, hex.EncodeToString(key))
	return err
}

// login exchanges the password for a device token, so the password is never stored on a device.
// Signing in again from the same device replaces its token and keeps its push receipts.
func (s *Server) login(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 30*time.Second)
	defer cancel()
	var input struct {
		Username string `json:"username"`
		Password string `json:"password"`
		DeviceID string `json:"deviceId"`
		Device   string `json:"deviceName"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8<<10)).Decode(&input); err != nil {
		http.Error(w, "invalid sign-in request", 400)
		return
	}
	if !validID(input.DeviceID) || !validID(input.Device) || len(input.Password) > maxPasswordBytes {
		http.Error(w, "invalid sign-in request", 400)
		return
	}
	var username, saltHex, hashHex string
	var iterations int
	err := s.DB.QueryRow(ctx, "SELECT username,salt,iterations,password_hash FROM account WHERE id=1").Scan(&username, &saltHex, &iterations, &hashHex)
	if errors.Is(err, pgx.ErrNoRows) {
		http.Error(w, "password sign-in is not set up", 403)
		return
	}
	if err != nil {
		s.fail(w, err)
		return
	}
	if !s.logins.take(time.Now()) {
		w.Header().Set("Retry-After", "60")
		http.Error(w, "too many sign-in attempts", 429)
		return
	}
	salt, err := hex.DecodeString(saltHex)
	if err != nil {
		s.fail(w, err)
		return
	}
	want, err := hex.DecodeString(hashHex)
	if err != nil {
		s.fail(w, err)
		return
	}
	// Derive before comparing the username, so timing does not reveal which part was wrong.
	got, err := derivePassword(input.Password, salt, iterations)
	if err != nil {
		s.fail(w, err)
		return
	}
	sameUser := subtle.ConstantTimeCompare([]byte(Hash(strings.TrimSpace(input.Username))), []byte(Hash(username)))
	if sameUser&subtle.ConstantTimeCompare(got, want) != 1 {
		http.Error(w, "wrong username or password", 401)
		return
	}
	s.logins.restore()
	token := NewID() + NewID()
	if _, err = s.DB.Exec(ctx, `INSERT INTO devices(id,name,token_hash) VALUES($1,$2,$3)
		ON CONFLICT(id) DO UPDATE SET name=excluded.name,token_hash=excluded.token_hash,revoked=false`,
		input.DeviceID, input.Device, Hash(token)); err != nil {
		s.fail(w, err)
		return
	}
	writeJSON(w, map[string]string{"token": token})
}

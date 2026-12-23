package syncserver

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"testing"
	"time"
)

func signIn(s *Server, username, password, device string) *httptest.ResponseRecorder {
	return request(s, "", "POST", "/v1/login", map[string]string{"username": username, "password": password, "deviceId": device, "deviceName": "Test"})
}
func signInToken(t *testing.T, s *Server, username, password, device string) string {
	t.Helper()
	w := signIn(s, username, password, device)
	var result struct{ Token string }
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil || len(result.Token) != 64 {
		t.Fatalf("sign-in failed: %d", w.Code)
	}
	return result.Token
}
func TestPasswordSignIn(t *testing.T) {
	s, _, existing := setup(t)
	ctx := context.Background()
	if w := signIn(s, "owner", "correct horse", "phone"); w.Code != 403 {
		t.Fatalf("sign-in without an account: %d", w.Code)
	}
	if err := s.SetPassword(ctx, "owner", "too short"); err == nil {
		t.Fatal("accepted a short password")
	}
	if err := s.SetPassword(ctx, "owner", "correct horse"); err != nil {
		t.Fatal(err)
	}
	for _, bad := range [][2]string{{"owner", "wrong horse!"}, {"someone", "correct horse"}, {"", ""}} {
		if w := signIn(s, bad[0], bad[1], "phone"); w.Code != 401 {
			t.Fatalf("bad sign-in %q: %d", bad[0], w.Code)
		}
	}
	if w := signIn(s, "owner", "correct horse", ""); w.Code != 400 {
		t.Fatalf("missing device: %d", w.Code)
	}
	first := signInToken(t, s, "owner", "correct horse", "phone")
	op := noteOp("signed-in", "body", 0)
	want := apply(t, s, first, op)

	// Signing in again replaces the token, and a retried upload is still recognised.
	second := signInToken(t, s, " owner ", "correct horse", "phone")
	if w := request(s, first, "GET", "/v1/info", nil); w.Code != 401 {
		t.Fatalf("replaced token still works: %d", w.Code)
	}
	if got := apply(t, s, second, op); got.Conflict || got.Current.Revision != want.Current.Revision {
		t.Fatalf("retry after sign-in was not idempotent: %+v", got)
	}

	// Changing the password keeps devices connected and stops the old password.
	if err := s.SetPassword(ctx, "owner", "battery staple"); err != nil {
		t.Fatal(err)
	}
	for _, token := range []string{existing, second} {
		if w := request(s, token, "GET", "/v1/info", nil); w.Code != 200 {
			t.Fatalf("connected device was signed out: %d", w.Code)
		}
	}
	if w := signIn(s, "owner", "correct horse", "phone"); w.Code != 401 {
		t.Fatalf("old password: %d", w.Code)
	}
	var stored string
	if err := s.DB.QueryRow(ctx, "SELECT password_hash FROM account").Scan(&stored); err != nil || stored == "battery staple" || len(stored) != 64 {
		t.Fatal("password was not hashed")
	}
}
func TestPasswordGuessingIsLimited(t *testing.T) {
	s, _, token := setup(t)
	if err := s.SetPassword(context.Background(), "owner", "correct horse"); err != nil {
		t.Fatal(err)
	}
	for range loginBurst {
		if w := signIn(s, "owner", "wrong horse!", "phone"); w.Code != 401 {
			t.Fatalf("guess: %d", w.Code)
		}
	}
	if w := signIn(s, "owner", "correct horse", "phone"); w.Code != 429 {
		t.Fatalf("limit was not applied: %d", w.Code)
	}
	if w := request(s, token, "GET", "/v1/info", nil); w.Code != 200 {
		t.Fatalf("limit blocked a connected device: %d", w.Code)
	}
}
func TestLoginLimiterRefills(t *testing.T) {
	var l loginLimiter
	now := time.Unix(1000, 0)
	for range loginBurst {
		if !l.take(now) {
			t.Fatal("burst refused")
		}
	}
	if l.take(now.Add(loginRefill - 1)) {
		t.Fatal("allowed before refill")
	}
	if !l.take(now.Add(loginRefill)) || l.take(now.Add(loginRefill)) {
		t.Fatal("refill should allow exactly one attempt")
	}
	l.restore()
	if !l.take(now.Add(loginRefill)) {
		t.Fatal("restored attempt refused")
	}
}

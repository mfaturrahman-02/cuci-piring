package ws

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/mfaturrahman-02/cuci-piring/backend/internal/score"
)

type recordingScoreStore struct {
	mu      sync.Mutex
	records []score.Score
}

func (s *recordingScoreStore) InsertScore(_ context.Context, playerName string, cleanCount, durationSec int) (score.Score, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	rec := score.Score{
		ID:          int64(len(s.records) + 1),
		PlayerName:  playerName,
		CleanCount:  cleanCount,
		DurationSec: durationSec,
		CreatedAt:   time.Now(),
	}
	s.records = append(s.records, rec)
	return rec, nil
}

func (s *recordingScoreStore) list() []score.Score {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make([]score.Score, len(s.records))
	copy(out, s.records)
	return out
}

func readJSONMsg(t *testing.T, ctx context.Context, conn *websocket.Conn) map[string]any {
	t.Helper()
	_, data, err := conn.Read(ctx)
	if err != nil {
		t.Fatalf("read ws message: %v", err)
	}
	var m map[string]any
	if err := json.Unmarshal(data, &m); err != nil {
		t.Fatalf("unmarshal ws message %q: %v", string(data), err)
	}
	return m
}

func TestFullTwoPlayerMatchAndPersistence(t *testing.T) {
	store := &recordingScoreStore{}
	hub := NewHubWithOptions(store, nil, HubOptions{
		CountdownSec:     2,
		RoundDurationSec: 8,
		MinPlateInterval: 80 * time.Millisecond,
		PingInterval:     5 * time.Second,
		TickInterval:     40 * time.Millisecond,
	})
	handler := NewHandler(hub, []string{"https://mfaturrahman-02.github.io"}, nil)
	srv := httptest.NewServer(http.HandlerFunc(handler.HandleWS))
	defer srv.Close()

	wsURL := "ws" + strings.TrimPrefix(srv.URL, "http")
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	c1, _, err := websocket.Dial(ctx, wsURL+"?room=ABCD&name=Fatur", nil)
	if err != nil {
		t.Fatalf("dial p1: %v", err)
	}
	defer c1.CloseNow()

	// Player 1 receives initial lobby_state waiting for opponent
	msg := readJSONMsg(t, ctx, c1)
	if msg["type"] != "lobby_state" || msg["room"] != "ABCD" {
		t.Fatalf("expected lobby_state ABCD, got %v", msg)
	}

	c2, _, err := websocket.Dial(ctx, wsURL+"?room=abcd&name=Lawan", nil)
	if err != nil {
		t.Fatalf("dial p2: %v", err)
	}
	defer c2.CloseNow()

	// Wait until both see round_start
	waitForType := func(c *websocket.Conn, want string) map[string]any {
		for {
			m := readJSONMsg(t, ctx, c)
			if m["type"] == want {
				return m
			}
		}
	}

	start1 := waitForType(c1, "round_start")
	start2 := waitForType(c2, "round_start")
	if int(start1["duration_sec"].(float64)) != 8 || int(start2["duration_sec"].(float64)) != 8 {
		t.Fatalf("unexpected duration_sec: %v / %v", start1, start2)
	}

	// Send plate_done for Fatur (2 valid, 1 immediate spam that should be ignored)
	_ = c1.Write(ctx, websocket.MessageText, []byte(`{"type":"plate_done"}`))
	_ = c1.Write(ctx, websocket.MessageText, []byte(`{"type":"plate_done"}`)) // spam
	time.Sleep(110 * time.Millisecond)
	_ = c1.Write(ctx, websocket.MessageText, []byte(`{"type":"plate_done"}`))

	end1 := waitForType(c1, "round_end")
	_ = waitForType(c2, "round_end")

	if end1["winner"] != "Fatur" || end1["is_draw"] != false {
		t.Fatalf("expected Fatur winner, got %v", end1)
	}

	// Wait briefly for persistence and cleanup goroutine to finish
	time.Sleep(80 * time.Millisecond)
	saved := store.list()
	if len(saved) != 2 {
		t.Fatalf("expected 2 persisted scores, got %d", len(saved))
	}
	for _, rec := range saved {
		if rec.PlayerName == "Fatur" && rec.CleanCount != 2 {
			t.Fatalf("expected Fatur score 2 (spam throttled), got %d", rec.CleanCount)
		}
		if rec.DurationSec != 8 {
			t.Fatalf("expected duration 8, got %d", rec.DurationSec)
		}
	}
	if hub.RoomCount() != 0 {
		t.Fatalf("expected room cleaned up, remaining: %d", hub.RoomCount())
	}
}

func TestRejectsThirdPlayerInvalidRoomAndBadOrigin(t *testing.T) {
	hub := NewHubWithOptions(nil, nil, HubOptions{
		CountdownSec:     5,
		RoundDurationSec: 5,
		TickInterval:     time.Second,
	})
	handler := NewHandler(hub, []string{"https://mfaturrahman-02.github.io"}, nil)
	srv := httptest.NewServer(http.HandlerFunc(handler.HandleWS))
	defer srv.Close()

	wsURL := "ws" + strings.TrimPrefix(srv.URL, "http")
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()

	// Disallowed origin
	req, _ := http.NewRequest(http.MethodGet, srv.URL+"?room=WXYZ&name=A", nil)
	req.Header.Set("Origin", "https://evil.example.com")
	badOriginResp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("bad origin request failed: %v", err)
	}
	badOriginResp.Body.Close()
	if badOriginResp.StatusCode != http.StatusForbidden {
		t.Fatalf("expected 403 for bad origin, got %d", badOriginResp.StatusCode)
	}

	// Invalid room code
	badRoomResp, err := http.Get(srv.URL + "?room=AB&name=A")
	if err != nil {
		t.Fatalf("bad room request failed: %v", err)
	}
	badRoomResp.Body.Close()
	if badRoomResp.StatusCode != http.StatusBadRequest {
		t.Fatalf("expected 400 for invalid room code, got %d", badRoomResp.StatusCode)
	}

	// Fill room with 2 players, reject 3rd with 409
	c1, _, err := websocket.Dial(ctx, wsURL+"?room=ROOM&name=P1", nil)
	if err != nil {
		t.Fatalf("dial p1: %v", err)
	}
	c2, _, err := websocket.Dial(ctx, wsURL+"?room=ROOM&name=P2", nil)
	if err != nil {
		t.Fatalf("dial p2: %v", err)
	}

	_, thirdResp, err := websocket.Dial(ctx, wsURL+"?room=ROOM&name=P3", nil)
	if err == nil {
		t.Fatal("expected 3rd player to be rejected")
	}
	if thirdResp != nil && thirdResp.StatusCode != http.StatusConflict {
		t.Fatalf("expected 409 for 3rd player, got %d", thirdResp.StatusCode)
	}

	// Disconnect both -> room should be cleaned up
	_ = c1.Close(websocket.StatusNormalClosure, "bye")
	_ = c2.Close(websocket.StatusNormalClosure, "bye")
	time.Sleep(80 * time.Millisecond)
	if hub.RoomCount() != 0 {
		t.Fatalf("expected room cleaned up after disconnect, remaining: %d", hub.RoomCount())
	}
}

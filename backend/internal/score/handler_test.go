package score

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

type mockStore struct {
	fn func(ctx context.Context, playerName string, cleanCount, durationSec int) (Score, error)
}

func (m mockStore) InsertScore(ctx context.Context, playerName string, cleanCount, durationSec int) (Score, error) {
	return m.fn(ctx, playerName, cleanCount, durationSec)
}

func TestHandleCreateValid(t *testing.T) {
	now := time.Date(2027, 1, 2, 8, 0, 0, 0, time.UTC)
	var gotName string
	var gotClean, gotDur int

	h := NewHandler(mockStore{
		fn: func(_ context.Context, name string, clean, dur int) (Score, error) {
			gotName, gotClean, gotDur = name, clean, dur
			return Score{
				ID:          42,
				PlayerName:  name,
				CleanCount:  clean,
				DurationSec: dur,
				CreatedAt:   now,
			}, nil
		},
	}, nil)

	tests := []struct {
		name      string
		body      string
		wantName  string
		wantClean int
		wantDur   int
	}{
		{
			name:      "normal payload with whitespace trim",
			body:      `{"player_name":"  Budi  ","clean_count":12,"duration_sec":65}`,
			wantName:  "Budi",
			wantClean: 12,
			wantDur:   65,
		},
		{
			name:      "zero clean_count allowed",
			body:      `{"player_name":"Pemula","clean_count":0,"duration_sec":10}`,
			wantName:  "Pemula",
			wantClean: 0,
			wantDur:   10,
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodPost, "/api/score", strings.NewReader(tc.body))
			rec := httptest.NewRecorder()

			h.HandleCreate(rec, req)

			if rec.Code != http.StatusCreated {
				t.Fatalf("expected 201, got %d: %s", rec.Code, rec.Body.String())
			}
			if gotName != tc.wantName || gotClean != tc.wantClean || gotDur != tc.wantDur {
				t.Fatalf("unexpected store args: (%q, %d, %d)", gotName, gotClean, gotDur)
			}

			var resp Score
			if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
				t.Fatalf("failed to decode response: %v", err)
			}
			if resp.ID != 42 || resp.PlayerName != tc.wantName {
				t.Fatalf("unexpected response: %+v", resp)
			}
		})
	}
}

func TestHandleCreateValidationErrors(t *testing.T) {
	h := NewHandler(mockStore{
		fn: func(_ context.Context, _ string, _, _ int) (Score, error) {
			t.Fatal("store should not be called on invalid payload")
			return Score{}, nil
		},
	}, nil)

	tests := []struct {
		name string
		body string
	}{
		{"missing player_name", `{"clean_count":5,"duration_sec":30}`},
		{"blank player_name", `{"player_name":"   ","clean_count":5,"duration_sec":30}`},
		{"too long player_name", `{"player_name":"` + strings.Repeat("a", 33) + `","clean_count":5,"duration_sec":30}`},
		{"control char player_name", `{"player_name":"Budi\nHack","clean_count":5,"duration_sec":30}`},
		{"missing clean_count", `{"player_name":"Budi","duration_sec":30}`},
		{"negative clean_count", `{"player_name":"Budi","clean_count":-1,"duration_sec":30}`},
		{"missing duration_sec", `{"player_name":"Budi","clean_count":5}`},
		{"zero duration_sec", `{"player_name":"Budi","clean_count":5,"duration_sec":0}`},
		{"unknown field", `{"player_name":"Budi","clean_count":5,"duration_sec":30,"extra":true}`},
		{"malformed json", `{"player_name":"Budi"`},
		{"trailing json", `{"player_name":"Budi","clean_count":5,"duration_sec":30} {"x":1}`},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodPost, "/api/score", strings.NewReader(tc.body))
			rec := httptest.NewRecorder()

			h.HandleCreate(rec, req)

			if rec.Code != http.StatusBadRequest {
				t.Fatalf("expected 400, got %d: %s", rec.Code, rec.Body.String())
			}
		})
	}
}

func TestHandleCreateStoreError(t *testing.T) {
	h := NewHandler(mockStore{
		fn: func(_ context.Context, _ string, _, _ int) (Score, error) {
			return Score{}, errors.New("db down")
		},
	}, nil)

	req := httptest.NewRequest(http.MethodPost, "/api/score", strings.NewReader(`{"player_name":"Budi","clean_count":5,"duration_sec":30}`))
	rec := httptest.NewRecorder()

	h.HandleCreate(rec, req)

	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("expected 500, got %d", rec.Code)
	}
}

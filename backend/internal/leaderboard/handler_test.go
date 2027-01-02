package leaderboard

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
	fn func(ctx context.Context, limit int) ([]Entry, error)
}

func (m mockStore) ListTop(ctx context.Context, limit int) ([]Entry, error) {
	return m.fn(ctx, limit)
}

func TestHandleListLimits(t *testing.T) {
	var gotLimit int
	now := time.Date(2027, 1, 2, 8, 0, 0, 0, time.UTC)

	h := NewHandler(mockStore{
		fn: func(_ context.Context, limit int) ([]Entry, error) {
			gotLimit = limit
			return []Entry{
				{Rank: 1, ID: 10, PlayerName: "Sari", CleanCount: 20, DurationSec: 60, CreatedAt: now},
			}, nil
		},
	}, nil)

	tests := []struct {
		name      string
		target    string
		wantLimit int
	}{
		{"default limit", "/api/leaderboard", 10},
		{"custom limit", "/api/leaderboard?limit=5", 5},
		{"clamped max limit", "/api/leaderboard?limit=200", 50},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodGet, tc.target, nil)
			rec := httptest.NewRecorder()

			h.HandleList(rec, req)

			if rec.Code != http.StatusOK {
				t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
			}
			if gotLimit != tc.wantLimit {
				t.Fatalf("expected limit %d, got %d", tc.wantLimit, gotLimit)
			}

			var resp Response
			if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
				t.Fatalf("failed to decode response: %v", err)
			}
			if resp.Count != 1 || len(resp.Entries) != 1 || resp.Entries[0].Rank != 1 {
				t.Fatalf("unexpected response: %+v", resp)
			}
		})
	}
}

func TestHandleListInvalidLimit(t *testing.T) {
	h := NewHandler(mockStore{
		fn: func(_ context.Context, _ int) ([]Entry, error) {
			t.Fatal("store should not be called on invalid limit")
			return nil, nil
		},
	}, nil)

	for _, target := range []string{"/api/leaderboard?limit=0", "/api/leaderboard?limit=-3", "/api/leaderboard?limit=abc"} {
		req := httptest.NewRequest(http.MethodGet, target, nil)
		rec := httptest.NewRecorder()
		h.HandleList(rec, req)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("expected 400 for %s, got %d", target, rec.Code)
		}
	}
}

func TestHandleListEmptySliceIsArray(t *testing.T) {
	h := NewHandler(mockStore{
		fn: func(_ context.Context, _ int) ([]Entry, error) {
			return nil, nil
		},
	}, nil)

	req := httptest.NewRequest(http.MethodGet, "/api/leaderboard", nil)
	rec := httptest.NewRecorder()
	h.HandleList(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	if !strings.Contains(rec.Body.String(), `"entries":[]`) {
		t.Fatalf("expected empty JSON array, got %s", rec.Body.String())
	}
}

func TestHandleListStoreError(t *testing.T) {
	h := NewHandler(mockStore{
		fn: func(_ context.Context, _ int) ([]Entry, error) {
			return nil, errors.New("query failed")
		},
	}, nil)

	req := httptest.NewRequest(http.MethodGet, "/api/leaderboard", nil)
	rec := httptest.NewRecorder()
	h.HandleList(rec, req)

	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("expected 500, got %d", rec.Code)
	}
}

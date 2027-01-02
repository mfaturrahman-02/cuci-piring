package leaderboard

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	defaultLimit = 10
	maxLimit     = 50
)

// Entry represents a ranked leaderboard item.
type Entry struct {
	Rank        int       `json:"rank"`
	ID          int64     `json:"id"`
	PlayerName  string    `json:"player_name"`
	CleanCount  int       `json:"clean_count"`
	DurationSec int       `json:"duration_sec"`
	CreatedAt   time.Time `json:"created_at"`
}

// Response is the JSON response envelope for GET /api/leaderboard.
type Response struct {
	Entries []Entry `json:"entries"`
	Count   int     `json:"count"`
}

// Store abstracts leaderboard queries for handler testing.
type Store interface {
	ListTop(ctx context.Context, limit int) ([]Entry, error)
}

// PostgresStore queries ranked scores from PostgreSQL.
type PostgresStore struct {
	pool *pgxpool.Pool
}

// NewPostgresStore creates a Postgres-backed leaderboard store.
func NewPostgresStore(pool *pgxpool.Pool) *PostgresStore {
	return &PostgresStore{pool: pool}
}

const listTopSQL = `
SELECT id, player_name, clean_count, duration_sec, created_at
FROM scores
ORDER BY clean_count DESC, duration_sec ASC, created_at ASC
LIMIT $1
`

// ListTop retrieves the top scores ordered by highest clean_count then fastest duration_sec.
func (s *PostgresStore) ListTop(ctx context.Context, limit int) ([]Entry, error) {
	rows, err := s.pool.Query(ctx, listTopSQL, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	entries := make([]Entry, 0, limit)
	rank := 1
	for rows.Next() {
		var entry Entry
		if err := rows.Scan(
			&entry.ID,
			&entry.PlayerName,
			&entry.CleanCount,
			&entry.DurationSec,
			&entry.CreatedAt,
		); err != nil {
			return nil, err
		}
		entry.Rank = rank
		rank++
		entries = append(entries, entry)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}

	return entries, nil
}

// Handler handles HTTP requests for the leaderboard.
type Handler struct {
	store  Store
	logger *slog.Logger
}

// NewHandler creates a leaderboard HTTP handler.
func NewHandler(store Store, logger *slog.Logger) *Handler {
	if logger == nil {
		logger = slog.Default()
	}
	return &Handler{store: store, logger: logger}
}

// HandleList returns ranked top scores (GET /api/leaderboard).
func (h *Handler) HandleList(w http.ResponseWriter, r *http.Request) {
	limit := defaultLimit
	if rawLimit := r.URL.Query().Get("limit"); rawLimit != "" {
		parsed, err := strconv.Atoi(rawLimit)
		if err != nil || parsed <= 0 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "limit must be a positive integer"})
			return
		}
		if parsed > maxLimit {
			parsed = maxLimit
		}
		limit = parsed
	}

	entries, err := h.store.ListTop(r.Context(), limit)
	if err != nil {
		h.logger.Error("failed to query leaderboard", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to load leaderboard"})
		return
	}
	if entries == nil {
		entries = []Entry{}
	}

	writeJSON(w, http.StatusOK, Response{
		Entries: entries,
		Count:   len(entries),
	})
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

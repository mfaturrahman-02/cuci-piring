package score

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	maxBodyBytes     = 4096
	maxPlayerNameLen = 32
	maxCleanCount    = 100000
	maxDurationSec   = 86400
)

// Score represents a persisted score record.
type Score struct {
	ID          int64     `json:"id"`
	PlayerName  string    `json:"player_name"`
	CleanCount  int       `json:"clean_count"`
	DurationSec int       `json:"duration_sec"`
	CreatedAt   time.Time `json:"created_at"`
}

// CreateRequest defines the JSON payload for POST /api/score.
type CreateRequest struct {
	PlayerName  *string `json:"player_name"`
	CleanCount  *int    `json:"clean_count"`
	DurationSec *int    `json:"duration_sec"`
}

// Store abstracts score persistence for handler testing.
type Store interface {
	InsertScore(ctx context.Context, playerName string, cleanCount, durationSec int) (Score, error)
}

// PostgresStore persists scores using a pgx connection pool.
type PostgresStore struct {
	pool *pgxpool.Pool
}

// NewPostgresStore creates a Postgres-backed score store.
func NewPostgresStore(pool *pgxpool.Pool) *PostgresStore {
	return &PostgresStore{pool: pool}
}

const insertScoreSQL = `
INSERT INTO scores (player_name, clean_count, duration_sec)
VALUES ($1, $2, $3)
RETURNING id, player_name, clean_count, duration_sec, created_at
`

// InsertScore inserts a validated score into PostgreSQL and returns the created row.
func (s *PostgresStore) InsertScore(ctx context.Context, playerName string, cleanCount, durationSec int) (Score, error) {
	var created Score
	err := s.pool.QueryRow(ctx, insertScoreSQL, playerName, cleanCount, durationSec).Scan(
		&created.ID,
		&created.PlayerName,
		&created.CleanCount,
		&created.DurationSec,
		&created.CreatedAt,
	)
	if err != nil {
		return Score{}, err
	}
	return created, nil
}

// Handler handles HTTP requests for score submission.
type Handler struct {
	store  Store
	logger *slog.Logger
}

// NewHandler creates a score HTTP handler.
func NewHandler(store Store, logger *slog.Logger) *Handler {
	if logger == nil {
		logger = slog.Default()
	}
	return &Handler{store: store, logger: logger}
}

// HandleCreate validates and stores a new score record (POST /api/score).
func (h *Handler) HandleCreate(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, maxBodyBytes)
	defer r.Body.Close()

	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()

	var req CreateRequest
	if err := dec.Decode(&req); err != nil {
		var maxBytesErr *http.MaxBytesError
		if errors.As(err, &maxBytesErr) {
			writeJSON(w, http.StatusRequestEntityTooLarge, map[string]string{"error": "request body too large"})
			return
		}
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid JSON payload"})
		return
	}

	if err := dec.Decode(&struct{}{}); err != io.EOF {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "request body must contain a single JSON object"})
		return
	}

	playerName, cleanCount, durationSec, errMsg := validateRequest(req)
	if errMsg != "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": errMsg})
		return
	}

	created, err := h.store.InsertScore(r.Context(), playerName, cleanCount, durationSec)
	if err != nil {
		h.logger.Error("failed to insert score", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to save score"})
		return
	}

	writeJSON(w, http.StatusCreated, created)
}

func validateRequest(req CreateRequest) (string, int, int, string) {
	if req.PlayerName == nil {
		return "", 0, 0, "player_name is required"
	}
	name := strings.TrimSpace(*req.PlayerName)
	nameLen := utf8.RuneCountInString(name)
	if nameLen < 1 || nameLen > maxPlayerNameLen {
		return "", 0, 0, "player_name must be between 1 and 32 characters"
	}
	for _, r := range name {
		if unicode.IsControl(r) {
			return "", 0, 0, "player_name must not contain control characters"
		}
	}

	if req.CleanCount == nil {
		return "", 0, 0, "clean_count is required"
	}
	if *req.CleanCount < 0 || *req.CleanCount > maxCleanCount {
		return "", 0, 0, "clean_count must be between 0 and 100000"
	}

	if req.DurationSec == nil {
		return "", 0, 0, "duration_sec is required"
	}
	if *req.DurationSec <= 0 || *req.DurationSec > maxDurationSec {
		return "", 0, 0, "duration_sec must be between 1 and 86400"
	}

	return name, *req.CleanCount, *req.DurationSec, ""
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

package database

import (
	"context"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	pingTimeout   = 5 * time.Second
	healthTimeout = 3 * time.Second
)

const ensureSchemaSQL = `
CREATE TABLE IF NOT EXISTS scores (
    id BIGSERIAL PRIMARY KEY,
    player_name VARCHAR(32) NOT NULL,
    clean_count INT NOT NULL CHECK (clean_count >= 0),
    duration_sec INT NOT NULL CHECK (duration_sec > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_scores_ranking
ON scores (clean_count DESC, duration_sec ASC);
`

// NewPool initializes a pgxpool tuned for serverless/free-tier PostgreSQL (e.g. Neon)
// and verifies connectivity with a ping.
func NewPool(ctx context.Context, databaseURL string) (*pgxpool.Pool, error) {
	poolCfg, err := pgxpool.ParseConfig(databaseURL)
	if err != nil {
		return nil, fmt.Errorf("parse database url: %w", err)
	}

	poolCfg.MaxConns = 5
	poolCfg.MinConns = 0
	poolCfg.MaxConnLifetime = 30 * time.Minute
	poolCfg.MaxConnIdleTime = 5 * time.Minute
	poolCfg.HealthCheckPeriod = 1 * time.Minute

	pool, err := pgxpool.NewWithConfig(ctx, poolCfg)
	if err != nil {
		return nil, fmt.Errorf("create pgx pool: %w", err)
	}

	pingCtx, cancel := context.WithTimeout(ctx, pingTimeout)
	defer cancel()

	if err := pool.Ping(pingCtx); err != nil {
		pool.Close()
		return nil, fmt.Errorf("ping database: %w", err)
	}

	return pool, nil
}

// HealthCheck verifies database reachability with a short timeout.
func HealthCheck(ctx context.Context, pool *pgxpool.Pool) error {
	if pool == nil {
		return fmt.Errorf("database pool is nil")
	}

	checkCtx, cancel := context.WithTimeout(ctx, healthTimeout)
	defer cancel()

	return pool.Ping(checkCtx)
}

// EnsureSchema runs the idempotent table and index creation SQL matching 001_scores.sql.
func EnsureSchema(ctx context.Context, pool *pgxpool.Pool) error {
	execCtx, cancel := context.WithTimeout(ctx, pingTimeout)
	defer cancel()

	if _, err := pool.Exec(execCtx, ensureSchemaSQL); err != nil {
		return fmt.Errorf("ensure scores schema: %w", err)
	}

	return nil
}

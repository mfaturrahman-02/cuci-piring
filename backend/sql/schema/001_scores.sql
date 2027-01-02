-- +goose Up
CREATE TABLE IF NOT EXISTS scores (
    id BIGSERIAL PRIMARY KEY,
    player_name VARCHAR(32) NOT NULL,
    clean_count INT NOT NULL CHECK (clean_count >= 0),
    duration_sec INT NOT NULL CHECK (duration_sec > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_scores_ranking
ON scores (clean_count DESC, duration_sec ASC);

-- +goose Down
DROP TABLE IF EXISTS scores;

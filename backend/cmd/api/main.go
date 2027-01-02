package main

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"slices"
	"syscall"
	"time"

	"github.com/mfaturrahman-02/cuci-piring/backend/internal/config"
	"github.com/mfaturrahman-02/cuci-piring/backend/internal/database"
	"github.com/mfaturrahman-02/cuci-piring/backend/internal/leaderboard"
	"github.com/mfaturrahman-02/cuci-piring/backend/internal/score"
	"github.com/mfaturrahman-02/cuci-piring/backend/internal/ws"
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))

	cfg, err := config.Load()
	if err != nil {
		logger.Error("invalid configuration", "error", err)
		os.Exit(1)
	}

	ctx := context.Background()
	pool, err := database.NewPool(ctx, cfg.DatabaseURL)
	if err != nil {
		logger.Error("failed to connect database", "error", err)
		os.Exit(1)
	}
	defer pool.Close()

	if cfg.AutoMigrate {
		if err := database.EnsureSchema(ctx, pool); err != nil {
			logger.Error("failed to ensure database schema", "error", err)
			os.Exit(1)
		}
		logger.Info("database schema verified")
	}

	scoreStore := score.NewPostgresStore(pool)
	scoreHandler := score.NewHandler(scoreStore, logger)
	leaderboardHandler := leaderboard.NewHandler(leaderboard.NewPostgresStore(pool), logger)
	wsHub := ws.NewHub(scoreStore, logger)
	wsHandler := ws.NewHandler(wsHub, cfg.AllowedOrigins, logger)

	handler := newRouter(
		cfg.AllowedOrigins,
		func(checkCtx context.Context) error {
			return database.HealthCheck(checkCtx, pool)
		},
		scoreHandler,
		leaderboardHandler,
		wsHandler,
	)

	srv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           handler,
		ReadTimeout:       0, // Disabled so long-lived WebSocket connections are not dropped.
		ReadHeaderTimeout: 5 * time.Second,
		WriteTimeout:      0, // Disabled for WebSocket streaming; per-write timeouts live in ws.writePump.
		IdleTimeout:       60 * time.Second,
	}

	shutdownCtx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	errCh := make(chan error, 1)
	go func() {
		logger.Info("server listening", "port", cfg.Port, "allowed_origins", cfg.AllowedOrigins)
		if serveErr := srv.ListenAndServe(); serveErr != nil && !errors.Is(serveErr, http.ErrServerClosed) {
			errCh <- serveErr
		}
	}()

	select {
	case serveErr := <-errCh:
		logger.Error("server error", "error", serveErr)
		os.Exit(1)
	case <-shutdownCtx.Done():
		logger.Info("shutdown signal received")
	}

	ctxTimeout, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	if err := srv.Shutdown(ctxTimeout); err != nil {
		logger.Error("graceful shutdown failed", "error", err)
		os.Exit(1)
	}

	logger.Info("server stopped cleanly")
}

func newRouter(
	allowedOrigins []string,
	healthFn func(context.Context) error,
	scoreH *score.Handler,
	leaderboardH *leaderboard.Handler,
	wsH *ws.Handler,
) http.Handler {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		if healthFn != nil {
			if err := healthFn(r.Context()); err != nil {
				w.WriteHeader(http.StatusServiceUnavailable)
				_ = json.NewEncoder(w).Encode(map[string]string{"status": "error", "database": "unreachable"})
				return
			}
		}
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(map[string]string{"status": "ok"})
	})

	if scoreH != nil {
		mux.HandleFunc("POST /api/score", scoreH.HandleCreate)
	}
	if leaderboardH != nil {
		mux.HandleFunc("GET /api/leaderboard", leaderboardH.HandleList)
	}
	if wsH != nil {
		mux.HandleFunc("GET /ws", wsH.HandleWS)
	}

	return corsMiddleware(allowedOrigins, mux)
}

func corsMiddleware(allowedOrigins []string, next http.Handler) http.Handler {
	allowAll := slices.Contains(allowedOrigins, "*")

	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := r.Header.Get("Origin")
		w.Header().Add("Vary", "Origin")

		allowed := false
		if origin != "" {
			if allowAll {
				w.Header().Set("Access-Control-Allow-Origin", "*")
				allowed = true
			} else if slices.Contains(allowedOrigins, origin) {
				w.Header().Set("Access-Control-Allow-Origin", origin)
				allowed = true
			}
		}

		if r.Method == http.MethodOptions {
			if origin != "" && !allowed {
				w.WriteHeader(http.StatusForbidden)
				return
			}
			w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
			w.Header().Set("Access-Control-Allow-Headers", "Content-Type")
			w.Header().Set("Access-Control-Max-Age", "86400")
			w.WriteHeader(http.StatusNoContent)
			return
		}

		next.ServeHTTP(w, r)
	})
}

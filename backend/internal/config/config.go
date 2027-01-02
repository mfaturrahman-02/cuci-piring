package config

import (
	"errors"
	"net/url"
	"os"
	"strings"
)

const (
	defaultPort          = "8080"
	defaultAllowedOrigin = "https://mfaturrahman-02.github.io,http://localhost:8060,http://127.0.0.1:8060"
)

// Config holds runtime configuration loaded from environment variables.
type Config struct {
	Port           string
	DatabaseURL    string
	AllowedOrigins []string
	AutoMigrate    bool
}

// Load reads and validates backend configuration from environment variables.
func Load() (Config, error) {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = defaultPort
	}

	databaseURL := strings.TrimSpace(os.Getenv("DATABASE_URL"))
	if databaseURL == "" {
		return Config{}, errors.New("DATABASE_URL environment variable is required")
	}

	rawOrigins := strings.TrimSpace(os.Getenv("ALLOWED_ORIGIN"))
	if rawOrigins == "" {
		rawOrigins = defaultAllowedOrigin
	}
	allowedOrigins := parseOrigins(rawOrigins)
	if len(allowedOrigins) == 0 {
		allowedOrigins = []string{defaultAllowedOrigin}
	}

	autoMigrate := true
	switch strings.ToLower(strings.TrimSpace(os.Getenv("AUTO_MIGRATE"))) {
	case "false", "0", "no":
		autoMigrate = false
	}

	return Config{
		Port:           port,
		DatabaseURL:    databaseURL,
		AllowedOrigins: allowedOrigins,
		AutoMigrate:    autoMigrate,
	}, nil
}

// parseOrigins splits comma-separated origins and normalizes URLs containing
// a path or trailing slash down to scheme://host.
func parseOrigins(raw string) []string {
	parts := strings.Split(raw, ",")
	out := make([]string, 0, len(parts))
	seen := make(map[string]struct{}, len(parts))

	for _, part := range parts {
		origin := strings.TrimSpace(part)
		if origin == "" {
			continue
		}
		if origin != "*" {
			if parsed, err := url.Parse(origin); err == nil && parsed.Scheme != "" && parsed.Host != "" {
				origin = parsed.Scheme + "://" + parsed.Host
			} else {
				origin = strings.TrimRight(origin, "/")
			}
		}
		if _, exists := seen[origin]; exists {
			continue
		}
		seen[origin] = struct{}{}
		out = append(out, origin)
	}

	return out
}

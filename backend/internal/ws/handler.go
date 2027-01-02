package ws

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"slices"
	"time"

	"github.com/coder/websocket"
)

const (
	wsReadLimitBytes = 1024
	wsWriteTimeout   = 5 * time.Second
)

// Handler upgrades HTTP requests to WebSocket connections managed by Hub.
type Handler struct {
	hub            *Hub
	allowedOrigins []string
	logger         *slog.Logger
}

// NewHandler creates a WebSocket HTTP handler.
func NewHandler(hub *Hub, allowedOrigins []string, logger *slog.Logger) *Handler {
	if logger == nil {
		logger = slog.Default()
	}
	return &Handler{
		hub:            hub,
		allowedOrigins: allowedOrigins,
		logger:         logger,
	}
}

// HandleWS serves GET /ws?room=<CODE>&name=<PLAYER_NAME>.
func (h *Handler) HandleWS(w http.ResponseWriter, r *http.Request) {
	origin := r.Header.Get("Origin")
	if !h.isOriginAllowed(origin) {
		writeHTTPError(w, http.StatusForbidden, "origin not allowed")
		return
	}

	roomCode, err := NormalizeRoomCode(r.URL.Query().Get("room"))
	if err != nil {
		writeHTTPError(w, http.StatusBadRequest, err.Error())
		return
	}

	if err := h.hub.CanJoin(roomCode); err != nil {
		writeHTTPError(w, http.StatusConflict, err.Error())
		return
	}

	conn, err := websocket.Accept(w, r, &websocket.AcceptOptions{
		InsecureSkipVerify: true, // Origin explicitly verified above.
	})
	if err != nil {
		h.logger.Warn("websocket accept failed", "error", err)
		return
	}
	conn.SetReadLimit(wsReadLimitBytes)

	room, player, err := h.hub.Join(roomCode, r.URL.Query().Get("name"))
	if err != nil {
		_ = conn.Close(websocket.StatusPolicyViolation, err.Error())
		return
	}

	defer func() {
		h.hub.Leave(room, player)
		_ = conn.CloseNow()
	}()

	ctx, cancel := context.WithCancel(r.Context())
	defer cancel()

	go h.writePump(ctx, cancel, conn, player)
	h.readPump(ctx, conn, room, player)
}

func (h *Handler) isOriginAllowed(origin string) bool {
	// Native desktop clients / CLI tools send no Origin header.
	if origin == "" {
		return true
	}
	if origin == "http://localhost:8060" || origin == "http://127.0.0.1:8060" {
		return true
	}
	if slices.Contains(h.allowedOrigins, "*") {
		return true
	}
	return slices.Contains(h.allowedOrigins, origin)
}

func (h *Handler) readPump(ctx context.Context, conn *websocket.Conn, room *Room, player *Player) {
	for {
		msgType, data, err := conn.Read(ctx)
		if err != nil {
			if websocket.CloseStatus(err) != websocket.StatusNormalClosure &&
				websocket.CloseStatus(err) != websocket.StatusGoingAway &&
				!errors.Is(err, context.Canceled) {
				h.logger.Debug("ws read ended", "room", room.code, "player", player.name, "error", err)
			}
			return
		}
		if msgType != websocket.MessageText {
			continue
		}

		var msg ClientMessage
		if err := json.Unmarshal(data, &msg); err != nil {
			continue
		}
		if msg.Type == "plate_done" {
			h.hub.HandlePlateDone(room, player)
		}
	}
}

func (h *Handler) writePump(ctx context.Context, cancel context.CancelFunc, conn *websocket.Conn, player *Player) {
	defer cancel()

	ticker := time.NewTicker(h.hub.pingInterval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case payload, ok := <-player.send:
			if !ok {
				_ = conn.Close(websocket.StatusNormalClosure, "room closed")
				return
			}
			writeCtx, writeCancel := context.WithTimeout(ctx, wsWriteTimeout)
			err := conn.Write(writeCtx, websocket.MessageText, payload)
			writeCancel()
			if err != nil {
				return
			}
		case <-ticker.C:
			pingCtx, pingCancel := context.WithTimeout(ctx, wsWriteTimeout)
			err := conn.Ping(pingCtx)
			pingCancel()
			if err != nil {
				return
			}
		}
	}
}

func writeHTTPError(w http.ResponseWriter, status int, msg string) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]string{"error": msg})
}

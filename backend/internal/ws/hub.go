package ws

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"log/slog"
	"math/big"
	"strings"
	"sync"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/mfaturrahman-02/cuci-piring/backend/internal/score"
)

const (
	maxPlayersPerRoom = 2
	roomCodeLen       = 4
	maxNameRunes      = 32
	roomCodeAlphabet  = "ABCDEFGHJKLMNPQRSTUVWXYZ"
	sendBufferSize    = 32

	defaultCountdownSec     = 3
	defaultRoundDurationSec = 60
	defaultMinPlateInterval = 350 * time.Millisecond
	defaultPingInterval     = 20 * time.Second
)

var (
	// ErrRoomFull is returned when a room already has 2 players.
	ErrRoomFull = errors.New("room is full")
	// ErrRoundInProgress is returned when a player attempts to join an active or finished room.
	ErrRoundInProgress = errors.New("round already in progress")
	// ErrInvalidRoomCode is returned when a provided room code does not match 4 alphanumeric chars.
	ErrInvalidRoomCode = errors.New("room code must be 4 uppercase letters or digits")
)

type roomState int

const (
	stateWaiting roomState = iota
	stateCountdown
	statePlaying
	stateFinished
)

// HubOptions allows configuring timings (especially useful for fast unit tests).
type HubOptions struct {
	CountdownSec     int
	RoundDurationSec int
	MinPlateInterval time.Duration
	PingInterval     time.Duration
	TickInterval     time.Duration
}

// Player represents a single WebSocket participant in a room.
type Player struct {
	id            string
	name          string
	score         int
	connected     bool
	lastPlateTime time.Time
	send          chan []byte
}

// Room holds state for one 1v1 match.
type Room struct {
	code         string
	state        roomState
	countdown    int
	remainingSec int
	players      []*Player
	cancelLoop   context.CancelFunc
	mu           sync.Mutex
}

// Hub manages active 1v1 rooms in memory.
type Hub struct {
	mu               sync.RWMutex
	rooms            map[string]*Room
	scoreStore       score.Store
	logger           *slog.Logger
	countdownSec     int
	roundDurationSec int
	minPlateInterval time.Duration
	pingInterval     time.Duration
	tickInterval     time.Duration
}

// NewHub constructs a Hub with production defaults (3s countdown, 60s round).
func NewHub(scoreStore score.Store, logger *slog.Logger) *Hub {
	return NewHubWithOptions(scoreStore, logger, HubOptions{})
}

// NewHubWithOptions constructs a Hub with custom timing options.
func NewHubWithOptions(scoreStore score.Store, logger *slog.Logger, opts HubOptions) *Hub {
	if logger == nil {
		logger = slog.Default()
	}
	countdown := opts.CountdownSec
	if countdown <= 0 {
		countdown = defaultCountdownSec
	}
	roundDur := opts.RoundDurationSec
	if roundDur <= 0 {
		roundDur = defaultRoundDurationSec
	}
	minInterval := opts.MinPlateInterval
	if minInterval <= 0 {
		minInterval = defaultMinPlateInterval
	}
	pingInterval := opts.PingInterval
	if pingInterval <= 0 {
		pingInterval = defaultPingInterval
	}
	tickInterval := opts.TickInterval
	if tickInterval <= 0 {
		tickInterval = time.Second
	}

	return &Hub{
		rooms:            make(map[string]*Room),
		scoreStore:       scoreStore,
		logger:           logger,
		countdownSec:     countdown,
		roundDurationSec: roundDur,
		minPlateInterval: minInterval,
		pingInterval:     pingInterval,
		tickInterval:     tickInterval,
	}
}

// RoomCount returns the number of currently active rooms in memory.
func (h *Hub) RoomCount() int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.rooms)
}

// NormalizeRoomCode trims and uppercases a room code; generates one if empty.
func NormalizeRoomCode(raw string) (string, error) {
	code := strings.ToUpper(strings.TrimSpace(raw))
	if code == "" {
		return generateRoomCode(), nil
	}
	if len(code) != roomCodeLen {
		return "", ErrInvalidRoomCode
	}
	for _, r := range code {
		if !((r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9')) {
			return "", ErrInvalidRoomCode
		}
	}
	return code, nil
}

// SanitizePlayerName trims whitespace, strips control characters, and bounds to 32 runes.
func SanitizePlayerName(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "Player"
	}
	var b strings.Builder
	count := 0
	for _, r := range trimmed {
		if unicode.IsControl(r) {
			continue
		}
		if count >= maxNameRunes {
			break
		}
		b.WriteRune(r)
		count++
	}
	name := strings.TrimSpace(b.String())
	if name == "" {
		return "Player"
	}
	return name
}

func generateRoomCode() string {
	buf := make([]byte, roomCodeLen)
	maxIdx := big.NewInt(int64(len(roomCodeAlphabet)))
	for i := 0; i < roomCodeLen; i++ {
		n, err := rand.Int(rand.Reader, maxIdx)
		if err != nil {
			buf[i] = roomCodeAlphabet[i%len(roomCodeAlphabet)]
			continue
		}
		buf[i] = roomCodeAlphabet[n.Int64()]
	}
	return string(buf)
}

func generatePlayerID() string {
	b := make([]byte, 8)
	_, _ = rand.Read(b)
	const hexChars = "0123456789abcdef"
	out := make([]byte, 16)
	for i, v := range b {
		out[i*2] = hexChars[v>>4]
		out[i*2+1] = hexChars[v&0x0f]
	}
	return string(out)
}

// CanJoin validates pre-upgrade whether a room can accept another player.
func (h *Hub) CanJoin(code string) error {
	h.mu.RLock()
	room, exists := h.rooms[code]
	h.mu.RUnlock()
	if !exists {
		return nil
	}
	room.mu.Lock()
	defer room.mu.Unlock()
	if room.state != stateWaiting {
		return ErrRoundInProgress
	}
	if countConnected(room.players) >= maxPlayersPerRoom {
		return ErrRoomFull
	}
	return nil
}

// Join adds a player to the room (creating it if needed) and starts countdown when 2 players join.
func (h *Hub) Join(code, rawName string) (*Room, *Player, error) {
	name := SanitizePlayerName(rawName)

	h.mu.Lock()
	room, exists := h.rooms[code]
	if !exists {
		room = &Room{
			code:    code,
			state:   stateWaiting,
			players: make([]*Player, 0, maxPlayersPerRoom),
		}
		h.rooms[code] = room
	}
	room.mu.Lock()
	h.mu.Unlock()

	if room.state != stateWaiting {
		room.mu.Unlock()
		return nil, nil, ErrRoundInProgress
	}
	if countConnected(room.players) >= maxPlayersPerRoom {
		room.mu.Unlock()
		return nil, nil, ErrRoomFull
	}

	// Ensure player names are distinguishable inside the same room.
	for _, existing := range room.players {
		if existing.name == name {
			suffix := " (2)"
			if utf8.RuneCountInString(name)+len(suffix) > maxNameRunes {
				runes := []rune(name)
				name = string(runes[:maxNameRunes-len(suffix)])
			}
			name = name + suffix
			break
		}
	}

	player := &Player{
		id:        generatePlayerID(),
		name:      name,
		score:     0,
		connected: true,
		send:      make(chan []byte, sendBufferSize),
	}
	room.players = append(room.players, player)

	startCountdown := countConnected(room.players) == maxPlayersPerRoom
	if startCountdown {
		room.state = stateCountdown
		room.countdown = h.countdownSec
		ctx, cancel := context.WithCancel(context.Background())
		room.cancelLoop = cancel
		h.broadcastLocked(room, LobbyStateMessage{
			Type:      "lobby_state",
			Room:      room.code,
			Countdown: room.countdown,
			Players:   snapshotPlayers(room.players),
		})
		room.mu.Unlock()
		go h.runMatchLoop(ctx, room)
		return room, player, nil
	}

	h.broadcastLocked(room, LobbyStateMessage{
		Type:      "lobby_state",
		Room:      room.code,
		Countdown: 0,
		Players:   snapshotPlayers(room.players),
	})
	room.mu.Unlock()
	return room, player, nil
}

// HandlePlateDone processes a plate_done message with server-side anti-spam throttling.
func (h *Hub) HandlePlateDone(room *Room, player *Player) {
	now := time.Now()
	room.mu.Lock()
	defer room.mu.Unlock()

	if room.state != statePlaying || !player.connected {
		return
	}
	if !player.lastPlateTime.IsZero() && now.Sub(player.lastPlateTime) < h.minPlateInterval {
		return
	}
	player.lastPlateTime = now
	player.score++

	h.broadcastLocked(room, StateUpdateMessage{
		Type:         "state_update",
		RemainingSec: room.remainingSec,
		Players:      snapshotPlayers(room.players),
	})
}

// Leave removes or disconnects a player and cleans up the room when empty.
func (h *Hub) Leave(room *Room, player *Player) {
	room.mu.Lock()
	if !player.connected {
		room.mu.Unlock()
		return
	}
	player.connected = false
	close(player.send)

	switch room.state {
	case stateWaiting, stateCountdown:
		// Remove player completely so another player can join cleanly.
		filtered := room.players[:0]
		for _, p := range room.players {
			if p.id != player.id {
				filtered = append(filtered, p)
			}
		}
		room.players = filtered

		if room.cancelLoop != nil {
			room.cancelLoop()
			room.cancelLoop = nil
		}
		room.state = stateWaiting
		room.countdown = 0

		if len(room.players) == 0 {
			room.mu.Unlock()
			h.removeRoom(room.code, room)
			return
		}
		h.broadcastLocked(room, LobbyStateMessage{
			Type:      "lobby_state",
			Room:      room.code,
			Countdown: 0,
			Players:   snapshotPlayers(room.players),
		})
		room.mu.Unlock()
	case statePlaying:
		// Keep player's score for end-of-round results unless everyone disconnected.
		if countConnected(room.players) == 0 {
			if room.cancelLoop != nil {
				room.cancelLoop()
				room.cancelLoop = nil
			}
			room.state = stateFinished
			room.mu.Unlock()
			h.removeRoom(room.code, room)
			return
		}
		room.mu.Unlock()
	default:
		if countConnected(room.players) == 0 {
			room.mu.Unlock()
			h.removeRoom(room.code, room)
			return
		}
		room.mu.Unlock()
	}
}

func (h *Hub) runMatchLoop(ctx context.Context, room *Room) {
	ticker := time.NewTicker(h.tickInterval)
	defer ticker.Stop()

	// Countdown phase (default: 3 -> 2 -> 1 -> start)
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			room.mu.Lock()
			if room.state != stateCountdown || countConnected(room.players) < maxPlayersPerRoom {
				room.mu.Unlock()
				return
			}
			room.countdown--
			if room.countdown > 0 {
				h.broadcastLocked(room, LobbyStateMessage{
					Type:      "lobby_state",
					Room:      room.code,
					Countdown: room.countdown,
					Players:   snapshotPlayers(room.players),
				})
				room.mu.Unlock()
				continue
			}

			room.state = statePlaying
			room.remainingSec = h.roundDurationSec
			playersSnap := snapshotPlayers(room.players)
			h.broadcastLocked(room, RoundStartMessage{
				Type:        "round_start",
				DurationSec: h.roundDurationSec,
				Players:     playersSnap,
			})
			h.broadcastLocked(room, StateUpdateMessage{
				Type:         "state_update",
				RemainingSec: room.remainingSec,
				Players:      playersSnap,
			})
			room.mu.Unlock()
			goto playing
		}
	}

playing:
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			room.mu.Lock()
			if room.state != statePlaying {
				room.mu.Unlock()
				return
			}
			room.remainingSec--
			if room.remainingSec > 0 {
				h.broadcastLocked(room, StateUpdateMessage{
					Type:         "state_update",
					RemainingSec: room.remainingSec,
					Players:      snapshotPlayers(room.players),
				})
				room.mu.Unlock()
				continue
			}

			room.state = stateFinished
			playersSnap := snapshotPlayers(room.players)
			winner, isDraw := resolveWinner(playersSnap)
			h.broadcastLocked(room, RoundEndMessage{
				Type:    "round_end",
				Winner:  winner,
				IsDraw:  isDraw,
				Players: playersSnap,
			})
			room.mu.Unlock()

			h.persistScores(playersSnap)
			h.removeRoom(room.code, room)
			return
		}
	}
}

func (h *Hub) persistScores(players []PlayerState) {
	if h.scoreStore == nil {
		return
	}
	saveCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	for _, p := range players {
		if _, err := h.scoreStore.InsertScore(saveCtx, p.Name, p.Score, h.roundDurationSec); err != nil {
			h.logger.Error("failed to persist multiplayer score", "player", p.Name, "score", p.Score, "error", err)
		}
	}
}

func (h *Hub) removeRoom(code string, target *Room) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if current, exists := h.rooms[code]; exists && current == target {
		delete(h.rooms, code)
	}
}

func (h *Hub) broadcastLocked(room *Room, msg any) {
	data, err := json.Marshal(msg)
	if err != nil {
		h.logger.Error("failed to marshal ws message", "error", err)
		return
	}
	for _, p := range room.players {
		if !p.connected {
			continue
		}
		select {
		case p.send <- data:
		default:
			// Drop message if slow client buffer is full rather than blocking the room.
		}
	}
}

func snapshotPlayers(players []*Player) []PlayerState {
	out := make([]PlayerState, len(players))
	for i, p := range players {
		out[i] = PlayerState{
			Name:  p.name,
			Score: p.score,
		}
	}
	return out
}

func countConnected(players []*Player) int {
	n := 0
	for _, p := range players {
		if p.connected {
			n++
		}
	}
	return n
}

func resolveWinner(players []PlayerState) (string, bool) {
	if len(players) == 0 {
		return "", true
	}
	if len(players) == 1 {
		return players[0].Name, false
	}
	best := players[0]
	draw := false
	for _, p := range players[1:] {
		if p.Score > best.Score {
			best = p
			draw = false
		} else if p.Score == best.Score {
			draw = true
		}
	}
	if draw {
		return "", true
	}
	return best.Name, false
}

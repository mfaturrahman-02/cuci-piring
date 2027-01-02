package ws

// ClientMessage is a JSON command sent from a Godot client to the server.
type ClientMessage struct {
	Type string `json:"type"`
}

// PlayerState represents a player's current public state inside a room.
type PlayerState struct {
	Name  string `json:"name"`
	Score int    `json:"score"`
}

// LobbyStateMessage is broadcast while waiting for players or counting down.
type LobbyStateMessage struct {
	Type      string        `json:"type"`
	Room      string        `json:"room"`
	Countdown int           `json:"countdown"`
	Players   []PlayerState `json:"players"`
}

// RoundStartMessage signals the beginning of the authoritative 60-second round.
type RoundStartMessage struct {
	Type        string        `json:"type"`
	DurationSec int           `json:"duration_sec"`
	Players     []PlayerState `json:"players"`
}

// StateUpdateMessage broadcasts remaining time and player scores during play.
type StateUpdateMessage struct {
	Type         string        `json:"type"`
	RemainingSec int           `json:"remaining_sec"`
	Players      []PlayerState `json:"players"`
}

// RoundEndMessage announces the final result when the round timer expires.
type RoundEndMessage struct {
	Type    string        `json:"type"`
	Winner  string        `json:"winner"`
	IsDraw  bool          `json:"is_draw"`
	Players []PlayerState `json:"players"`
}

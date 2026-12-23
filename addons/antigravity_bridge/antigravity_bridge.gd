@tool
extends EditorPlugin

const DEFAULT_HOST := "127.0.0.1"
const DEFAULT_PORT := 6570
const CLIENT_TIMEOUT_MS := 5000
const MAX_REQUEST_BYTES := 4 * 1024 * 1024

var _server: TCPServer = null
var _clients: Array[Dictionary] = []
var _port: int = DEFAULT_PORT


func _enter_tree() -> void:
	var env_port := OS.get_environment("GODOT_BRIDGE_PORT").strip_edges()
	if not env_port.is_empty() and env_port.is_valid_int():
		var parsed := env_port.to_int()
		if parsed > 0 and parsed <= 65535:
			_port = parsed

	_server = TCPServer.new()
	var err := _server.listen(_port, DEFAULT_HOST)
	if err != OK:
		push_error("[Antigravity Bridge] Failed to listen on %s:%d (error %d)" % [DEFAULT_HOST, _port, err])
		_server = null
		return
	print("[Antigravity Bridge] Listening on http://%s:%d" % [DEFAULT_HOST, _port])


func _exit_tree() -> void:
	for client in _clients:
		var peer: StreamPeerTCP = client["peer"]
		peer.disconnect_from_host()
	_clients.clear()
	if _server != null:
		_server.stop()
		_server = null
		print("[Antigravity Bridge] Stopped")


func _process(_delta: float) -> void:
	if _server == null:
		return

	while _server.is_connection_available():
		var peer := _server.take_connection()
		if peer != null:
			peer.set_no_delay(true)
			_clients.append({
				"peer": peer,
				"buffer": PackedByteArray(),
				"write_buffer": PackedByteArray(),
				"write_offset": 0,
				"sending": false,
				"started_ms": Time.get_ticks_msec(),
			})

	var now := Time.get_ticks_msec()
	var i := _clients.size() - 1
	while i >= 0:
		var client := _clients[i]
		var peer: StreamPeerTCP = client["peer"]
		peer.poll()
		var status := peer.get_status()

		if status == StreamPeerTCP.STATUS_ERROR or status == StreamPeerTCP.STATUS_NONE:
			_clients.remove_at(i)
			i -= 1
			continue

		if now - int(client["started_ms"]) > CLIENT_TIMEOUT_MS:
			peer.disconnect_from_host()
			_clients.remove_at(i)
			i -= 1
			continue

		if bool(client["sending"]):
			var out_buf: PackedByteArray = client["write_buffer"]
			var offset := int(client["write_offset"])
			if offset < out_buf.size():
				var slice := out_buf.slice(offset, out_buf.size())
				var res := peer.put_partial_data(slice)
				if res[0] != OK:
					peer.disconnect_from_host()
					_clients.remove_at(i)
					i -= 1
					continue
				offset += int(res[1])
				client["write_offset"] = offset
			if offset >= out_buf.size():
				peer.disconnect_from_host()
				_clients.remove_at(i)
			i -= 1
			continue

		if status == StreamPeerTCP.STATUS_CONNECTED:
			var avail := peer.get_available_bytes()
			if avail > 0:
				var read_res := peer.get_data(avail)
				if read_res[0] == OK:
					var buf: PackedByteArray = client["buffer"]
					buf.append_array(read_res[1])
					client["buffer"] = buf
					if buf.size() > MAX_REQUEST_BYTES:
						_queue_response(client, 413, "Payload Too Large", {"ok": false, "error": "Request exceeds max size"})
						i -= 1
						continue
					var parsed := _try_parse_http_request(buf)
					if parsed["ready"]:
						if parsed.has("error"):
							_queue_response(client, 400, "Bad Request", {"ok": false, "error": str(parsed["error"])})
						else:
							var response := _route_request(str(parsed["method"]), str(parsed["path"]), str(parsed["body"]))
							_queue_response(client, int(response["status"]), str(response["reason"]), response["data"])
		i -= 1


func _try_parse_http_request(buf: PackedByteArray) -> Dictionary:
	var sep := PackedByteArray([13, 10, 13, 10])
	var header_end := _find_bytes(buf, sep)
	if header_end < 0:
		return {"ready": false}

	var header_text := buf.slice(0, header_end).get_string_from_utf8()
	var lines := header_text.split("\r\n", false)
	if lines.is_empty():
		return {"ready": true, "error": "Empty HTTP request"}

	var req_parts := lines[0].split(" ")
	if req_parts.size() < 2:
		return {"ready": true, "error": "Malformed HTTP request line"}

	var method := req_parts[0].to_upper()
	var full_path := req_parts[1]
	var path := full_path.split("?")[0]

	var content_length := 0
	for idx in range(1, lines.size()):
		var colon := lines[idx].find(":")
		if colon > 0:
			var key := lines[idx].substr(0, colon).strip_edges().to_lower()
			var val := lines[idx].substr(colon + 1).strip_edges()
			if key == "content-length" and val.is_valid_int():
				content_length = maxi(0, val.to_int())

	var body_start := header_end + 4
	if buf.size() - body_start < content_length:
		return {"ready": false}

	var body_bytes := buf.slice(body_start, body_start + content_length)
	return {
		"ready": true,
		"method": method,
		"path": path,
		"body": body_bytes.get_string_from_utf8(),
	}


func _find_bytes(haystack: PackedByteArray, needle: PackedByteArray) -> int:
	var h_len := haystack.size()
	var n_len := needle.size()
	if n_len == 0 or h_len < n_len:
		return -1
	for i in range(0, h_len - n_len + 1):
		var matched := true
		for j in range(n_len):
			if haystack[i + j] != needle[j]:
				matched = false
				break
		if matched:
			return i
	return -1


func _queue_response(client: Dictionary, status_code: int, reason: String, data: Dictionary) -> void:
	var body_bytes := JSON.stringify(data).to_utf8_buffer()
	var headers := "HTTP/1.1 %d %s\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status_code, reason, body_bytes.size()]
	var packet := headers.to_utf8_buffer()
	packet.append_array(body_bytes)
	client["write_buffer"] = packet
	client["write_offset"] = 0
	client["sending"] = true


func _route_request(method: String, path: String, body: String) -> Dictionary:
	if method == "GET" and path == "/health":
		return {
			"status": 200,
			"reason": "OK",
			"data": {
				"ok": true,
				"bridge": "antigravity_bridge",
				"version": "1.0.0",
				"port": _port,
				"godot_version": Engine.get_version_info(),
				"project_name": str(ProjectSettings.get_setting("application/config/name", "")),
				"project_path": ProjectSettings.globalize_path("res://"),
			},
		}

	if method == "POST" and path == "/command":
		var json := JSON.new()
		var parse_err := json.parse(body)
		if parse_err != OK or typeof(json.data) != TYPE_DICTIONARY:
			return {
				"status": 400,
				"reason": "Bad Request",
				"data": {"ok": false, "error": "Invalid JSON body"},
			}
		var req: Dictionary = json.data
		var action := str(req.get("action", "")).strip_edges()
		var params: Dictionary = req.get("params", {}) if typeof(req.get("params")) == TYPE_DICTIONARY else {}
		var result := _handle_command(action, params)
		return {
			"status": 200 if bool(result.get("ok", false)) else 400,
			"reason": "OK" if bool(result.get("ok", false)) else "Bad Request",
			"data": result,
		}

	return {
		"status": 404,
		"reason": "Not Found",
		"data": {"ok": false, "error": "Unknown route: %s %s" % [method, path]},
	}


func _handle_command(action: String, params: Dictionary) -> Dictionary:
	match action:
		"status":
			var root := EditorInterface.get_edited_scene_root()
			return {
				"ok": true,
				"bridge": "antigravity_bridge",
				"version": "1.0.0",
				"godot_version": Engine.get_version_info(),
				"project_name": str(ProjectSettings.get_setting("application/config/name", "")),
				"project_path": ProjectSettings.globalize_path("res://"),
				"is_playing": EditorInterface.is_playing_scene(),
				"playing_scene": EditorInterface.get_playing_scene(),
				"edited_scene": root.scene_file_path if root != null else "",
			}

		"get_open_scenes":
			return {
				"ok": true,
				"open_scenes": Array(EditorInterface.get_open_scenes()),
			}

		"get_edited_scene_tree":
			var root := EditorInterface.get_edited_scene_root()
			if root == null:
				return {"ok": false, "error": "No scene is currently open in the editor."}
			return {
				"ok": true,
				"scene_path": root.scene_file_path,
				"tree": _serialize_node(root, root),
			}

		"open_scene":
			var scene_path := str(params.get("scene_path", "")).strip_edges()
			if scene_path.is_empty():
				return {"ok": false, "error": "Missing params.scene_path"}
			EditorInterface.open_scene_from_path(scene_path)
			return {"ok": true, "scene_path": scene_path}

		"save_scene":
			var err := EditorInterface.save_scene()
			return {"ok": err == OK, "error_code": err}

		"save_all_scenes":
			EditorInterface.save_all_scenes()
			return {"ok": true}

		"reload_filesystem":
			EditorInterface.get_resource_filesystem().scan()
			return {"ok": true}

		"play_main_scene":
			EditorInterface.play_main_scene()
			return {"ok": true, "playing": "main"}

		"play_current_scene":
			EditorInterface.play_current_scene()
			return {"ok": true, "playing": "current"}

		"play_custom_scene":
			var scene_path := str(params.get("scene_path", "")).strip_edges()
			if scene_path.is_empty():
				return {"ok": false, "error": "Missing params.scene_path"}
			EditorInterface.play_custom_scene(scene_path)
			return {"ok": true, "playing": scene_path}

		"stop_playing":
			EditorInterface.stop_playing_scene()
			return {"ok": true, "stopped": true}

		"get_selected_nodes":
			var root := EditorInterface.get_edited_scene_root()
			var nodes := EditorInterface.get_selection().get_selected_nodes()
			var out: Array = []
			for n in nodes:
				out.append({
					"name": str(n.name),
					"type": n.get_class(),
					"path": "." if (root != null and n == root) else (str(root.get_path_to(n)) if root != null else str(n.get_path())),
				})
			return {"ok": true, "selected_nodes": out}

		"select_node":
			var root := EditorInterface.get_edited_scene_root()
			if root == null:
				return {"ok": false, "error": "No scene is currently open in the editor."}
			var node_path := str(params.get("node_path", ".")).strip_edges()
			var target: Node = root if (node_path.is_empty() or node_path == ".") else root.get_node_or_null(NodePath(node_path))
			if target == null:
				return {"ok": false, "error": "Node not found: %s" % node_path}
			var selection := EditorInterface.get_selection()
			selection.clear()
			selection.add_node(target)
			return {
				"ok": true,
				"selected_path": "." if target == root else str(root.get_path_to(target)),
				"name": str(target.name),
				"type": target.get_class(),
			}

		_:
			return {"ok": false, "error": "Unknown command action: %s" % action}


func _serialize_node(node: Node, root: Node) -> Dictionary:
	var script_res = node.get_script()
	var script_path := ""
	if script_res != null and script_res is Resource:
		script_path = (script_res as Resource).resource_path
	var groups: Array = []
	for g in node.get_groups():
		var gs := str(g)
		if not gs.begins_with("_"):
			groups.append(gs)
	var children: Array = []
	for child in node.get_children():
		children.append(_serialize_node(child, root))
	return {
		"name": str(node.name),
		"path": "." if node == root else str(root.get_path_to(node)),
		"type": node.get_class(),
		"script": script_path,
		"groups": groups,
		"scene_file_path": "" if node == root else node.scene_file_path,
		"children": children,
	}

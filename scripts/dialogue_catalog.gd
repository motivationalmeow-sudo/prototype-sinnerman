class_name DialogueCatalog
extends RefCounted
## Loads all player-facing narrative text from one editable JSON catalog.
##
## Add a conversation under a new id in data/dialogue.json, then assign that id
## to a StoryNPC or request it from main.gd. No dialogue wording belongs in the
## level scene or event script.

const DEFAULT_PATH: String = "res://data/dialogue.json"

var _conversations: Dictionary = {}


func load_file(path: String = DEFAULT_PATH) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Dialogue catalog cannot open: %s" % path)
		return false
	var parser := JSON.new()
	var error: Error = parser.parse(file.get_as_text())
	if error != OK:
		push_error("Dialogue catalog JSON error at line %d: %s" % [
			parser.get_error_line(), parser.get_error_message()])
		return false
	if not parser.data is Dictionary:
		push_error("Dialogue catalog root must be a JSON object")
		return false
	var root := parser.data as Dictionary
	var catalog: Variant = root.get("conversations", {})
	if not catalog is Dictionary:
		push_error("Dialogue catalog 'conversations' must be an object")
		return false
	var problems: Array[String] = []
	for raw_id: Variant in catalog.keys():
		var conversation_id := str(raw_id)
		var entries: Variant = catalog[raw_id]
		if conversation_id.strip_edges().is_empty():
			problems.append("conversation id cannot be empty")
		if not entries is Array or entries.is_empty():
			problems.append("'%s' must contain at least one line" % conversation_id)
			continue
		var line_number := 0
		for raw_line: Variant in entries:
			line_number += 1
			if not raw_line is Dictionary:
				problems.append("'%s' line %d must be an object" % [conversation_id, line_number])
				continue
			var line := raw_line as Dictionary
			if not line.get("speaker") is String or str(line.get("speaker", "")).strip_edges().is_empty():
				problems.append("'%s' line %d needs a speaker" % [conversation_id, line_number])
			if not line.get("text") is String or str(line.get("text", "")).strip_edges().is_empty():
				problems.append("'%s' line %d needs non-empty text" % [conversation_id, line_number])
	if not problems.is_empty():
		for problem in problems:
			push_error("Dialogue catalog: " + problem)
		return false
	_conversations = catalog
	return true


func lines(conversation_id: String) -> Array[Dictionary]:
	## Return validated copies so callers can safely hand entries to the HUD.
	var result: Array[Dictionary] = []
	var raw: Variant = _conversations.get(conversation_id, [])
	if not raw is Array:
		return result
	for item: Variant in raw:
		if not item is Dictionary:
			continue
		var entry := item as Dictionary
		var line_text := str(entry.get("text", "")).strip_edges()
		if line_text.is_empty():
			continue
		result.append({
			"speaker": str(entry.get("speaker", "")),
			"text": line_text,
		})
	return result


func text(conversation_id: String, fallback: String = "") -> String:
	## Short status beats use only the first line; longer conversations use lines().
	var conversation := lines(conversation_id)
	if conversation.is_empty():
		return fallback
	return str(conversation[0]["text"])


func copy(conversation_id: String, separator: String = "\n\n") -> String:
	## Join a sequence for non-interactive copy such as the title-card premise.
	var pieces := PackedStringArray()
	for entry in lines(conversation_id):
		pieces.append(str(entry["text"]))
	return separator.join(pieces)


func has_conversation(conversation_id: String) -> bool:
	return not lines(conversation_id).is_empty()

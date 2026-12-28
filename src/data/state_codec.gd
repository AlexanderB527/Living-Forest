extends RefCounted
class_name StateCodec
## Конверт {schema_version, checksum, state}; checksum = MD5 канонического JSON state
## (ключи отсортированы рекурсивно, целые числа нормализованы, чтобы JSON-roundtrip был стабилен).


static func canonicalize(value):
	match typeof(value):
		TYPE_DICTIONARY:
			var keys: Array = value.keys()
			keys.sort_custom(func(a, b): return str(a) < str(b))
			var out := {}
			for key in keys:
				out[str(key)] = canonicalize(value[key])
			return out
		TYPE_ARRAY:
			var out_arr: Array = []
			for item in value:
				out_arr.append(canonicalize(item))
			return out_arr
		TYPE_FLOAT:
			if is_finite(value) and value == floor(value) and abs(value) < 9.0e15:
				return int(value)
			return value
		_:
			return value


static func canonical_json(state) -> String:
	return JSON.stringify(canonicalize(state))


static func checksum(state) -> String:
	return canonical_json(state).md5_text()


static func encode(state: Dictionary) -> String:
	var envelope := {
		"schema_version": SaveState.SCHEMA_VERSION,
		"checksum": checksum(state),
		"state": state,
	}
	return JSON.stringify(envelope)


static func decode(text: String) -> Dictionary:
	if text.is_empty():
		return {"ok": false, "error": "invalid_json", "state": {}}
	var parser := JSON.new()
	if parser.parse(text) != OK or typeof(parser.data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid_json", "state": {}}
	var envelope: Dictionary = parser.data
	var version = envelope.get("schema_version", null)
	if LFValidation.as_whole_int(version) == LFValidation.INVALID_INT:
		return {"ok": false, "error": "invalid_envelope", "state": {}}
	if LFValidation.as_whole_int(version) != SaveState.SCHEMA_VERSION:
		return {"ok": false, "error": "unsupported_schema", "state": {}}
	var payload = envelope.get("state", null)
	var stored_checksum = envelope.get("checksum", null)
	if typeof(payload) != TYPE_DICTIONARY or typeof(stored_checksum) != TYPE_STRING:
		return {"ok": false, "error": "invalid_envelope", "state": {}}
	if checksum(payload) != stored_checksum:
		return {"ok": false, "error": "checksum_mismatch", "state": {}}
	var validation := SaveState.validate(payload)
	if not validation.ok:
		return {"ok": false, "error": "invalid_state", "detail": validation.error, "state": {}}
	return {"ok": true, "error": "", "state": SaveState.normalize(payload)}

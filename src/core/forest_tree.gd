extends RefCounted
class_name ForestTree
## Модель дерева-награды. ID детерминирован: tree:<session_id>:<ordinal>.

var id: String = ""
var reward_session_id: String = ""
var ordinal: int = 0
var species: String = "pine"
var x: float = 0.0
var z: float = 0.0
var variation_seed: int = 0
var planted_utc_ms: int = 0
var growth_floor: int = 0


static func make_id(session_id: String, ordinal: int) -> String:
	return "tree:%s:%d" % [session_id, ordinal]


static func variation_for(forest_seed: int, session_id: String, ordinal: int) -> int:
	return abs(hash("%d:%s:%d" % [forest_seed, session_id, ordinal]))


func to_dict() -> Dictionary:
	return {
		"id": id,
		"reward_session_id": reward_session_id,
		"ordinal": ordinal,
		"species": species,
		"x": x,
		"z": z,
		"variation_seed": variation_seed,
		"planted_utc_ms": planted_utc_ms,
		"growth_floor": growth_floor,
	}


static func from_dict(data: Dictionary) -> ForestTree:
	var t := ForestTree.new()
	if typeof(data) != TYPE_DICTIONARY:
		return t
	t.id = str(data.get("id", ""))
	t.reward_session_id = str(data.get("reward_session_id", ""))
	t.ordinal = int(data.get("ordinal", 0))
	t.species = str(data.get("species", "pine"))
	t.x = float(data.get("x", 0.0))
	t.z = float(data.get("z", 0.0))
	t.variation_seed = int(data.get("variation_seed", 0))
	t.planted_utc_ms = int(data.get("planted_utc_ms", 0))
	t.growth_floor = int(data.get("growth_floor", 0))
	return t

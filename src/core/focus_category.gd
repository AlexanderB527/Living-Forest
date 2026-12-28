extends RefCounted
class_name FocusCategory
## Необязательная категория фокуса. Удаление = archived=true; сессии хранят category_id строкой.

var id: String = ""
var name: String = ""
var color: String = "#6b8f71"
var archived: bool = false


func to_dict() -> Dictionary:
	return {"id": id, "name": name, "color": color, "archived": archived}


static func from_dict(data: Dictionary) -> FocusCategory:
	var c := FocusCategory.new()
	if typeof(data) != TYPE_DICTIONARY:
		return c
	c.id = str(data.get("id", ""))
	c.name = str(data.get("name", ""))
	c.color = str(data.get("color", "#6b8f71"))
	c.archived = bool(data.get("archived", false))
	return c

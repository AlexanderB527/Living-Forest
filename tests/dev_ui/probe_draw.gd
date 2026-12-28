extends SceneTree
## Dev-only probe: draws every SaplingGrowth species once to catch polygon errors.

const SaplingScript = preload("res://src/presentation/sapling_growth.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var host := Control.new()
	root.add_child(host)
	for id in SaplingScript.SPECIES.keys():
		var preview := Control.new()
		preview.set_script(SaplingScript)
		preview.position = Vector2(20, 20)
		preview.size = Vector2(220, 220)
		host.add_child(preview)
		preview.set("species_id", id)
		preview.set("growth", 0.8)
		preview.queue_redraw()
		print("drew ", id)
	await process_frame
	await process_frame
	print("PROBE DONE")
	quit(0)

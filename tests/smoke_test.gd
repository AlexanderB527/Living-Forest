extends SceneTree

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_project_settings()
	_check_export_preset()
	await _check_main_scene()

	if _failures.is_empty():
		print("SMOKE PASS: Living Forest foundation project loaded and main scene is valid.")
		quit(0)
	else:
		for failure in _failures:
			print("SMOKE FAIL: ", failure)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _check_project_settings() -> void:
	_expect(int(ProjectSettings.get_setting("display/window/size/viewport_width")) == 720, "viewport_width must be 720")
	_expect(int(ProjectSettings.get_setting("display/window/size/viewport_height")) == 1280, "viewport_height must be 1280")
	_expect(int(ProjectSettings.get_setting("display/window/handheld/orientation")) == DisplayServer.SCREEN_PORTRAIT, "handheld orientation must be portrait")
	_expect(str(ProjectSettings.get_setting("display/window/stretch/mode")) == "canvas_items", "stretch mode must be canvas_items")
	_expect(str(ProjectSettings.get_setting("display/window/stretch/aspect")) == "expand", "stretch aspect must be expand")
	_expect(str(ProjectSettings.get_setting("rendering/renderer/rendering_method")) == "mobile", "rendering method must be mobile")
	_expect(str(ProjectSettings.get_setting("application/run/main_scene")) == "res://src/presentation/main.tscn", "main scene path is unexpected")


func _check_export_preset() -> void:
	var preset_file := FileAccess.open("res://export_presets.cfg", FileAccess.READ)
	_expect(preset_file != null, "export_presets.cfg must exist")
	if preset_file == null:
		return
	var text := preset_file.get_as_text()
	_expect(text.contains('name="Android Debug"'), "Android Debug export preset missing")
	_expect(text.contains('platform="Android"'), "export preset platform must be Android")
	_expect(text.contains('package/unique_name="com.livingforest.app"'), "Android package name is unexpected")
	_expect(text.contains("gradle_build/use_gradle_build=true"), "stage 002 expects Gradle build with Android plugin")
	_expect(text.contains("permissions/post_notifications=true"), "stage 002 expects notification permission")


func _check_main_scene() -> void:
	var packed := load("res://src/presentation/main.tscn") as PackedScene
	_expect(packed != null, "main scene failed to load")
	if packed == null:
		return

	var main := packed.instantiate()
	_expect(main != null, "main scene failed to instantiate")
	if main == null:
		return

	root.add_child(main)
	await process_frame

	_expect(main.get_node_or_null("Diorama") != null, "Diorama node missing")
	_expect(main.get_node_or_null("Diorama/Camera") is Camera3D, "Diorama camera missing")
	_expect(main.get_node_or_null("Diorama/DioramaRoot") != null, "DioramaRoot node missing")
	_expect(main.get_node_or_null("UI") is CanvasLayer, "UI layer missing")
	var title := main.get_node_or_null("UI/Screen/Title") as Label
	_expect(title != null and title.text == "Living Forest", "title label missing or wrong")

	main.queue_free()

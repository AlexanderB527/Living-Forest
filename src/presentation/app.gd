extends CanvasLayer
class_name LFApp
## Composition root and UI shell for Stage 002.
## Creates SystemClock, SaveStore, ForestRepository, FocusController and AndroidBridge,
## wires lifecycle notifications and owns all screens. Timer display is driven by controller snapshots;
## no business logic (time, rewards, persistence) lives in the UI.

const HomeScreenScript = preload("res://src/presentation/home_screen.gd")
const FocusScreenScript = preload("res://src/presentation/focus_screen.gd")
const CompleteScreenScript = preload("res://src/presentation/complete_screen.gd")
const RestScreenScript = preload("res://src/presentation/rest_screen.gd")
const StubScreenScript = preload("res://src/presentation/stub_screen.gd")
const StatisticsScreenScript = preload("res://src/presentation/statistics_screen.gd")
const SettingsScreenScript = preload("res://src/presentation/settings_screen.gd")
const UIFmtScript = preload("res://src/presentation/ui_format.gd")
const AndroidBridgeScript = preload("res://src/android/android_bridge.gd")
const AndroidClockScript = preload("res://src/android/android_clock.gd")
const FocusControllerScript = preload("res://src/controllers/focus_controller.gd")
const StatisticsControllerScript = preload("res://src/controllers/statistics_controller.gd")
const BackupControllerScript = preload("res://src/controllers/backup_controller.gd")
const WildlifeControllerScript = preload("res://src/controllers/wildlife_controller.gd")
const UpdateControllerScript = preload("res://src/controllers/update_controller.gd")
const SystemClockScript = preload("res://src/core/system_clock.gd")
const SaveStoreScript = preload("res://src/data/save_store.gd")
const ForestRepositoryScript = preload("res://src/data/forest_repository.gd")

const APP_VERSION := "0.4.0"
const DEFAULT_STORE_DIR := "user://living_forest"
const DURATION_PRESETS := [
	{"focus_minutes": 15, "rest_minutes": 5},
	{"focus_minutes": 25, "rest_minutes": 5},
	{"focus_minutes": 50, "rest_minutes": 10},
	{"focus_minutes": 90, "rest_minutes": 20},
]
const NOTIFICATION_TITLE := "Фокус завершён"
const NOTIFICATION_BODY := "Время концентрации истекло. Ваш саженец ждёт в Living Forest."
const POLL_INTERVAL := 0.2

## Test seams: set before add_child() to isolate UI tests from the real save directory.
var store_dir_override := ""
var clock_override: Variant = null
var bridge_override: Variant = null
var offset_minutes_override: Variant = null

var controller: Node
var bridge: RefCounted
var _repository: RefCounted = null
var _stats_controller: Node = null
var _backup_controller: Node = null
var _wildlife_controller: Node = null
var _update_controller: Node = null

var _diorama: Node = null
var _clock: Variant = null
var _home: Control
var _focus: Control
var _complete: Control
var _rest: Control
var _stub: Control
var _statistics: Control
var _settings: Control
var _durations: Array = []
var _ui_ready := false
var _screen := ""
var _poll_accum := 0.0
var _last_result: Dictionary = {}
var _effective_notification_status := ""
var _requested_permission_session := ""
var _rest_busy := false
var _wither_token := 0
var _current_planned_ms := 0
var _current_species := "pine"
var _focus_species := ""
var _last_cancel_reason := "user"
var _framing_serial := 0
var _last_wildlife_profile := ""
var _growth_refresh_accum := 0.0
var _touch_growth_accum := 0.0


func _ready() -> void:
	bridge = bridge_override if bridge_override != null else AndroidBridgeScript.new()
	var clock = clock_override if clock_override != null else AndroidClockScript.new(bridge)
	_clock = clock
	var store_dir := store_dir_override if store_dir_override != "" else DEFAULT_STORE_DIR
	var store = SaveStoreScript.new(store_dir.trim_suffix("/") + "/state.json")
	var repository = ForestRepositoryScript.new(store)
	_repository = repository
	controller = FocusControllerScript.new(clock, repository, bridge)
	add_child(controller)
	_stats_controller = StatisticsControllerScript.new(repository, controller)
	add_child(_stats_controller)
	_backup_controller = BackupControllerScript.new(repository, controller, Callable(), bridge)
	add_child(_backup_controller)
	_wildlife_controller = WildlifeControllerScript.new(repository, clock)
	add_child(_wildlife_controller)
	_update_controller = UpdateControllerScript.new()
	_update_controller.configure(bridge, APP_VERSION)
	add_child(_update_controller)
	_update_controller.state_changed.connect(_on_update_state_changed)
	_connect_wildlife()
	_last_wildlife_profile = str(controller.get_settings().get("performance_profile", "balanced"))
	_connect_controller()
	_build_ui()
	_setup_diorama()
	_ui_ready = true
	controller.reconcile()
	_wildlife_controller.reconcile()
	_sync_from_controller()
	_auto_check_updates.call_deferred()


func _auto_check_updates() -> void:
	if _update_controller != null and _update_controller.is_supported():
		_update_controller.check_for_updates()


func _on_update_requested() -> void:
	_on_navigate_requested("settings")
	if _update_controller == null:
		return
	var status := str(_update_controller.get_state().get("status", ""))
	if status == "available":
		_update_controller.download_update()
	if _settings != null and _settings.has_method("scroll_to_updates"):
		_settings.scroll_to_updates()


func _on_update_state_changed(state: Dictionary) -> void:
	if _settings != null and _settings.has_method("apply_update_state"):
		_settings.apply_update_state(state)
	if _home != null and _home.has_method("set_update_available"):
		var status := str(state.get("status", ""))
		_home.set_update_available(str(state.get("latest_version", "")) if status == "available" else "")


func _connect_wildlife() -> void:
	if _wildlife_controller != null and not _wildlife_controller.wildlife_changed.is_connected(_on_wildlife_changed):
		_wildlife_controller.wildlife_changed.connect(_on_wildlife_changed)


func _on_wildlife_changed(snapshot: Dictionary) -> void:
	_sync_diorama_wildlife(snapshot)


func _sync_diorama_wildlife(snapshot: Variant = null) -> void:
	if _diorama == null or _wildlife_controller == null:
		return
	if _diorama.has_method("set_wildlife_snapshot"):
		var snap: Dictionary = snapshot if typeof(snapshot) == TYPE_DICTIONARY else _wildlife_controller.get_snapshot()
		_diorama.set_wildlife_snapshot(snap, 1.0, 0.25)


func _connect_controller() -> void:
	controller.state_changed.connect(_on_state_changed)
	controller.session_started.connect(_on_session_started)
	controller.session_completed.connect(_on_session_completed)
	controller.session_cancelled.connect(_on_session_cancelled)
	controller.rest_changed.connect(_on_rest_changed)
	controller.notification_warning.connect(_on_notification_warning)


func _build_ui() -> void:
	var snapshot: Dictionary = controller.get_snapshot()
	var settings: Dictionary = snapshot.get("settings", {})
	_durations = _build_duration_list(settings)
	var selected_minutes := _selected_minutes_for(int(settings.get("focus_duration_ms", 1500000)))
	var species_ids: Array[String] = []
	for id in snapshot.get("species_list", []):
		species_ids.append(str(id))
	if species_ids.is_empty():
		species_ids.append("pine")
	var selected_species := str(settings.get("selected_species", species_ids[0]))
	if not species_ids.has(selected_species):
		selected_species = species_ids[0]
	_current_species = selected_species

	_home = HomeScreenScript.new()
	_home.name = "Screen"
	_home.durations = _durations
	_home.species_ids = species_ids
	add_child(_home)
	_home.set_selection(selected_minutes, selected_species)
	_home.start_requested.connect(_on_start_requested)
	_home.selection_changed.connect(_on_selection_changed)
	_home.navigate_requested.connect(_on_navigate_requested)
	_home.update_requested.connect(_on_update_requested)

	_focus = FocusScreenScript.new()
	_focus.name = "FocusScreen"
	_focus.visible = false
	add_child(_focus)
	_focus.cancel_confirmed.connect(_on_cancel_confirmed)
	_focus.set_species(selected_species)

	_complete = CompleteScreenScript.new()
	_complete.name = "CompleteScreen"
	_complete.visible = false
	add_child(_complete)
	_complete.rest_requested.connect(_on_start_rest_requested)
	_complete.home_requested.connect(_on_home_requested)

	_rest = RestScreenScript.new()
	_rest.name = "RestScreen"
	_rest.visible = false
	add_child(_rest)
	_rest.finish_requested.connect(_on_finish_rest_requested)
	_rest.close_requested.connect(_on_rest_close_requested)

	_stub = StubScreenScript.new()
	_stub.name = "StubScreen"
	_stub.visible = false
	add_child(_stub)
	_stub.back_requested.connect(_on_home_requested)

	_statistics = StatisticsScreenScript.new()
	_statistics.name = "StatisticsScreen"
	_statistics.visible = false
	add_child(_statistics)
	_statistics.configure(_stats_controller)
	_statistics.set_time_offset(_stats_offset_minutes())
	_statistics.navigate_requested.connect(_on_navigate_requested)

	_settings = SettingsScreenScript.new()
	_settings.name = "SettingsScreen"
	_settings.visible = false
	add_child(_settings)
	_settings.configure(_stats_controller, _backup_controller, controller, bridge, APP_VERSION, _update_controller)
	_settings.set_time_offset(_stats_offset_minutes())
	_settings.navigate_requested.connect(_on_navigate_requested)
	_settings.settings_changed.connect(_on_settings_changed)
	_settings.import_completed.connect(_on_import_completed)
	_settings.test_focus_requested.connect(_on_test_focus_requested)


func _build_duration_list(settings: Dictionary) -> Array:
	var list: Array = []
	for preset in DURATION_PRESETS:
		list.append(preset.duplicate())
	# Separate 1-minute test chip in the duration row (starts a 60000 ms session).
	list.append({"focus_minutes": 1, "rest_minutes": 5, "test": true})
	var focus_ms := int(settings.get("focus_duration_ms", 1500000))
	var rest_ms := int(settings.get("rest_duration_ms", 300000))
	if focus_ms > 0 and focus_ms % 60000 == 0:
		var minutes := focus_ms / 60000
		var found := false
		for entry in list:
			if int(entry["focus_minutes"]) == minutes:
				found = true
				break
		if not found:
			var rest_minutes := maxi(1, int(round(float(rest_ms) / 60000.0)))
			list.append({"focus_minutes": minutes, "rest_minutes": rest_minutes})
	return list


func _selected_minutes_for(focus_ms: int) -> int:
	for entry in _durations:
		if int(entry["focus_minutes"]) * 60000 == focus_ms:
			return int(entry["focus_minutes"])
	return int(_durations[1]["focus_minutes"]) if _durations.size() > 1 else int(_durations[0]["focus_minutes"])


func _rest_minutes_for(minutes: int) -> int:
	for entry in _durations:
		if int(entry["focus_minutes"]) == minutes:
			return int(entry["rest_minutes"])
	return 5


# --- Screen switching ---------------------------------------------------------------------

func _stats_offset_minutes() -> int:
	if offset_minutes_override != null and (typeof(offset_minutes_override) == TYPE_INT or typeof(offset_minutes_override) == TYPE_FLOAT):
		return int(offset_minutes_override)
	return UIFmtScript.utc_offset_minutes()


func _show_screen(screen_name: String) -> void:
	_screen = screen_name
	_home.visible = screen_name == "home"
	_focus.visible = screen_name == "focus"
	_complete.visible = screen_name == "complete"
	_rest.visible = screen_name == "rest"
	_stub.visible = screen_name == "stub"
	_statistics.visible = screen_name == "statistics"
	_settings.visible = screen_name == "settings"
	if screen_name != "focus":
		_focus.set_modal_closed()
	_update_diorama_framing.call_deferred()


func _setup_diorama() -> void:
	if get_parent() == null:
		return
	_diorama = get_parent().get_node_or_null("Diorama")
	if _diorama == null:
		return
	if get_viewport() != null and not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)


func _on_viewport_resized() -> void:
	_update_diorama_framing.call_deferred()


func _refresh_diorama() -> void:
	if _diorama == null or not _diorama.has_method("set_forest_state"):
		return
	var snapshot: Dictionary = controller.get_snapshot()
	var forest = snapshot.get("forest", {})
	var now_ms := -1
	if _clock != null and _clock.has_method("wall_utc_ms"):
		now_ms = int(_clock.wall_utc_ms())
	_diorama.set_forest_state(forest if typeof(forest) == TYPE_DICTIONARY else {}, now_ms)
	var count := int(snapshot.get("tree_count", 0))
	_home.set_forest_badge(count)
	if _screen == "stub" and _stub.current_section() == "forest":
		_stub.show_section("forest", count)
	_sync_diorama_wildlife()
	_update_diorama_framing.call_deferred()


func _update_diorama_framing() -> void:
	_framing_serial += 1
	var serial := _framing_serial
	# Wait one frame so the panel layout is measured before computing the effective diorama rect.
	await get_tree().process_frame
	if serial != _framing_serial:
		return
	if _diorama == null or not _diorama.has_method("set_frame_rect"):
		return
	var forest_view: bool = _screen == "stub" and _stub.current_section() == "forest"
	if _diorama.has_method("set_view_mode"):
		_diorama.set_view_mode("forest" if forest_view else "home")
	var rect: Rect2
	if forest_view:
		rect = _stub.get_diorama_rect()
	else:
		rect = _home.get_diorama_rect()
	if rect.size.x > 1.0 and rect.size.y > 1.0:
		_diorama.set_frame_rect(rect)


func _touch_growth() -> void:
	if controller != null and controller.has_method("touch_growth"):
		controller.touch_growth()


func _show_home() -> void:
	_touch_growth_if_leaving_forest()
	_sync_home_selection_from_settings()
	_show_screen("home")
	_refresh_diorama()


func _touch_growth_if_leaving_forest() -> void:
	if _screen == "stub" and _stub.current_section() == "forest":
		_touch_growth()


func _show_complete() -> void:
	var snapshot: Dictionary = controller.get_snapshot()
	var rest_ms := int(snapshot.get("settings", {}).get("rest_duration_ms", 300000))
	var rest_minutes := maxi(1, int(round(float(rest_ms) / 60000.0)))
	_complete.show_result(_last_result, rest_minutes)
	_show_screen("complete")


func _sync_from_controller() -> void:
	var snapshot: Dictionary = controller.get_snapshot()
	_last_result = _normalize_completion(snapshot.get("last_result", {})) if typeof(snapshot.get("last_result")) == TYPE_DICTIONARY and not (snapshot.get("last_result", {}) as Dictionary).is_empty() else {}
	match str(snapshot.get("state", "idle")):
		"focusing":
			_enter_focus(snapshot, true)
		"resting":
			_enter_rest(snapshot)
		"rest_finished":
			_show_rest_finished()
		"completed":
			_show_complete_from_snapshot(snapshot)
		"cancelled":
			_show_home()
			_home.show_status(_cancel_message())
		_:
			_show_home()
	_refresh_diorama()


func _show_complete_from_snapshot(snapshot: Dictionary) -> void:
	var last = snapshot.get("last_result", {})
	if typeof(last) == TYPE_DICTIONARY and not (last as Dictionary).is_empty():
		_last_result = _normalize_completion(last)
	elif _last_result.is_empty():
		_last_result = _result_from_history(snapshot)
	_show_complete()


func _result_from_history(snapshot: Dictionary) -> Dictionary:
	for session in controller.get_history():
		if typeof(session) == TYPE_DICTIONARY and str(session.get("status", "")) == "completed":
			var planned := int(session.get("planned_ms", 0))
			var successful := int(session.get("successful_ms", planned))
			return {
				"minutes": int(successful / 60000),
				"species_id": str(session.get("species", "pine")),
				"trees_gained": int(session.get("reward_count", 0)),
				"remainder_ms": int(snapshot.get("reward_remainder_ms", 0)),
				"is_test": bool(session.get("is_test", false)),
			}
	return {"minutes": 0, "species_id": "pine", "trees_gained": 0, "remainder_ms": int(snapshot.get("reward_remainder_ms", 0))}


# --- Controller signals -------------------------------------------------------------------

func _on_state_changed(snapshot: Dictionary) -> void:
	if not _ui_ready:
		return
	var state := str(snapshot.get("state", "idle"))
	match state:
		"focusing":
			_enter_focus(snapshot, false)
		"completed":
			_show_complete_from_snapshot(snapshot)
		"cancelled":
			_handle_cancelled()
		"resting":
			_enter_rest(snapshot)
		"rest_finished":
			_show_rest_finished()
		"idle":
			if _screen == "statistics":
				_statistics.refresh()
			elif _screen == "settings":
				_settings.refresh()
			else:
				_show_home()
	_refresh_diorama()


func _on_session_started(session: Dictionary) -> void:
	if not _ui_ready:
		return
	_last_result = {}
	_current_planned_ms = int(session.get("planned_ms", 0))
	_current_species = str(session.get("species", "pine"))
	_focus_species = ""
	if _screen == "focus":
		_focus.set_species(_current_species)
	_refresh_diorama()


func _on_session_completed(result: Dictionary) -> void:
	if not _ui_ready:
		return
	_last_result = _normalize_completion(result)
	_refresh_diorama()
	if _wildlife_controller != null:
		_wildlife_controller.reconcile()
	if _screen != "complete":
		_show_complete()


func _on_session_cancelled(result: Dictionary) -> void:
	_last_cancel_reason = str(result.get("cancel_reason", "user"))
	_last_result = {}
	_refresh_diorama()


func _on_rest_changed(_rest: Variant) -> void:
	if not _ui_ready:
		return
	if _screen == "rest" and controller.get_snapshot().get("state", "") == "resting":
		_refresh_rest_view(controller.get_snapshot())
	_refresh_diorama()


func _on_notification_warning(code: String) -> void:
	if not _ui_ready:
		return
	_effective_notification_status = code
	if code == "no_permission":
		var active = controller.get_snapshot().get("active_session")
		if typeof(active) == TYPE_DICTIONARY:
			_request_permission_once(active)
	_update_focus_warning()


# --- Focus / rest views -------------------------------------------------------------------

func _enter_focus(snapshot: Dictionary, reschedule: bool) -> void:
	_wither_token += 1
	_last_result = {}
	_focus_species = ""
	var active = snapshot.get("active_session")
	var session: Dictionary = active if typeof(active) == TYPE_DICTIONARY else {}
	_current_planned_ms = int(snapshot.get("planned_ms", session.get("planned_ms", 0)))
	_current_species = str(session.get("species", _current_species))
	_effective_notification_status = str(snapshot.get("notification_status", ""))
	_focus.reset_for_focus()
	_focus.set_species(_current_species)
	if reschedule or _effective_notification_status == "":
		_reschedule_for_snapshot(snapshot)
	_show_screen("focus")
	_refresh_focus_view(snapshot)
	_update_focus_warning()


func _refresh_focus_view(snapshot: Dictionary) -> void:
	if str(snapshot.get("state", "")) != "focusing":
		return
	var active = snapshot.get("active_session")
	if typeof(active) == TYPE_DICTIONARY:
		_current_species = str(active.get("species", _current_species))
		_current_planned_ms = int(active.get("planned_ms", _current_planned_ms))
	if _focus_species != _current_species:
		_focus_species = _current_species
		_focus.set_species(_current_species)
	var planned := int(snapshot.get("planned_ms", _current_planned_ms))
	var remaining := int(snapshot.get("remaining_ms", 0))
	_focus.apply_state(remaining, planned)


func _enter_rest(snapshot: Dictionary) -> void:
	_rest_busy = false
	_complete.set_rest_busy(false)
	_show_screen("rest")
	_refresh_rest_view(snapshot)


func _show_rest_finished() -> void:
	_show_screen("rest")
	_rest.show_finished()


func _refresh_rest_view(snapshot: Dictionary) -> void:
	if str(snapshot.get("state", "")) != "resting":
		return
	var planned := int(snapshot.get("planned_ms", 0))
	if planned <= 0:
		planned = int(snapshot.get("settings", {}).get("rest_duration_ms", 300000))
	_rest.show_rest_state(int(snapshot.get("remaining_ms", 0)), planned)


func _handle_cancelled() -> void:
	_wither_token += 1
	var token := _wither_token
	if _screen == "focus":
		await _focus.play_wither()
		if token != _wither_token:
			return
	controller.dismiss()
	_show_home()
	_home.show_status(_cancel_message())
	_update_diorama_framing.call_deferred()


func _cancel_message() -> String:
	if _last_cancel_reason == "clock_anomaly":
		return "Сессия отменена из-за смены часов. Минуты не засчитаны."
	return "Сессия отменена. Растение завяло, минуты не засчитаны."


func _normalize_completion(result: Dictionary) -> Dictionary:
	var session = result.get("session", {})
	var session_dict: Dictionary = session if typeof(session) == TYPE_DICTIONARY else {}
	var successful := int(session_dict.get("successful_ms", session_dict.get("planned_ms", _current_planned_ms)))
	var minutes := int(successful / 60000)
	if minutes <= 0 and _current_planned_ms > 0:
		minutes = int(_current_planned_ms / 60000)
	var species := str(session_dict.get("species", _current_species))
	var trees := int(result.get("reward_count", 0))
	if trees <= 0 and typeof(result.get("trees")) == TYPE_ARRAY:
		trees = (result.get("trees") as Array).size()
	var remainder := int(result.get("reward_remainder_ms", -1))
	if remainder < 0:
		remainder = int(controller.get_snapshot().get("reward_remainder_ms", 0))
	return {
		"minutes": minutes,
		"species_id": species,
		"trees_gained": trees,
		"remainder_ms": remainder,
		"is_test": bool(session_dict.get("is_test", false)),
	}


# --- Notifications and Android adapter ----------------------------------------------------

func _request_permission_once(active: Dictionary) -> void:
	if bridge == null or not bridge.is_available():
		return
	var session_id := str(active.get("id", ""))
	if session_id == "" or session_id == _requested_permission_session:
		return
	_requested_permission_session = session_id
	bridge.request_notification_permission()


func _reschedule_for_snapshot(snapshot: Dictionary) -> void:
	var settings: Dictionary = snapshot.get("settings", {})
	if not bool(settings.get("notifications_enabled", true)):
		_effective_notification_status = "disabled"
		return
	if bridge == null or not bridge.is_available():
		_effective_notification_status = "unavailable"
		return
	var active = snapshot.get("active_session")
	if typeof(active) != TYPE_DICTIONARY:
		_effective_notification_status = "unavailable"
		return
	if not bridge.has_notification_permission():
		_effective_notification_status = "no_permission"
		_request_permission_once(active)
		return
	_effective_notification_status = str(bridge.schedule_focus_end(
		str(active.get("id", "")),
		int(active.get("deadline_utc_ms", 0)),
		NOTIFICATION_TITLE,
		NOTIFICATION_BODY))


func _update_focus_warning() -> void:
	if not _ui_ready:
		return
	var settings: Dictionary = controller.get_snapshot().get("settings", {})
	if not bool(settings.get("notifications_enabled", true)):
		_focus.show_notice("")
		return
	match _effective_notification_status:
		"no_permission":
			_focus.show_notice("Уведомление о завершении не покажется: нет разрешения. Таймер работает.")
		"unavailable":
			_focus.show_notice("Уведомления о завершении недоступны на этом устройстве. Таймер работает.")
		"scheduled_inexact":
			_focus.show_notice("Уведомление может прийти с задержкой: точные будильники недоступны.")
		_:
			_focus.show_notice("")


# --- UI requests --------------------------------------------------------------------------

func _on_start_requested(minutes: int, species_id: String) -> void:
	if str(controller.get_snapshot().get("state", "")) == "focusing":
		return
	var default_category := str(controller.get_settings().get("selected_category_id", ""))
	var result: Dictionary = controller.start_focus(species_id, minutes * 60000, default_category)
	if not bool(result.get("ok", false)):
		_home.show_status(_friendly_error(str(result.get("error", "start_failed"))))
		_update_diorama_framing.call_deferred()
	else:
		_home.show_status("")


func _on_test_focus_requested() -> void:
	if str(controller.get_snapshot().get("state", "")) == "focusing":
		return
	var settings: Dictionary = controller.get_settings()
	var species_id := str(settings.get("selected_species", "pine"))
	var default_category := str(settings.get("selected_category_id", ""))
	var result: Dictionary = controller.start_focus(species_id, 60000, default_category)
	if not bool(result.get("ok", false)):
		_settings.show_status_message(_friendly_error(str(result.get("error", "start_failed"))))
	else:
		_settings.show_status_message("")


func _on_selection_changed(minutes: int, species_id: String) -> void:
	if minutes == 1:
		# The 1-minute test chip is ephemeral: it must not overwrite the saved focus/rest preset.
		var test_result: Dictionary = controller.update_settings({"selected_species": species_id})
		if not bool(test_result.get("ok", false)):
			_home.show_status(_friendly_error(str(test_result.get("error", "update_failed"))))
			_update_diorama_framing.call_deferred()
		return
	var rest_minutes := _rest_minutes_for(minutes)
	var result: Dictionary = controller.update_settings({
		"focus_duration_ms": minutes * 60000,
		"rest_duration_ms": rest_minutes * 60000,
		"selected_species": species_id,
	})
	if not bool(result.get("ok", false)):
		_home.show_status(_friendly_error(str(result.get("error", "update_failed"))))
		_update_diorama_framing.call_deferred()


func _on_cancel_confirmed() -> void:
	if str(controller.get_snapshot().get("state", "")) != "focusing":
		_focus.reset_cancel_controls()
		return
	var result: Dictionary = controller.cancel_focus()
	if bool(result.get("ok", false)):
		return
	if str(result.get("outcome", "")) == "completed":
		return
	_focus.reset_cancel_controls()
	_focus.show_error(_friendly_error(str(result.get("error", "cancel_failed"))))


func _on_start_rest_requested() -> void:
	if _rest_busy:
		return
	_rest_busy = true
	_complete.set_rest_busy(true)
	var rest_ms := int(controller.get_settings().get("rest_duration_ms", 300000))
	var result: Dictionary = controller.start_rest(rest_ms)
	if not bool(result.get("ok", false)):
		_rest_busy = false
		_complete.set_rest_busy(false)
		_complete.show_rest_error(_friendly_error(str(result.get("error", "rest_failed"))))


func _on_home_requested() -> void:
	var state := str(controller.get_snapshot().get("state", ""))
	if state in ["completed", "cancelled", "rest_finished"]:
		controller.dismiss()
	_show_home()
	_refresh_diorama()


func _on_finish_rest_requested() -> void:
	if str(controller.get_snapshot().get("state", "")) != "resting":
		return
	var result: Dictionary = controller.stop_rest()
	if not bool(result.get("ok", false)):
		_refresh_rest_view(controller.get_snapshot())


func _on_rest_close_requested() -> void:
	if str(controller.get_snapshot().get("state", "")) == "rest_finished":
		controller.dismiss()
	_show_home()


func _on_navigate_requested(section: String) -> void:
	if section != "forest" and _screen == "stub" and _stub.current_section() == "forest":
		_touch_growth()
	match section:
		"statistics":
			_statistics.set_time_offset(_stats_offset_minutes())
			_statistics.refresh()
			_show_screen("statistics")
		"settings":
			_settings.set_time_offset(_stats_offset_minutes())
			_settings.refresh()
			_show_screen("settings")
		"forest":
			var snapshot: Dictionary = controller.get_snapshot()
			_stub.show_section("forest", int(snapshot.get("tree_count", 0)))
			_show_screen("stub")
			_refresh_diorama()
		_:
			_on_home_requested()


func _on_settings_changed() -> void:
	_sync_home_selection_from_settings()
	var profile := str(controller.get_settings().get("performance_profile", "balanced"))
	if profile != _last_wildlife_profile:
		_last_wildlife_profile = profile
		if _wildlife_controller != null:
			_wildlife_controller.reconcile()
	_refresh_diorama()


func _sync_home_selection_from_settings() -> void:
	if _home == null:
		return
	var settings: Dictionary = controller.get_settings()
	var focus_ms := int(settings.get("focus_duration_ms", 1500000))
	var minutes := _selected_minutes_for(focus_ms)
	var species := str(settings.get("selected_species", "pine"))
	if _home.species_ids.has(species):
		_home.set_selection(minutes, species)


func _on_import_completed(_summary: Dictionary) -> void:
	if _wildlife_controller != null:
		_wildlife_controller.queue_free()
		_wildlife_controller = null
	_wildlife_controller = WildlifeControllerScript.new(_repository, _clock)
	add_child(_wildlife_controller)
	_connect_wildlife()
	_last_wildlife_profile = str(controller.get_settings().get("performance_profile", "balanced"))
	_wildlife_controller.reconcile()
	_touch_growth()
	_sync_home_selection_from_settings()
	_refresh_diorama()
	if _statistics != null:
		_statistics.set_time_offset(_stats_offset_minutes())
		_statistics.refresh()
	if _settings != null:
		_settings.set_time_offset(_stats_offset_minutes())
		_settings.refresh()


func _friendly_error(code: String) -> String:
	match code:
		"already_focusing":
			return "Сессия фокуса уже активна."
		"invalid_species":
			return "Неизвестный вид растения."
		"invalid_duration", "invalid_focus_duration":
			return "Недопустимая длительность."
		"invalid_category":
			return "Категория недоступна."
		"not_focusing":
			return "Нет активной сессии фокуса."
		"not_resting":
			return "Отдых не запущен."
		"invalid_state":
			return "Действие сейчас недоступно."
		"storage_write_failed", "persist_failed":
			return "Не удалось сохранить данные. Попробуйте ещё раз."
		_:
			return "Не удалось выполнить действие."


# --- Timer polling and Android lifecycle --------------------------------------------------

func _process(delta: float) -> void:
	if not _ui_ready:
		return
	if _wildlife_controller != null and (_screen == "home" or _screen == "stub"):
		_wildlife_controller.advance(int(delta * 1000.0))
	# Рост леса по календарному времени: не чаще раза в 60 с и только вне экрана фокуса.
	if _screen == "home" or (_screen == "stub" and _stub.current_section() == "forest"):
		_growth_refresh_accum += delta
		if _growth_refresh_accum >= 60.0:
			_growth_refresh_accum = 0.0
			_refresh_diorama()
		_touch_growth_accum += delta
		if _touch_growth_accum >= 3600.0:
			_touch_growth_accum = 0.0
			_touch_growth()
	_poll_accum += delta
	if _poll_accum < POLL_INTERVAL:
		return
	_poll_accum = 0.0
	var snapshot: Dictionary = controller.get_snapshot()
	var state := str(snapshot.get("state", ""))
	if state == "focusing":
		if int(snapshot.get("remaining_ms", 1)) <= 0:
			controller.reconcile()
			snapshot = controller.get_snapshot()
		if str(snapshot.get("state", "")) == "focusing" and _screen == "focus":
			_refresh_focus_view(snapshot)
	elif state == "resting":
		if int(snapshot.get("remaining_ms", 1)) <= 0:
			controller.reconcile()
			snapshot = controller.get_snapshot()
		if str(snapshot.get("state", "")) == "resting" and _screen == "rest":
			_refresh_rest_view(snapshot)


func _notification(what: int) -> void:
	if not _ui_ready:
		return
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			controller.reconcile()
			_touch_growth()
			if _wildlife_controller != null:
				_wildlife_controller.save_if_due()
		NOTIFICATION_APPLICATION_RESUMED:
			_on_resumed()
		NOTIFICATION_WM_CLOSE_REQUEST:
			controller.reconcile()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_on_back_requested()


func _on_back_requested() -> void:
	match _screen:
		"focus":
			_focus.request_cancel_confirmation()
		"complete", "stub":
			_on_home_requested()
		"statistics":
			_show_home()
		"settings":
			if not _settings.handle_back():
				_show_home()
		"rest":
			if str(controller.get_snapshot().get("state", "")) == "rest_finished":
				_on_rest_close_requested()


func _on_resumed() -> void:
	controller.reconcile()
	if _wildlife_controller != null:
		_wildlife_controller.reconcile()
	_refresh_diorama()
	var snapshot: Dictionary = controller.get_snapshot()
	var state := str(snapshot.get("state", ""))
	if state == "focusing":
		_reschedule_for_snapshot(snapshot)
		_update_focus_warning()
		_refresh_focus_view(snapshot)
	elif state == "resting":
		_refresh_rest_view(snapshot)
	elif state == "rest_finished" and _screen == "rest":
		_rest.show_finished()
	if _screen == "statistics":
		_statistics.set_time_offset(_stats_offset_minutes())
		_statistics.refresh()
	elif _screen == "settings":
		_settings.set_time_offset(_stats_offset_minutes())
		_settings.refresh()

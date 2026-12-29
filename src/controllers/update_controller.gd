extends Node
## In-app updater: checks the public GitHub Release, downloads the APK with SHA-256
## verification, and opens the Android system installer for an in-place update
## (same package id + same signing key => data is preserved, no uninstall needed).

signal state_changed(state: Dictionary)

const REPO := "AlexanderB527/Living-Forest"
const API_URL := "https://api.github.com/repos/AlexanderB527/Living-Forest/releases/latest"
const DOWNLOAD_DIR := "user://updates"
const CHECK_TIMEOUT_SEC := 20.0
const DOWNLOAD_TIMEOUT_SEC := 1800.0

var bridge: RefCounted = null
var current_version := "0.2.0"

var _state: Dictionary = {}
var _check_http: HTTPRequest = null
var _download_http: HTTPRequest = null
var _checking := false
var _downloading := false
var _target_path := ""
var _http_ready := false


func _ready() -> void:
	_ensure_http()
	if _state.is_empty():
		_state = _base_state()


func configure(bridge_ref: RefCounted, version: String) -> void:
	bridge = bridge_ref
	current_version = version
	_state = _base_state()


func get_state() -> Dictionary:
	if _state.is_empty():
		_state = _base_state()
	return _state.duplicate(true)


func is_supported() -> bool:
	return bridge != null and bridge.is_available() and bridge.has_method("install_update")


func _base_state() -> Dictionary:
	return {
		"status": "idle",
		"current_version": current_version,
		"latest_version": "",
		"message": "Проверка обновлений…",
		"error": "",
		"release_url": "",
		"release_notes": "",
		"asset_name": "",
		"asset_url": "",
		"asset_size": 0,
		"asset_sha256": "",
		"progress": 0.0,
		"apk_path": "",
	}


func _ensure_http() -> void:
	if _http_ready:
		return
	_http_ready = true
	_check_http = HTTPRequest.new()
	_check_http.name = "UpdateCheckHttp"
	_check_http.timeout = CHECK_TIMEOUT_SEC
	add_child(_check_http)
	_check_http.request_completed.connect(_on_check_completed)
	_download_http = HTTPRequest.new()
	_download_http.name = "UpdateDownloadHttp"
	_download_http.timeout = DOWNLOAD_TIMEOUT_SEC
	add_child(_download_http)
	_download_http.request_completed.connect(_on_download_completed)


func _emit_state() -> void:
	state_changed.emit(get_state())


func _set_error(code: String, message: String) -> void:
	_state["status"] = "error"
	_state["error"] = code
	_state["message"] = message
	_state["progress"] = 0.0
	_emit_state()


func check_for_updates(_force: bool = false) -> void:
	_ensure_http()
	if _checking or _downloading:
		return
	_checking = true
	var old_apk := str(_state.get("apk_path", ""))
	_state = _base_state()
	if old_apk != "":
		_state["apk_path"] = old_apk
	_state["status"] = "checking"
	_state["message"] = "Проверка обновлений…"
	_emit_state()
	var err := _check_http.request(API_URL, [
		"Accept: application/vnd.github+json",
		"User-Agent: LivingForest/" + current_version,
		"X-GitHub-Api-Version: 2022-11-28",
	])
	if err != OK:
		_checking = false
		_set_error("request_failed", "Не удалось начать проверку обновлений.")


func _on_check_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_checking = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_set_error("http_error", "Не удалось проверить обновления (код %d)." % response_code)
		return
	var parsed := parse_latest_release(body.get_string_from_utf8(), current_version)
	var next := _base_state()
	for key in parsed:
		next[key] = parsed[key]
	_state = next
	_emit_state()


static func compare_versions(candidate: String, current: String) -> int:
	var a := _version_parts(candidate)
	var b := _version_parts(current)
	for i in 3:
		if a[i] > b[i]:
			return 1
		if a[i] < b[i]:
			return -1
	return 0


static func _version_parts(value: String) -> Array:
	var s := value.strip_edges()
	if s.begins_with("v") or s.begins_with("V"):
		s = s.substr(1)
	var dash := s.find("-")
	if dash >= 0:
		s = s.substr(0, dash)
	var plus := s.find("+")
	if plus >= 0:
		s = s.substr(0, plus)
	var out := [0, 0, 0]
	var parts := s.split(".")
	for i in mini(3, parts.size()):
		if parts[i].is_valid_int():
			out[i] = int(parts[i])
	return out


static func parse_latest_release(body: String, current_ver: String) -> Dictionary:
	var base := {
		"status": "error",
		"current_version": current_ver,
		"latest_version": "",
		"message": "Не удалось прочитать ответ GitHub.",
		"error": "invalid_response",
		"release_url": "",
		"release_notes": "",
		"asset_name": "",
		"asset_url": "",
		"asset_size": 0,
		"asset_sha256": "",
		"progress": 0.0,
		"apk_path": "",
	}
	var parser := JSON.new()
	if parser.parse(body) != OK or typeof(parser.data) != TYPE_DICTIONARY:
		return base
	var data: Dictionary = parser.data
	var tag := str(data.get("tag_name", "")).strip_edges()
	var latest := tag.trim_prefix("v").trim_prefix("V")
	if latest == "":
		return base
	base["latest_version"] = latest
	base["release_url"] = str(data.get("html_url", ""))
	base["release_notes"] = str(data.get("body", ""))
	var asset := _pick_apk_asset(data.get("assets", []))
	if asset.is_empty():
		base["status"] = "error"
		base["error"] = "no_asset"
		base["message"] = "В релизе нет APK-файла."
		return base
	base["asset_name"] = str(asset.get("name", ""))
	base["asset_url"] = str(asset.get("browser_download_url", ""))
	base["asset_size"] = int(asset.get("size", 0))
	var digest := str(asset.get("digest", ""))
	if digest.begins_with("sha256:"):
		base["asset_sha256"] = digest.substr(7).to_lower()
	if base["asset_url"] == "":
		base["status"] = "error"
		base["error"] = "no_asset"
		base["message"] = "Не удалось получить ссылку на APK."
		return base
	if compare_versions(latest, current_ver) > 0:
		base["status"] = "available"
		base["error"] = ""
		base["message"] = "Доступно обновление %s." % latest
	else:
		base["status"] = "up_to_date"
		base["error"] = ""
		base["message"] = "Установлена последняя версия (%s)." % current_ver
	return base


static func _pick_apk_asset(assets: Variant) -> Dictionary:
	if typeof(assets) != TYPE_ARRAY:
		return {}
	var fallback := {}
	for raw in assets:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		var asset_name := str(item.get("name", ""))
		if not asset_name.ends_with(".apk"):
			continue
		if asset_name.begins_with("living-forest-debug"):
			return item
		if fallback.is_empty():
			fallback = item
	return fallback


func download_update() -> bool:
	_ensure_http()
	if _downloading:
		return false
	var status := str(_state.get("status", ""))
	if status == "ready" and FileAccess.file_exists(str(_state.get("apk_path", ""))):
		return true
	if status != "available" and status != "error":
		return false
	var url := str(_state.get("asset_url", ""))
	if url == "":
		_set_error("no_asset", "Не удалось получить ссылку на APK.")
		return false
	var dir_user := DOWNLOAD_DIR
	var dir_abs := ProjectSettings.globalize_path(dir_user)
	if DirAccess.make_dir_recursive_absolute(dir_abs) != OK and not DirAccess.dir_exists_absolute(dir_abs):
		_set_error("io_error", "Не удалось создать каталог загрузок.")
		return false
	var latest := str(_state.get("latest_version", "update"))
	var safe_ver := ""
	for ch in latest:
		if ch.is_valid_identifier() or ch.is_valid_int() or ch in [".", "-", "_"]:
			safe_ver += ch
	if safe_ver == "":
		safe_ver = "update"
	_target_path = ProjectSettings.globalize_path("%s/living-forest-%s.apk" % [dir_user, safe_ver])
	if FileAccess.file_exists(_target_path):
		DirAccess.remove_absolute(_target_path)
	_download_http.download_file = _target_path
	var err := _download_http.request(url, [
		"User-Agent: LivingForest/" + current_version,
		"Accept: application/octet-stream",
	])
	if err != OK:
		_download_http.download_file = ""
		_set_error("request_failed", "Не удалось начать загрузку обновления.")
		return false
	_downloading = true
	_state["status"] = "downloading"
	_state["error"] = ""
	_state["progress"] = 0.0
	_state["apk_path"] = _target_path
	_state["message"] = "Загрузка обновления… 0%"
	_emit_state()
	return true


func _process(_delta: float) -> void:
	if not _downloading or _download_http == null:
		return
	var total := _download_http.get_body_size()
	if total <= 0:
		total = int(_state.get("asset_size", 0))
	if total <= 0:
		return
	var got := _download_http.get_downloaded_bytes()
	var progress := clampf(float(got) / float(total), 0.0, 1.0)
	if progress - float(_state.get("progress", 0.0)) >= 0.01 or (progress >= 1.0 and float(_state.get("progress", 0.0)) < 1.0):
		_state["progress"] = progress
		_state["message"] = "Загрузка обновления… %d%%" % int(progress * 100.0)
		_emit_state()


func _on_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_downloading = false
	if _download_http != null:
		_download_http.download_file = ""
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_remove_target()
		_set_error("download_failed", "Не удалось скачать обновление (код %d)." % response_code)
		return
	if _target_path == "" or not FileAccess.file_exists(_target_path):
		_set_error("download_failed", "Файл обновления не был сохранён.")
		return
	var size := 0
	var f := FileAccess.open(_target_path, FileAccess.READ)
	if f != null:
		size = f.get_length()
		f.close()
	var expected_size := int(_state.get("asset_size", 0))
	if expected_size > 0 and size != expected_size:
		_remove_target()
		_set_error("size_mismatch", "Размер загруженного APK не совпадает с ожидаемым.")
		return
	var expected_sha := str(_state.get("asset_sha256", "")).to_lower()
	if expected_sha != "":
		var actual := _sha256_file(_target_path)
		if actual != expected_sha:
			_remove_target()
			_set_error("checksum_mismatch", "Контрольная сумма APK не совпадает.")
			return
	_state["status"] = "ready"
	_state["error"] = ""
	_state["progress"] = 1.0
	_state["apk_path"] = _target_path
	_state["message"] = "Обновление загружено. Нажмите «Установить обновление»."
	_emit_state()


func _remove_target() -> void:
	if _target_path != "" and FileAccess.file_exists(_target_path):
		DirAccess.remove_absolute(_target_path)


static func _sha256_file(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while not file.eof_reached():
		var chunk := file.get_buffer(65536)
		if chunk.size() > 0:
			ctx.update(chunk)
	file.close()
	return ctx.finish().hex_encode().to_lower()


func install_or_request_permission() -> Dictionary:
	if bridge == null or not bridge.is_available():
		_set_error("unavailable", "Обновления доступны только в Android-приложении.")
		return {"ok": false, "error": "unavailable"}
	var status := str(_state.get("status", ""))
	if status != "ready" and status != "permission_required":
		return {"ok": false, "error": "not_ready"}
	if bridge.has_method("can_request_package_installs") and not bool(bridge.can_request_package_installs()):
		if bridge.has_method("open_install_permission_settings"):
			bridge.open_install_permission_settings()
		_state["status"] = "permission_required"
		_state["message"] = "Разрешите установку обновлений для Living Forest в настройках Android и вернитесь сюда."
		_emit_state()
		return {"ok": false, "error": "permission_required"}
	if not bridge.has_method("install_update"):
		return {"ok": false, "error": "unavailable"}
	var res = bridge.install_update(str(_state.get("apk_path", "")))
	var ok := typeof(res) == TYPE_DICTIONARY and bool(res.get("ok", false))
	if ok:
		_state["status"] = "installing"
		_state["error"] = ""
		_state["message"] = "Открыт установщик Android. Подтвердите обновление — данные сохранятся."
		_emit_state()
		return {"ok": true}
	var err := "install_failed"
	if typeof(res) == TYPE_DICTIONARY:
		err = str(res.get("error", "install_failed"))
	_set_error(err, "Не удалось открыть установщик обновления (%s)." % err)
	return {"ok": false, "error": err}

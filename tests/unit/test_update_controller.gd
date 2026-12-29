extends RefCounted
## Auto-update controller pure logic: SemVer comparison, GitHub release parsing, APK asset selection.

const UpdateController = preload("res://src/controllers/update_controller.gd")


static func run(t) -> void:
	t.begin("update/version compare")
	t.eq(UpdateController.compare_versions("v0.2.0", "0.2.0"), 0, "same version")
	t.eq(UpdateController.compare_versions("0.2.1", "0.2.0"), 1, "patch newer")
	t.eq(UpdateController.compare_versions("v0.3.0", "0.2.9"), 1, "minor newer")
	t.eq(UpdateController.compare_versions("0.1.9", "0.2.0"), -1, "older")
	t.eq(UpdateController.compare_versions("1.0.0-beta", "0.9.9"), 1, "suffix ignored for ordering")

	t.begin("update/release parsing")
	var payload := JSON.stringify({
		"tag_name": "v0.2.1",
		"html_url": "https://github.com/AlexanderB527/Living-Forest/releases/tag/v0.2.1",
		"body": "- fix something",
		"assets": [
			{"name": "notes.txt", "size": 10, "browser_download_url": "https://example/notes.txt"},
			{"name": "other.apk", "size": 5, "browser_download_url": "https://example/other.apk"},
			{
				"name": "living-forest-debug-0.2.1.apk",
				"size": 168737591,
				"browser_download_url": "https://example/living-forest-debug-0.2.1.apk",
				"digest": "sha256:A9D955D5B041E74ABAF602AAE6C1F0AB7CF8723E0E5825B26C5909438262B031"
			}
		]
	})
	var avail := UpdateController.parse_latest_release(payload, "0.2.0")
	t.eq(avail.status, "available", "newer release available")
	t.eq(avail.latest_version, "0.2.1", "latest version parsed")
	t.eq(avail.asset_name, "living-forest-debug-0.2.1.apk", "preferred APK asset chosen")
	t.eq(avail.asset_url, "https://example/living-forest-debug-0.2.1.apk", "asset download url")
	t.eq(avail.asset_size, 168737591, "asset size")
	t.eq(avail.asset_sha256, "a9d955d5b041e74abaf602aae6c1f0ab7cf8723e0e5825b26c5909438262b031", "sha256 digest normalized")
	t.check(avail.release_notes.contains("fix something"), "release notes included")

	var same := UpdateController.parse_latest_release(payload, "0.2.1")
	t.eq(same.status, "up_to_date", "same version is up to date")

	var older := UpdateController.parse_latest_release(payload, "0.3.0")
	t.eq(older.status, "up_to_date", "local newer version is up to date")

	t.begin("update/release errors")
	var no_asset := UpdateController.parse_latest_release(JSON.stringify({"tag_name": "v0.3.0", "assets": []}), "0.2.0")
	t.eq(no_asset.status, "error", "no apk asset is error")
	t.eq(no_asset.error, "no_asset", "no_asset code")
	var bad := UpdateController.parse_latest_release("not json", "0.2.0")
	t.eq(bad.status, "error", "invalid json is error")
	t.eq(bad.error, "invalid_response", "invalid_response code")
	var no_tag := UpdateController.parse_latest_release(JSON.stringify({"assets": []}), "0.2.0")
	t.eq(no_tag.error, "invalid_response", "missing tag is invalid_response")

	t.begin("update/sha256 file check")
	var path := ProjectSettings.globalize_path("user://update_test_sha256.bin")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("living-forest-update")
	f.close()
	t.eq(UpdateController._sha256_file(path), "2b39a51c5e5d36b4c04eb42dd7c8eae7c872b9a459fc763325974232ca661ea4", "sha256 known vector")
	t.eq(UpdateController._sha256_file(path).length(), 64, "sha256 hex length")
	DirAccess.remove_absolute(path)
	t.begin("update/permissions and unsupported bridge")
	var no_bridge = UpdateController.new()
	no_bridge.configure(null, "0.2.0")
	t.eq(no_bridge.is_supported(), false, "no bridge -> updater unsupported")
	var res: Dictionary = no_bridge.install_or_request_permission()
	t.eq(res.get("error", ""), "unavailable", "install without bridge returns unavailable")
	no_bridge.free()

@tool
extends EditorPlugin
## Export plugin for the LivingForestAndroid v2 Android plugin.
## Copy this folder to res://addons/LivingForestAndroid (together with bin/debug and bin/release AARs).

var export_plugin: AndroidExportPlugin


func _enter_tree() -> void:
	export_plugin = AndroidExportPlugin.new()
	add_export_plugin(export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(export_plugin)
	export_plugin = null


class AndroidExportPlugin extends EditorExportPlugin:
	var _plugin_name := "LivingForestAndroid"

	func _supports_platform(platform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform, debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray([_plugin_name + "/bin/debug/" + _plugin_name + "-debug.aar"])
		return PackedStringArray([_plugin_name + "/bin/release/" + _plugin_name + "-release.aar"])

	func _get_android_dependencies(_platform, _debug: bool) -> PackedStringArray:
		return PackedStringArray([])

	func _get_name() -> String:
		return _plugin_name

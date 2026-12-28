extends RefCounted
## Harness self-check: storage isolation and assertion reporting work headless.

const Harness = preload("res://tests/harness/harness.gd")


func run(t) -> void:
	t.begin("H00", "harness self-check (temp storage + assertions)")
	var dir: String = t.store_dir("h00")
	var probe := dir.path_join("probe.txt")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	t.ok(f != null, "temp storage dir is writable", dir)
	if f != null:
		f.store_string("ok")
		f.close()
	t.ok(FileAccess.file_exists(probe), "probe file written")
	# Second store_dir call for the same case must start empty.
	var dir2: String = t.store_dir("h00")
	t.ok(not FileAccess.file_exists(probe), "store_dir resets isolated directory")
	t.eq(dir, dir2, "store_dir path is deterministic per case")
	t.end()

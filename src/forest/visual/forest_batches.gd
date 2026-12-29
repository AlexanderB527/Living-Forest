class_name ForestBatches
extends RefCounted
## Stage 004: MultiMesh-батчи деревьев по (species, variant, lod). Пересчёт только при изменении
## состояния (вызывается ForestView.sync_from_state), не каждый кадр. LOD0 — кольца <=4, LOD1 — внешние/молодые.

const TreeMeshLibraryScript = preload("res://src/forest/visual/tree_mesh_library.gd")
const SPECIES := ["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]


static func empty_species_counts() -> Dictionary:
	var counts := {}
	for id in SPECIES:
		counts[id] = 0
	return counts


static func apply(root: Node3D, tree_dicts: Array, forest: Dictionary, now_utc_ms: int, material: Material) -> Dictionary:
	if root == null:
		return {"batches": 0, "draw_calls": 0, "triangles": 0, "species_counts": {}, "instance_count": 0}
	var seed_value: int = int(forest.get("seed", 0))
	var version: int = int(forest.get("generator_version", ForestConfig.GENERATOR_VERSION))
	var now_ms: int = now_utc_ms if now_utc_ms > 0 else int(Time.get_unix_time_from_system() * 1000.0)
	var batches := {}
	var species_counts := empty_species_counts()

	for raw in tree_dicts:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var tree: Dictionary = raw
		var species: String = str(tree.get("species", "pine"))
		if not SPECIES.has(species):
			species = "pine"
		var x: float = float(tree.get("x", 0.0))
		var z: float = float(tree.get("z", 0.0))
		var variation_seed: int = int(tree.get("variation_seed", 0))
		var planted: int = int(tree.get("planted_utc_ms", 0))
		var floor_ms: int = max(0, int(tree.get("growth_floor", 0)))
		var age: int = 0
		if planted > 0:
			age = ForestGrowth.age_ms(planted, now_ms, floor_ms)
		var stage: int = ForestGrowth.stage(age)
		var ring: int = ForestConfig.ring_of_chunk(int(floor(x / ForestConfig.CHUNK_SIZE_M)), int(floor(z / ForestConfig.CHUNK_SIZE_M)))
		var lod: int = 1 if (ring > 4 or stage <= 1) else 0
		var variant: int = TreeMeshLibraryScript.variant_of(variation_seed)
		var key := "%s:%d:%d" % [species, variant, lod]
		if not batches.has(key):
			batches[key] = {
				"species": species, "variant": variant, "lod": lod, "stage": stage,
				"mesh": TreeMeshLibraryScript.get_tree_mesh(species, variant, lod, stage),
				"transforms": [],
			}
		# R02-масштаб × вариация 0.94–1.06 по variation_seed (STAGE_004 §5); stage 0 не ниже 0.5×base.
		var scale_v: float = ForestGrowth.visual_scale(age, species) if planted > 0 else 1.0
		if planted > 0:
			var variation_scale: float = 0.94 + float(abs(ForestHash.hash_ints([variation_seed, 17])) % 13) / 100.0
			scale_v *= variation_scale
			if stage == 0:
				scale_v = maxf(scale_v, float(ForestGrowth.BASE_SCALES.get(species, 1.0)) * 0.5)
		var yaw: float = float(abs(variation_seed) % 360) * PI / 180.0
		var y: float = ForestField.height_at(x, z, seed_value, version) - 0.015 * scale_v
		var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale_v, scale_v, scale_v))
		batches[key].transforms.append(Transform3D(basis, Vector3(x, y, z)))
		species_counts[species] = int(species_counts.get(species, 0)) + 1

	var seen := {}
	var total_tris := 0
	var total_instances := 0
	for key in batches:
		var batch: Dictionary = batches[key]
		var node_name := "TreeBatch_%s" % str(key).replace(":", "_")
		seen[node_name] = true
		var node := root.get_node_or_null(node_name) as MultiMeshInstance3D
		if node == null:
			node = MultiMeshInstance3D.new()
			node.name = node_name
			root.add_child(node)
		var transforms: Array = batch.transforms
		node.multimesh = build_multimesh(batch.mesh, transforms)
		node.set_meta("instance_transforms", transforms.duplicate(true))
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		node.set_meta("lod", int(batch.lod))
		node.set_meta("species", str(batch.species))
		node.set_meta("variant", int(batch.variant))
		total_instances += transforms.size()
		total_tris += mesh_triangles(batch.mesh) * transforms.size()
	# Удалить устаревшие батчи (изменился состав/кольца).
	for child in root.get_children():
		if child is MultiMeshInstance3D and not seen.has(str(child.name)):
			root.remove_child(child)
			child.free()
	var count: int = batches.size()
	return {
		"batches": count,
		"draw_calls": count,
		"triangles": total_tris,
		"species_counts": species_counts,
		"instance_count": total_instances,
	}


static func mesh_triangles(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	return mesh.get_faces().size() / 3


static func build_multimesh(mesh: ArrayMesh, transforms: Array) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	mm.visible_instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	return mm


static func make_multimesh_node(node_name: String, mesh: ArrayMesh, transforms: Array, material: Material, cast_shadow: bool = true) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = build_multimesh(mesh, transforms)
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

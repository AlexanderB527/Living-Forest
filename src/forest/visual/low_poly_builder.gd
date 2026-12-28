class_name LFLowPoly
extends RefCounted
## Flat-shaded low-poly mesh builder (procedural, original, no textures).
## Every triangle gets its own flat normal and vertex color; callers pass an outward hint so
## winding is corrected automatically for Godot's clockwise front-face convention.

var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _tri_count := 0


static func begin() -> LFLowPoly:
	return LFLowPoly.new()


func triangle_count() -> int:
	return _tri_count


func vertex_count() -> int:
	return _verts.size()


func add_tri(a: Vector3, b: Vector3, c: Vector3, color: Color, outward: Vector3 = Vector3.ZERO) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	if outward != Vector3.ZERO and n.dot(outward) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	_verts.push_back(a)
	_verts.push_back(b)
	_verts.push_back(c)
	_normals.push_back(n)
	_normals.push_back(n)
	_normals.push_back(n)
	_colors.push_back(color)
	_colors.push_back(color)
	_colors.push_back(color)
	_tri_count += 1


func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, outward: Vector3 = Vector3.ZERO) -> void:
	add_tri(a, b, c, color, outward)
	add_tri(a, c, d, color, outward)


func add_flat_face(points: Array, color: Color, outward: Vector3 = Vector3.ZERO) -> void:
	if points.size() < 3:
		return
	var hint := outward
	if hint == Vector3.ZERO:
		hint = (points[2] - points[0]).cross(points[1] - points[0])
	for i in range(1, points.size() - 1):
		add_tri(points[0], points[i], points[i + 1], color, hint)


## Cone-shaped tree tier: base ring -> mid ring (twisted) -> apex. Flat side faces.
func add_cone_tier(center: Vector3, radius: float, height: float, sides: int, color: Color, color_top: Color, rotation: float = 0.0, apex_offset: Vector3 = Vector3.ZERO, twist: float = 0.35) -> void:
	var count: int = maxi(3, sides)
	var mid_y := center.y + height * 0.42
	var mid_radius := radius * 0.55
	var apex := center + Vector3(apex_offset.x, height, apex_offset.z)
	var low_color := color.darkened(0.06)
	for i in count:
		var a0 := rotation + TAU * float(i) / float(count)
		var a1 := rotation + TAU * float(i + 1) / float(count)
		var b0 := center + Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var b1 := center + Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var m0 := Vector3(center.x + cos(a0 + twist) * mid_radius, mid_y, center.z + sin(a0 + twist) * mid_radius)
		var m1 := Vector3(center.x + cos(a1 + twist) * mid_radius, mid_y, center.z + sin(a1 + twist) * mid_radius)
		var mid_angle := (a0 + a1) * 0.5 + twist * 0.5
		var radial := Vector3(cos(mid_angle), 0.0, sin(mid_angle))
		add_quad(b0, b1, m1, m0, low_color, radial + Vector3(0.0, 0.25, 0.0))
		add_tri(m0, m1, apex, color_top, radial + Vector3(0.0, 0.9, 0.0))


## Faceted icosahedron blob (used for canopies, bushes and stones).
static func add_icosahedron(builder: LFLowPoly, center: Vector3, radii: Vector3, rng: RandomNumberGenerator, color_low: Color, color_high: Color, jitter: float = 0.12, rotation_y: float = 0.0, moss_color: Color = Color(0, 0, 0, 0)) -> void:
	const T := 1.6180339887498949
	var base_verts: Array[Vector3] = [
		Vector3(-1, T, 0), Vector3(1, T, 0), Vector3(-1, -T, 0), Vector3(1, -T, 0),
		Vector3(0, -1, T), Vector3(0, 1, T), Vector3(0, -1, -T), Vector3(0, 1, -T),
		Vector3(T, 0, -1), Vector3(T, 0, 1), Vector3(-T, 0, -1), Vector3(-T, 0, 1),
	]
	const FACES := [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
	]
	var rot := Basis(Vector3.UP, rotation_y)
	var verts: Array[Vector3] = []
	verts.resize(12)
	for i in 12:
		var v := base_verts[i].normalized()
		var k := 1.0 + rng.randf_range(-jitter, jitter)
		v = rot * v
		verts[i] = Vector3(v.x * radii.x, v.y * radii.y, v.z * radii.z) * k
	var has_high := color_high.a > 0.0 and color_high != color_low
	for face in FACES:
		var p0 := center + verts[int(face[0])]
		var p1 := center + verts[int(face[1])]
		var p2 := center + verts[int(face[2])]
		var face_center := (p0 + p1 + p2) / 3.0
		var outward := face_center - center
		var color := color_low
		if has_high:
			var h := clampf((outward.y / maxf(radii.y, 0.001) + 1.0) * 0.5, 0.0, 1.0)
			color = color_low.lerp(color_high, smoothstep(0.2, 0.85, h) * 0.85)
		if moss_color.a > 0.0:
			var n := (p2 - p0).cross(p1 - p0)
			if n.length_squared() > 1e-12:
				var up := absf(n.normalized().y)
				if up > 0.55:
					color = color.lerp(moss_color, clampf((up - 0.55) / 0.45, 0.0, 0.7))
		color = color.lightened(rng.randf_range(-0.02, 0.05))
		builder.add_tri(p0, p1, p2, color, outward)


func add_faceted_blob(center: Vector3, radii: Vector3, rng: RandomNumberGenerator, color: Color, color_top: Color = Color(0, 0, 0, 0), rotation_y: float = 0.0, jitter: float = 0.12) -> void:
	add_icosahedron(self, center, radii, rng, color, color_top, jitter, rotation_y)


## Prism between two arbitrary points (trunk, branch, stem).
func add_trunk(base: Vector3, top: Vector3, r_bottom: float, r_top: float, sides: int, color: Color, rotation: float = 0.0, cap_color: Color = Color(0, 0, 0, 0), rng: RandomNumberGenerator = null) -> void:
	var axis := top - base
	if axis.length_squared() < 1e-10:
		return
	var dir := axis.normalized()
	var ref := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var u := dir.cross(ref).normalized()
	var v := dir.cross(u).normalized()
	var count: int = maxi(3, sides)
	var bottom: Array[Vector3] = []
	var top_ring: Array[Vector3] = []
	for i in count:
		var a := rotation + TAU * float(i) / float(count)
		var radial := u * cos(a) + v * sin(a)
		bottom.append(base + radial * r_bottom)
		top_ring.append(top + radial * r_top)
	for i in count:
		var j := (i + 1) % count
		var a := rotation + TAU * (float(i) + 0.5) / float(count)
		var radial := u * cos(a) + v * sin(a)
		var face_color := color
		if rng != null:
			face_color = color.lightened(rng.randf_range(-0.03, 0.05))
		add_quad(bottom[i], bottom[j], top_ring[j], top_ring[i], face_color, radial)
	var cap := cap_color if cap_color.a > 0.0 else color.darkened(0.08)
	for i in range(1, count - 1):
		add_tri(top_ring[0], top_ring[i], top_ring[i + 1], cap, dir)


## Short dark band around a vertical trunk (birch bark marks).
func add_bark_band(center: Vector3, radius: float, height: float, sides: int, color: Color, rotation: float = 0.0) -> void:
	add_trunk(center - Vector3(0.0, height * 0.5, 0.0), center + Vector3(0.0, height * 0.5, 0.0), radius, radius * 0.94, sides, color, rotation, color.darkened(0.05))


## Transform all triangles of another builder and append them.
func append(other: LFLowPoly, xform: Transform3D = Transform3D.IDENTITY) -> void:
	if other == null or other._tri_count == 0:
		return
	var basis := xform.basis
	var origin := xform.origin
	var normal_basis := basis
	if absf(basis.determinant()) > 1e-9:
		normal_basis = basis.inverse().transposed()
	for i in other._verts.size():
		_verts.push_back(basis * other._verts[i] + origin)
		var n := (normal_basis * other._normals[i])
		_normals.push_back(n.normalized() if n.length_squared() > 1e-12 else other._normals[i])
		_colors.push_back(other._colors[i])
	_tri_count += other._tri_count


func commit() -> ArrayMesh:
	if _tri_count == 0:
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in _verts.size():
		st.set_normal(_normals[i])
		st.set_color(_colors[i])
		st.add_vertex(_verts[i])
	return st.commit()

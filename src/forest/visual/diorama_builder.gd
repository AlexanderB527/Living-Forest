class_name DioramaBuilder
extends RefCounted
## Общий flat-shaded материал диорамы (vertex colors, без текстур и внешних ассетов).


static func make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "LivingForestLowPoly"
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.9
	material.metallic = 0.0
	material.metallic_specular = 0.15
	return material

class_name SlashData
extends Resource

## How a weapon slash looks and moves. SlashEffect spawns it inside the
## character's model SubViewport, under ModelPivot, so it turns with the
## character. Timings are frames at AttackData.FPS.
##
## Mesh convention (for slashes made in Blender): the character model's space,
## in metres, origin between the feet, +Z forward, +Y up. UV.x runs along the
## swing (0 where it starts, 1 where it ends) and UV.y across it (0 = inner
## edge, 1 = outer edge, where the blade tip passed).
## With no mesh, a flat placeholder arc is built from the Placeholder Arc group.
##
## The mesh and material are built on first use and cached, so edits made
## while the game runs show up after a restart.

const SHADER := preload("res://vfx/slash/slash.gdshader")
const SHADER_ON_TOP := preload("res://vfx/slash/slash_on_top.gdshader")

## Ribbon mesh following the convention above; empty = placeholder arc.
@export var mesh: Mesh

@export_group("Placement")
## Applied on top of the mesh, in the model's space.
@export var position := Vector3.ZERO
@export var rotation_degrees := Vector3.ZERO
@export var scale := Vector3.ONE
## Draw over the character instead of being hidden where the body is in front.
@export var on_top := true

@export_group("Placeholder Arc")
## Centre of the arc in the model's space.
@export var arc_center := Vector3(0.0, 1.1, 0.0)
## Where the swing starts and ends, in degrees around arc_center, in the plane
## the camera sees: 0 = forward, 90 = straight up, -90 = straight down.
## The slash sweeps from start to end.
@export_range(-360.0, 360.0) var arc_start_angle := 120.0
@export_range(-360.0, 360.0) var arc_end_angle := -40.0
@export var arc_inner_radius := 0.5
@export var arc_outer_radius := 1.3
@export_range(2, 64) var arc_segments := 24

@export_group("Timing")
## Frames for the leading edge to sweep from start to end.
@export var sweep_frames := 4
## Frames the full slash holds before it starts eroding.
@export var hold_frames := 2
## Frames to erode away completely.
@export var erode_frames := 8

@export_group("Look")
## Faint edge (left) to hot core (right). Empty = warm steel.
@export var gradient: Gradient
## Optional authored shape (red channel) over the mesh's UVs; empty = procedural.
@export var shape_mask: Texture2D
## Fraction of the arc behind the leading edge that stays visible.
@export_range(0.05, 1.0) var tail_length := 0.7
## How much the procedural ribbon thins toward its tail.
@export_range(0.0, 1.0) var taper := 0.6
## Higher = the procedural ribbon's brightness hugs the outer edge more tightly.
@export_range(0.2, 6.0) var edge_falloff := 1.5
@export_range(0.01, 0.5) var erode_softness := 0.15
@export_range(0.0, 1.0) var opacity := 1.0
@export_range(1.0, 4.0) var hdr_boost := 2.1
## Gentle 3D vertical dome camber on the procedural arc for stylized depth.
@export_range(-0.4, 0.4) var arc_camber := 0.14

var _mesh_cache: Mesh
var _material_cache: ShaderMaterial


func get_mesh() -> Mesh:
	if mesh:
		return mesh
	if _mesh_cache == null:
		_mesh_cache = build_arc(arc_center, arc_start_angle, arc_end_angle,
			arc_inner_radius, arc_outer_radius, arc_segments, arc_camber)
	return _mesh_cache


func get_material() -> ShaderMaterial:
	if _material_cache:
		return _material_cache
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient if gradient else default_gradient()
	_material_cache = ShaderMaterial.new()
	_material_cache.shader = SHADER_ON_TOP if on_top else SHADER
	_material_cache.set_shader_parameter(&"gradient", ramp)
	_material_cache.set_shader_parameter(&"use_shape_mask", shape_mask != null)
	if shape_mask:
		_material_cache.set_shader_parameter(&"shape_mask", shape_mask)
	_material_cache.set_shader_parameter(&"tail_length", tail_length)
	_material_cache.set_shader_parameter(&"taper", taper)
	_material_cache.set_shader_parameter(&"edge_falloff", edge_falloff)
	_material_cache.set_shader_parameter(&"erode_softness", erode_softness)
	_material_cache.set_shader_parameter(&"opacity", opacity)
	_material_cache.set_shader_parameter(&"hdr_boost", hdr_boost)
	return _material_cache


func get_lifetime_frames() -> int:
	return sweep_frames + hold_frames + erode_frames


## Warm steel: transparent amber at the faint edge up to a white core.
static func default_gradient() -> Gradient:
	return gradient_steel()


static func gradient_steel() -> Gradient:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.3, 0.7, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.45, 0.15, 0.0),
		Color(1.0, 0.65, 0.3, 0.7),
		Color(1.0, 0.9, 0.7, 0.95),
		Color(1.0, 1.0, 1.0, 1.0),
	])
	return ramp


## Image 5 stylized Poison slash gradient (deep forest -> emerald -> neon mint rim).
static func gradient_poison() -> Gradient:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.28, 0.68, 1.0])
	ramp.colors = PackedColorArray([
		Color(0.04, 0.18, 0.11, 0.0),
		Color(0.08, 0.52, 0.31, 0.82),
		Color(0.18, 0.92, 0.62, 0.96),
		Color(0.76, 1.0, 0.90, 1.0),
	])
	return ramp


static func gradient_shadow() -> Gradient:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.3, 0.72, 1.0])
	ramp.colors = PackedColorArray([
		Color(0.12, 0.03, 0.24, 0.0),
		Color(0.36, 0.12, 0.72, 0.86),
		Color(0.68, 0.36, 1.0, 0.96),
		Color(0.95, 0.84, 1.0, 1.0),
	])
	return ramp


static func gradient_electric() -> Gradient:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.28, 0.68, 1.0])
	ramp.colors = PackedColorArray([
		Color(0.24, 0.18, 0.74, 0.0),
		Color(0.32, 0.64, 1.0, 0.86),
		Color(0.64, 0.88, 1.0, 0.98),
		Color(1.0, 1.0, 1.0, 1.0),
	])
	return ramp


static func gradient_fire() -> Gradient:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.3, 0.7, 1.0])
	ramp.colors = PackedColorArray([
		Color(0.55, 0.08, 0.04, 0.0),
		Color(0.95, 0.32, 0.08, 0.85),
		Color(1.0, 0.76, 0.24, 0.96),
		Color(1.0, 0.97, 0.82, 1.0),
	])
	return ramp


static func gradient_frost() -> Gradient:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.3, 0.7, 1.0])
	ramp.colors = PackedColorArray([
		Color(0.14, 0.26, 0.58, 0.0),
		Color(0.30, 0.68, 0.96, 0.84),
		Color(0.72, 0.94, 1.0, 0.96),
		Color(1.0, 1.0, 1.0, 1.0),
	])
	return ramp


## A slightly cambered 3D arc ribbon in the model's side plane (x = 0), following
## the mesh convention above. Angles in degrees: 0 = forward (+Z), 90 = up (+Y).
static func build_arc(center: Vector3, start_degrees: float, end_degrees: float,
		inner_radius: float, outer_radius: float, segments: int, camber: float = 0.14) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in segments + 1:
		var u := float(i) / segments
		var angle := deg_to_rad(lerpf(start_degrees, end_degrees, u))
		var direction := Vector3(0.0, sin(angle), cos(angle))
		var mid_arc := sin(u * PI)
		var x_bow := camber * mid_arc
		vertices.append(center + direction * inner_radius + Vector3(-x_bow * 0.35, 0.0, 0.0))
		vertices.append(center + direction * outer_radius + Vector3(x_bow, 0.0, 0.0))
		normals.append(Vector3.RIGHT)
		normals.append(Vector3.RIGHT)
		uvs.append(Vector2(u, 0.0))
		uvs.append(Vector2(u, 1.0))
	for i in segments:
		var a := i * 2
		indices.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var arc := ArrayMesh.new()
	arc.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return arc

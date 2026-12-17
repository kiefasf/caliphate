extends Node3D
## The rolling robot you explore in (style test, 17 Dec 2026), from the user's drawing: a dark ball it rolls on,
## and on it a squat head that stays upright: a grey upper band, an orange lower band with orange corner plates,
## a dark visor with a glowing amber bar across the front, round ports on the sides, a slatted vent at the back
## and a plate on top. Faces -Z. Its feet (the ball's bottom) stand at the node's origin.

const BALL_R := 0.48
const HEAD_BASE := 0.80     # m: the head's underside, sunk a little over the ball's top
const EYE_HEIGHT := 1.30    # m: the visor, for the first-person view

var roller: Node3D          # the ball and its seams, which turn as it rolls
var head: Node3D            # stays upright, turns to face where it goes

var _orange := _mat(Color(0.86, 0.60, 0.17), 0.15, 0.55)
var _grey := _mat(Color(0.74, 0.72, 0.66), 0.1, 0.6)
var _dark := _mat(Color(0.07, 0.07, 0.08), 0.55, 0.4)
var _seam := _mat(Color(0.02, 0.02, 0.025), 0.3, 0.7)


func _ready() -> void:
	roller = Node3D.new()
	roller.position.y = BALL_R
	add_child(roller)
	var ball := SphereMesh.new()
	ball.radius = BALL_R
	ball.height = BALL_R * 2.0
	ball.radial_segments = 32
	ball.rings = 16
	_add(roller, ball, _dark, Transform3D())
	# the ball's panel seams: three grooves round it, and two more at a slant, so its rolling shows
	for t in [Basis(), Basis(Vector3.RIGHT, PI / 2), Basis(Vector3.FORWARD, PI / 2), Basis(Vector3.RIGHT, PI / 4), Basis(Vector3.FORWARD, -PI / 4)]:
		var ring := TorusMesh.new()
		ring.inner_radius = BALL_R - 0.006
		ring.outer_radius = BALL_R + 0.008
		ring.rings = 48
		ring.ring_segments = 6
		_add(roller, ring, _seam, Transform3D(t, Vector3.ZERO))

	head = Node3D.new()
	head.position.y = HEAD_BASE
	add_child(head)
	# the two bands, their corners cut, with a dark seam between
	_add(head, _chamfer_box(Vector3(1.10, 0.34, 0.96), 0.16), _orange, Transform3D(Basis(), Vector3(0, 0.17, 0)))
	_add(head, _chamfer_box(Vector3(1.04, 0.025, 0.90), 0.15), _seam, Transform3D(Basis(), Vector3(0, 0.352, 0)))
	_add(head, _chamfer_box(Vector3(1.06, 0.36, 0.92), 0.15), _grey, Transform3D(Basis(), Vector3(0, 0.545, 0)))
	# orange corner plates on the upper band, front and back
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var plate := BoxMesh.new()
			plate.size = Vector3(0.20, 0.30, 0.05)
			var b := Basis(Vector3.UP, sx * sz * PI / 4)
			_add(head, plate, _orange, Transform3D(b, Vector3(sx * 0.47, 0.55, sz * 0.40)))
	# the visor: a dark housing across the front, and the glowing bar in it
	var housing := BoxMesh.new()
	housing.size = Vector3(0.80, 0.20, 0.08)
	_add(head, housing, _dark, Transform3D(Basis(), Vector3(0, 0.50, -0.45)))
	var bar := BoxMesh.new()
	bar.size = Vector3(0.66, 0.045, 0.03)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.80, 0.38)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.74, 0.30)
	glow.emission_energy_multiplier = 3.0
	_add(head, bar, glow, Transform3D(Basis(), Vector3(0, 0.50, -0.495)))
	# round ports on both sides
	for sx in [-1.0, 1.0]:
		var port := CylinderMesh.new()
		port.top_radius = 0.09
		port.bottom_radius = 0.09
		port.height = 0.05
		port.radial_segments = 16
		_add(head, port, _dark, Transform3D(Basis(Vector3.FORWARD, PI / 2), Vector3(sx * 0.53, 0.50, -0.05)))
		var rim := TorusMesh.new()
		rim.inner_radius = 0.09
		rim.outer_radius = 0.115
		_add(head, rim, _grey, Transform3D(Basis(Vector3.FORWARD, PI / 2), Vector3(sx * 0.535, 0.50, -0.05)))
	# the vent at the back: a dark frame and grey slats
	var vent := BoxMesh.new()
	vent.size = Vector3(0.36, 0.20, 0.04)
	_add(head, vent, _dark, Transform3D(Basis(), Vector3(0, 0.52, 0.47)))
	for i in 3:
		var slat := BoxMesh.new()
		slat.size = Vector3(0.28, 0.025, 0.02)
		_add(head, slat, _grey, Transform3D(Basis(), Vector3(0, 0.46 + i * 0.06, 0.495)))
	# the plate on top, with a slot
	var top := BoxMesh.new()
	top.size = Vector3(0.62, 0.04, 0.52)
	_add(head, top, _grey, Transform3D(Basis(), Vector3(0, 0.74, 0.02)))
	var slot := BoxMesh.new()
	slot.size = Vector3(0.30, 0.02, 0.05)
	_add(head, slot, _dark, Transform3D(Basis(), Vector3(0, 0.765, -0.14)))


## Rolls the ball by how far the robot moved (in world metres, flat).
func roll(moved: Vector3) -> void:
	var d := Vector3(moved.x, 0.0, moved.z)
	if d.length() < 1e-5:
		return
	var axis := Vector3.UP.cross(d.normalized())
	roller.global_basis = Basis(axis, d.length() / BALL_R) * roller.global_basis
	roller.basis = roller.basis.orthonormalized()


## Hides the head (for the eye inside it, in first person) or shows it.
func show_head(on: bool) -> void:
	head.visible = on


func _add(parent: Node3D, mesh: Mesh, mat: Material, xf: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	parent.add_child(mi)


static func _mat(c: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m


## A box with its four upright edges cut off at 45 degrees (an eight-sided block), as the head's bands are.
static func _chamfer_box(size: Vector3, cut: float) -> ArrayMesh:
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var hy := size.y * 0.5
	var ring: Array[Vector2] = [
		Vector2(-hx + cut, -hz), Vector2(hx - cut, -hz), Vector2(hx, -hz + cut), Vector2(hx, hz - cut),
		Vector2(hx - cut, hz), Vector2(-hx + cut, hz), Vector2(-hx, hz - cut), Vector2(-hx, -hz + cut)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		var a := ring[i]
		var b := ring[(i + 1) % 8]
		var n := Vector3(b.y - a.y, 0.0, -(b.x - a.x)).normalized()
		st.set_normal(n)
		st.add_vertex(Vector3(a.x, -hy, a.y))
		st.add_vertex(Vector3(b.x, hy, b.y))
		st.add_vertex(Vector3(b.x, -hy, b.y))
		st.add_vertex(Vector3(a.x, -hy, a.y))
		st.add_vertex(Vector3(a.x, hy, a.y))
		st.add_vertex(Vector3(b.x, hy, b.y))
		# top and bottom: a fan from the middle
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(0, hy, 0))
		st.add_vertex(Vector3(a.x, hy, a.y))
		st.add_vertex(Vector3(b.x, hy, b.y))
		st.set_normal(Vector3.DOWN)
		st.add_vertex(Vector3(0, -hy, 0))
		st.add_vertex(Vector3(b.x, -hy, b.y))
		st.add_vertex(Vector3(a.x, -hy, a.y))
	return st.commit()

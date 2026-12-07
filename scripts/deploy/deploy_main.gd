extends Node2D
## Builds the deployment screen: terrain, the deployment layer, camera, sidebar.

const Battlefield = preload("res://scripts/battle/battlefield.gd")
const Deploy = preload("res://scripts/deploy/deploy.gd")
const DeploySidebar = preload("res://scripts/deploy/deploy_sidebar.gd")
const CameraRig = preload("res://scripts/camera_rig.gd")


func _ready() -> void:
	var field := Battlefield.new()
	add_child(field)
	field.generate(randi())

	var deploy := Deploy.new()
	deploy.field = field
	deploy.ui_width = DeploySidebar.WIDTH
	add_child(deploy)

	var cam := CameraRig.new()
	cam.map_size = Battlefield.SIZE
	cam.min_zoom = CameraRig.CLOSE_ZOOM   # no zooming out for now (camera_rig.gd)
	cam.view_margin = CameraRig.CLOSE_MARGIN
	cam.max_zoom = 40.0               # close enough to see each man clearly
	cam.right_drag_pans = false   # right-click gives orders
	cam.left_drag_pans = true     # click and drag moves the map; a plain click places
	cam.start_zoom = CameraRig.CLOSE_START
	cam.right_margin_px = DeploySidebar.WIDTH
	cam.position = Vector2(4750, 3850)   # the deployment area, clear of the sidebar
	add_child(cam)
	deploy.camera = cam

	var sidebar := DeploySidebar.new()
	sidebar.deploy = deploy
	add_child(sidebar)

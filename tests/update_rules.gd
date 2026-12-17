extends SceneTree
## The update check: a newer version, or a newer build of the same version (17 Dec 2026), is offered; nothing else.
const U = preload("res://scripts/updater.gd")
var fails := 0


func _ok(name: String, got, want) -> void:
	var good: bool = str(got) == str(want)
	if not good:
		fails += 1
	print("%s  %s  (got %s)" % ["PASS" if good else "FAIL", name, str(got)])


func _rel(tag: String, body: String) -> Dictionary:
	return {"tag_name": tag, "body": body, "assets": [{"name": "Warstrategy-setup.exe", "browser_download_url": "U"}]}


func _initialize() -> void:
	var notes := "What's new\n\n<!-- build 202612171830 -->\n"
	_ok("newer version offered", U.offer(_rel("v0.7", ""), "0.6", 202612171830), ["0.7", "U", false])
	_ok("same version, newer build offered", U.offer(_rel("v0.6", notes), "0.6", 202612161900), ["0.6", "U", true])
	_ok("same version, same build not offered", U.offer(_rel("v0.6", notes), "0.6", 202612171830), [])
	_ok("same version, older build in release not offered", U.offer(_rel("v0.6", notes), "0.6", 202612180000), [])
	_ok("same version, no build line not offered", U.offer(_rel("v0.6", "notes"), "0.6", 0), [])
	_ok("game from before build numbers offered a numbered rebuild", U.offer(_rel("v0.6", notes), "0.6", 0), ["0.6", "U", true])
	_ok("older version not offered even with a build", U.offer(_rel("v0.5", notes), "0.6", 0), [])
	_ok("no setup in release not offered", U.offer({"tag_name": "v0.6", "body": notes, "assets": []}, "0.6", 0), [])
	print("ALL PASS" if fails == 0 else "%d FAIL" % fails)
	quit()

extends Node
## (The Painted World's copy of the game's update check, 17 Dec 2026: its own releases, its own version and build.)
## The update check (your words, 12 Dec 2026: "Is there anyway where the game detects an update and
## installs by itself when approved"). When the main menu opens, the game asks GitHub for the newest
## release of the game. If it is newer than this one, the menu asks you; on yes it downloads that
## release's setup, starts it and closes, and the setup puts the new version in and opens the game
## again. A new build of the same version counts too (your words, 17 Dec 2026: "I want updates to be done from
## within the app, even though it's the same version"): every build has a build number, and the release names the
## number of the build it carries in a line hidden in its notes. Only in the exported game (not in the editor or the tests). Nothing about you is sent.

const LATEST := "https://api.github.com/repos/kiefasf/warstrategy-painted-world/releases/latest"
const ASSET := "Painted-World-setup.exe"

signal found(version: String, url: String, rebuild: bool)
signal progress(text: String)
signal failed(text: String)

var _http: HTTPRequest
var _file := ""


static func current() -> String:
	return String(ProjectSettings.get_setting("application/config/pw_version", "0"))


## This build's number (the time it was built, UTC, as yyyymmddhhmm); 0 in a build from before build numbers.
static func build() -> int:
	return int(String(ProjectSettings.get_setting("application/config/pw_build", "0")))


## The build number a release's notes name ("<!-- build 202612171830 -->"), or 0.
static func release_build(notes: String) -> int:
	var re := RegEx.create_from_string("<!--\\s*build\\s+(\\d+)\\s*-->")
	var m := re.search(notes)
	return int(m.get_string(1)) if m != null else 0


## What to offer from GitHub's answer about the newest release: [version, setup url, a rebuild of this version], or
## [] when it is not newer than this game (its version, or the same version and its build).
static func offer(data: Dictionary, cur_v: String, cur_b: int) -> Array:
	var v := String(data.get("tag_name", "")).trim_prefix("v")
	if v == "":
		return []
	var rebuild := false
	if not newer(v, cur_v):
		if newer(cur_v, v) or release_build(String(data.get("body", ""))) <= cur_b:
			return []
		rebuild = true
	for a in data.get("assets", []):
		if typeof(a) == TYPE_DICTIONARY and String(a.get("name", "")) == ASSET:
			return [v, String(a.get("browser_download_url", "")), rebuild]
	return []


## Is version a newer than b? ("0.10" is newer than "0.9")
static func newer(a: String, b: String) -> bool:
	var x := a.split(".")
	var y := b.split(".")
	for i in maxi(x.size(), y.size()):
		var p := int(x[i]) if i < x.size() else 0
		var q := int(y[i]) if i < y.size() else 0
		if p != q:
			return p > q
	return false


func check() -> void:
	if not OS.has_feature("template"):
		return
	_http = HTTPRequest.new()
	add_child(_http)
	_http.timeout = 15.0
	_http.request_completed.connect(_checked)
	_http.request(LATEST, ["User-Agent: Warstrategy-Painted-World", "Accept: application/vnd.github+json"])


func _checked(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	_http.queue_free()
	_http = null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return   # (no internet, or GitHub not answering: the game goes on as it is)
	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY:
		return
	var o := offer(data, current(), build())
	if not o.is_empty():
		found.emit(o[0], o[1], o[2])


func download(url: String) -> void:
	_file = OS.get_cache_dir().path_join(ASSET) if OS.get_cache_dir() != "" else ProjectSettings.globalize_path("user://" + ASSET)
	_http = HTTPRequest.new()
	add_child(_http)
	_http.download_file = _file
	_http.max_redirects = 10
	_http.request_completed.connect(_downloaded)
	_http.request(url, ["User-Agent: Warstrategy-Painted-World"])
	set_process(true)


func _process(_dt: float) -> void:
	if _http == null:
		set_process(false)
		return
	var total := _http.get_body_size()
	var got := _http.get_downloaded_bytes()
	if total > 0:
		progress.emit("Downloading: %d of %d MB" % [got / 1048576, total / 1048576])


func _downloaded(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	_http.queue_free()
	_http = null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not FileAccess.file_exists(_file):
		failed.emit("The download did not finish. Try again later.")
		return
	progress.emit("Installing...")
	if OS.create_process(_file, ["/update"]) <= 0:
		failed.emit("The setup could not be started.")
		return
	get_tree().quit()

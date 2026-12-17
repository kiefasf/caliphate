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
signal fraction(done: float)       # 0 to 1 while downloading (-1: the size is not known)
signal failed(text: String)

var _http: HTTPRequest
var _file := ""
var _size := 0          # the setup's size in bytes (GitHub says it), for the bar
var _pid := -1          # curl, while it works
var _job := ""          # "check" or "download"
var _t := 0.0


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
			return [v, String(a.get("browser_download_url", "")), rebuild, int(a.get("size", 0))]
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


## (17 Dec 2026) GitHub is asked through Windows' own curl, not Godot's HTTP: on this computer Godot took 30 s to
## connect to GitHub (curl: 0.08 s), so the update sat at nothing for half a minute. curl writes to a file; the bar
## fills from that file's size against the size GitHub gives for the setup.
const CURL := "C:/Windows/System32/curl.exe"


func _where(f: String) -> String:
	return OS.get_cache_dir().path_join(f) if OS.get_cache_dir() != "" else ProjectSettings.globalize_path("user://" + f)


func check() -> void:
	if not OS.has_feature("template") or not FileAccess.file_exists(CURL):
		return
	_file = _where("painted_world_latest.json")
	DirAccess.remove_absolute(_file)
	_pid = OS.create_process(CURL, ["-s", "-L", "--max-time", "20", "-H", "User-Agent: Warstrategy-Painted-World",
		"-H", "Accept: application/vnd.github+json", "-o", _file, LATEST])
	_job = "check"
	_t = 0.0
	set_process(_pid > 0)


func download(url: String) -> void:
	_file = _where(ASSET)
	DirAccess.remove_absolute(_file)
	_pid = OS.create_process(CURL, ["-s", "-L", "--max-time", "900", "-H", "User-Agent: Warstrategy-Painted-World", "-o", _file, url])
	if _pid <= 0:
		failed.emit("The download could not be started.")
		return
	_job = "download"
	_t = 0.0
	set_process(true)


func _process(dt: float) -> void:
	if _pid <= 0:
		set_process(false)
		return
	_t += dt
	var running := OS.is_process_running(_pid)
	if _job == "download":
		var got := FileAccess.get_size(_file) if FileAccess.file_exists(_file) else 0
		if _size > 0:
			progress.emit("Downloading the update: %d of %d MB" % [got / 1048576, _size / 1048576])
			fraction.emit(clampf(float(got) / _size, 0.0, 1.0))
		else:
			progress.emit("Downloading the update: %d MB" % (got / 1048576))
			fraction.emit(-1.0)
		if not running:
			_pid = -1
			_downloaded(got)
	elif not running:
		_pid = -1
		var data = JSON.parse_string(FileAccess.get_file_as_string(_file)) if FileAccess.file_exists(_file) else null
		if typeof(data) != TYPE_DICTIONARY:
			return   # (no internet, or GitHub not answering: the game goes on as it is)
		var o := offer(data, current(), build())
		if not o.is_empty():
			_size = o[3]
			found.emit(o[0], o[1], o[2])


func _downloaded(got: int) -> void:
	if got <= 0 or (_size > 0 and got != _size):
		failed.emit("The download did not finish. Try again later.")
		return
	progress.emit("Installing: the game closes now and opens again by itself in a few seconds.")
	fraction.emit(1.0)
	await get_tree().create_timer(1.5).timeout
	if OS.create_process(_file, ["/update"]) <= 0:
		failed.emit("The setup could not be started.")
		return
	get_tree().quit()

extends Node
## Built-in BeatSaver API client: searches community Beat Saber maps and downloads/extracts
## them directly into the local songs/ directory with one click.

signal search_completed(results: Array, error_msg: String)
signal download_completed(song_folder: String, error_msg: String)

var _search_req: HTTPRequest
var _dl_req: HTTPRequest
var _dl_slug := ""


func _ready() -> void:
	_search_req = HTTPRequest.new()
	_search_req.request_completed.connect(_on_search_done)
	add_child(_search_req)

	_dl_req = HTTPRequest.new()
	_dl_req.request_completed.connect(_on_download_done)
	add_child(_dl_req)


func search(query: String) -> void:
	var q := query.strip_edges().uri_encode()
	if q == "":
		return
	_search_req.cancel_request()
	var url := "https://api.beatsaver.com/search/text/0?q=%s&sortOrder=Relevance" % q
	var err := _search_req.request(url, ["User-Agent: SaberMotion/1.0"])
	if err != OK:
		search_completed.emit([], "HTTP request failed (%d)" % err)


func _on_search_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		search_completed.emit([], "BeatSaver error (HTTP %d)" % code)
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY or not data.has("docs"):
		search_completed.emit([], "Unexpected BeatSaver response")
		return
	var out: Array = []
	for doc in data["docs"]:
		if typeof(doc) != TYPE_DICTIONARY:
			continue
		var meta: Dictionary = doc.get("metadata", {})
		var versions: Array = doc.get("versions", [])
		if versions.is_empty():
			continue
		var v0: Dictionary = versions[0]
		var dl_url := str(v0.get("downloadURL", ""))
		if dl_url == "":
			continue
		var has_one := false
		for d in v0.get("diffs", []):
			if typeof(d) == TYPE_DICTIONARY and str(d.get("characteristic", "")) == "OneSaber":
				has_one = true
				break
		out.append({
			"id": str(doc.get("id", "")),
			"title": str(meta.get("songName", doc.get("name", "Untitled"))),
			"artist": str(meta.get("songAuthorName", "Unknown")),
			"bpm": int(round(float(meta.get("bpm", 120)))),
			"one_saber": has_one,
			"download_url": dl_url,
		})
		if out.size() >= 10:
			break
	search_completed.emit(out, "")


func download_map(entry: Dictionary) -> void:
	var url := str(entry.get("download_url", ""))
	if url == "":
		download_completed.emit("", "Missing download URL")
		return
	var clean := str(entry.get("title", "song")).replace("/", "_").replace("\\", "_").replace(":", "").replace("?", "").replace("*", "").replace("\"", "").replace("<", "").replace(">", "").replace("|", "").strip_edges()
	_dl_slug = "%s_%s" % [clean.substr(0, 36), str(entry.get("id", "bs"))]
	_dl_req.cancel_request()
	var err := _dl_req.request(url, ["User-Agent: SaberMotion/1.0"])
	if err != OK:
		download_completed.emit("", "Download failed (%d)" % err)


func _on_download_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.is_empty():
		download_completed.emit("", "Download failed (HTTP %d)" % code)
		return
	var tmp_zip := "user://beatsaver_tmp.zip"
	var f := FileAccess.open(tmp_zip, FileAccess.WRITE)
	if f == null:
		download_completed.emit("", "Could not write temporary zip")
		return
	f.store_buffer(body)
	f.close()

	var zr := ZIPReader.new()
	if zr.open(tmp_zip) != OK:
		download_completed.emit("", "Invalid zip archive")
		return

	var songs_root := (ProjectSettings.globalize_path("res://").path_join("..").simplify_path().path_join("songs")
		if OS.has_feature("editor") else OS.get_executable_path().get_base_dir().path_join("songs"))
	var target_dir := songs_root.path_join(_dl_slug)
	DirAccess.make_dir_recursive_absolute(target_dir)

	for fname in zr.get_files():
		if fname.ends_with("/"):
			continue
		var base := fname.get_file()
		if base == "":
			continue
		var out_f := FileAccess.open(target_dir.path_join(base), FileAccess.WRITE)
		if out_f != null:
			out_f.store_buffer(zr.read_file(fname))
			out_f.close()
	zr.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_zip))
	download_completed.emit(target_dir, "")

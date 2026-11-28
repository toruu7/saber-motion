extends RefCounted
## Scans bundled res://songs/ and external songs/ folders for Beat Saber v2/v3
## OneSaber (or Standard filtered to single-saber) charts + audio (.ogg/.egg/.wav/.mp3).

var songs: Array[Dictionary] = []
var scan_warnings: PackedStringArray = []


func rescan() -> void:
	songs.clear()
	scan_warnings.clear()

	# External songs/ folder first so user's custom songs appear at the top!
	var ext_dirs := PackedStringArray()
	if OS.has_feature("editor"):
		var proj_parent := ProjectSettings.globalize_path("res://").path_join("..").simplify_path().path_join("songs")
		ext_dirs.append(proj_parent)
	else:
		ext_dirs.append(OS.get_executable_path().get_base_dir().path_join("songs"))
	ext_dirs.append(ProjectSettings.globalize_path("user://songs"))

	var seen_paths := {}
	for d in ext_dirs:
		if seen_paths.has(d):
			continue
		seen_paths[d] = true
		if DirAccess.dir_exists_absolute(d):
			_scan_root(d, false)

	if OS.has_feature("editor"):
		_scan_root("res://songs", true)


func _scan_root(root_path: String, is_builtin: bool) -> void:
	var dir := DirAccess.open(root_path)
	if dir == null:
		return
	var folders: Array[String] = []
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if dir.current_is_dir() and not entry.begins_with("."):
			folders.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	folders.sort()

	for f in folders:
		var folder_path := root_path.path_join(f)
		var song := _parse_song_folder(folder_path, is_builtin)
		if not song.is_empty():
			songs.append(song)


func _find_file_ci(folder: String, wanted: String) -> String:
	var direct := folder.path_join(wanted)
	if FileAccess.file_exists(direct):
		return direct
	var dir := DirAccess.open(folder)
	if dir == null:
		return ""
	var low := wanted.to_lower()
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if not dir.current_is_dir() and f.to_lower() == low:
			dir.list_dir_end()
			return folder.path_join(f)
		f = dir.get_next()
	dir.list_dir_end()
	return ""


func _parse_song_folder(folder: String, is_builtin: bool) -> Dictionary:
	var info_path := _find_file_ci(folder, "Info.dat")
	if info_path == "":
		scan_warnings.append("%s: missing Info.dat" % folder.get_file())
		return {}
	var info_data = JSON.parse_string(FileAccess.get_file_as_string(info_path))
	if typeof(info_data) != TYPE_DICTIONARY:
		scan_warnings.append("%s: invalid Info.dat JSON" % folder.get_file())
		return {}

	var title := str(info_data.get("_songName", folder.get_file()))
	var artist := str(info_data.get("_songAuthorName", "Unknown"))
	var bpm := float(info_data.get("_beatsPerMinute", 120.0))
	if bpm <= 10.0:
		bpm = 120.0
	var time_offset := float(info_data.get("_songTimeOffset", 0.0))
	var audio_name := str(info_data.get("_songFilename", ""))
	var audio_path := _find_file_ci(folder, audio_name)
	if audio_path == "":
		scan_warnings.append("%s: missing audio '%s'" % [title, audio_name])
		return {}

	var sets = info_data.get("_difficultyBeatmapSets", [])
	if typeof(sets) != TYPE_ARRAY or sets.is_empty():
		scan_warnings.append("%s: no beatmap sets in Info.dat" % title)
		return {}

	# Prefer OneSaber; fall back to Standard (filtered to right-hand notes).
	var chosen_set: Dictionary = {}
	var is_standard_fallback := false
	for s in sets:
		if typeof(s) == TYPE_DICTIONARY and str(s.get("_beatmapCharacteristicName", "")) == "OneSaber":
			chosen_set = s
			break
	if chosen_set.is_empty():
		for s in sets:
			if typeof(s) == TYPE_DICTIONARY and str(s.get("_beatmapCharacteristicName", "")) == "Standard":
				chosen_set = s
				is_standard_fallback = true
				break
	if chosen_set.is_empty():
		scan_warnings.append("%s: no OneSaber or Standard chart" % title)
		return {}

	var maps = chosen_set.get("_difficultyBeatmaps", [])
	if typeof(maps) != TYPE_ARRAY or maps.is_empty():
		return {}

	# Load ALL available difficulties in this beatmap set, sorted Easy -> ExpertPlus
	var diffs: Array[Dictionary] = []
	for m in maps:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var chart_name := str(m.get("_beatmapFilename", ""))
		var chart_path := _find_file_ci(folder, chart_name)
		if chart_path == "":
			continue
		var d_name := str(m.get("_difficulty", "Normal"))
		var d_rank := int(m.get("_difficultyRank", 3))
		var njs := float(m.get("_noteJumpMovementSpeed", 10.5))
		if njs <= 0.1:
			njs = 9.0 + float(d_rank) * 0.6
		njs = clampf(njs, 8.5, 16.0)
		var notes := _parse_chart(chart_path, bpm, time_offset, is_standard_fallback)
		if notes.is_empty():
			continue
		var last_t: float = notes[notes.size() - 1]["time"]
		diffs.append({
			"name": d_name,
			"rank": d_rank,
			"njs": njs,
			"notes": notes,
			"note_count": notes.size(),
			"duration": last_t + 3.0,
		})

	if diffs.is_empty():
		scan_warnings.append("%s: 0 playable charts" % title)
		return {}

	diffs.sort_custom(func(a, b): return int(a["rank"]) < int(b["rank"]))

	# If a song only ships 1 chart (e.g., built-in starter or auto-charted MP3),
	# synthesize Easy (relaxed spacing & NJS) and Hard (faster NJS) so every song has 3 difficulties!
	if diffs.size() == 1:
		var base := diffs[0]
		var base_notes: Array = base["notes"]
		var easy_notes: Array[Dictionary] = []
		for n in base_notes:
			if easy_notes.is_empty() or float(n["time"]) - float(easy_notes[easy_notes.size() - 1]["time"]) >= 0.56:
				easy_notes.append(n)
		if easy_notes.size() >= 8 and easy_notes.size() < base_notes.size():
			diffs.insert(0, {
				"name": "Easy",
				"rank": 1,
				"njs": 9.0,
				"notes": easy_notes,
				"note_count": easy_notes.size(),
				"duration": base["duration"],
			})
		diffs.append({
			"name": "Hard",
			"rank": 5,
			"njs": clampf(float(base["njs"]) + 2.5, 12.0, 15.5),
			"notes": base_notes,
			"note_count": base_notes.size(),
			"duration": base["duration"],
		})

	var def_idx := 0
	for i in diffs.size():
		if int(diffs[i]["rank"]) == 3 or str(diffs[i]["name"]) == "Normal":
			def_idx = i
			break

	var def_d: Dictionary = diffs[def_idx]
	return {
		"id": folder,
		"title": title,
		"artist": artist,
		"bpm": bpm,
		"njs": def_d["njs"],
		"audio_path": audio_path,
		"is_builtin": is_builtin,
		"is_standard_fallback": is_standard_fallback,
		"difficulty": def_d["name"],
		"difficulties": diffs,
		"default_diff_idx": def_idx,
		"notes": def_d["notes"],
		"note_count": def_d["note_count"],
		"duration": def_d["duration"],
	}


func _parse_chart(path: String, bpm: float, offset_s: float, merge_two_hand: bool) -> Array[Dictionary]:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		return []
	var sec_per_beat := 60.0 / bpm
	var raw: Array[Dictionary] = []

	if data.has("_notes") and typeof(data["_notes"]) == TYPE_ARRAY:
		# Beat Saber v2 schema — keep BOTH Red (0) and Blue (1) so 100% of the song's rhythm stays intact!
		for n in data["_notes"]:
			if typeof(n) != TYPE_DICTIONARY:
				continue
			var ntype := int(n.get("_type", 1))
			if ntype != 0 and ntype != 1:
				continue # skip bombs
			var beat := float(n.get("_time", 0.0))
			var col := clampi(int(n.get("_lineIndex", 1)), 0, 3)
			var row := clampi(int(n.get("_lineLayer", 1)), 0, 2)
			var cut := _no_diagonals(clampi(int(n.get("_cutDirection", 8)), 0, 8))
			raw.append({"beat": beat, "time": beat * sec_per_beat + offset_s, "x": col, "y": row, "cut": cut, "color": ntype})
	elif data.has("colorNotes") and typeof(data["colorNotes"]) == TYPE_ARRAY:
		# Beat Saber v3 schema
		for n in data["colorNotes"]:
			if typeof(n) != TYPE_DICTIONARY:
				continue
			var col_type := int(n.get("c", 1))
			if col_type != 0 and col_type != 1:
				continue
			var beat := float(n.get("b", 0.0))
			var col := clampi(int(n.get("x", 1)), 0, 3)
			var row := clampi(int(n.get("y", 1)), 0, 2)
			var cut := _no_diagonals(clampi(int(n.get("d", 8)), 0, 8))
			raw.append({"beat": beat, "time": beat * sec_per_beat + offset_s, "x": col, "y": row, "cut": cut, "color": col_type})

	raw.sort_custom(func(a, b): return a["time"] < b["time"])
	if not merge_two_hand:
		return raw

	# On Standard two-hand maps, keep every alternating Red + Blue rhythm hit, and only collapse
	# simultaneous 2-hand chords (< 60 ms apart) into 1 clean block so a single saber can hit every beat!
	var out: Array[Dictionary] = []
	for n in raw:
		if out.is_empty():
			out.append(n)
		else:
			var prev: Dictionary = out[out.size() - 1]
			if float(n["time"]) - float(prev["time"]) < 0.06:
				# Keep the right-hand (blue) block on simultaneous chords
				if int(n["color"]) == 1:
					out[out.size() - 1] = n
			else:
				out.append(n)
	return out


func _no_diagonals(cut: int) -> int:
	# Convert Beat Saber diagonals (4=UL, 5=UR -> 0=Up; 6=DL, 7=DR -> 1=Down) to clean cardinal cuts
	if cut == 4 or cut == 5:
		return 0
	if cut == 6 or cut == 7:
		return 1
	return cut


func load_audio_stream(audio_path: String) -> AudioStream:
	if audio_path.begins_with("res://") and ResourceLoader.exists(audio_path):
		var res := ResourceLoader.load(audio_path)
		if res is AudioStream:
			return res
	var ext := audio_path.get_extension().to_lower()
	if ext == "ogg" or ext == "egg":
		return AudioStreamOggVorbis.load_from_file(audio_path)
	if ext == "mp3":
		return AudioStreamMP3.load_from_file(audio_path)
	if ext == "wav":
		return AudioStreamWAV.load_from_file(audio_path)
	# Magic-byte fallback for unknown extensions (OggS)
	var f := FileAccess.open(audio_path, FileAccess.READ)
	if f != null and f.get_length() >= 4:
		var magic := f.get_buffer(4).get_string_from_ascii()
		f.close()
		if magic == "OggS":
			return AudioStreamOggVorbis.load_from_file(audio_path)
	return null

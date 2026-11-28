extends Node
## Authoritative monotonic audio clock for Rhythm Mode.
## Drives note positions from hardware audio playback time + mix interpolation - output latency + user offset.

signal song_finished

const LEAD_IN_S := 2.0

var player: AudioStreamPlayer
var bpm := 120.0
var duration := 60.0
var speed := 1.0
var user_offset_s := 0.0
var song_time := -LEAD_IN_S
var beat_pulse := 0.0 ## 1.0 on each beat, decays smoothly to 0.0
var playing := false
var paused := false
var last_raw_audio_pos := 0.0
var last_output_latency := 0.0

var _started_audio := false
var _last_beat_idx := -999
var _resume_countdown := 0.0


func _ready() -> void:
	player = AudioStreamPlayer.new()
	player.bus = &"Music"
	add_child(player)


func start_song(stream: AudioStream, song_bpm: float, song_duration: float, offset_ms: float, song_speed := 1.0) -> void:
	bpm = maxf(song_bpm, 30.0)
	duration = song_duration
	speed = clampf(song_speed, 0.5, 1.5)
	user_offset_s = offset_ms / 1000.0
	player.stop()
	player.stream = stream
	player.pitch_scale = speed
	song_time = -LEAD_IN_S
	beat_pulse = 0.0
	_started_audio = false
	_last_beat_idx = -999
	_resume_countdown = 0.0
	paused = false
	playing = true


func stop_song() -> void:
	playing = false
	paused = false
	_started_audio = false
	_resume_countdown = 0.0
	player.stop()


func pause_song() -> void:
	if not playing or paused:
		return
	paused = true
	if _started_audio:
		player.stream_paused = true


func begin_resume_countdown(seconds := 2.0) -> void:
	if not playing or not paused:
		return
	_resume_countdown = seconds


func resume_countdown_left() -> float:
	return _resume_countdown


func set_offset_ms(offset_ms: float) -> void:
	user_offset_s = offset_ms / 1000.0


func step(dt: float) -> void:
	if not playing:
		return
	if paused:
		if _resume_countdown > 0.0:
			_resume_countdown -= dt
			if _resume_countdown <= 0.0:
				_resume_countdown = 0.0
				paused = false
				if _started_audio:
					player.stream_paused = false
		return

	last_output_latency = AudioServer.get_output_latency()
	if not _started_audio:
		song_time += dt * speed
		if song_time >= 0.0:
			_started_audio = true
			player.play(0.0)
			song_time = maxf(0.0, user_offset_s)
	else:
		if player.playing:
			last_raw_audio_pos = player.get_playback_position()
			var t := last_raw_audio_pos + (AudioServer.get_time_since_last_mix() - last_output_latency) * speed + user_offset_s
			if t > song_time:
				song_time = t
			else:
				song_time += dt * speed * 0.25
		else:
			song_time += dt * speed

	var sec_per_beat := 60.0 / bpm
	var b_idx := int(floor(song_time / sec_per_beat))
	if b_idx != _last_beat_idx:
		_last_beat_idx = b_idx
		beat_pulse = 1.0
	else:
		beat_pulse = maxf(0.0, beat_pulse - dt * 3.8)

	if _started_audio and (song_time >= duration or (not player.playing and song_time > 2.0)):
		playing = false
		song_finished.emit()

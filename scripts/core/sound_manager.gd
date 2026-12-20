extends Node
## 외부 오디오 파일 없이 Godot 내장 AudioStreamWAV를 실시간 합성하는 프로시저럴 사운드 엔진.
## 헤드리스 테스트 환경에서도 안전하게 동작한다.

const SAMPLE_RATE: int = 22050
const POOL_SIZE: int = 6

var muted: bool = false
var master_volume_db: float = -4.0

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player_idx: int = 0
var _is_headless: bool = false


func _ready() -> void:
	_is_headless = (DisplayServer.get_name() == "headless")
	if _is_headless:
		return
	for i: int in range(POOL_SIZE):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.name = "SfxChannel_%d" % i
		p.volume_db = master_volume_db
		add_child(p)
		_players.append(p)
	_build_all_sfx_library()


var crowd_db:=0.0

func play(sfx_name: String, pitch_scale: float = 1.0, volume_offset_db: float = 0.0) -> void:
	if muted or _is_headless or _players.is_empty():
		return
	if not _streams.has(sfx_name):
		return
	var player: AudioStreamPlayer = _players[_next_player_idx]
	_next_player_idx = (_next_player_idx + 1) % _players.size()
	player.stream = _streams[sfx_name] as AudioStream
	player.pitch_scale = pitch_scale
	player.volume_db = master_volume_db + volume_offset_db + (crowd_db if sfx_name.begins_with("crowd_") else 0.0)
	player.play()


func set_muted(value: bool) -> void:
	muted = value
	if muted:
		for p: AudioStreamPlayer in _players:
			p.stop()


func _build_all_sfx_library() -> void:
	# 1. 배트 스위트스팟 크랙 (퍼펙트/배럴: 목재 공명 + 날카로운 임팩트)
	_streams["bat_perfect"] = _synth_bat_crack(0.24, 920.0, 220.0, 0.95)
	# 2. 일반 타격음
	_streams["bat_hit"] = _synth_bat_crack(0.18, 680.0, 175.0, 0.78)
	# 3. 빗맞은 파울 / 번트
	_streams["bat_foul"] = _synth_bat_crack(0.12, 460.0, 140.0, 0.55)
	_streams["bat_bunt"] = _synth_bat_crack(0.10, 280.0, 110.0, 0.45)
	# 4. 포수 미트 포구음 (가죽 펀치)
	_streams["mitt_pop"] = _synth_mitt_pop(0.13)
	# 5. 투구 공기 가르는 쉭 소리
	_streams["pitch_whoosh"] = _synth_whoosh(0.18)
	# 6. 관중 환호 & 탄식
	_streams["crowd_cheer"] = _synth_crowd_roar(1.35, 950.0, 0.52)
	_streams["crowd_sigh"] = _synth_crowd_roar(0.75, 420.0, 0.34)
	# 7. 홈런 팡파르 & 심판 콜 & UI 클릭
	_streams["homerun_fanfare"] = _synth_fanfare()
	_streams["umpire_call"] = _synth_tone_burst(0.18, 520.0, 390.0, 0.45)
	_streams["ui_click"] = _synth_tone_burst(0.055, 880.0, 1120.0, 0.32)


func _pcm_to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var n: int = samples.size()
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i: int in range(n):
		var s: int = clampi(int(round(samples[i] * 32767.0)), -32768, 32767)
		data[i * 2] = s & 0xFF
		data[i * 2 + 1] = (s >> 8) & 0xFF
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav


func _synth_bat_crack(dur: float, freq_hi: float, freq_lo: float, gain: float) -> AudioStreamWAV:
	var n: int = int(dur * SAMPLE_RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(freq_hi)
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env_snap: float = exp(-t * 58.0)
		var env_wood: float = exp(-t * 22.0)
		var noise: float = rng.randf_range(-1.0, 1.0) * env_snap * 0.65
		var wood: float = (sin(TAU * freq_hi * t) * 0.55 + sin(TAU * freq_lo * t) * 0.45) * env_wood
		buf[i] = clampf((noise + wood) * gain, -0.98, 0.98)
	return _pcm_to_wav(buf)


func _synth_mitt_pop(dur: float) -> AudioStreamWAV:
	var n: int = int(dur * SAMPLE_RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 901
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 42.0)
		var f: float = lerpf(210.0, 75.0, clampf(t / dur, 0.0, 1.0))
		var thud: float = sin(TAU * f * t) * 0.72
		var slap: float = rng.randf_range(-1.0, 1.0) * exp(-t * 85.0) * 0.40
		buf[i] = clampf((thud + slap) * env * 0.85, -0.95, 0.95)
	return _pcm_to_wav(buf)


func _synth_whoosh(dur: float) -> AudioStreamWAV:
	var n: int = int(dur * SAMPLE_RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 442
	var lp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var env: float = sin(PI * u) * 0.42
		var raw: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw, 0.16)
		buf[i] = clampf(lp * env, -0.9, 0.9)
	return _pcm_to_wav(buf)


func _synth_crowd_roar(dur: float, cutoff_hz: float, gain: float) -> AudioStreamWAV:
	var n: int = int(dur * SAMPLE_RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 777
	var alpha: float = clampf(cutoff_hz / float(SAMPLE_RATE) * 2.2, 0.04, 0.45)
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var env: float = minf(u * 5.0, 1.0) * pow(maxf(0.0, 1.0 - u), 0.85)
		var raw: float = rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, raw, alpha)
		lp2 = lerpf(lp2, lp1, alpha * 0.7)
		var shimmer: float = 0.85 + 0.15 * sin(TAU * 7.5 * t)
		buf[i] = clampf((lp1 - lp2 * 0.5) * env * shimmer * gain * 2.2, -0.95, 0.95)
	return _pcm_to_wav(buf)


func _synth_fanfare() -> AudioStreamWAV:
	var notes: Array[float] = [523.25, 659.25, 783.99, 1046.50] # C5-E5-G5-C6
	var note_dur: float = 0.13
	var total_dur: float = note_dur * float(notes.size()) + 0.35
	var n: int = int(total_dur * SAMPLE_RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var idx: int = mini(int(t / note_dur), notes.size() - 1)
		var local_t: float = t - float(idx) * note_dur
		var env: float = minf(local_t * 45.0, 1.0) * exp(-local_t * (3.2 if idx == notes.size() - 1 else 7.5))
		var f: float = notes[idx]
		var wave: float = (sin(TAU * f * t) * 0.65 + sin(TAU * f * 1.5 * t) * 0.22 + sin(TAU * f * 2.0 * t) * 0.13)
		buf[i] = clampf(wave * env * 0.55, -0.95, 0.95)
	return _pcm_to_wav(buf)


func _synth_tone_burst(dur: float, f_start: float, f_end: float, gain: float) -> AudioStreamWAV:
	var n: int = int(dur * SAMPLE_RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var f: float = lerpf(f_start, f_end, u)
		var env: float = minf(u * 12.0, 1.0) * exp(-u * 5.0)
		buf[i] = clampf(sin(TAU * f * t) * env * gain, -0.95, 0.95)
	return _pcm_to_wav(buf)

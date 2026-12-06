class_name Sfx
extends Node

# 运行时合成音频：不依赖外部音频文件，全部用程序生成立体声波形。
# 音效走 10 个复用播放器，BGM 是一条循环的原创芯片音乐。

const RATE := 16000

# 30 位英雄的施法/命中/大招音色参数：波形、起止频率、噪声量、普攻音高。
const HERO_AUDIO := {
	"tiger": {"cast0": 320.0, "cast1": 820.0, "wave": "square", "hit0": 240.0, "hit1": 90.0, "noise": 0.55, "shoot": 0.0},
	"fox": {"cast0": 520.0, "cast1": 1280.0, "wave": "triangle", "hit0": 460.0, "hit1": 300.0, "noise": 0.18, "shoot": 920.0},
	"rabbit": {"cast0": 680.0, "cast1": 1180.0, "wave": "sine", "hit0": 620.0, "hit1": 880.0, "noise": 0.10, "shoot": 720.0},
	"bear": {"cast0": 180.0, "cast1": 420.0, "wave": "square", "hit0": 150.0, "hit1": 55.0, "noise": 0.75, "shoot": 0.0},
	"frog": {"cast0": 380.0, "cast1": 620.0, "wave": "triangle", "hit0": 340.0, "hit1": 180.0, "noise": 0.30, "shoot": 480.0},
	"cat": {"cast0": 760.0, "cast1": 1500.0, "wave": "triangle", "hit0": 720.0, "hit1": 420.0, "noise": 0.16, "shoot": 1200.0},
	"panda": {"cast0": 260.0, "cast1": 560.0, "wave": "triangle", "hit0": 210.0, "hit1": 95.0, "noise": 0.45, "shoot": 0.0},
	"owl": {"cast0": 620.0, "cast1": 1600.0, "wave": "sine", "hit0": 700.0, "hit1": 1100.0, "noise": 0.08, "shoot": 1050.0},
	"turtle": {"cast0": 220.0, "cast1": 480.0, "wave": "triangle", "hit0": 180.0, "hit1": 90.0, "noise": 0.55, "shoot": 0.0},
	"hedgehog": {"cast0": 780.0, "cast1": 1550.0, "wave": "triangle", "hit0": 520.0, "hit1": 340.0, "noise": 0.25, "shoot": 980.0},
	"redpanda": {"cast0": 300.0, "cast1": 720.0, "wave": "square", "hit0": 280.0, "hit1": 140.0, "noise": 0.42, "shoot": 0.0},
	"wolf": {"cast0": 420.0, "cast1": 960.0, "wave": "triangle", "hit0": 300.0, "hit1": 120.0, "noise": 0.38, "shoot": 0.0},
	"crane": {"cast0": 700.0, "cast1": 1700.0, "wave": "sine", "hit0": 660.0, "hit1": 990.0, "noise": 0.10, "shoot": 1120.0},
	"axolotl": {"cast0": 460.0, "cast1": 980.0, "wave": "sine", "hit0": 520.0, "hit1": 760.0, "noise": 0.05, "shoot": 780.0},
	"deer": {"cast0": 680.0, "cast1": 1600.0, "wave": "triangle", "hit0": 640.0, "hit1": 980.0, "noise": 0.08, "shoot": 1020.0},
	"monkey": {"cast0": 360.0, "cast1": 900.0, "wave": "triangle", "hit0": 300.0, "hit1": 150.0, "noise": 0.30, "shoot": 0.0},
	"elephant": {"cast0": 150.0, "cast1": 380.0, "wave": "square", "hit0": 110.0, "hit1": 45.0, "noise": 0.70, "shoot": 0.0},
	"penguin": {"cast0": 620.0, "cast1": 1500.0, "wave": "sine", "hit0": 720.0, "hit1": 1200.0, "noise": 0.08, "shoot": 980.0},
	"sheep": {"cast0": 560.0, "cast1": 880.0, "wave": "sine", "hit0": 480.0, "hit1": 720.0, "noise": 0.06, "shoot": 720.0},
	"bat": {"cast0": 780.0, "cast1": 1800.0, "wave": "triangle", "hit0": 820.0, "hit1": 1300.0, "noise": 0.10, "shoot": 0.0},
	"croc": {"cast0": 240.0, "cast1": 520.0, "wave": "square", "hit0": 190.0, "hit1": 80.0, "noise": 0.62, "shoot": 0.0},
	"giraffe": {"cast0": 540.0, "cast1": 1350.0, "wave": "sine", "hit0": 600.0, "hit1": 900.0, "noise": 0.06, "shoot": 900.0},
	"raccoon": {"cast0": 700.0, "cast1": 1500.0, "wave": "triangle", "hit0": 560.0, "hit1": 300.0, "noise": 0.22, "shoot": 1100.0},
	"koala": {"cast0": 400.0, "cast1": 860.0, "wave": "sine", "hit0": 340.0, "hit1": 210.0, "noise": 0.12, "shoot": 0.0},
	"peacock": {"cast0": 660.0, "cast1": 1750.0, "wave": "sine", "hit0": 720.0, "hit1": 1080.0, "noise": 0.07, "shoot": 1250.0},
	"qilin": {"cast0": 540.0, "cast1": 1180.0, "wave": "sine", "hit0": 430.0, "hit1": 680.0, "noise": 0.08, "shoot": 0.0},
	"azure_dragon": {"cast0": 260.0, "cast1": 880.0, "wave": "triangle", "hit0": 210.0, "hit1": 95.0, "noise": 0.42, "shoot": 0.0},
	"white_tiger": {"cast0": 330.0, "cast1": 1020.0, "wave": "square", "hit0": 250.0, "hit1": 110.0, "noise": 0.48, "shoot": 0.0},
	"vermilion_bird": {"cast0": 720.0, "cast1": 1880.0, "wave": "triangle", "hit0": 640.0, "hit1": 980.0, "noise": 0.14, "shoot": 1320.0},
	"black_tortoise": {"cast0": 170.0, "cast1": 430.0, "wave": "square", "hit0": 120.0, "hit1": 55.0, "noise": 0.62, "shoot": 0.0},
	# 4.52 新英雄音色：蜂鸣高频 / 橡果木质 / 变色细颤 / 萤光铃音 / 犀牛低频。
	"bee": {"cast0": 260.0, "cast1": 560.0, "wave": "square", "hit0": 220.0, "hit1": 95.0, "noise": 0.45, "shoot": 640.0},
	"squirrel": {"cast0": 420.0, "cast1": 760.0, "wave": "triangle", "hit0": 380.0, "hit1": 240.0, "noise": 0.30, "shoot": 700.0},
	"chameleon": {"cast0": 560.0, "cast1": 1180.0, "wave": "sine", "hit0": 500.0, "hit1": 320.0, "noise": 0.14, "shoot": 980.0},
	"firefly": {"cast0": 820.0, "cast1": 1760.0, "wave": "sine", "hit0": 760.0, "hit1": 560.0, "noise": 0.08, "shoot": 1120.0},
	"rhino": {"cast0": 160.0, "cast1": 380.0, "wave": "square", "hit0": 130.0, "hit1": 60.0, "noise": 0.70, "shoot": 0.0},
	# 4.71 新英雄音色：海豚水鸣 / 树懒低沉 / 章鱼墨泡 / 蛛丝细刺 / 鹰唳清亮。
	"dolphin": {"cast0": 620.0, "cast1": 1450.0, "wave": "sine", "hit0": 560.0, "hit1": 380.0, "noise": 0.10, "shoot": 900.0},
	"sloth": {"cast0": 200.0, "cast1": 460.0, "wave": "square", "hit0": 160.0, "hit1": 70.0, "noise": 0.55, "shoot": 0.0},
	"octopus": {"cast0": 480.0, "cast1": 1100.0, "wave": "sine", "hit0": 420.0, "hit1": 260.0, "noise": 0.16, "shoot": 820.0},
	"spider": {"cast0": 800.0, "cast1": 1650.0, "wave": "triangle", "hit0": 720.0, "hit1": 480.0, "noise": 0.22, "shoot": 0.0},
	"eagle": {"cast0": 880.0, "cast1": 1980.0, "wave": "triangle", "hit0": 800.0, "hit1": 1200.0, "noise": 0.10, "shoot": 1180.0},
}

var enabled := true
var _streams: Dictionary = {}
var _players: Array = []
var _next := 0
var _last_ms: Dictionary = {}
var _bgm: AudioStreamPlayer


func _ready() -> void:
	_ensure_bus("SFX")
	_ensure_bus("BGM")
	for i in range(10):
		var p := AudioStreamPlayer.new()
		p.volume_db = -9.0
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	_bgm = AudioStreamPlayer.new()
	_bgm.volume_db = -8.0
	_bgm.bus = "BGM"
	add_child(_bgm)
	_build()
	_bgm.stream = _make_bgm()
	_bgm.play()


func play(key: String, volume_db := 0.0, at := Vector2.INF, listener := Vector2.ZERO) -> void:
	if not enabled:
		return
	var stream = _streams.get(key)
	if stream == null:
		return
	var extra := attenuation_db(key, at, listener)
	if extra <= -60.0:
		return
	var now := Time.get_ticks_msec()
	if key.begins_with("hit") and now - int(_last_ms.get(key, -999)) < 45:
		return
	_last_ms[key] = now
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.volume_db = -9.0 + volume_db + extra
	p.play()


func attenuation_db(key: String, at: Vector2, listener: Vector2) -> float:
	# 近大远小：260 单位内满音量；到 1200（大招/爆炸 1600）衰减 -20dB；再远直接不播。
	# at 不是有限值时视为 UI/全局音效，不衰减。
	if not (is_finite(at.x) and is_finite(at.y)):
		return 0.0
	var far := 1600.0 if (key.begins_with("ult") or key == "boom") else 1200.0
	var near := 260.0
	var d := at.distance_to(listener)
	if d >= far * 1.2:
		return -99.0
	var t := clampf((d - near) / (far - near), 0.0, 1.0)
	return -20.0 * pow(t, 1.35)


func _ensure_bus(bus_name: String) -> void:
	# 预留 SFX / BGM 两条总线，方便后续加音量设置项。
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")


func set_enabled(on: bool) -> void:
	enabled = on
	_bgm.volume_db = -8.0 if on else -80.0
	if on and not _bgm.playing:
		_bgm.play()


func _build() -> void:
	_streams["hit"] = _make_hit()
	_streams["cast"] = _make_cast()
	_streams["boom"] = _make_boom()
	_streams["ult"] = _make_ult()
	_streams["win"] = _make_win()
	_streams["lose"] = _make_lose()
	_streams["draw"] = _make_draw()
	_streams["click"] = _make_click()
	_streams["pickup"] = _make_pickup()
	# 4.48：单次击败独立音色 + 连续击败升调琶音（二连…五连）+ 结构物弹射音。
	_streams["kill"] = _make_kill()
	for n in range(2, 6):
		_streams["multikill_%d" % n] = _make_multikill(n)
	_streams["structure_shot"] = _make_structure_shot()
	# 每个英雄的施法 / 命中 / 大招 / 普攻音色都不同。
	for id in HERO_AUDIO:
		_streams["cast_" + id] = _make_cast_variant(id)
		_streams["hit_" + id] = _make_hit_variant(id)
		_streams["ult_" + id] = _make_ult_variant(id)
		if float(HERO_AUDIO[id]["shoot"]) > 0.0:
			_streams["shoot_" + id] = _make_shoot_variant(id)


func _wav(samples: PackedFloat32Array, loop := false, rate := RATE) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


func _buf(seconds: float, rate := RATE) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(maxi(1, int(seconds * float(rate))))
	return b


func _tone(buf: PackedFloat32Array, start: float, dur: float, f0: float, f1: float,
		vol: float, kind := "sine", rate := RATE) -> void:
	var i0 := int(start * float(rate))
	var n := maxi(1, int(dur * float(rate)))
	var phase := 0.0
	for k in range(n):
		var i := i0 + k
		if i < 0 or i >= buf.size():
			continue
		var t := float(k) / float(n)
		var f := lerpf(f0, f1, t)
		phase += TAU * f / float(rate)
		var s := sin(phase)
		if kind == "square":
			s = signf(s) * 0.55
		elif kind == "triangle":
			s = asin(sin(phase)) * 0.64
		var env := minf(1.0, t * 40.0) * (1.0 - t)
		buf[i] += s * vol * env


func _noise(buf: PackedFloat32Array, start: float, dur: float, vol: float, decay := 2.5,
		rate := RATE) -> void:
	var i0 := int(start * float(rate))
	var n := maxi(1, int(dur * float(rate)))
	var last := 0.0
	for k in range(n):
		var i := i0 + k
		if i < 0 or i >= buf.size():
			continue
		var t := float(k) / float(n)
		last = lerpf(last, randf_range(-1.0, 1.0), 0.34)
		buf[i] += last * vol * pow(1.0 - t, decay)


func _make_hit() -> AudioStreamWAV:
	var b := _buf(0.12)
	_noise(b, 0.0, 0.09, 0.55, 3.0)
	_tone(b, 0.0, 0.10, 230.0, 90.0, 0.38, "square")
	return _wav(b)


func _make_cast() -> AudioStreamWAV:
	var b := _buf(0.24)
	_tone(b, 0.0, 0.20, 420.0, 940.0, 0.42, "triangle")
	_tone(b, 0.03, 0.18, 640.0, 1280.0, 0.16, "sine")
	return _wav(b)


func _make_boom() -> AudioStreamWAV:
	var b := _buf(0.55)
	_noise(b, 0.0, 0.40, 0.85, 2.2)
	_tone(b, 0.0, 0.42, 95.0, 42.0, 0.62, "sine")
	_tone(b, 0.0, 0.26, 150.0, 60.0, 0.22, "square")
	return _wav(b)


func _make_ult() -> AudioStreamWAV:
	var b := _buf(0.50)
	_tone(b, 0.0, 0.30, 300.0, 980.0, 0.36, "saw")
	_tone(b, 0.10, 0.36, 620.0, 1500.0, 0.22, "sine")
	_tone(b, 0.24, 0.22, 900.0, 1800.0, 0.16, "triangle")
	return _wav(b)


func _make_win() -> AudioStreamWAV:
	var b := _buf(0.95)
	var notes := [523.25, 659.25, 783.99, 1046.5]
	for i in range(notes.size()):
		var at := float(i) * 0.16
		_tone(b, at, 0.30, notes[i], notes[i], 0.34, "square")
		_tone(b, at, 0.28, notes[i] * 0.5, notes[i] * 0.5, 0.14, "triangle")
	_tone(b, 0.64, 0.30, 1046.5, 1046.5, 0.26, "square")
	return _wav(b)


func _make_lose() -> AudioStreamWAV:
	var b := _buf(0.85)
	var notes := [392.0, 329.63, 261.63, 196.0]
	for i in range(notes.size()):
		_tone(b, float(i) * 0.18, 0.34, notes[i], notes[i], 0.32, "triangle")
	return _wav(b)


func _make_kill() -> AudioStreamWAV:
	# 单次击败：短促下扫音，和"放大招"（ult）明确区分。
	var b := _buf(0.35)
	_tone(b, 0.0, 0.18, 880.0, 660.0, 0.28, "square")
	_tone(b, 0.05, 0.2, 660.0, 440.0, 0.2, "triangle")
	return _wav(b)


func _make_multikill(count: int) -> AudioStreamWAV:
	# 连续击败：升调琶音，连击越高音越多（二连 2 音 … 五连 5 音）。
	var b := _buf(0.95)
	var notes := [523.25, 659.25, 783.99, 1046.5, 1318.5]
	for i in range(clampi(count, 2, 5)):
		_tone(b, float(i) * 0.11, 0.3, notes[i], notes[i], 0.3, "square")
		_tone(b, float(i) * 0.11, 0.28, notes[i] * 0.5, notes[i] * 0.5, 0.12, "triangle")
	return _wav(b)


func _make_structure_shot() -> AudioStreamWAV:
	# 塔/水晶弹射：低沉的短"咚"，让结构物攻击有存在感。
	var b := _buf(0.25)
	_tone(b, 0.0, 0.16, 196.0, 147.0, 0.24, "square")
	return _wav(b)


func _make_draw() -> AudioStreamWAV:
	# 平局：柔和的双音和声，不上扬也不下沉。
	var b := _buf(0.85)
	_tone(b, 0.0, 0.55, 523.25, 523.25, 0.24, "triangle")
	_tone(b, 0.0, 0.55, 659.25, 659.25, 0.20, "triangle")
	_tone(b, 0.45, 0.38, 523.25, 523.25, 0.16, "triangle")
	return _wav(b)


func _make_click() -> AudioStreamWAV:
	var b := _buf(0.07)
	_tone(b, 0.0, 0.055, 900.0, 620.0, 0.30, "square")
	return _wav(b)


func _make_pickup() -> AudioStreamWAV:
	var b := _buf(0.20)
	_tone(b, 0.0, 0.08, 660.0, 880.0, 0.26, "sine")
	_tone(b, 0.07, 0.11, 880.0, 1320.0, 0.22, "sine")
	return _wav(b)


func _make_cast_variant(id: String) -> AudioStreamWAV:
	var p: Dictionary = HERO_AUDIO[id]
	var b := _buf(0.24)
	_tone(b, 0.0, 0.20, float(p["cast0"]), float(p["cast1"]), 0.40, str(p["wave"]))
	_tone(b, 0.03, 0.16, float(p["cast1"]) * 0.75, float(p["cast1"]) * 1.2, 0.12, "sine")
	return _wav(b)


func _make_hit_variant(id: String) -> AudioStreamWAV:
	var p: Dictionary = HERO_AUDIO[id]
	var b := _buf(0.13)
	_noise(b, 0.0, 0.09, float(p["noise"]), 3.0)
	_tone(b, 0.0, 0.10, float(p["hit0"]), float(p["hit1"]), 0.32, str(p["wave"]))
	return _wav(b)


func _make_ult_variant(id: String) -> AudioStreamWAV:
	var p: Dictionary = HERO_AUDIO[id]
	var b := _buf(0.55)
	var f := float(p["cast1"])
	_tone(b, 0.0, 0.28, f * 0.5, f, 0.34, str(p["wave"]))
	_tone(b, 0.12, 0.34, f * 0.8, f * 1.5, 0.18, "sine")
	_tone(b, 0.28, 0.22, f, f * 1.8, 0.12, "triangle")
	return _wav(b)


func _make_shoot_variant(id: String) -> AudioStreamWAV:
	var p: Dictionary = HERO_AUDIO[id]
	var f := float(p["shoot"])
	var b := _buf(0.09)
	_tone(b, 0.0, 0.07, f, f * 1.4, 0.16, str(p["wave"]))
	_tone(b, 0.0, 0.05, f * 0.5, f * 0.5, 0.06, "sine")
	return _wav(b)


func _bell(buf: PackedFloat32Array, start: float, dur: float, freq: float,
		vol: float, rate := RATE) -> void:
	# 柔和钟琴/木琴音色：基音 + 少量二三次谐波，快速起音、自然衰减。
	var i0 := int(start * float(rate))
	var n := maxi(1, int(dur * float(rate)))
	var phase := 0.0
	for k in range(n):
		var i := i0 + k
		if i < 0 or i >= buf.size():
			continue
		var t := float(k) / float(n)
		phase += TAU * freq / float(rate)
		var s := sin(phase) + 0.24 * sin(phase * 2.0) + 0.10 * sin(phase * 3.0)
		var env := minf(1.0, t * 24.0) * exp(-4.6 * t)
		buf[i] += s * vol * env


func _make_bgm() -> AudioStreamWAV:
	# 儿童向的明亮 8 小节循环：C - F - G - C，钟琴主旋律 + 温柔低音和轻拍手。
	# 100 BPM、C 大调、无小调；音量留出余量，避免连续播放刺耳。
	var br := 16000
	var bpm := 100.0
	var beat := 60.0 / bpm
	var bars := 8
	var total := beat * 4.0 * float(bars)
	var buf := _buf(total, br)

	var chords := [
		[261.63, 329.63, 392.0], [349.23, 440.0, 523.25],
		[392.0, 493.88, 587.33], [261.63, 329.63, 392.0],
		[261.63, 329.63, 392.0], [349.23, 440.0, 523.25],
		[392.0, 493.88, 587.33], [261.63, 329.63, 392.0],
	]
	var roots := [261.63, 349.23, 392.0, 261.63, 261.63, 349.23, 392.0, 261.63]
	# 八个八分音符一栏；0 表示休止，旋律尽量级进、可跟唱。
	var melody := [
		[659.25, 783.99, 880.0, 783.99, 659.25, 587.33, 523.25, 0.0],
		[698.46, 880.0, 1046.5, 880.0, 783.99, 698.46, 659.25, 0.0],
		[587.33, 783.99, 987.77, 783.99, 880.0, 783.99, 698.46, 587.33],
		[523.25, 659.25, 783.99, 1046.5, 987.77, 783.99, 659.25, 0.0],
		[783.99, 659.25, 783.99, 880.0, 783.99, 659.25, 587.33, 523.25],
		[880.0, 1046.5, 880.0, 783.99, 698.46, 783.99, 880.0, 0.0],
		[987.77, 1174.66, 987.77, 783.99, 880.0, 987.77, 783.99, 587.33],
		[1046.5, 783.99, 659.25, 783.99, 659.25, 587.33, 523.25, 0.0],
	]

	for bar in range(bars):
		var at := float(bar) * 4.0 * beat
		var ch: Array = chords[bar]
		for b in range(4):
			var bt := at + float(b) * beat
			# 低音：每小节第 1、3 拍，三角波，温暖不轰头。
			if b % 2 == 0:
				_tone(buf, bt, beat * 0.86, roots[bar] * 0.5, roots[bar] * 0.5, 0.168, "triangle", br)
			# 和弦垫：轻三角波，长音铺底。
			if b == 0:
				for tone in ch:
					_tone(buf, bt, beat * 3.6, tone, tone, 0.029, "sine", br)
			# 轻拍手：2、4 拍，很轻的噪声短点。
			if b == 1 or b == 3:
				_noise(buf, bt, 0.028, 0.042, 4.5, br)
			# 木鱼/木块：给小朋友一个清楚的拍点。
			_tone(buf, bt, 0.035, 920.0, 660.0, 0.035, "sine", br)

		for step in range(8):
			var f: float = melody[bar][step]
			if f <= 0.0:
				continue
			_bell(buf, at + float(step) * beat * 0.5, beat * 0.58, f, 0.125, br)

		# 每小节开头轻轻起一下，循环衔接更自然。
		_tone(buf, at, 0.07, 120.0, 72.0, 0.048, "sine", br)

	return _wav(buf, true, br)

# juice.gd – „šťáva“ klienta (M12): zvuky generované v kódu (žádné soubory – syntéza do AudioStreamWAV při startu)
# a nastavení zvuku a rychlosti animací (uloženo lokálně v user://juice.json). Jediná instance (Juice.inst), kterou
# vytvoří ClientMain; když neexistuje (testy, nástroje), Juice.play() nic nedělá.
class_name Juice
extends Node

signal settings_changed

const RATE := 22050
const PREFS := "user://juice.json"
const SPEEDS := [1.0, 2.0, 0.0]

static var inst: Juice = null

var sound := true
var volume := 0.7            # 0–1
var anim_speed := 1.0        # 1, 2, 0 (vypnuto)
var prefs_path := PREFS
var _streams: Dictionary = {}
var _players: Array = []
var _next := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	inst = self
	var p = JsonUtil.load_file(prefs_path, {}) if prefs_path != "" else {}
	if p is Dictionary:
		sound = bool(p.get("sound", sound))
		volume = clampf(float(p.get("volume", 0.7)), 0.0, 1.0)
		anim_speed = float(p.get("anim_speed", 1.0)) if SPEEDS.has(float(p.get("anim_speed", 1.0))) else 1.0
	_rng.seed = 7
	_build()
	for i in 8:
		var pl := AudioStreamPlayer.new()
		add_child(pl)
		_players.append(pl)


func _exit_tree() -> void:
	if inst == self:
		inst = null


static func play(name: String, pitch: float = 1.0, gain_db: float = 0.0) -> void:
	if inst == null or not inst.sound or inst.volume <= 0.0 or not inst._streams.has(name):
		return
	var pl: AudioStreamPlayer = inst._players[inst._next]
	inst._next = (inst._next + 1) % inst._players.size()
	pl.stream = inst._streams[name]
	pl.pitch_scale = pitch
	pl.volume_db = linear_to_db(inst.volume) + gain_db
	pl.play()


static func speed() -> float:
	return inst.anim_speed if inst != null else 1.0


static func speed_label() -> String:
	var s := speed()
	return TranslationServer.translate("Animace vyp") if s <= 0.0 else (TranslationServer.translate("Animace %d×") % int(s))


static func cycle_speed() -> float:
	if inst == null:
		return 1.0
	var i := SPEEDS.find(inst.anim_speed)
	inst.anim_speed = SPEEDS[(i + 1) % SPEEDS.size()]
	inst._save()
	return inst.anim_speed


static func toggle_sound() -> bool:
	if inst == null:
		return false
	inst.sound = not inst.sound
	inst._save()
	if inst.sound:
		play("ping")
	else:
		for pl in inst._players:
			pl.stop()
	return inst.sound


static func sound_on() -> bool:
	return inst != null and inst.sound


func _save() -> void:
	if prefs_path != "":
		JsonUtil.save_file_atomic(prefs_path, {"sound": sound, "volume": volume, "anim_speed": anim_speed})
	settings_changed.emit()


# --- Syntéza ----------------------------------------------------------------------------------

func _build() -> void:
	_streams["dice"] = _wav(_dice_rattle())
	_streams["land"] = _wav(_knock(0.07, 210.0, 0.5))
	_streams["hit"] = _wav(_mix([_sweep(0.22, 150.0, 55.0, 0.9, 14.0), _noise(0.05, 0.5, 60.0)]))
	_streams["crit"] = _wav(_mix([_sweep(0.25, 170.0, 50.0, 0.9, 12.0), _noise(0.06, 0.6, 50.0),
		_delay(_bell(0.6, [880.0, 1320.0, 1760.0], 0.35), 0.05)]))
	_streams["miss"] = _wav(_whoosh(0.32))
	_streams["heal"] = _wav(_arp([523.25, 659.25, 783.99, 1046.5], 0.08, 0.35))
	_streams["spell"] = _wav(_shimmer(0.45))
	_streams["death"] = _wav(_sweep(0.7, 320.0, 70.0, 0.6, 4.0))
	_streams["turn"] = _wav(_bell(0.4, [659.25, 988.0], 0.25))
	_streams["nat1"] = _wav(_mix([_sweep(0.25, 330.0, 260.0, 0.5, 6.0), _delay(_sweep(0.4, 260.0, 180.0, 0.5, 5.0), 0.22)]))
	_streams["ping"] = _wav(_bell(0.25, [1046.5], 0.3))
	_streams["step"] = _wav(_knock(0.04, 120.0, 0.18))


func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


func _buf(sec: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * RATE))
	return b


func _sweep(sec: float, f0: float, f1: float, amp: float, decay: float) -> PackedFloat32Array:
	# Tón s klesající / stoupající frekvencí a exponenciálním doznění (dunění, pád).
	var b := _buf(sec)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var k := t / sec
		ph += TAU * lerpf(f0, f1, k) / RATE
		var env := exp(-t * decay) * minf(1.0, t * 400.0)
		b[i] = sin(ph) * amp * env
	return b


func _noise(sec: float, amp: float, decay: float) -> PackedFloat32Array:
	var b := _buf(sec)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.35)
		b[i] = lp * amp * exp(-t * decay)
	return b


func _knock(sec: float, f: float, amp: float) -> PackedFloat32Array:
	return _mix([_sweep(sec, f, f * 0.7, amp, 40.0), _noise(sec * 0.6, amp * 0.6, 90.0)])


func _dice_rattle() -> PackedFloat32Array:
	# Kostka chrastí: několik krátkých klapnutí v nepravidelných rozestupech.
	var out := _buf(0.55)
	var t := 0.0
	var n := 0
	while t < 0.48 and n < 9:
		var click := _knock(0.035, _rng.randf_range(900.0, 1600.0), _rng.randf_range(0.18, 0.32))
		var off := int(t * RATE)
		for i in click.size():
			if off + i < out.size():
				out[off + i] += click[i]
		t += _rng.randf_range(0.035, 0.08)
		n += 1
	return out


func _whoosh(sec: float) -> PackedFloat32Array:
	# Šum s plynule se měnícím filtrem a obálkou nahoru-dolů (máchnutí vedle).
	var b := _buf(sec)
	var lp := 0.0
	for i in b.size():
		var k := float(i) / b.size()
		var a := lerpf(0.04, 0.25, sin(k * PI))
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), a)
		b[i] = lp * 0.9 * sin(k * PI)
	return b


func _bell(sec: float, freqs: Array, amp: float) -> PackedFloat32Array:
	var b := _buf(sec)
	for i in b.size():
		var t := float(i) / RATE
		var s := 0.0
		for j in freqs.size():
			s += sin(TAU * float(freqs[j]) * t) / (j + 1)
		b[i] = s * amp * exp(-t * 7.0) * minf(1.0, t * 300.0)
	return b


func _arp(freqs: Array, step: float, amp: float) -> PackedFloat32Array:
	var out := _buf(step * freqs.size() + 0.35)
	for j in freqs.size():
		var tone := _bell(0.35, [freqs[j], float(freqs[j]) * 2.0], amp)
		var off := int(j * step * RATE)
		for i in tone.size():
			if off + i < out.size():
				out[off + i] += tone[i]
	return out


func _shimmer(sec: float) -> PackedFloat32Array:
	# Kouzlo: stoupající tón s vibratem a třpytivým tremolem.
	var b := _buf(sec)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var k := t / sec
		var f := lerpf(500.0, 1250.0, k) * (1.0 + 0.02 * sin(TAU * 7.0 * t))
		ph += TAU * f / RATE
		var env := sin(k * PI) * (0.65 + 0.35 * sin(TAU * 18.0 * t))
		b[i] = (sin(ph) + 0.35 * sin(ph * 2.01)) * 0.3 * env
	return b


func _delay(src: PackedFloat32Array, sec: float) -> PackedFloat32Array:
	var off := int(sec * RATE)
	var b := PackedFloat32Array()
	b.resize(off + src.size())
	for i in src.size():
		b[off + i] = src[i]
	return b


func _mix(parts: Array) -> PackedFloat32Array:
	var n := 0
	for p in parts:
		n = maxi(n, (p as PackedFloat32Array).size())
	var b := PackedFloat32Array()
	b.resize(n)
	for p in parts:
		for i in (p as PackedFloat32Array).size():
			b[i] += p[i]
	return b

# map_painter.gd – namaluje vygenerovanou mapu (MapGen) do obrázku: podlaha a skála shaderem, zdi, stromy a vybavení kreslením.
# Vše vzniká v kódu na grafické kartě, žádné stažené assety. Použití: var img: Image = await MapPainter.paint(uzel_ve_scéně, výsledek_MapGen)
class_name MapPainter
extends Node2D

const MAX_SIDE := 4096
const MAX_PX := 96.0
const MASK_PX := 16
const INK := Color(0.09, 0.07, 0.06)

const GROUND := """
shader_type canvas_item;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform vec2 dims;
uniform int style;
uniform float seed;

float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21) + seed * 0.013); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { v += a * noise(p); p = p * 2.03 + 17.1; a *= 0.5; } return v; }
vec2 voro(vec2 p) {      // (vzdálenost k nejbližšímu bodu, rozdíl k druhému)
	vec2 b = floor(p); float d1 = 9.0; float d2 = 9.0;
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 c = b + vec2(float(x), float(y)); vec2 o = c + vec2(hash(c), hash(c + 31.7)); float d = distance(p, o);
		if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
	}
	return vec2(d1, d2 - d1);
}
vec4 top(vec2 p) { return texture(mask, clamp(p / dims, vec2(0.001), vec2(0.999)) * vec2(1.0, 0.5)); }
vec4 low(vec2 p) { return texture(mask, clamp(p / dims, vec2(0.001), vec2(0.999)) * vec2(1.0, 0.5) + vec2(0.0, 0.5)); }
float around(vec2 p, float r, int ch) {      // průměr masky v kruhu = měkká vzdálenost od okraje
	float s = 0.0;
	float turn = hash(p * 91.7) * 0.5236;      // zrno místo proužků
	for (int i = 0; i < 24; i++) {
		float a = float(i) * 0.5236 + turn; vec2 q = p + vec2(cos(a), sin(a)) * r * (i < 12 ? 1.0 : 0.55);
		s += ch == 0 ? top(q).r : (ch == 1 ? top(q).g : (ch == 2 ? low(q).g : low(q).r));
	}
	return s / 24.0;
}
vec3 flags(vec2 p, vec3 a, vec3 b, float worn) {      // kamenná dlažba: dlaždice různě dělené, spáry, otlučené rohy
	vec2 c = floor(p); vec2 f = fract(p); float h = hash(c);
	if (h < 0.35) { f.x = fract(f.x * 2.0); c.x += floor(fract(p.x) * 2.0) * 0.5; } else if (h < 0.6) { f.y = fract(f.y * 2.0); c.y += floor(fract(p.y) * 2.0) * 0.5; }
	vec2 e = min(f, 1.0 - f); float w = h < 0.6 ? 0.045 : 0.03;
	float n = noise(p * 9.0) * 0.03;
	float gap = smoothstep(w + n, w + n + 0.035, min(e.x, e.y));
	vec3 col = mix(a, b, hash(c + 7.3) * 0.7 + fbm(p * 1.3) * 0.3);
	col *= 0.9 + 0.2 * fbm(p * 7.0);
	col *= mix(1.0, 0.75 + 0.25 * smoothstep(0.0, 0.05, abs(fbm(p * 1.7 + 3.0) - 0.5)), worn);
	return mix(col * 0.42, col, gap);
}
vec3 grass(vec2 p) {
	vec3 g = mix(vec3(0.235, 0.300, 0.150), vec3(0.355, 0.400, 0.205), fbm(p * 0.45));
	g = mix(g, vec3(0.430, 0.420, 0.235), smoothstep(0.55, 0.8, fbm(p * 0.8 + 40.0)) * 0.6);
	float blades = noise(vec2(p.x * 17.0 + noise(p * 6.0) * 3.0, p.y * 9.0));
	return g * (0.84 + 0.3 * blades) * (0.92 + 0.16 * noise(p * 30.0));
}
vec3 dirt(vec2 p) {
	vec3 d = mix(vec3(0.360, 0.285, 0.205), vec3(0.470, 0.385, 0.280), fbm(p * 1.1 + 9.0));
	vec2 v = voro(p * 5.0);
	return d * (0.88 + 0.22 * noise(p * 12.0)) * mix(1.0, 0.8, smoothstep(0.16, 0.1, v.x) * step(0.7, noise(p * 3.0)));
}
void fragment() {
	vec2 p = UV * dims;
	vec2 wob = vec2(fbm(p * 2.2), fbm(p * 2.2 + 50.0)) - 0.5;
	vec2 q = p + wob * (style == 1 || style == 3 ? 0.0 : 0.22);
	float floor_m = smoothstep(0.42, 0.58, top(q).r);
	float near = around(p, 0.35, 0);
	float wide = around(p, 1.0, 0);
	vec3 col;
	if (style == 0) {
		vec3 ground = mix(vec3(0.330, 0.285, 0.240), vec3(0.465, 0.405, 0.340), fbm(p * 0.6));
		ground *= 0.82 + 0.34 * fbm(p * 4.0);
		vec2 v = voro(p * 1.1 + wob * 1.5);
		ground *= 0.86 + 0.14 * smoothstep(0.0, 0.07, v.y);
		ground *= mix(0.45, 1.0, smoothstep(0.45, 1.0, min(near, wide * 1.15)));
		vec3 rock = mix(vec3(0.115, 0.100, 0.095), vec3(0.235, 0.205, 0.185), fbm(p * vec2(1.4, 2.6) + wob * 2.0));
		vec2 r = voro(p * 1.6 + wob * 2.0);
		rock *= 0.65 + 0.5 * smoothstep(0.0, 0.12, r.y);
		rock = mix(rock * 0.28, rock * 1.25, smoothstep(0.02, 0.5, wide));
		col = mix(rock, ground, floor_m);
	} else if (style == 1) {
		vec3 ground = flags(p, vec3(0.335, 0.330, 0.340), vec3(0.455, 0.440, 0.425), 1.0);
		ground *= mix(0.5, 1.0, smoothstep(0.5, 1.0, min(near, wide * 1.2)));
		vec3 rock = vec3(0.085, 0.082, 0.092) * (0.7 + 0.8 * fbm(p * 2.0));
		col = mix(rock, ground, floor_m);
	} else if (style == 2) {
		vec3 ground = grass(p);
		float tr = smoothstep(0.26, 0.50, around(p + wob * 0.9, 0.5, 3) + (fbm(p * 3.0) - 0.5) * 0.3);
		ground = mix(ground, dirt(p), tr * 0.9);
		ground *= mix(0.55, 1.0, smoothstep(0.35, 0.95, min(near, wide * 1.1)));
		vec3 under = vec3(0.080, 0.110, 0.060) * (0.7 + 0.8 * fbm(p * 3.0));
		col = mix(under, ground, floor_m);
	} else {
		vec3 ground = grass(p);
		float tr = smoothstep(0.26, 0.50, around(p + wob * 0.9, 0.5, 3) + (fbm(p * 3.0) - 0.5) * 0.3);
		ground = mix(ground, dirt(p), tr * 0.9);
		float ins = low(p + wob * 0.12).g;
		float moss = smoothstep(0.52, 0.70, fbm(p * 0.9 + 80.0));
		vec3 fl = flags(p, vec3(0.400, 0.385, 0.350), vec3(0.520, 0.495, 0.440), 1.0);
		fl = mix(fl, grass(p) * 0.95, moss * 0.85);
		ground *= mix(1.0, 0.72, smoothstep(0.0, 0.6, around(p, 0.6, 2)) * (1.0 - ins));
		fl *= mix(0.62, 1.0, smoothstep(0.55, 1.0, around(p, 0.45, 2)));
		col = mix(ground, fl, smoothstep(0.42, 0.58, ins));
	}
	// Suť a křoví: kamínky, v lese kapradí
	float rub = smoothstep(0.25, 0.7, top(p + wob * 0.5).b + (noise(p * 4.0) - 0.5) * 0.4);
	vec2 s = voro(p * 4.2 + wob);
	vec3 peb = (style == 2 ? vec3(0.200, 0.290, 0.120) : vec3(0.430, 0.390, 0.340)) * (0.55 + 0.75 * hash(floor(p * 4.2 + wob)));
	peb = mix(peb * 0.25, peb, smoothstep(0.03, 0.14, s.y)) * (1.15 - s.x * 0.7);
	col = mix(col, peb, rub * smoothstep(0.62, 0.45, s.x) * floor_m);
	// Voda
	float wat = top(p + wob * 0.55).g;
	float wm = smoothstep(0.40, 0.56, wat) * floor_m;
	float deep = smoothstep(0.5, 1.0, around(p, 0.55, 1));
	vec3 wcol = mix(vec3(0.200, 0.330, 0.330), vec3(0.070, 0.165, 0.205), deep);
	float rip = fbm(vec2(p.x * 2.2 + fbm(p * 1.4) * 2.0, p.y * 4.5));
	wcol += 0.07 * smoothstep(0.52, 0.64, rip) + 0.16 * smoothstep(0.70, 0.76, rip) * (1.0 - deep * 0.5);
	col = mix(col, wcol, wm * 0.94);
	col *= 1.0 - 0.45 * smoothstep(0.10, 0.0, abs(wat - 0.44)) * floor_m * step(0.02, wat);
	// Zrno papíru a ztmavené okraje mapy
	col *= 0.95 + 0.1 * noise(p * 55.0);
	vec2 e = min(UV, 1.0 - UV) * dims;
	col *= mix(0.72, 1.0, smoothstep(0.0, 2.2, min(e.x, e.y) + fbm(p) * 0.8));
	COLOR = vec4(col, 1.0);
}
"""

var data: Dictionary
var px := 80.0
var mode := "mask"        # mask | main
var rnd := RandomNumberGenerator.new()


static func paint(host: Node, r: Dictionary) -> Image:
	# Dva průchody: nejdřív maska terénu, pak samotná malba. host = libovolný uzel ve scéně (drží viewporty jen po dobu kreslení).
	var dims := Vector2(r["cols"], r["rows"])
	var mask_img: Image = await _pass(host, r, "mask", Vector2i(dims * MASK_PX) * Vector2i(1, 2), MASK_PX, null)
	if mask_img == null:
		return null
	var p := floorf(minf(MAX_PX, MAX_SIDE / maxf(dims.x, dims.y)))
	return await _pass(host, r, "main", Vector2i(dims * p), p, ImageTexture.create_from_image(mask_img))


static func _pass(host: Node, r: Dictionary, what: String, size: Vector2i, p: float, mask: Texture2D) -> Image:
	var vp := SubViewport.new()
	vp.size = size
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if what == "main":
		var g := ColorRect.new()
		g.size = Vector2(size)
		var sh := Shader.new()
		sh.code = GROUND
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("mask", mask)
		mat.set_shader_parameter("dims", Vector2(r["cols"], r["rows"]))
		mat.set_shader_parameter("style", ["cave", "dungeon", "forest", "ruins"].find(str(r["kind"])))
		mat.set_shader_parameter("seed", float(int(r["seed"]) % 997))
		g.material = mat
		vp.add_child(g)
	else:
		var bg := ColorRect.new()
		bg.size = Vector2(size)
		bg.color = Color.BLACK
		vp.add_child(bg)
	var n := MapPainter.new()
	n.data = r
	n.px = p
	n.mode = what
	if what == "mask":
		var add := CanvasItemMaterial.new()
		add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		n.material = add
	vp.add_child(n)
	host.add_child(vp)
	# V úsporném režimu se bez změny v okně nekreslí a snímek by nikdy nepřišel.
	var lazy := OS.low_processor_usage_mode
	OS.low_processor_usage_mode = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	OS.low_processor_usage_mode = lazy
	var img: Image = vp.get_texture().get_image()
	vp.queue_free()
	if img != null and img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGB8)
	return img


func _draw() -> void:
	rnd.seed = int(data["seed"]) + 5
	if mode == "mask":
		_mask()
		return
	var kind := str(data["kind"])
	if ["dungeon", "ruins"].has(kind):
		_walls(true)
		_walls(false)
	for d in data["decor"]:
		_decor(d, true)
	for d in data["decor"]:
		_decor(d, false)
	for c in data["solid"]:
		_solid(c, str(data["solid"][c]))
	if kind == "forest":
		_canopies()


# --- Maska --------------------------------------------------------------------------------

func _mask() -> void:
	# Horní půlka: R podlaha, G voda, B suť. Dolní půlka: R cesty, G vnitřek budov.
	var kind := str(data["kind"])
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * px)
	var w := int(data["cols"])
	var h := int(data["rows"])
	var red := Color(1, 0, 0)
	if ["cave", "forest"].has(kind):
		# Podlaha po políčkách, okraj přesně podle obrysů (stejných jako zdi)
		var rows_done := {}
		for lp in _nested(data["loops"]):
			draw_colored_polygon(lp, red)
		rows_done.clear()
	else:
		for y in h:
			for x in w:
				if data["cells"][y * w + x] != MapGen.ROCK:
					draw_rect(Rect2(x, y, 1, 1), red)
	for c in data["water"]:
		draw_rect(Rect2(Vector2(c), Vector2.ONE), Color(0, 1, 0))
	for c in data["difficult"]:
		draw_circle(Vector2(c) + Vector2(0.5, 0.5), 0.62, Color(0, 0, 0.75))
	draw_set_transform(Vector2(0, h * px), 0.0, Vector2.ONE * px)
	for c in data["trails"]:
		draw_rect(Rect2(Vector2(c), Vector2.ONE), Color(0.8, 0, 0))
	if kind == "ruins":
		for r in data["rooms"]:
			if not bool(r["open"]):
				draw_rect(Rect2(r["rect"]), Color(0, 1, 0))


static func _nested(lps: Array) -> Array:
	# Obrysy s dírami (skála uprostřed jeskyně) → mnohoúhelníky bez děr: díra se s obalem spojí tenkým řezem.
	var outer: Array = []
	var holes: Array = []
	for lp in lps:
		(holes if _area(lp) * _sign(lps) < 0.0 else outer).append(lp)
	for hole in holes:
		for i in outer.size():
			if Geometry2D.is_point_in_polygon(hole[0], outer[i]):
				outer[i] = _bridge(outer[i], hole)
				break
	return outer


static func _sign(lps: Array) -> float:
	# Orientace vnějšího obrysu = orientace největší smyčky.
	var best := 0.0
	for lp in lps:
		var a := _area(lp)
		if absf(a) > absf(best):
			best = a
	return signf(best)


static func _area(lp: PackedVector2Array) -> float:
	var s := 0.0
	for i in lp.size():
		s += lp[i].cross(lp[(i + 1) % lp.size()])
	return s * 0.5


static func _bridge(outer: PackedVector2Array, hole: PackedVector2Array) -> PackedVector2Array:
	var hi := 0
	for i in hole.size():
		if hole[i].x > hole[hi].x:
			hi = i
	var best := 0
	var bd := INF
	for i in outer.size():
		var d := outer[i].distance_squared_to(hole[hi])
		if d < bd and not _crosses(outer, hole, outer[i], hole[hi]):
			bd = d
			best = i
	var out := PackedVector2Array()
	for i in best + 1:
		out.append(outer[i])
	for i in hole.size() + 1:
		out.append(hole[(hi + i) % hole.size()])
	for i in range(best, outer.size()):
		out.append(outer[i])
	return out


static func _crosses(a: PackedVector2Array, b: PackedVector2Array, p: Vector2, q: Vector2) -> bool:
	for poly in [a, b]:
		for i in poly.size():
			var u: Vector2 = poly[i]
			var v: Vector2 = poly[(i + 1) % poly.size()]
			if u == p or v == p or u == q or v == q:
				continue
			if Geometry2D.segment_intersects_segment(p, q, u, v) != null:
				return true
	return false


# --- Zdi ----------------------------------------------------------------------------------

func _walls(shadow: bool) -> void:
	var ruin := str(data["kind"]) == "ruins"
	var t := 0.30
	for wd in data["map"]["walls"]:
		var a := MapData.pt(wd["a"])
		var b := MapData.pt(wd["b"])
		if not (is_equal_approx(a.x, b.x) or is_equal_approx(a.y, b.y)) or a.distance_to(b) < 0.95:
			continue      # sloupy a stromy se kreslí zvlášť
		var kind := str(wd["kind"])
		var dir := (b - a).normalized()
		var len := a.distance_to(b)
		draw_set_transform((a + (Vector2(0.10, 0.14) if shadow else Vector2.ZERO)) * px, dir.angle(), Vector2.ONE * px)
		if shadow:
			if kind != "door":
				draw_rect(Rect2(-t * 0.5, -t * 0.5, len + t, t * 1.25), Color(0, 0, 0, 0.42))
			continue
		if kind == "door":
			# Jen práh a zárubně, křídlo dveří kreslí hra podle jejich stavu
			draw_rect(Rect2(0, -t * 0.4, len, t * 0.8), Color(0.27, 0.19, 0.12))
			for k in int(len * 5):
				draw_line(Vector2(k * 0.2, -t * 0.4), Vector2(k * 0.2, t * 0.4), Color(0.16, 0.11, 0.07), 0.02)
			for x in [0.0, len - 0.16]:
				_box(Rect2(x, -t * 0.62, 0.16, t * 1.24), Color(0.42, 0.40, 0.38))
			continue
		draw_rect(Rect2(-t * 0.5 - 0.03, -t * 0.5 - 0.03, len + t + 0.06, t + 0.06), INK)
		var x := -t * 0.5
		var end := len + t * 0.5
		while x < end - 0.02:
			var step := minf(rnd.randf_range(0.34, 0.62), end - x)
			if end - x - step < 0.18:
				step = end - x
			var tint := rnd.randf_range(-0.06, 0.06)
			var base := Color(0.50 + tint, 0.475 + tint, 0.43 + tint) if ruin else Color(0.42 + tint, 0.41 + tint, 0.42 + tint)
			if kind == "window":
				base = Color(0.33, 0.37, 0.38)
			var j := rnd.randf_range(0.0, 0.05) if ruin else 0.0
			draw_rect(Rect2(x + 0.015, -t * 0.5 + j, step - 0.03, t - j * 1.6), base)
			draw_rect(Rect2(x + 0.015, -t * 0.5 + j, step - 0.03, t * 0.28), base.lightened(0.13))
			draw_line(Vector2(x + step, -t * 0.5), Vector2(x + step, t * 0.5), INK, 0.025)
			x += step


# --- Stromy, sloupy, balvany ----------------------------------------------------------------

func _solid(c: Vector2i, what: String) -> void:
	var m := Vector2(c) + Vector2(0.5, 0.5)
	match what:
		"pillar":
			_at(m + Vector2(0.09, 0.12), 0.0)
			draw_circle(Vector2.ZERO, 0.42, Color(0, 0, 0, 0.4))
			_at(m, 0.0)
			_box(Rect2(-0.40, -0.40, 0.8, 0.8), Color(0.40, 0.39, 0.40))
			_disc(Vector2.ZERO, 0.33, Color(0.52, 0.505, 0.50))
			draw_arc(Vector2(-0.03, -0.03), 0.22, PI * 0.9, PI * 1.7, 12, Color(0.68, 0.66, 0.64), 0.05)
		"boulder":
			_rock(m, 0.52, rnd.randi())
		"tree":
			_tree(m, rnd.randf_range(0.85, 1.15), 0.86)


func _canopies() -> void:
	# Hustý les v místech, kudy se neprojde: koruny přes sebe, okraj lehce přesahuje na louku.
	var w := int(data["cols"])
	var list: Array = []
	for y in int(data["rows"]):
		for x in w:
			if data["cells"][y * w + x] != MapGen.ROCK:
				continue
			for _i in 1 if rnd.randf() < 0.45 else 2:
				list.append([Vector2(x + rnd.randf(), y + rnd.randf()), rnd.randf_range(0.62, 1.02)])
	list.shuffle()
	list.sort_custom(func(a, b): return a[1] < b[1])
	for t in list:
		_at(t[0] + Vector2(0.13, 0.18), 0.0)
		draw_circle(Vector2.ZERO, t[1] * 0.95, Color(0.02, 0.04, 0.02, 0.35))
	for t in list:
		_tree(t[0], t[1], 1.0, false)


func _tree(m: Vector2, r: float, alpha: float, shadow: bool = true) -> void:
	if shadow:
		_at(m + Vector2(0.14, 0.2), 0.0)
		draw_circle(Vector2.ZERO, r * 0.95, Color(0, 0, 0, 0.32))
	var hue := rnd.randf_range(-0.03, 0.035)
	var base := Color(0.165 + hue, 0.255 + hue * 0.6, 0.110)
	_at(m, rnd.randf() * TAU)
	var lobes := rnd.randi_range(8, 11)
	var pts := PackedVector2Array()
	for i in lobes * 4:
		var a := TAU * i / (lobes * 4.0)
		pts.append(Vector2.from_angle(a) * r * (0.90 + 0.10 * absf(sin(a * lobes * 0.5)) + rnd.randf_range(-0.03, 0.03)))
	_shape(pts, Color(base.darkened(0.25), alpha), Color(0.04, 0.06, 0.03, alpha), 0.045)
	for ring in [[0.70, 0.10], [0.44, 0.24]]:
		var q := PackedVector2Array()
		for i in lobes * 3:
			var a := TAU * i / (lobes * 3.0) + 0.3
			q.append(Vector2(-0.06, -0.06) * r + Vector2.from_angle(a) * r * float(ring[0]) * (0.86 + 0.16 * absf(sin(a * lobes * 0.5 + ring[1] * 9.0)) + rnd.randf_range(-0.04, 0.04)))
		draw_colored_polygon(q, Color(base.lightened(float(ring[1])), alpha))
	for _i in 7:
		var p := Vector2.from_angle(rnd.randf() * TAU) * r * rnd.randf_range(0.15, 0.8)
		draw_arc(p, r * 0.13, 0.4, 2.8, 6, Color(base.darkened(0.45), alpha * 0.8), 0.03)


func _rock(m: Vector2, r: float, s: int) -> void:
	var g := RandomNumberGenerator.new()
	g.seed = s
	_at(m + Vector2(0.07, 0.10), 0.0)
	draw_circle(Vector2.ZERO, r * 0.95, Color(0, 0, 0, 0.35))
	_at(m, 0.0)
	var pts := PackedVector2Array()
	var n := g.randi_range(7, 9)
	for i in n:
		pts.append(Vector2.from_angle(TAU * i / n + g.randf_range(-0.2, 0.2)) * r * g.randf_range(0.82, 1.05))
	var tint := g.randf_range(-0.05, 0.05)
	var base := Color(0.40 + tint, 0.375 + tint, 0.345 + tint)
	_shape(pts, base, INK, 0.045)
	var topp := PackedVector2Array()
	for p in pts:
		topp.append(p * 0.62 + Vector2(-0.10, -0.12) * r)
	draw_colored_polygon(topp, base.lightened(0.16))
	for i in [1, 4]:
		draw_line(topp[i % n], pts[i % n], INK.lightened(0.15), 0.03)


# --- Kreslicí pomůcky (jednotka = políčko) --------------------------------------------------

func _at(p: Vector2, rot: float, s: float = 1.0) -> void:
	draw_set_transform(p * px, rot, Vector2.ONE * px * s)


func _shape(pts: PackedVector2Array, fill: Color, line: Color = INK, width: float = 0.035) -> void:
	draw_colored_polygon(pts, fill)
	var c := pts.duplicate()
	c.append(pts[0])
	draw_polyline(c, line, width, true)


func _box(r: Rect2, fill: Color, width: float = 0.035) -> void:
	draw_rect(r, fill)
	draw_rect(r, INK, false, width)


func _disc(c: Vector2, r: float, fill: Color, width: float = 0.035) -> void:
	draw_circle(c, r, fill)
	draw_arc(c, r, 0, TAU, 28, INK, width, true)


func _planks(r: Rect2, n: int, wood: Color) -> void:
	_box(r, wood)
	for i in range(1, n):
		var y := r.position.y + r.size.y * i / n
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), wood.darkened(0.45), 0.02)


# --- Vybavení -----------------------------------------------------------------------------

func _decor(d: Dictionary, shadow: bool) -> void:
	var t := str(d["t"])
	var m: Vector2 = d["pos"]
	var s := float(d["s"])
	var rot := float(d["rot"])
	rnd.seed = int(d["n"])
	if shadow:
		var sr: float = {"crate": 0.36, "barrel": 0.32, "sack": 0.26, "table": 0.55, "coffin": 0.5, "altar": 0.55, "statue": 0.36, "stool": 0.18, "tent": 0.7,
			"chest": 0.32, "throne": 0.4, "well": 0.55, "menhir": 0.4, "urn": 0.2, "bush": 0.42, "cage": 0.42, "stump": 0.28, "brazier": 0.28, "grave": 0.3}.get(t, 0.0)
		if sr > 0.0:
			_at(m + Vector2(0.09, 0.13), 0.0, s)
			draw_circle(Vector2.ZERO, sr, Color(0, 0, 0, 0.34))
		return
	_at(m, rot, s)
	var wood := Color(0.44, 0.31, 0.19).lightened(rnd.randf_range(-0.05, 0.08))
	var iron := Color(0.33, 0.33, 0.36)
	match t:
		"crate":
			_planks(Rect2(-0.32, -0.32, 0.64, 0.64), 4, wood)
			draw_line(Vector2(-0.3, -0.3), Vector2(0.3, 0.3), wood.darkened(0.4), 0.07)
			draw_rect(Rect2(-0.32, -0.32, 0.64, 0.64), wood.darkened(0.35), false, 0.07)
			draw_rect(Rect2(-0.355, -0.355, 0.71, 0.71), INK, false, 0.03)
		"barrel":
			_disc(Vector2.ZERO, 0.30, wood)
			draw_arc(Vector2.ZERO, 0.235, 0, TAU, 24, iron, 0.045)
			for i in 3:
				draw_line(Vector2(-0.2, -0.12 + i * 0.12), Vector2(0.2, -0.12 + i * 0.12), wood.darkened(0.4), 0.018)
		"sack":
			_shape(_blob(0.27, 9, 0.12), Color(0.60, 0.50, 0.34))
			draw_line(Vector2(-0.06, -0.16), Vector2(0.08, -0.12), INK, 0.05)
			draw_arc(Vector2(0.02, 0.05), 0.12, 0.3, 2.4, 8, Color(0.42, 0.34, 0.22), 0.025)
		"table":
			_planks(Rect2(-0.85, -0.42, 1.7, 0.84), 4, wood)
			for i in 3:
				var p := Vector2(rnd.randf_range(-0.65, 0.65), rnd.randf_range(-0.22, 0.22))
				if i == 0:
					_box(Rect2(p, Vector2(0.24, 0.18)), Color(0.80, 0.73, 0.58), 0.02)
				else:
					_disc(p, 0.075, Color(0.62, 0.55, 0.42), 0.02)
		"stool":
			_disc(Vector2.ZERO, 0.16, wood)
			draw_line(Vector2(-0.12, 0), Vector2(0.12, 0), wood.darkened(0.4), 0.02)
		"shelf":
			_box(Rect2(-0.46, -0.44, 0.92, 0.32), wood.darkened(0.2))
			var x := -0.42
			while x < 0.36:
				var bw := rnd.randf_range(0.05, 0.1)
				draw_rect(Rect2(x, -0.40, bw, rnd.randf_range(0.18, 0.24)), [Color(0.50, 0.17, 0.14), Color(0.19, 0.33, 0.30), Color(0.55, 0.44, 0.20), Color(0.24, 0.24, 0.40)][rnd.randi() % 4])
				x += bw + 0.012
		"papers":
			for i in 3:
				draw_set_transform((m + Vector2(rnd.randf_range(-0.25, 0.25), rnd.randf_range(-0.25, 0.25))) * px, rnd.randf() * TAU, Vector2.ONE * px)
				_box(Rect2(-0.11, -0.14, 0.22, 0.28), Color(0.82, 0.76, 0.62), 0.018)
				for k in 3:
					draw_line(Vector2(-0.07, -0.08 + k * 0.07), Vector2(0.06, -0.08 + k * 0.07), Color(0.4, 0.35, 0.28), 0.012)
		"bedroll":
			_box(Rect2(-0.62, -0.26, 1.24, 0.52), [Color(0.42, 0.24, 0.18), Color(0.28, 0.33, 0.24), Color(0.34, 0.30, 0.40)][rnd.randi() % 3])
			_box(Rect2(-0.60, -0.22, 0.30, 0.44), Color(0.66, 0.59, 0.47), 0.025)
			draw_line(Vector2(0.1, -0.24), Vector2(0.16, 0.24), INK.lightened(0.2), 0.02)
		"campfire", "brazier":
			if t == "campfire":
				for i in 9:
					_disc(Vector2.from_angle(TAU * i / 9.0) * 0.34, 0.09, Color(0.42, 0.40, 0.38).darkened(rnd.randf() * 0.2), 0.02)
				for i in 4:
					var a := i * 0.8 + 0.2
					draw_line(Vector2.from_angle(a) * -0.24, Vector2.from_angle(a) * 0.24, Color(0.23, 0.14, 0.09), 0.09)
			else:
				_disc(Vector2.ZERO, 0.28, iron)
				draw_circle(Vector2.ZERO, 0.21, Color(0.16, 0.10, 0.08))
			for f in [[0.21, Color(0.85, 0.30, 0.10)], [0.14, Color(0.97, 0.58, 0.16)], [0.07, Color(1.0, 0.90, 0.55)]]:
				var pts := PackedVector2Array()
				for i in 12:
					pts.append(Vector2.from_angle(TAU * i / 12.0) * float(f[0]) * (1.15 if i % 2 == 0 else 0.72))
				draw_colored_polygon(pts, f[1])
			for i in 5:
				draw_circle(Vector2.ZERO, 0.35 + i * 0.13, Color(1.0, 0.55, 0.18, 0.045))
		"torch":
			draw_line(Vector2(0, -0.42), Vector2(0, -0.20), Color(0.30, 0.20, 0.12), 0.07)
			_disc(Vector2(0, -0.17), 0.09, Color(0.98, 0.62, 0.18), 0.02)
			draw_circle(Vector2(0, -0.17), 0.045, Color(1.0, 0.92, 0.6))
			for i in 4:
				draw_circle(Vector2(0, -0.17), 0.22 + i * 0.13, Color(1.0, 0.6, 0.2, 0.05))
		"candles":
			for i in 4:
				var p := Vector2(rnd.randf_range(-0.24, 0.24), rnd.randf_range(-0.2, 0.2))
				_disc(p, 0.06, Color(0.86, 0.80, 0.66), 0.018)
				draw_circle(p, 0.028, Color(1.0, 0.78, 0.30))
				draw_circle(p, 0.19, Color(1.0, 0.7, 0.3, 0.09))
		"coffin":
			_shape(PackedVector2Array([Vector2(-0.82, -0.18), Vector2(-0.48, -0.32), Vector2(0.82, -0.20), Vector2(0.82, 0.20), Vector2(-0.48, 0.32), Vector2(-0.82, 0.18)]), Color(0.45, 0.43, 0.42))
			_shape(PackedVector2Array([Vector2(-0.70, -0.12), Vector2(-0.44, -0.22), Vector2(0.70, -0.13), Vector2(0.70, 0.13), Vector2(-0.44, 0.22), Vector2(-0.70, 0.12)]), Color(0.55, 0.53, 0.51), INK, 0.02)
			draw_line(Vector2(-0.45, 0), Vector2(0.35, 0), INK, 0.03)
			draw_line(Vector2(-0.22, -0.12), Vector2(-0.22, 0.12), INK, 0.03)
		"urn":
			_disc(Vector2.ZERO, 0.17, Color(0.55, 0.36, 0.25))
			_disc(Vector2.ZERO, 0.08, Color(0.20, 0.13, 0.10), 0.02)
		"altar":
			_box(Rect2(-0.90, -0.46, 1.8, 0.92), Color(0.46, 0.44, 0.44))
			_box(Rect2(-0.78, -0.36, 1.56, 0.72), Color(0.57, 0.55, 0.53), 0.02)
			draw_rect(Rect2(-0.24, -0.46, 0.48, 0.92), Color(0.45, 0.13, 0.13))
			draw_arc(Vector2.ZERO, 0.16, 0, TAU, 20, Color(0.80, 0.63, 0.28), 0.035)
			for x in [-0.62, 0.62]:
				_disc(Vector2(x, 0), 0.06, Color(0.88, 0.80, 0.62), 0.015)
				draw_circle(Vector2(x, 0), 0.026, Color(1, 0.75, 0.3))
		"runes":
			var glow := Color(0.40, 0.78, 0.74, 0.55)
			draw_arc(Vector2.ZERO, 1.25, 0, TAU, 48, glow, 0.05)
			draw_arc(Vector2.ZERO, 0.98, 0, TAU, 48, glow, 0.03)
			for i in 5:
				draw_line(Vector2.from_angle(TAU * i / 5.0) * 0.98, Vector2.from_angle(TAU * (i + 2) / 5.0) * 0.98, glow, 0.03)
			for i in 10:
				var p := Vector2.from_angle(TAU * i / 10.0) * 1.115
				draw_line(p + Vector2(-0.05, -0.05), p + Vector2(0.05, 0.05), glow, 0.03)
				draw_line(p + Vector2(0.05, -0.05), p + Vector2(0.0, 0.05), glow, 0.03)
		"statue":
			_box(Rect2(-0.34, -0.34, 0.68, 0.68), Color(0.42, 0.41, 0.40))
			_disc(Vector2.ZERO, 0.24, Color(0.60, 0.58, 0.55))
			_disc(Vector2(0, -0.03), 0.11, Color(0.70, 0.68, 0.64), 0.025)
			draw_line(Vector2(0.16, -0.24), Vector2(0.16, 0.22), Color(0.72, 0.70, 0.66), 0.05)
		"bones":
			for i in 4:
				var a := rnd.randf() * TAU
				var p := Vector2(rnd.randf_range(-0.22, 0.22), rnd.randf_range(-0.22, 0.22))
				var e := Vector2.from_angle(a) * 0.15
				draw_line(p - e, p + e, INK, 0.085)
				draw_line(p - e, p + e, Color(0.82, 0.77, 0.66), 0.05)
				draw_circle(p - e, 0.04, Color(0.82, 0.77, 0.66))
				draw_circle(p + e, 0.04, Color(0.82, 0.77, 0.66))
			_disc(Vector2(0.08, 0.06), 0.1, Color(0.86, 0.81, 0.70), 0.022)
			draw_circle(Vector2(0.05, 0.06), 0.024, INK)
			draw_circle(Vector2(0.115, 0.06), 0.024, INK)
		"nest":
			for i in 26:
				var a := rnd.randf() * TAU
				var p := Vector2.from_angle(rnd.randf() * TAU) * rnd.randf_range(0.05, 0.42)
				draw_line(p, p + Vector2.from_angle(a) * 0.26, Color(0.50, 0.41, 0.24).darkened(rnd.randf() * 0.45), 0.035)
		"rock":
			_rock(m, rnd.randf_range(0.20, 0.34), int(d["n"]))
		"web":
			var c := Color(0.86, 0.87, 0.88, 0.5)
			for i in 9:
				draw_line(Vector2.ZERO, Vector2.from_angle(TAU * i / 9.0) * rnd.randf_range(0.6, 0.85), c, 0.018)
			for ring in [0.18, 0.34, 0.5, 0.64]:
				var pts := PackedVector2Array()
				for i in 10:
					pts.append(Vector2.from_angle(TAU * i / 9.0) * ring * (0.95 if i % 2 == 0 else 1.0))
				draw_polyline(pts, c, 0.015)
		"cocoon":
			_shape(_oval(0.40, 0.17), Color(0.80, 0.79, 0.75))
			for i in 5:
				draw_line(Vector2(-0.3 + i * 0.14, -0.14), Vector2(-0.22 + i * 0.14, 0.14), Color(0.58, 0.57, 0.55), 0.02)
		"cage":
			_box(Rect2(-0.42, -0.42, 0.84, 0.84), Color(0.17, 0.15, 0.14))
			for i in 5:
				draw_line(Vector2(-0.34 + i * 0.17, -0.42), Vector2(-0.34 + i * 0.17, 0.42), iron.lightened(0.15), 0.045)
			for y in [-0.42, 0.0, 0.42]:
				draw_line(Vector2(-0.42, y), Vector2(0.42, y), iron, 0.06)
		"chains":
			for k in [-0.14, 0.14]:
				for i in 5:
					draw_arc(Vector2(k + sin(i * 1.3) * 0.03, -0.38 + i * 0.1), 0.048, 0, TAU, 10, iron.lightened(0.1), 0.028)
				draw_arc(Vector2(k, 0.16), 0.08, 0, TAU, 12, iron.lightened(0.2), 0.04)
		"bucket":
			_disc(Vector2.ZERO, 0.17, wood.darkened(0.1))
			draw_circle(Vector2.ZERO, 0.11, Color(0.15, 0.13, 0.11))
		"rug":
			_box(Rect2(-1.35, -0.85, 2.7, 1.7), Color(0.42, 0.12, 0.13))
			draw_rect(Rect2(-1.22, -0.72, 2.44, 1.44), Color(0.72, 0.55, 0.27), false, 0.05)
			draw_rect(Rect2(-1.06, -0.56, 2.12, 1.12), Color(0.30, 0.08, 0.10))
			_shape(PackedVector2Array([Vector2(-0.5, 0), Vector2(0, -0.38), Vector2(0.5, 0), Vector2(0, 0.38)]), Color(0.62, 0.45, 0.22), Color(0.72, 0.55, 0.27), 0.03)
		"throne":
			_box(Rect2(-0.38, -0.46, 0.76, 0.80), wood.darkened(0.25))
			_box(Rect2(-0.24, -0.26, 0.48, 0.52), Color(0.50, 0.13, 0.14), 0.02)
			_box(Rect2(-0.42, -0.50, 0.84, 0.18), Color(0.70, 0.54, 0.24), 0.03)
			for x in [-0.36, 0.36]:
				_disc(Vector2(x, 0.30), 0.07, Color(0.78, 0.61, 0.28), 0.02)
		"chest":
			_planks(Rect2(-0.30, -0.22, 0.60, 0.44), 3, wood.darkened(0.05))
			for x in [-0.2, 0.2]:
				draw_line(Vector2(x, -0.22), Vector2(x, 0.22), iron, 0.055)
			_box(Rect2(-0.06, 0.08, 0.12, 0.12), Color(0.82, 0.66, 0.30), 0.02)
		"coins":
			for i in 14:
				var p := Vector2.from_angle(rnd.randf() * TAU) * sqrt(rnd.randf()) * 0.32
				_disc(p, 0.05, Color(0.90, 0.72, 0.28).darkened(rnd.randf() * 0.2), 0.015)
		"mushroom":
			for i in 4:
				var p := Vector2(rnd.randf_range(-0.28, 0.28), rnd.randf_range(-0.24, 0.24))
				var rr := rnd.randf_range(0.07, 0.15)
				draw_circle(p, rr * 2.4, Color(0.35, 0.85, 0.80, 0.07))
				_disc(p, rr, Color(0.36, 0.62, 0.62), 0.022)
				draw_circle(p + Vector2(-0.3, -0.3) * rr, rr * 0.35, Color(0.70, 0.92, 0.88))
		"bush":
			for i in 5:
				var p := Vector2.from_angle(TAU * i / 5.0) * 0.17
				_shape(_moved(_blob(0.22, 9, 0.16), p), Color(0.20, 0.31, 0.13).lightened(rnd.randf() * 0.09), Color(0.06, 0.09, 0.04), 0.03)
			draw_circle(Vector2(-0.05, -0.06), 0.15, Color(0.29, 0.41, 0.18))
		"log":
			_box(Rect2(-0.80, -0.15, 1.6, 0.30), Color(0.36, 0.26, 0.17))
			for i in 4:
				draw_line(Vector2(-0.7 + i * 0.32, -0.07 + (i % 2) * 0.12), Vector2(-0.45 + i * 0.32, -0.05 + (i % 2) * 0.12), Color(0.23, 0.16, 0.10), 0.025)
			_disc(Vector2(0.80, 0), 0.15, Color(0.66, 0.53, 0.36), 0.03)
			draw_arc(Vector2(0.80, 0), 0.08, 0, TAU, 14, Color(0.45, 0.33, 0.21), 0.02)
		"stump":
			_disc(Vector2.ZERO, 0.24, Color(0.62, 0.49, 0.33), 0.06)
			for q in [0.07, 0.14]:
				draw_arc(Vector2.ZERO, q, 0, TAU, 18, Color(0.43, 0.32, 0.20), 0.02)
		"flowers":
			for i in 12:
				var p := Vector2.from_angle(rnd.randf() * TAU) * sqrt(rnd.randf()) * 0.42
				var c: Color = [Color(0.86, 0.80, 0.42), Color(0.78, 0.52, 0.62), Color(0.84, 0.84, 0.80), Color(0.55, 0.52, 0.78)][rnd.randi() % 4]
				for k in 4:
					draw_circle(p + Vector2.from_angle(TAU * k / 4.0) * 0.028, 0.024, c)
				draw_circle(p, 0.018, Color(0.92, 0.72, 0.25))
		"tent":
			var cloth: Color = [Color(0.55, 0.47, 0.34), Color(0.40, 0.42, 0.33), Color(0.50, 0.35, 0.27)][rnd.randi() % 3]
			_shape(PackedVector2Array([Vector2(-0.95, -0.70), Vector2(0.95, -0.70), Vector2(0.95, 0.70), Vector2(-0.95, 0.70)]), cloth.darkened(0.12), INK, 0.045)
			draw_colored_polygon(PackedVector2Array([Vector2(-0.95, -0.70), Vector2(0.95, -0.70), Vector2(0.95, 0), Vector2(-0.95, 0)]), cloth.lightened(0.1))
			draw_line(Vector2(-1.0, 0), Vector2(1.0, 0), INK, 0.05)
			for x in [-0.45, 0.05, 0.5]:
				draw_line(Vector2(x, -0.68), Vector2(x + 0.04, 0.68), cloth.darkened(0.3), 0.02)
			_shape(PackedVector2Array([Vector2(0.95, -0.28), Vector2(0.60, 0), Vector2(0.95, 0.28)]), Color(0.13, 0.10, 0.08), INK, 0.02)
		"menhir":
			_shape(_blob(0.36, 7, 0.14), Color(0.46, 0.45, 0.43), INK, 0.045)
			draw_colored_polygon(_moved(_blob(0.2, 7, 0.14), Vector2(-0.06, -0.07)), Color(0.58, 0.57, 0.54))
			draw_line(Vector2(-0.05, -0.12), Vector2(-0.05, 0.12), Color(0.42, 0.76, 0.72, 0.8), 0.03)
			draw_line(Vector2(-0.05, -0.02), Vector2(0.07, -0.1), Color(0.42, 0.76, 0.72, 0.8), 0.03)
		"grave":
			_shape(_oval(0.42, 0.26), Color(0.33, 0.27, 0.19), Color(0.15, 0.12, 0.08), 0.03)
			_box(Rect2(-0.50, -0.16, 0.13, 0.32), Color(0.56, 0.55, 0.53))
		"well":
			_disc(Vector2.ZERO, 0.55, Color(0.50, 0.48, 0.45))
			for i in 12:
				var a := TAU * i / 12.0
				draw_line(Vector2.from_angle(a) * 0.36, Vector2.from_angle(a) * 0.55, INK, 0.03)
			_disc(Vector2.ZERO, 0.36, Color(0.09, 0.16, 0.19))
			draw_line(Vector2(-0.60, 0), Vector2(0.60, 0), wood, 0.09)
			_disc(Vector2(0.05, 0), 0.08, wood.darkened(0.2), 0.02)


func _blob(r: float, n: int, rough: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		out.append(Vector2.from_angle(TAU * i / n) * r * (1.0 + rnd.randf_range(-rough, rough)))
	return out


static func _oval(rx: float, ry: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 20:
		out.append(Vector2(cos(TAU * i / 20.0) * rx, sin(TAU * i / 20.0) * ry))
	return out


static func _moved(pts: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(p + by)
	return out

# map_import.gd – příprava podkladu mapy (zadání map, kap. 4 a 7.3): načtení obrázku, zarovnání mřížky
# (tažení přes N×M políček, počet políček), zmenšení na max. 100 px/políčko a 4096 px (volitelně 6144) do WebP
# 0,85, import Universal VTT (.dd2vtt/.uvtt/.json) a export/import balíčku .zip (map.json + obrázek).
class_name MapImport
extends RefCounted

const MAX_SIDE := 4096
const MAX_SIDE_BIG := 6144
const MAX_CELL_PX := 100.0
const WEBP_QUALITY := 0.85
const UVTT_EXTS := ["dd2vtt", "uvtt", "df2vtt"]


static func kind_of(file_name: String, bytes: PackedByteArray) -> String:
	# "image" | "uvtt" | "zip" | "json" | ""
	var ext := file_name.get_extension().to_lower()
	if UVTT_EXTS.has(ext):
		return "uvtt"
	if bytes.size() > 4 and bytes[0] == 0x50 and bytes[1] == 0x4B and bytes[2] == 0x03 and bytes[3] == 0x04:
		return "zip"
	if AssetStore.sniff_mime(bytes) != "":
		return "image"
	if ext == "json":
		# UVTT export bývá i jako .json – pozná se podle „resolution“ na začátku souboru.
		var head := bytes.slice(0, 4096).get_string_from_utf8()
		return "uvtt" if head.contains("\"resolution\"") or head.contains("\"pixels_per_grid\"") else "json"
	return ""


static func load_image(bytes: PackedByteArray) -> Image:
	return AssetStore.load_image(bytes, AssetStore.sniff_mime(bytes))


# --- Zarovnání mřížky ------------------------------------------------------------------

static func grid_from_drag(p0: Vector2, p1: Vector2, n: int, m: int) -> Dictionary:
	# Obdélník přes n × m políček v pixelech obrázku → velikost políčka a posun mřížky ({} = moc malé).
	var r := Rect2(p0, p1 - p0).abs()
	var cpx := (r.size.x / maxi(1, n) + r.size.y / maxi(1, m)) / 2.0
	if cpx < 4.0:
		return {}
	var off := Vector2(fposmod(r.position.x, cpx), fposmod(r.position.y, cpx))
	return {"cell_px": snappedf(cpx, 0.01), "offset_px": [snappedf(off.x, 0.01), snappedf(off.y, 0.01)]}


static func grid_from_counts(w: int, h: int, c: int, r: int) -> Dictionary:
	# Obrázek bez mřížky: DM zadá počet sloupců × řádků, políčka se rozpočítají od levého horního rohu.
	var cpx := minf(float(w) / maxi(1, c), float(h) / maxi(1, r))
	return {"cell_px": snappedf(cpx, 0.01), "offset_px": [0.0, 0.0]}


static func fit_counts(w: int, h: int, cpx: float, off: Vector2) -> Vector2i:
	# Kolik celých políček se do obrázku vejde od posunu mřížky.
	var c := floori((w - off.x) / maxf(cpx, 1.0) + 0.02)
	var r := floori((h - off.y) / maxf(cpx, 1.0) + 0.02)
	return Vector2i(clampi(c, 1, MapData.MAX_CELLS), clampi(r, 1, MapData.MAX_CELLS))


# --- Zmenšení a převod do WebP -------------------------------------------------------------

static func scale_for(w: int, h: int, cell_px: float, big: bool = false) -> float:
	# min(1, 100 / cell_px, 4096 / delší strana) – s volbou „velké obrázky“ až 6144 px.
	var lim := float(MAX_SIDE_BIG if big else MAX_SIDE)
	return minf(1.0, minf(MAX_CELL_PX / maxf(cell_px, 1.0), lim / maxf(1.0, float(maxi(w, h)))))


static func finalize(img: Image, grid: Dictionary, big: bool = false) -> Dictionary:
	# Zmenší obrázek (LANCZOS) a uloží do WebP; velikost políčka a posun mřížky přepočítá.
	# → {bytes, mime, width, height, grid, scale, image}
	var w := img.get_width()
	var h := img.get_height()
	var cpx := float(grid.get("cell_px", 64.0))
	var s := scale_for(w, h, cpx, big)
	var out := img.duplicate() as Image
	if out.is_compressed():
		out.decompress()
	var sx := 1.0
	var sy := 1.0
	if s < 0.999:
		var nw := maxi(1, roundi(w * s))
		var nh := maxi(1, roundi(h * s))
		out.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
		sx = float(nw) / w
		sy = float(nh) / h
	var bytes := out.save_webp_to_buffer(true, WEBP_QUALITY)
	var g: Dictionary = grid.duplicate(true)
	g["cell_px"] = snappedf(cpx * (sx + sy) / 2.0, 0.001)
	var off := MapData.pt(grid.get("offset_px", [0, 0]))
	g["offset_px"] = [snappedf(off.x * sx, 0.01), snappedf(off.y * sy, 0.01)]
	return {"bytes": bytes, "mime": "image/webp", "width": out.get_width(), "height": out.get_height(), "grid": g,
		"scale": s, "image": out}


# --- Universal VTT (.dd2vtt / .uvtt) -----------------------------------------------------

static func parse_uvtt(text: String) -> Dictionary:
	# → {ok, error, image_bytes, cell_px, offset_px, cols, rows, walls, ignored: [..]}
	# Souřadnice v UVTT jsou v políčkách od map_origin; mřížka začne prvním celým políčkem obrázku.
	var js := JSON.new()
	if js.parse(text) != OK or not (js.data is Dictionary):
		return {"ok": false, "error": "Soubor není platný JSON (Universal VTT)."}
	var d: Dictionary = js.data
	var res: Dictionary = d.get("resolution", {}) if d.get("resolution") is Dictionary else {}
	var ppg := float(res.get("pixels_per_grid", 0))
	if ppg <= 0.0:
		return {"ok": false, "error": "V souboru chybí resolution.pixels_per_grid."}
	var msize := _uv_pt(res.get("map_size", {}))
	var org := _uv_pt(res.get("map_origin", {}))
	var b64 := str(d.get("image", ""))
	if b64.begins_with("data:"):
		b64 = b64.substr(b64.find(",") + 1)
	if b64 == "":
		return {"ok": false, "error": "Soubor neobsahuje obrázek mapy."}
	var bytes := Marshalls.base64_to_raw(b64)
	if AssetStore.sniff_mime(bytes) == "":
		return {"ok": false, "error": "Obrázek v souboru má nepodporovaný formát (jen PNG, JPEG, WebP)."}
	var k := Vector2(ceilf(org.x - 1e-6), ceilf(org.y - 1e-6))
	var shift := k - org
	var cols := clampi(floori(msize.x - shift.x + 1e-6), 1, MapData.MAX_CELLS)
	var rows := clampi(floori(msize.y - shift.y + 1e-6), 1, MapData.MAX_CELLS)
	if msize.x <= 0.0 or msize.y <= 0.0:
		var img := load_image(bytes)
		if img != null:
			var fc := fit_counts(img.get_width(), img.get_height(), ppg, shift * ppg)
			cols = fc.x
			rows = fc.y
	var walls: Array = []
	var bounds := Vector2(cols, rows)
	for key in ["line_of_sight", "objects_line_of_sight"]:
		var lines = d.get(key, [])
		if not (lines is Array):
			continue
		for line in lines:
			if not (line is Array):
				continue
			var pts: Array = []
			for p in line:
				pts.append(_uv_pt(p) - k)
			for seg in _simplify(pts):
				_add_wall(walls, seg[0], seg[1], bounds, "wall", "")
	var doors := 0
	for portal in d.get("portals", []) if d.get("portals") is Array else []:
		if not (portal is Dictionary):
			continue
		var bd: Array = portal.get("bounds", []) if portal.get("bounds") is Array else []
		if bd.size() < 2:
			continue
		var st := "closed" if bool(portal.get("closed", true)) else "open"
		if _add_wall(walls, _uv_pt(bd[0]) - k, _uv_pt(bd[1]) - k, bounds, "door", st):
			doors += 1
	if walls.size() > MapData.MAX_WALLS:
		return {"ok": false, "error": "Mapa má příliš mnoho zdí (%d, nejvýš %d)." % [walls.size(), MapData.MAX_WALLS]}
	var ignored: Array = []
	var light := parse_lights(d, k, bounds)
	return {"ok": true, "image_bytes": bytes, "cell_px": ppg, "offset_px": [snappedf(shift.x * ppg, 0.01), snappedf(shift.y * ppg, 0.01)],
		"cols": cols, "rows": rows, "walls": walls, "doors": doors, "light": light, "ignored": ignored}


static func parse_lights(d: Dictionary, k: Vector2, bounds: Vector2) -> Dictionary:
	# Světla UVTT: {position, range (políčka), color „aarrggbb“}. Dosah = šero, půlka = jasno. Okolní světlo podle
	# environment.ambient_light (barva): tmavá → tma, střední → šero. Bez světel zůstane mapa jasná.
	var out := LightMap.default_light()
	for l in d.get("lights", []) if d.get("lights") is Array else []:
		if not (l is Dictionary):
			continue
		var p := _uv_pt(l.get("position", {})) - k
		if p.x < 0 or p.y < 0 or p.x >= bounds.x or p.y >= bounds.y or float(l.get("range", 0)) <= 0.0:
			continue
		var dim := int(round(float(l["range"]) * 5.0))
		var col := str(l.get("color", "")).trim_prefix("#")
		out["sources"].append({"id": "l%d" % (out["sources"].size() + 1), "name": "", "pos": [p.x, p.y], "bright": int(dim / 2.0), "dim": dim,
			"on": true, "color": "#" + (col.substr(2) if col.length() == 8 else col)})
	if out["sources"].size() > 0 and d.get("environment") is Dictionary:
		var amb := str(d["environment"].get("ambient_light", "")).trim_prefix("#")
		if amb.length() == 8 and Color.html_is_valid(amb.substr(2)):
			var lum := Color.html(amb.substr(2)).get_luminance() * (amb.substr(0, 2).hex_to_int() / 255.0)
			out["ambient"] = "dark" if lum < 0.2 else ("dim" if lum < 0.6 else "bright")
	return LightMap.normalize(out)


static func _uv_pt(p) -> Vector2:
	if p is Dictionary:
		return Vector2(float(p.get("x", 0.0)), float(p.get("y", 0.0)))
	return MapData.pt(p)


static func _simplify(pts: Array) -> Array:
	# Lomená čára → úsečky; navazující úsečky v jedné přímce se spojí (exporty mívají stovky drobných kousků).
	var out: Array = []
	if pts.size() < 2:
		return out
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	for i in range(2, pts.size()):
		var c: Vector2 = pts[i]
		var d1 := b - a
		var d2 := c - b
		if d1.length() > 1e-6 and d2.length() > 1e-6 and absf(d1.normalized().cross(d2.normalized())) < 1e-4 and d1.dot(d2) > 0.0:
			b = c
			continue
		out.append([a, b])
		a = b
		b = c
	out.append([a, b])
	return out


static func _add_wall(walls: Array, a: Vector2, b: Vector2, bounds: Vector2, kind: String, state: String) -> bool:
	# Body mimo mapu se přitáhnou na okraj; úsečka celá mimo nebo nulové délky se zahodí.
	if (a.x < 0 and b.x < 0) or (a.y < 0 and b.y < 0) or (a.x > bounds.x and b.x > bounds.x) or (a.y > bounds.y and b.y > bounds.y):
		return false
	a = a.clamp(Vector2.ZERO, bounds)
	b = b.clamp(Vector2.ZERO, bounds)
	if a.distance_to(b) < 0.01:
		return false
	var prefix := "d" if kind == "door" else "w"
	var wd := {"id": "%s%d" % [prefix, walls.size() + 1], "a": [snappedf(a.x, 0.001), snappedf(a.y, 0.001)],
		"b": [snappedf(b.x, 0.001), snappedf(b.y, 0.001)], "kind": kind}
	if state != "":
		wd["state"] = state
	walls.append(wd)
	return true


# --- Balíček .zip (map.json + obrázek) ----------------------------------------------------

static func export_zip(m: Dictionary, image_bytes: PackedByteArray) -> PackedByteArray:
	var path := "user://map_export_tmp.zip"
	var z := ZIPPacker.new()
	if z.open(path) != OK:
		return PackedByteArray()
	var out: Dictionary = m.duplicate(true)
	if out.get("vision") is Dictionary:
		out["vision"]["explored"] = []
	z.start_file("map.json")
	z.write_file(JSON.stringify(out, "  ").to_utf8_buffer())
	z.close_file()
	if image_bytes.size() > 0:
		z.start_file("background." + AssetStore.ext_for(AssetStore.sniff_mime(image_bytes)))
		z.write_file(image_bytes)
		z.close_file()
	z.close()
	var bytes := FileAccess.get_file_as_bytes(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return bytes


static func import_zip(bytes: PackedByteArray) -> Dictionary:
	# → {ok, error, map, image_bytes}
	var path := "user://map_import_tmp.zip"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Nejde zapsat dočasný soubor."}
	f.store_buffer(bytes)
	f.close()
	var z := ZIPReader.new()
	if z.open(path) != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return {"ok": false, "error": "Soubor není platný .zip."}
	var files := z.get_files()
	var out := {"ok": false, "error": "V balíčku chybí map.json.", "image_bytes": PackedByteArray()}
	for fn in files:
		if fn.get_file() == "map.json":
			var js := JSON.new()
			if js.parse(z.read_file(fn).get_string_from_utf8()) == OK and js.data is Dictionary:
				out["map"] = js.data
				out["ok"] = true
				out["error"] = ""
			else:
				out["error"] = "map.json nejde přečíst."
		elif fn.get_file().begins_with("background."):
			out["image_bytes"] = z.read_file(fn)
	z.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return out

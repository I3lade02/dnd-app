# make_tiles.gd – připraví textury povrchů mapy ze surových obrázků (vygenerovaných v Meshy, viz DECISIONS.md):
# zmenší na 512 px, změří, jestli textura navazuje na okrajích, a když ne, švy rozmaže (prolnutí s posunutou
# kopií jen v pásu u okraje). Výstup client/theme/tiles/<název>.png (+ .import se ztrátovou kompresí a mipmapami)
# a náhled 2×2 pro kontrolu švů. Potom spusť godot --headless --path . --import.
#   godot --headless --path . --script res://tools/make_tiles.gd -- --src=<složka> [--preview=<složka>] [--only=a,b]
# Zdroj: buď <src>/<název>.png, nebo <src>/<název>/image_0.png (rozložení stažené z Meshy CLI).
extends SceneTree

const OUT := "res://client/theme/tiles"
const SIZE := 512
const BAND := 0.14          # šířka pásu prolnutí (podíl strany)
const SEAM_LIMIT := 1.6     # šev / běžný rozdíl sousedních pixelů; nad touto hranicí se šev rozmaže


func _initialize() -> void:
	var src := ""
	var preview := ""
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--src="):
			src = a.substr(6)
		elif a.begins_with("--preview="):
			preview = a.substr(10)
		elif a.begins_with("--only="):
			only = Array(a.substr(7).split(",", false))
	if src == "":
		print("Použití: --src=<složka> [--preview=<složka>] [--only=stone,wall]")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	if preview != "":
		DirAccess.make_dir_recursive_absolute(preview)
	var done := 0
	for entry in _sources(src):
		var name: String = entry[0]
		if only.size() > 0 and not only.has(name):
			continue
		var img := Image.load_from_file(entry[1])
		if img == null or img.is_empty():
			print("  CHYBA nelze načíst ", entry[1])
			continue
		img.convert(Image.FORMAT_RGB8)
		img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
		var seam := seam_ratio(img)
		var fixed := false
		if seam > SEAM_LIMIT:
			img = make_seamless(img)
			fixed = true
		img.save_png(ProjectSettings.globalize_path("%s/%s.png" % [OUT, name]))
		_write_import(name)
		print("  %-8s šev %.2f%s (po úpravě %.2f)" % [name, seam, " – rozmazán" if fixed else "", seam_ratio(img)])
		if preview != "":
			var p := Image.create(SIZE * 2, SIZE * 2, false, Image.FORMAT_RGB8)
			for k in 4:
				p.blit_rect(img, Rect2i(0, 0, SIZE, SIZE), Vector2i((k % 2) * SIZE, (k / 2) * SIZE))
			p.save_png(preview.path_join("%s_2x2.png" % name))
		done += 1
	print("Textur: %d" % done)
	quit(0 if done > 0 else 1)


func _write_import(name: String) -> void:
	# Nová textura dostane rovnou nastavení importu (ztrátová WebP + mipmapy, ať web nenaroste a při oddálení
	# se povrch nemihotá). Existující .import se nepřepisuje (drží uid). Godot zbytek doplní při --import.
	var path := ProjectSettings.globalize_path("%s/%s.png.import" % [OUT, name])
	if FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n\n" +
		"compress/mode=1\ncompress/lossy_quality=0.85\nmipmaps/generate=true\n")
	f.close()


func _sources(src: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(src)
	if d == null:
		return out
	for f in d.get_files():
		if f.get_extension().to_lower() == "png":
			out.append([f.get_basename(), src.path_join(f)])
	for sub in d.get_directories():
		var p := src.path_join(sub).path_join("image_0.png")
		if FileAccess.file_exists(p):
			out.append([sub, p])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out


static func _diff(a: Color, b: Color) -> float:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)


static func seam_ratio(img: Image) -> float:
	# Průměrný rozdíl přes okraj (poslední vs. první sloupec/řádek) vůči průměrnému rozdílu sousedů uvnitř.
	var w := img.get_width()
	var h := img.get_height()
	var seam := 0.0
	var base := 0.0
	var n := 0
	for i in range(0, h, 2):
		seam += _diff(img.get_pixel(w - 1, i), img.get_pixel(0, i))
		seam += _diff(img.get_pixel(i % w, h - 1), img.get_pixel(i % w, 0))
		var x := (i * 7) % (w - 1)
		var y := (i * 13) % (h - 1)
		base += _diff(img.get_pixel(x, i), img.get_pixel(x + 1, i))
		base += _diff(img.get_pixel(i % w, y), img.get_pixel(i % w, y + 1))
		n += 2
	return (seam / n) / maxf(0.0001, base / n)


static func make_seamless(img: Image) -> Image:
	# Dva průchody (nejdřív vodorovně, pak svisle). Kopie posunutá o půl strany v jedné ose na svých okrajích
	# navazuje a šev má uprostřed. U okraje se použije ona, uprostřed původní obrázek, v pásu plynulé prolnutí.
	return _blend_axis(_blend_axis(img, true), false)


static func _blend_axis(img: Image, horizontal: bool) -> Image:
	var w := img.get_width()
	var h := img.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGB8)
	var band := BAND * (w if horizontal else h)
	for y in h:
		for x in w:
			var d := minf(x, w - 1 - x) if horizontal else minf(y, h - 1 - y)
			var k := clampf(d / band, 0.0, 1.0)
			k = k * k * (3.0 - 2.0 * k)
			var o := img.get_pixel((x + w / 2) % w, y) if horizontal else img.get_pixel(x, (y + h / 2) % h)
			out.set_pixel(x, y, o.lerp(img.get_pixel(x, y), k))
	return out

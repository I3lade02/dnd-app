# make_portraits.gd – připraví portréty (tokeny postav, monster a NPC) ze surových obrázků vygenerovaných v Meshy:
# zmenší na 384 px, uloží jako client/theme/portraits/<id>.jpg (+ .import se ztrátovou kompresí a mipmapami)
# a přegeneruje seznam client/theme/portrait_list.gd (export nečte adresáře, proto seznam jako skript).
#   godot --headless --path . --script res://tools/make_portraits.gd -- --src=<složka> [--only=a,b]
# Zdroj: <src>/<id>.png|jpg nebo <src>/<id>/image_0.png (rozložení z Meshy CLI). Id: m_<monstrum>,
# pc_<rasa>_<povolání>_<m|f>, npc_<povolání>_<m|f>. Potom godot --headless --path . --import.
extends SceneTree

const OUT := "res://client/theme/portraits"
const LIST := "res://client/theme/portrait_list.gd"
const SIZE := 384
const ID_RE := "^(m|pc|npc)_[a-z0-9_]{1,44}$"


func _initialize() -> void:
	var src := ""
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--src="):
			src = a.substr(6)
		elif a.begins_with("--only="):
			only = Array(a.substr(7).split(",", false))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var re := RegEx.create_from_string(ID_RE)
	var done := 0
	if src != "":
		for entry in _sources(src):
			var id: String = entry[0]
			if re.search(id) == null or id.contains("__") or (only.size() > 0 and not only.has(id)):
				continue
			var img := Image.load_from_file(entry[1])
			if img == null or img.is_empty():
				print("  CHYBA nelze načíst ", entry[1])
				continue
			img.convert(Image.FORMAT_RGB8)
			var s := mini(img.get_width(), img.get_height())
			img = img.get_region(Rect2i((img.get_width() - s) / 2, (img.get_height() - s) / 2, s, s))
			img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
			img.save_jpg(ProjectSettings.globalize_path("%s/%s.jpg" % [OUT, id]), 0.9)
			_write_import(id)
			done += 1
	var ids := _write_list()
	print("Zpracováno: %d, v seznamu: %d" % [done, ids])
	quit()


func _write_import(id: String) -> void:
	var path := ProjectSettings.globalize_path("%s/%s.jpg.import" % [OUT, id])
	if FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n\n" +
		"compress/mode=1\ncompress/lossy_quality=0.85\nmipmaps/generate=true\n")
	f.close()


func _write_list() -> int:
	var ids: Array = []
	for f in DirAccess.get_files_at(ProjectSettings.globalize_path(OUT)):
		if f.get_extension() == "jpg":
			ids.append(f.get_basename())
	ids.sort()
	var lines: Array = []
	for i in range(0, ids.size(), 6):
		var chunk: Array = []
		for id in ids.slice(i, i + 6):
			chunk.append("\"%s\"" % id)
		lines.append("\t" + ", ".join(chunk) + ",")
	var text := "# portrait_list.gd – seznam portrétů v client/theme/portraits (generuje tools/make_portraits.gd, needitovat).\n" + \
		"class_name PortraitList\nextends RefCounted\n\nconst IDS := [\n" + "\n".join(lines) + "\n]\n"
	var f := FileAccess.open(ProjectSettings.globalize_path(LIST), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return ids.size()


func _sources(src: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(src)
	if d == null:
		return out
	for f in d.get_files():
		if f.get_extension().to_lower() in ["png", "jpg"]:
			out.append([f.get_basename(), src.path_join(f)])
	for sub in d.get_directories():
		var p := src.path_join(sub).path_join("image_0.png")
		if FileAccess.file_exists(p):
			out.append([sub, p])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out

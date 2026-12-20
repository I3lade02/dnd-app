# skin.gd – vizuální styl mapy a tokenů (barvy dlaždic, stran, typů zranění). Oddělené od logiky kreslení,
# aby šel grafický styl později vyměnit (kap. 10).
class_name UISkin
extends RefCounted

const CELL := 64

# Paleta „Stůl“: tmavé dřevo stolu, kůže panelů, pergamen textu. Jantar jen pro to, co je „teď“ nebo vybrané.
const BG := Color("1a1613")            # deska stolu – pozadí aplikace
const PANEL := Color("231e1a")         # kůže – panely, postranní lišta
const PANEL_LIGHT := Color("2e2722")   # vyvýšené prvky, výběr, tlačítka
const SUNKEN := Color("15110f")        # vstupní pole
const LINE := Color("3a322b")          # tenké linky a okraje
const ACCENT := Color("f0b24a")        # jantar – na tahu, výběr, fokus
const ACCENT2 := Color("79a8d8")       # modrá – hráči, informace
const TEXT := Color("efe6d6")          # pergamen
const TEXT_DIM := Color("a69b8c")
const PARCHMENT := Color("eadcc2")     # výplň hlavního tlačítka
const INK := Color("1f1915")           # text na pergamenu
const DANGER := Color("e06352")
const OK := Color("86bc7e")

const FLOOR := {
	"stone": Color(0.43, 0.41, 0.38), "dirt": Color(0.45, 0.37, 0.27), "tiles": Color(0.5, 0.47, 0.42),
	"rubble": Color(0.42, 0.33, 0.24), "water": Color(0.2, 0.36, 0.55), "mud": Color(0.33, 0.27, 0.18),
	"brush": Color(0.3, 0.42, 0.24), "ice": Color(0.7, 0.82, 0.88), "grass": Color(0.33, 0.47, 0.27),
	"wood": Color(0.47, 0.34, 0.2), "rock": Color(0.16, 0.17, 0.2), "unknown": Color(0.02, 0.02, 0.03),
}
const WALL := Color(0.2, 0.21, 0.25)
const WALL_EDGE := Color(0.31, 0.32, 0.37)
const DOOR := Color(0.52, 0.33, 0.16)
const GRID_LINE := Color(0, 0, 0, 0.18)

const PARTY_COLORS := [Color(0.25, 0.49, 0.77), Color(0.25, 0.64, 0.48), Color(0.36, 0.56, 0.84), Color(0.18, 0.7, 0.66),
	Color(0.45, 0.42, 0.8), Color(0.3, 0.58, 0.32)]
const ENEMY := Color(0.74, 0.2, 0.18)
const NEUTRAL := Color(0.62, 0.55, 0.3)

const OVERLAY_MOVE := Color(0.45, 0.7, 1.0, 0.22)
const OVERLAY_PATH := Color(1.0, 0.95, 0.6, 0.85)
const OVERLAY_RANGE := Color(0.95, 0.3, 0.25, 0.85)
const OVERLAY_TARGET := Color(1.0, 0.35, 0.3, 0.35)
const OVERLAY_AREA := Color(1.0, 0.6, 0.15, 0.38)
const OVERLAY_ALLY := Color(0.4, 1.0, 0.5, 0.3)

const DAMAGE_COLORS := {
	"fire": Color(1.0, 0.55, 0.2), "cold": Color(0.55, 0.85, 1.0), "lightning": Color(0.75, 0.75, 1.0),
	"thunder": Color(0.7, 0.6, 1.0), "radiant": Color(1.0, 0.92, 0.5), "necrotic": Color(0.6, 0.85, 0.5),
	"poison": Color(0.55, 0.9, 0.35), "acid": Color(0.7, 1.0, 0.3), "force": Color(0.85, 0.55, 1.0),
	"psychic": Color(1.0, 0.5, 0.85), "slashing": Color(1.0, 0.35, 0.3), "piercing": Color(1.0, 0.35, 0.3),
	"bludgeoning": Color(1.0, 0.35, 0.3),
}
const HP_STATUS_COLORS := {"unhurt": Color(0.42, 0.8, 0.42), "hurt": Color(0.9, 0.8, 0.3), "bloodied": Color(0.92, 0.4, 0.22),
	"down": Color(0.4, 0.4, 0.4)}
const HP_STATUS_NAMES := {"unhurt": "nezraněný", "hurt": "zraněný", "bloodied": "těžce zraněný", "down": "padlý"}


static func floor_color(tile: String) -> Color:
	return FLOOR.get(tile, FLOOR["stone"])


# --- Textury povrchů (client/theme/tiles, vygenerované v Meshy a upravené tools/make_tiles.gd) ----------------
# Jedna textura pokrývá TILE_SPAN × TILE_SPAN políček (každé políčko kreslí svou výseč podle polohy na mapě,
# takže vzor plynule navazuje). Chybí-li textura, kreslí se plná barva z FLOOR jako dřív.
const TILE_DIR := "res://client/theme/tiles/"
const TILE_SPAN := 4
const TILE_TINT := {
	"stone": Color(0.82, 0.82, 0.82), "tiles": Color(0.78, 0.74, 0.68), "dirt": Color(0.85, 0.85, 0.85),
	"rubble": Color(0.85, 0.85, 0.85), "water": Color(0.9, 0.92, 0.95), "mud": Color(0.9, 0.9, 0.9),
	"brush": Color(0.85, 0.85, 0.85), "grass": Color(0.76, 0.78, 0.74), "ice": Color(0.74, 0.77, 0.8),
	"wood": Color(0.85, 0.85, 0.85), "rock": Color(0.8, 0.8, 0.8), "wall": Color(0.92, 0.92, 0.92),
}
const WALL_SHADOW := Color(0, 0, 0, 0.5)       # stín zdi na sousední podlaze
const WALL_RIM := Color(1, 0.95, 0.85, 0.16)    # světlá hrana horní plochy zdi
const GRIME := 0.34                            # síla nepravidelného ztmavení (rozbíjí opakování vzoru)
const GRID_LINE_TEX := Color(0, 0, 0, 0.24)

static var _tex_cache: Dictionary = {}


static func tile_texture(tile: String) -> Texture2D:
	if _tex_cache.has(tile):
		return _tex_cache[tile]
	var path := TILE_DIR + tile + ".png"
	var tex: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_tex_cache[tile] = tex
	return tex


static func wall_texture(tile: String) -> Texture2D:
	# Zeď na skále = přírodní stěna jeskyně, jinak zdivo.
	return tile_texture("rock" if tile == "rock" else "wall")


static func tile_tint(tile: String) -> Color:
	return TILE_TINT.get(tile, Color.WHITE)


static func token_color(c: Dictionary) -> Color:
	var tc := str(c.get("token_color", ""))
	if tc != "" and tc.begins_with("#"):
		return Color.html(tc)
	match str(c.get("side", "")):
		"party":
			return PARTY_COLORS[abs(hash(str(c.get("id", "")))) % PARTY_COLORS.size()]
		"enemy":
			return ENEMY
	return NEUTRAL


static func hp_color(frac: float) -> Color:
	if frac > 0.5:
		return HP_STATUS_COLORS["unhurt"].lerp(HP_STATUS_COLORS["hurt"], (1.0 - frac) * 2.0)
	if frac > 0.0:
		return HP_STATUS_COLORS["bloodied"]
	return HP_STATUS_COLORS["down"]


static func initials(name: String) -> String:
	var parts := name.strip_edges().split(" ", false)
	if parts.size() >= 2:
		var last := parts[parts.size() - 1]
		if last.is_valid_int():
			return parts[0].substr(0, 1).to_upper() + last
		return (parts[0].substr(0, 1) + parts[1].substr(0, 1)).to_upper()
	return name.substr(0, 2).capitalize() if name.length() > 1 else name.to_upper()


# --- Portréty (client/theme/portraits, vygenerované v Meshy, upravené tools/make_portraits.gd) -----------------
# Tvor nese veřejný klíč „portrait“ (id obrázku). Token kreslí portrét v kruhu (výřez kolem hlavy), okraj v barvě
# strany; chybí-li obrázek, zůstává kolečko s iniciálami.
const PORTRAIT_DIR := "res://client/theme/portraits/"
const PORTRAIT_TOKEN_UV := Rect2(0.18, 0.06, 0.64, 0.64)   # výřez hlavy pro kulatý token (v 0–1)
const SPECIES_CZ := {"human": "Člověk", "dwarf": "Trpaslík", "elf": "Elf", "halfling": "Půlčík", "orc": "Ork"}
const CLASS_CZ := {"fighter": "bojovník", "rogue": "tulák", "cleric": "klerik", "wizard": "kouzelník"}

static var _por_cache: Dictionary = {}


static func portrait_texture(id: String) -> Texture2D:
	if id == "":
		return null
	if _por_cache.has(id):
		return _por_cache[id]
	var path := PORTRAIT_DIR + id + ".jpg"
	var tex: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_por_cache[id] = tex
	return tex


static func draw_portrait_circle(ci: CanvasItem, tex: Texture2D, center: Vector2, radius: float, modulate: Color = Color.WHITE,
		uv: Rect2 = PORTRAIT_TOKEN_UV) -> void:
	# Portrét jako kruhový polygon s UV – bez masek a shaderů.
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var seg := 40
	for i in seg:
		var a := TAU * i / seg
		var d := Vector2(cos(a), sin(a))
		pts.append(center + d * radius)
		uvs.append(uv.get_center() + d * uv.size / 2.0)
	ci.draw_colored_polygon(pts, modulate, uvs, tex)


static func portraits_with_prefix(prefix: String) -> Array:
	return PortraitList.IDS.filter(func(id): return str(id).begins_with(prefix))


static func portrait_label(id: String, db: ContentDB = null) -> String:
	var parts := id.split("_")
	var g := ""
	if parts.size() > 2 and parts[parts.size() - 1] in ["m", "f"]:
		g = " (žena)" if parts[parts.size() - 1] == "f" else " (muž)"
	if id.begins_with("m_"):
		var mid := id.substr(2)
		var name := str(db.monster(mid).get("name", "")) if db != null else ""
		return (name if name != "" else mid.capitalize())
	if id.begins_with("pc_") and parts.size() >= 3:
		return "%s %s%s" % [SPECIES_CZ.get(parts[1], parts[1].capitalize()), CLASS_CZ.get(parts[2], parts[2]), g]
	if id.begins_with("npc_") and parts.size() >= 2:
		return "%s%s" % [NpcGen.occupation_name(parts[1]), g]
	return id

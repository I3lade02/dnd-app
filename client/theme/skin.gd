# skin.gd – vizuální styl mapy a tokenů (barvy dlaždic, stran, typů zranění). Oddělené od logiky kreslení,
# aby šel grafický styl později vyměnit (kap. 10).
class_name UISkin
extends RefCounted

const CELL := 64

const BG := Color(0.086, 0.094, 0.114)
const PANEL := Color(0.13, 0.14, 0.17)
const PANEL_LIGHT := Color(0.18, 0.19, 0.23)
const ACCENT := Color(0.89, 0.67, 0.27)        # zlatá
const ACCENT2 := Color(0.36, 0.62, 0.92)       # modrá
const TEXT := Color(0.93, 0.91, 0.86)
const TEXT_DIM := Color(0.66, 0.65, 0.62)
const DANGER := Color(0.86, 0.3, 0.27)
const OK := Color(0.42, 0.78, 0.45)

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

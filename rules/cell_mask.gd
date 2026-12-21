# cell_mask.gd – množina políček mapy jako bitová maska v base64 (mlha: viditelná a prozkoumaná políčka).
# Kratší než seznam dvojic [x, y] a rychle se dekóduje (60 × 60 políček = 450 bajtů).
class_name CellMask
extends RefCounted


static func encode(cells: Dictionary, w: int, h: int) -> String:
	var bytes := PackedByteArray()
	bytes.resize((w * h + 7) / 8)
	for c in cells:
		var v: Vector2i = c
		if v.x >= 0 and v.y >= 0 and v.x < w and v.y < h:
			var i := v.y * w + v.x
			bytes[i >> 3] |= 1 << (i & 7)
	return Marshalls.raw_to_base64(bytes)


static func decode_bits(s: String, w: int, h: int) -> PackedByteArray:
	# Výsledek: w*h bajtů 0/1.
	var out := PackedByteArray()
	out.resize(w * h)
	if s == "":
		return out
	var bytes := Marshalls.base64_to_raw(s)
	for i in w * h:
		if (i >> 3) < bytes.size() and bytes[i >> 3] & (1 << (i & 7)):
			out[i] = 1
	return out


static func decode(s: String, w: int, h: int) -> Dictionary:
	var out := {}
	var bits := decode_bits(s, w, h)
	for i in w * h:
		if bits[i]:
			out[Vector2i(i % w, i / w)] = true
	return out


static func from_list(cells: Array) -> Dictionary:
	var out := {}
	for c in cells:
		if c is Array and c.size() == 2:
			out[Vector2i(int(c[0]), int(c[1]))] = true
		elif c is Vector2i:
			out[c] = true
	return out

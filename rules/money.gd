# money.gd – peníze postavy: gold = zlaťáky (jako dřív), cp = zbytek v měďácích (0–99). Počítá se vždy v měďácích.
# 1 zlaťák (zl) = 10 stříbrňáků (st) = 100 měďáků (md).
class_name Money
extends RefCounted


static func total(ch: Dictionary) -> int:
	return int(ch.get("gold", 0)) * 100 + int(ch.get("cp", 0))


static func put(ch: Dictionary, cp: int) -> void:
	# Nastaví peníze postavy (nikdy pod nulu).
	cp = maxi(0, cp)
	ch["gold"] = cp / 100
	if cp % 100 > 0:
		ch["cp"] = cp % 100
	else:
		ch.erase("cp")


static func from_gp(gp: float) -> int:
	return roundi(gp * 100.0)


static func text(cp: int) -> String:
	# „12 zl 5 st 3 md“; nula = „0 zl“
	var parts: Array = []
	for u in [[100, "zl"], [10, "st"], [1, "md"]]:
		var n := cp / int(u[0])
		cp -= n * int(u[0])
		if n > 0:
			parts.append("%d %s" % [n, u[1]])
	return " ".join(parts) if parts.size() > 0 else "0 zl"


static func split(cp: int, n: int) -> Array:
	# Rovným dílem; zbylé měďáky dostanou první v pořadí.
	if n <= 0:
		return []
	return range(n).map(func(i): return cp / n + (1 if i < cp % n else 0))

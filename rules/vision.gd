# vision.gd – co hráči na mapě vidí (kap. 6 zadání map). Režim „manual“: odkryté buňky od DM.
# Režim „dynamic“: výhled tokenů družiny přes zdi (doplní MAP-5).
class_name Vision
extends RefCounted


static func sight_for(s: Dictionary, map_id: String, _user_id: String, _cd: Dictionary = {}) -> Dictionary:
	return Visibility.sight_of(Visibility.fog_of(s, map_id))

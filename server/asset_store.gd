# asset_store.gd – obrázky map (assety) uložené podle obsahového hashe (sha256).
class_name AssetStore
extends RefCounted


static func valid_id(id: String) -> bool:
	# Asset id = sha256 v hex (64 malých hex znaků) – nic jiného (cesty, přípony) se nepřijme.
	if id.length() != 64:
		return false
	for ch in id:
		if not "0123456789abcdef".contains(ch):
			return false
	return true

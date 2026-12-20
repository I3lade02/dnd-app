# max_width.gd – kontejner, který dětem nedovolí být širší než max_width (čitelná délka řádku na širokém okně).
# Obsah je zarovnaný vlevo; na užším okně zabere celou šířku.
class_name MaxWidth
extends Container

var max_width := 980.0
var centered := false


static func wrap(child: Control, w: float = 980.0, center: bool = false) -> MaxWidth:
	var m := MaxWidth.new()
	m.max_width = w
	m.centered = center
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(child)
	return m


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		var w := minf(size.x, max_width)
		for c in get_children():
			if c is Control and (c as Control).visible:
				fit_child_in_rect(c, Rect2((size.x - w) / 2.0 if centered else 0.0, 0, w, size.y))


func _get_minimum_size() -> Vector2:
	var m := Vector2.ZERO
	for c in get_children():
		if c is Control and (c as Control).visible:
			var cm := (c as Control).get_combined_minimum_size()
			m.x = maxf(m.x, minf(cm.x, max_width))
			m.y = maxf(m.y, cm.y)
	return m

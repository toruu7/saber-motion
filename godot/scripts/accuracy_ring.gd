extends Control
## Procedural circular accuracy ring with rank letter and percentage.

var accuracy := 1.0
var rank := "S+"


func set_values(acc: float, r: String) -> void:
	accuracy = clampf(acc, 0.0, 1.0)
	rank = r
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.42
	var width := 9.0
	# Background ring
	draw_arc(center, radius, 0.0, TAU, 48, Color(0.12, 0.16, 0.28, 0.75), width, true)
	# Foreground arc starting at 12 o'clock (-PI/2)
	var col := Color(0.25, 0.92, 1.0)
	if accuracy >= 0.90:
		col = Color(1.0, 0.84, 0.32)
	elif accuracy < 0.70:
		col = Color(1.0, 0.42, 0.25)
	if accuracy > 0.005:
		draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * accuracy, 48, col, width, true)
	# Rank letter + percentage centered inside
	var font := ThemeDB.fallback_font
	var r_size := 32
	var r_sz := font.get_string_size(rank, HORIZONTAL_ALIGNMENT_CENTER, -1, r_size)
	draw_string(font, center + Vector2(-r_sz.x * 0.5, 4.0), rank, HORIZONTAL_ALIGNMENT_LEFT, -1, r_size, col)
	var pct := "%d%%" % int(round(accuracy * 100.0))
	var p_size := 15
	var p_sz := font.get_string_size(pct, HORIZONTAL_ALIGNMENT_CENTER, -1, p_size)
	draw_string(font, center + Vector2(-p_sz.x * 0.5, 25.0), pct, HORIZONTAL_ALIGNMENT_LEFT, -1, p_size, Color(0.85, 0.9, 1.0))

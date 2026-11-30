class_name PieceData

const SHAPES := {
	"I": [Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)],
	"O": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)],
	"T": [Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)],
	"S": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1)],
	"Z": [Vector2i(-1, 0), Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1)],
	"J": [Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 1)],
	"L": [Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)],
}

# Paleta más suave y moderna
const COLORS := {
	"I": Color(0.13, 0.83, 0.93),
	"O": Color(0.98, 0.80, 0.08),
	"T": Color(0.66, 0.33, 0.97),
	"S": Color(0.29, 0.87, 0.50),
	"Z": Color(0.96, 0.25, 0.37),
	"J": Color(0.23, 0.51, 0.96),
	"L": Color(0.98, 0.57, 0.24),
}

static func random_type() -> String:
	return SHAPES.keys().pick_random()

static func rotate_cells(cells: Array, clockwise := true) -> Array:
	var result := []
	for c in cells:
		if clockwise:
			result.append(Vector2i(-c.y, c.x))
		else:
			result.append(Vector2i(c.y, -c.x))
	return result

class_name Board

var width: int
var height: int
var grid: Array = []  # grid[y][x] = "" si está vacío, o el tipo de pieza

func _init(w := 10, h := 20) -> void:
	width = w
	height = h
	reset()

func reset() -> void:
	grid.clear()
	for y in height:
		var row := []
		row.resize(width)
		row.fill("")
		grid.append(row)

func is_valid(cells: Array, origin: Vector2i) -> bool:
	for c in cells:
		var p: Vector2i = c + origin
		if p.x < 0 or p.x >= width or p.y >= height:
			return false
		if p.y >= 0 and grid[p.y][p.x] != "":
			return false
	return true

func lock_piece(type: String, cells: Array, origin: Vector2i) -> void:
	for c in cells:
		var p: Vector2i = c + origin
		if p.y >= 0:
			grid[p.y][p.x] = type

# Devuelve cuántas líneas se limpiaron
func clear_lines() -> int:
	var cleared := 0
	var y := height - 1
	while y >= 0:
		if not grid[y].has(""):
			grid.remove_at(y)
			var row := []
			row.resize(width)
			row.fill("")
			grid.push_front(row)
			cleared += 1
		else:
			y -= 1
	return cleared

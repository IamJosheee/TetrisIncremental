class_name Bot

# Devuelve {"rot": cuántas rotaciones, "x": columna destino}
static func find_best(board: Board, cells: Array) -> Dictionary:
	var best := {"rot": 0, "x": board.width / 2}
	var best_score := -INF
	var current := cells
	for rot in 4:
		for x in range(-2, board.width + 2):
			var origin := Vector2i(x, 0)
			if not board.is_valid(current, origin):
				continue
			while board.is_valid(current, origin + Vector2i(0, 1)):
				origin.y += 1
			var s := evaluate(board, current, origin)
			if s > best_score:
				best_score = s
				best = {"rot": rot, "x": x}
		current = PieceData.rotate_cells(current)
	return best

static func evaluate(board: Board, cells: Array, origin: Vector2i) -> float:
	# Copia del tablero con la pieza ya puesta
	var g: Array = []
	for row in board.grid:
		g.append(row.duplicate())
	for c in cells:
		var p: Vector2i = c + origin
		if p.y >= 0 and p.y < board.height:
			g[p.y][p.x] = "X"

	var lines := 0
	for y in board.height:
		if not g[y].has(""):
			lines += 1

	var heights: Array = []
	var holes := 0
	for x in board.width:
		var h := 0
		var seen := false
		for y in board.height:
			if g[y][x] != "":
				if not seen:
					seen = true
					h = board.height - y
			elif seen:
				holes += 1
		heights.append(h)

	var aggregate := 0
	var bumpiness := 0
	for i in heights.size():
		aggregate += heights[i]
		if i > 0:
			bumpiness += absi(heights[i] - heights[i - 1])

	return -0.51 * aggregate + 0.76 * lines - 0.36 * holes - 0.18 * bumpiness

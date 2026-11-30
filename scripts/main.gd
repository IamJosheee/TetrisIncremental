extends Node2D

# --- Pantallas base: el juego cambia solo entre horizontal (PC) y vertical (celular) ---
const LANDSCAPE_BASE := Vector2i(1152, 648)
const PORTRAIT_BASE := Vector2i(480, 854)    # ancho fijo de 480; el alto se adapta al celular

# --- Layout horizontal (coordenadas de diseño; se centra en la ventana) ---
const LAND_CELL := 28
const LAND_BOARD_POS := Vector2(64, 44)
const LAND_SIDE_X := 308.0                   # columna lateral, relativa al tablero
const LAND_SIDE_W := 140.0
const PANEL_POS := Vector2(548, 44)
const PANEL_SIZE := Vector2(340, 560)
# Centro del contenido (tablero + panel) en coordenadas de diseño
const CONTENT_CENTER := Vector2(471, 311)

# --- Layout vertical (celular) ---
const PORT_MARGIN := 12.0
const PORT_TOP_H := 68.0                     # barra superior: dinero y puntos
const PORT_GAP := 12.0
const PORT_SIDE_MIN := 130.0                 # ancho mínimo de la columna lateral
const PORT_CTRL_MIN := 128.0                 # alto mínimo de la zona de botones
const PORT_CTRL_MAX := 176.0

# --- Controles táctiles ---
const TOUCH_REPEAT_DELAY := 0.18             # mantener IZQ/DER/BAJAR repite el movimiento
const TOUCH_REPEAT_INTERVAL := 0.06
const TAP_MAX_TIME := 0.3                    # toque corto en el tablero = girar
const TAP_MAX_MOVE := 12.0

const NOTICE_WIDTH := 320.0
const SAVE_PATH := "user://savegame.json"
const AUTOSAVE_INTERVAL := 30.0
const SCORE_TABLE := [0, 100, 300, 500, 800]   # puntos base según líneas limpiadas a la vez
const MIN_REBIRTH_SCORE := 1000.0              # puntos mínimos para poder resucitar
const REBIRTH_DIVISOR := 1000.0                # bono de resurrección = raíz(puntos / divisor)
const REBIRTH_CONFIRM_TIME := 3.0              # segundos para confirmar la resurrección

# --- Colores ---
const GRID_COLOR := Color(1, 1, 1, 0.05)
const TEXT_DIM := Color(0.62, 0.67, 0.88)
const GOLD := Color(1.0, 0.82, 0.25)

# --- Efectos y bot ---
const FLASH_DURATION := 0.25
const CRIT_FLASH_DURATION := 0.5
const BOT_INTERVAL := 0.12
const BOT_PENALTY := 0.5          # con el bot activo ganas el 50%

# max = -1 significa sin límite
const UPGRADES := {
	"value":       {"name": "Más valor por línea",  "base": 50.0,   "growth": 1.6, "max": -1},
	"speed":       {"name": "Caída más rápida",     "base": 100.0,  "growth": 1.8, "max": -1},
	"preview":     {"name": "Vista previa",         "base": 200.0,  "growth": 3.0, "max": 3},
	"hold":        {"name": "Intercambiar pieza",   "base": 500.0,  "growth": 1.0, "max": 1, "requires": "preview"},
	"crit_chance": {"name": "Prob. línea crítica",  "base": 120.0,  "growth": 1.5, "max": 11},
	"crit_mult":   {"name": "Dinero crítico",       "base": 150.0,  "growth": 1.7, "max": -1},
	"bot":         {"name": "Bot automático",       "base": 2500.0, "growth": 1.0, "max": 1},
}

var board := Board.new()
var piece_type := ""
var piece_cells: Array = []
var piece_pos := Vector2i.ZERO
var next_queue: Array = []
var fall_timer := 0.0
var hold_used := false     # solo un intercambio por pieza

var money := 0.0
var score := 0.0           # puntos de este renacimiento (se reinician al resucitar)
var rebirth_bonus := 0.0   # bono permanente acumulado de todas las resurrecciones
var rebirths := 0
var levels := {}

# Bot
var bot_enabled := false
var bot_timer := 0.0
var bot_target := {"rot": 0, "x": 0}
var bot_rot_left := 0

# Efectos visuales
var flash_cells: Array = []
var flash_time := 0.0
var flash_color := Color.WHITE
var crit_flash := 0.0

# Layout actual (cambia entre horizontal y vertical)
var portrait := false
var cell := LAND_CELL
var board_pos := LAND_BOARD_POS
var side_x := LAND_SIDE_X
var side_w := LAND_SIDE_W
var preview_cell := 20
var preview_slot := 72.0
var preview_head := 40.0

# Pausa, tienda móvil y controles táctiles
var paused_game := false
var shop_open := false
var paused_by_shop := false
var held := {}                       # acción táctil mantenida -> próximo momento de repetición
var drag_active := false
var drag_start := Vector2.ZERO
var drag_acc := Vector2.ZERO
var drag_dist := 0.0
var drag_t0 := 0.0

# UI y sonido
var ui_root: Control
var title: Label
var money_label: Label
var money_top_label: Label
var score_label: Label
var notice_label: Label
var notice_tween: Tween
var panel: PanelContainer
var buttons := {}
var bot_button: Button
var close_shop_button: Button
var shop_button: Button
var bot_quick_button: Button
var drop_button: Button
var hold_button: Button
var pause_button: Button
var rebirth_button: Button
var left_button: Button
var right_button: Button
var rotate_button: Button
var down_button: Button
var touch_buttons: Array = []
var autosave_timer := 0.0
var rebirth_confirm_until := 0.0
var frame_style: StyleBoxFlat
var panel_style: StyleBoxFlat
var sfx_lock: AudioStreamPlayer
var sfx_line: AudioStreamPlayer
var sfx_crit: AudioStreamPlayer

# --- Datos de mejoras ---

func level(id: String) -> int:
	return levels[id]

func cost(id: String) -> float:
	var u: Dictionary = UPGRADES[id]
	return float(u["base"]) * pow(float(u["growth"]), levels[id])

func is_maxed(id: String) -> bool:
	var m: int = UPGRADES[id]["max"]
	return m >= 0 and levels[id] >= m

# Una mejora con "requires" solo se puede comprar si ya tienes la mejora requerida
func is_unlocked(id: String) -> bool:
	var req: String = UPGRADES[id].get("requires", "")
	return req == "" or level(req) > 0

# --- Fórmulas del juego ---

func line_value() -> float:
	return 10.0 * pow(1.5, level("value")) * rebirth_mult()

func fall_interval() -> float:
	return maxf(0.05, 0.8 * pow(0.9, level("speed")))

func crit_chance() -> float:
	return minf(0.60, 0.05 + 0.05 * level("crit_chance"))

func crit_mult() -> float:
	return 2.0 + 0.5 * level("crit_mult")

func earn_multiplier() -> float:
	return BOT_PENALTY if bot_enabled else 1.0

# Multiplicador permanente: sube dinero y puntos por fila
func rebirth_mult() -> float:
	return 1.0 + rebirth_bonus

# Cuánto bono ganarías si resucitaras ahora, según los puntos de este renacimiento
func rebirth_gain() -> float:
	return sqrt(score / REBIRTH_DIVISOR)

# --- Inicio ---

func _ready() -> void:
	for id in UPGRADES:
		levels[id] = 0
	load_game()
	setup_inputs()
	setup_audio()
	setup_styles()
	build_ui()
	get_window().size_changed.connect(update_content_scale)
	get_viewport().size_changed.connect(apply_layout)
	update_content_scale()
	apply_layout()
	spawn_piece()
	update_ui()

func setup_inputs() -> void:
	var keys := {
		"move_left": [KEY_LEFT, KEY_A],
		"move_right": [KEY_RIGHT, KEY_D],
		"move_down": [KEY_DOWN, KEY_S],
		"rotate": [KEY_UP, KEY_W],
		"hard_drop": [KEY_SPACE],
		"hold": [KEY_C, KEY_SHIFT],
		"pause": [KEY_P, KEY_ESCAPE],
	}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)

# --- Sonido (generado por código, no necesitas archivos) ---

func setup_audio() -> void:
	sfx_lock = make_player(make_beep(220.0, 0.08))
	sfx_line = make_player(make_beep(520.0, 0.18))
	sfx_crit = make_player(make_beep(880.0, 0.35))

func make_player(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	add_child(p)
	return p

func make_beep(freq: float, duration: float) -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in samples:
		var t := float(i) / rate
		var envelope := 1.0 - float(i) / samples
		var v := sin(TAU * freq * t) * envelope * 0.4
		data.encode_s16(i * 2, int(v * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav

# --- Estilos ---

func make_style(bg: Color, border: Color, radius := 10, border_w := 2, margin := -1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	if margin >= 0:
		s.set_content_margin_all(margin)
	else:
		s.content_margin_left = 10.0
		s.content_margin_right = 10.0
		s.content_margin_top = 6.0
		s.content_margin_bottom = 6.0
	return s

func setup_styles() -> void:
	frame_style = make_style(Color(0.10, 0.11, 0.18), Color(0.35, 0.42, 0.70), 14, 2)
	frame_style.shadow_color = Color(0, 0, 0, 0.5)
	frame_style.shadow_size = 12
	frame_style.shadow_offset = Vector2(0, 4)
	panel_style = make_style(Color(0.09, 0.10, 0.17, 0.95), Color(0.25, 0.30, 0.50), 14, 2)

func make_theme() -> Theme:
	var t := Theme.new()
	t.set_stylebox("normal", "Button", make_style(Color(0.16, 0.19, 0.30), Color(0.30, 0.36, 0.55)))
	t.set_stylebox("hover", "Button", make_style(Color(0.20, 0.25, 0.40), Color(0.45, 0.60, 0.95)))
	t.set_stylebox("pressed", "Button", make_style(Color(0.12, 0.15, 0.25), Color(0.45, 0.60, 0.95)))
	t.set_stylebox("disabled", "Button", make_style(Color(0.10, 0.11, 0.17), Color(0.18, 0.20, 0.30)))
	t.set_color("font_color", "Button", Color(0.92, 0.94, 1.0))
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.50, 0.54, 0.68))
	t.set_font_size("font_size", "Button", 14)
	t.set_color("font_color", "Label", Color(0.90, 0.92, 1.0))
	return t

# --- Interfaz (se construye una vez; apply_layout() la acomoda según la pantalla) ---

func build_ui() -> void:
	# Fondo con degradado, detrás de todo
	var bg_layer := CanvasLayer.new()
	bg_layer.layer = -1
	add_child(bg_layer)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.09, 0.10, 0.20))
	grad.set_color(1, Color(0.03, 0.04, 0.09))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 4
	tex.height = 256
	var bg := TextureRect.new()
	bg.texture = tex
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_layer.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Capa de interfaz con tema propio
	var layer := CanvasLayer.new()
	add_child(layer)
	ui_root = Control.new()
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.theme = make_theme()
	layer.add_child(ui_root)
	var root := ui_root

	title = Label.new()
	title.text = "TETRIS INCREMENTAL"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", GOLD)
	root.add_child(title)

	# Dinero arriba (solo en vertical; en horizontal está dentro del panel)
	money_top_label = Label.new()
	money_top_label.add_theme_font_size_override("font_size", 24)
	money_top_label.add_theme_color_override("font_color", GOLD)
	root.add_child(money_top_label)

	# Puntos, multiplicador y resurrecciones
	score_label = Label.new()
	root.add_child(score_label)

	# Panel de mejoras (en vertical funciona como pantalla de tienda)
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", make_style(Color(0.09, 0.10, 0.17, 0.95), Color(0.25, 0.30, 0.50), 16, 2, 16))
	root.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)

	var head := Label.new()
	head.text = "MEJORAS"
	head.add_theme_font_size_override("font_size", 14)
	head.add_theme_color_override("font_color", TEXT_DIM)
	col.add_child(head)

	money_label = Label.new()
	money_label.add_theme_font_size_override("font_size", 28)
	money_label.add_theme_color_override("font_color", GOLD)
	col.add_child(money_label)

	col.add_child(HSeparator.new())

	for id in UPGRADES:
		buttons[id] = make_button(col, buy.bind(id))
	bot_button = make_button(col, toggle_bot)

	# Espacio que empuja el botón de cerrar al fondo de la tienda
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	close_shop_button = make_button(col, close_shop)
	close_shop_button.text = "CERRAR"
	close_shop_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close_shop_button.add_theme_font_size_override("font_size", 18)

	# Botón de soltar bloque (hard drop)
	drop_button = Button.new()
	drop_button.text = "SOLTAR\n(Espacio)"
	drop_button.focus_mode = Control.FOCUS_NONE
	var dark := Color(0.18, 0.10, 0.0)
	drop_button.add_theme_color_override("font_color", dark)
	drop_button.add_theme_color_override("font_hover_color", dark)
	drop_button.add_theme_color_override("font_pressed_color", dark)
	drop_button.add_theme_stylebox_override("normal", make_style(Color(0.98, 0.65, 0.15), Color(1.0, 0.86, 0.45), 14))
	drop_button.add_theme_stylebox_override("hover", make_style(Color(1.0, 0.74, 0.28), Color(1.0, 0.92, 0.60), 14))
	drop_button.add_theme_stylebox_override("pressed", make_style(Color(0.85, 0.52, 0.08), Color(1.0, 0.86, 0.45), 14))
	drop_button.button_down.connect(manual_hard_drop)
	root.add_child(drop_button)

	# Botón de intercambiar pieza (hold)
	hold_button = Button.new()
	hold_button.text = "CAMBIAR\n(C / Shift)"
	hold_button.focus_mode = Control.FOCUS_NONE
	hold_button.add_theme_stylebox_override("normal", make_style(Color(0.12, 0.50, 0.58), Color(0.35, 0.85, 0.92), 14))
	hold_button.add_theme_stylebox_override("hover", make_style(Color(0.16, 0.62, 0.71), Color(0.55, 0.95, 1.0), 14))
	hold_button.add_theme_stylebox_override("pressed", make_style(Color(0.09, 0.38, 0.45), Color(0.35, 0.85, 0.92), 14))
	hold_button.button_down.connect(manual_hold)
	root.add_child(hold_button)

	# Botón de pausa
	pause_button = Button.new()
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.pressed.connect(toggle_pause)
	root.add_child(pause_button)

	# Botón de resurrección (morado)
	rebirth_button = Button.new()
	rebirth_button.focus_mode = Control.FOCUS_NONE
	rebirth_button.add_theme_stylebox_override("normal", make_style(Color(0.35, 0.18, 0.55), Color(0.70, 0.45, 0.95), 12))
	rebirth_button.add_theme_stylebox_override("hover", make_style(Color(0.45, 0.24, 0.70), Color(0.85, 0.60, 1.0), 12))
	rebirth_button.add_theme_stylebox_override("pressed", make_style(Color(0.27, 0.13, 0.43), Color(0.70, 0.45, 0.95), 12))
	rebirth_button.pressed.connect(on_rebirth_pressed)
	root.add_child(rebirth_button)

	# Solo en vertical: abrir la tienda y control rápido del bot
	shop_button = Button.new()
	shop_button.focus_mode = Control.FOCUS_NONE
	shop_button.add_theme_font_size_override("font_size", 16)
	shop_button.add_theme_stylebox_override("normal", make_style(Color(0.16, 0.50, 0.32), Color(0.45, 0.90, 0.62), 12))
	shop_button.add_theme_stylebox_override("hover", make_style(Color(0.20, 0.62, 0.40), Color(0.60, 1.0, 0.75), 12))
	shop_button.add_theme_stylebox_override("pressed", make_style(Color(0.12, 0.40, 0.25), Color(0.45, 0.90, 0.62), 12))
	shop_button.pressed.connect(open_shop)
	root.add_child(shop_button)

	bot_quick_button = Button.new()
	bot_quick_button.focus_mode = Control.FOCUS_NONE
	bot_quick_button.pressed.connect(toggle_bot)
	root.add_child(bot_quick_button)

	# Controles táctiles (solo en vertical)
	left_button = make_touch_button(root, "IZQ", "left")
	right_button = make_touch_button(root, "DER", "right")
	rotate_button = make_touch_button(root, "GIRAR", "rotate")
	down_button = make_touch_button(root, "BAJAR", "down")
	touch_buttons = [left_button, right_button, rotate_button, down_button]

	# Aviso flotante (centrado sobre el tablero)
	notice_label = Label.new()
	notice_label.custom_minimum_size = Vector2(NOTICE_WIDTH, 0)
	notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice_label.add_theme_font_size_override("font_size", 22)
	notice_label.add_theme_constant_override("outline_size", 6)
	notice_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	notice_label.modulate.a = 0.0
	root.add_child(notice_label)

func make_button(parent: Node, callback: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 46)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func make_touch_button(parent: Node, text: String, action: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 22)
	b.button_down.connect(touch_down.bind(action))
	b.button_up.connect(touch_up.bind(action))
	parent.add_child(b)
	return b

# --- Pantalla y layout ---

# Elige la base de escalado: vertical (ancho fijo) o horizontal (como antes)
func update_content_scale() -> void:
	var win := get_window()
	if win.size.y > win.size.x:
		win.content_scale_size = PORTRAIT_BASE
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP_WIDTH
	else:
		win.content_scale_size = LANDSCAPE_BASE
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND

func place(c: Control, pos: Vector2, sz: Vector2) -> void:
	c.position = pos
	c.custom_minimum_size = sz
	c.size = sz

# Acomoda todo según la orientación y el tamaño de la pantalla
func apply_layout() -> void:
	if ui_root == null:
		return
	var win_size := get_window().size
	portrait = win_size.y > win_size.x
	if not portrait and shop_open:
		close_shop()
	var vp := get_viewport_rect().size
	var offset := layout_portrait(vp) if portrait else layout_landscape(vp)
	position = board_pos + offset
	ui_root.position = offset
	notice_label.position = notice_base_pos()
	update_ui()
	queue_redraw()

func layout_landscape(vp: Vector2) -> Vector2:
	cell = LAND_CELL
	board_pos = LAND_BOARD_POS
	side_x = LAND_SIDE_X
	side_w = LAND_SIDE_W
	preview_cell = 20
	preview_slot = 72.0
	preview_head = 40.0
	var bh := float(board.height * cell)
	var sx := board_pos.x + side_x

	title.position = Vector2(board_pos.x, 8)
	score_label.position = Vector2(sx, 12)
	score_label.add_theme_font_size_override("font_size", 18)

	place(panel, PANEL_POS, PANEL_SIZE)
	for id in buttons:
		buttons[id].custom_minimum_size = Vector2(0, 46)
	bot_button.custom_minimum_size = Vector2(0, 46)

	place(pause_button, Vector2(sx, board_pos.y + 268.0), Vector2(side_w, 40))
	place(rebirth_button, Vector2(sx, board_pos.y + 316.0), Vector2(side_w, 56))
	place(hold_button, Vector2(sx, board_pos.y + bh - 80.0 - 10.0 - 56.0), Vector2(side_w, 56))
	place(drop_button, Vector2(sx, board_pos.y + bh - 80.0), Vector2(side_w, 80))
	hold_button.add_theme_font_size_override("font_size", 16)
	drop_button.add_theme_font_size_override("font_size", 20)
	return vp / 2.0 - CONTENT_CENTER

func layout_portrait(vp: Vector2) -> Vector2:
	var m := PORT_MARGIN
	# El tamaño de celda se adapta al ancho y al alto disponibles
	var by_w := floori((vp.x - 2.0 * m - PORT_SIDE_MIN - PORT_GAP) / board.width)
	var by_h := floori((vp.y - PORT_TOP_H - PORT_GAP - PORT_CTRL_MIN - m) / board.height)
	cell = clampi(mini(by_w, by_h), 16, 36)
	var bw := float(board.width * cell)
	var bh := float(board.height * cell)
	var ctrl_h := clampf(vp.y - PORT_TOP_H - bh - PORT_GAP - m, PORT_CTRL_MIN, PORT_CTRL_MAX)
	var content_h := PORT_TOP_H + bh + PORT_GAP + ctrl_h + m
	var offset := Vector2(0.0, maxf(0.0, (vp.y - content_h) / 2.0))

	board_pos = Vector2(m, PORT_TOP_H)
	side_x = bw + PORT_GAP
	side_w = vp.x - m - (board_pos.x + side_x)
	preview_cell = 18
	preview_slot = 56.0
	preview_head = 32.0

	# Barra superior
	money_top_label.position = Vector2(m, 0)
	score_label.position = Vector2(m, 36)
	score_label.add_theme_font_size_override("font_size", 14)

	# Tienda: pantalla completa (se muestra al tocar MEJORAS)
	var psz := Vector2(vp.x - 2.0 * m, vp.y - 2.0 * m)
	place(panel, Vector2(m, m) - offset, psz)
	for id in buttons:
		buttons[id].custom_minimum_size = Vector2(0, 56)
	close_shop_button.custom_minimum_size = Vector2(0, 56)

	# Columna lateral, debajo de la vista previa
	var sx := board_pos.x + side_x
	var y := board_pos.y + preview_head + 3.0 * preview_slot + 8.0
	place(shop_button, Vector2(sx, y), Vector2(side_w, 56))
	y += 64.0
	place(pause_button, Vector2(sx, y), Vector2(side_w, 44))
	y += 52.0
	place(bot_quick_button, Vector2(sx, y), Vector2(side_w, 56))
	y += 64.0
	place(rebirth_button, Vector2(sx, y), Vector2(side_w, 60))

	# Botones táctiles debajo del tablero
	var cy := board_pos.y + bh + PORT_GAP
	var row_h := (ctrl_h - 8.0) / 2.0
	var bwid := (vp.x - 2.0 * m - 3.0 * 8.0) / 4.0
	var xs := [m, m + (bwid + 8.0), m + 2.0 * (bwid + 8.0), m + 3.0 * (bwid + 8.0)]
	for i in 4:
		place(touch_buttons[i], Vector2(xs[i], cy), Vector2(bwid, row_h))
	var cy2 := cy + row_h + 8.0
	var hold_w := (vp.x - 2.0 * m - 8.0) * 0.38
	place(hold_button, Vector2(m, cy2), Vector2(hold_w, row_h))
	place(drop_button, Vector2(m + hold_w + 8.0, cy2), Vector2(vp.x - 2.0 * m - 8.0 - hold_w, row_h))
	hold_button.add_theme_font_size_override("font_size", 18)
	drop_button.add_theme_font_size_override("font_size", 22)
	return offset

func notice_base_pos() -> Vector2:
	var bw := float(board.width * cell)
	var bh := float(board.height * cell)
	return board_pos + Vector2((bw - NOTICE_WIDTH) / 2.0, bh * 0.39)

func effect_text(id: String) -> String:
	match id:
		"value": return "Valor por línea: %d" % int(line_value())
		"speed": return "Cae cada %.2f s" % fall_interval()
		"preview": return "Piezas visibles: %d" % level("preview")
		"hold": return "Cambia por la siguiente pieza"
		"crit_chance": return "Probabilidad: %d%%" % roundi(crit_chance() * 100.0)
		"crit_mult": return "Multiplicador: x%.1f" % crit_mult()
		"bot": return "Juega solo (ganancias -%d%%)" % roundi((1.0 - BOT_PENALTY) * 100.0)
	return ""

func update_ui() -> void:
	# En vertical, con la tienda abierta, solo se ve la tienda
	var main_visible := not (portrait and shop_open)
	var can_buy := false

	money_label.text = "$ %d" % int(money)
	money_top_label.text = money_label.text
	for id in UPGRADES:
		var b: Button = buttons[id]
		var u: Dictionary = UPGRADES[id]
		if is_maxed(id):
			b.text = "%s  (MAX)\n%s" % [u["name"], effect_text(id)]
			b.disabled = true
		elif not is_unlocked(id):
			b.text = "%s\nRequiere: %s" % [u["name"], UPGRADES[u["requires"]]["name"]]
			b.disabled = true
		else:
			b.text = "%s  (nv %d)  ·  $%d\n%s" % [u["name"], levels[id], int(cost(id)), effect_text(id)]
			b.disabled = money < cost(id)
		if not b.disabled:
			can_buy = true

	# Visibilidad según la orientación y la tienda
	panel.visible = (not portrait) or shop_open
	close_shop_button.visible = portrait
	title.visible = not portrait
	money_top_label.visible = portrait and main_visible
	score_label.visible = main_visible
	shop_button.visible = portrait and main_visible
	for b in touch_buttons:
		b.visible = portrait and main_visible
		b.disabled = bot_enabled or paused_game
	shop_button.text = "MEJORAS\n(nuevas)" if can_buy else "MEJORAS"

	# Bot
	bot_button.visible = level("bot") > 0 and not portrait
	bot_quick_button.visible = level("bot") > 0 and portrait and main_visible
	if bot_enabled:
		bot_button.text = "Bot: ACTIVADO\n(clic para desactivar)"
		bot_quick_button.text = "BOT ACTIVO\n(apagar)"
	else:
		bot_button.text = "Bot: DESACTIVADO\n(clic para activar)"
		bot_quick_button.text = "BOT APAGADO\n(activar)"

	# Intercambiar, soltar y pausa
	hold_button.visible = level("hold") > 0 and main_visible
	hold_button.disabled = bot_enabled or hold_used or paused_game
	if portrait:
		hold_button.text = "CAMBIAR\n(usado)" if hold_used else "CAMBIAR"
		drop_button.text = "SOLTAR\n(bot activo)" if bot_enabled else "SOLTAR"
		pause_button.text = "CONTINUAR" if paused_game else "PAUSA"
	else:
		hold_button.text = "CAMBIAR\n(usado)" if hold_used else "CAMBIAR\n(C / Shift)"
		drop_button.text = "SOLTAR\n(bot activo)" if bot_enabled else "SOLTAR\n(Espacio)"
		pause_button.text = "CONTINUAR (P)" if paused_game else "PAUSA (P)"
	drop_button.visible = main_visible
	drop_button.disabled = bot_enabled or paused_game
	pause_button.visible = main_visible

	# Puntos y resurrección
	# El multiplicador y las resurrecciones aparecen al tener el bot (o si ya resucitaste antes)
	score_label.text = "PUNTOS  %d" % int(score)
	if level("bot") > 0 or rebirths > 0:
		if portrait:
			score_label.text += "   ·   MULT  x%.2f   ·   RESURR.  %d" % [rebirth_mult(), rebirths]
		else:
			score_label.text += "    ·    MULT  x%.2f    ·    RESURRECCIONES  %d" % [rebirth_mult(), rebirths]
	var can_rebirth := score >= MIN_REBIRTH_SCORE
	rebirth_button.visible = level("bot") > 0 and main_visible
	rebirth_button.disabled = not can_rebirth or paused_game
	if not can_rebirth:
		rebirth_button.text = "RESURRECCIÓN\nMín. %d pts" % int(MIN_REBIRTH_SCORE)
	elif Time.get_ticks_msec() / 1000.0 < rebirth_confirm_until:
		rebirth_button.text = "¿SEGURO?\n(clic otra vez)"
	else:
		rebirth_button.text = "RESURRECCIÓN\nx%.2f -> x%.2f" % [rebirth_mult(), rebirth_mult() + rebirth_gain()]

func show_notice(text: String, color: Color) -> void:
	if notice_tween:
		notice_tween.kill()
	notice_label.text = text
	notice_label.modulate = color
	notice_label.position = notice_base_pos()
	notice_tween = create_tween()
	notice_tween.set_parallel(true)
	notice_tween.tween_property(notice_label, "modulate:a", 0.0, 1.2)
	notice_tween.tween_property(notice_label, "position:y", notice_base_pos().y - 50.0, 1.2)

# --- Tienda móvil ---

# Abrir la tienda pausa el juego; al cerrarla se reanuda (si no estaba ya en pausa)
func open_shop() -> void:
	shop_open = true
	if not paused_game:
		paused_game = true
		paused_by_shop = true
	save_game()
	update_ui()
	queue_redraw()

func close_shop() -> void:
	shop_open = false
	if paused_by_shop:
		paused_game = false
		paused_by_shop = false
	update_ui()
	queue_redraw()

# --- Resurrección ---

# Primer clic pide confirmación; el segundo (dentro de unos segundos) resucita
func on_rebirth_pressed() -> void:
	if level("bot") == 0 or score < MIN_REBIRTH_SCORE or paused_game:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < rebirth_confirm_until:
		rebirth_confirm_until = 0.0
		do_rebirth()
	else:
		rebirth_confirm_until = now + REBIRTH_CONFIRM_TIME
		update_ui()

# Reinicia puntos, dinero y mejoras; conserva el multiplicador permanente
func do_rebirth() -> void:
	rebirth_bonus += rebirth_gain()
	rebirths += 1
	score = 0.0
	money = 0.0
	for id in UPGRADES:
		levels[id] = 0
	bot_enabled = false
	board.reset()
	next_queue.clear()
	fall_timer = 0.0
	spawn_piece()
	save_game()
	sfx_crit.play()
	crit_flash = CRIT_FLASH_DURATION
	show_notice("¡RESURRECCIÓN!  x%.2f" % rebirth_mult(), GOLD)
	update_ui()
	queue_redraw()

# --- Pausa y guardado ---

func toggle_pause() -> void:
	paused_game = not paused_game
	if paused_game:
		save_game()
	update_ui()
	queue_redraw()

# Guardado automático: dinero, niveles de mejoras y estado del bot (no el tablero)
func save_game() -> void:
	var data := {
		"version": 1,
		"money": money,
		"levels": levels,
		"bot_enabled": bot_enabled,
		"score": score,
		"rebirth_bonus": rebirth_bonus,
		"rebirths": rebirths,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()

func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	money = maxf(0.0, float(parsed.get("money", 0.0)))
	score = maxf(0.0, float(parsed.get("score", 0.0)))
	rebirth_bonus = maxf(0.0, float(parsed.get("rebirth_bonus", 0.0)))
	rebirths = maxi(0, int(parsed.get("rebirths", 0)))
	var saved: Dictionary = parsed.get("levels", {})
	for id in UPGRADES:
		if saved.has(id):
			var lv := maxi(0, int(saved[id]))
			var m: int = UPGRADES[id]["max"]
			if m >= 0:
				lv = mini(lv, m)
			levels[id] = lv
	bot_enabled = bool(parsed.get("bot_enabled", false)) and levels["bot"] > 0

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED:
		save_game()

# --- Compras y bot ---

func buy(id: String) -> void:
	if is_maxed(id) or not is_unlocked(id) or money < cost(id):
		return
	money -= cost(id)
	levels[id] += 1
	save_game()
	if id == "bot" and rebirths == 0:
		show_notice("¡Resurrección desbloqueada!", Color(0.80, 0.55, 1.0))
	update_ui()

func toggle_bot() -> void:
	bot_enabled = not bot_enabled
	if bot_enabled:
		plan_bot()
	update_ui()

func plan_bot() -> void:
	bot_target = Bot.find_best(board, piece_cells)
	bot_rot_left = bot_target["rot"]

func bot_step() -> void:
	if bot_rot_left > 0:
		try_rotate()
		bot_rot_left -= 1
	elif piece_pos.x != bot_target["x"]:
		var dir := 1 if bot_target["x"] > piece_pos.x else -1
		if not try_move(Vector2i(dir, 0)):
			hard_drop()
	else:
		hard_drop()

func hard_drop() -> void:
	while try_move(Vector2i(0, 1)):
		pass
	fall_timer = 0.0
	lock_and_next()

func manual_hard_drop() -> void:
	if bot_enabled or paused_game:
		return
	hard_drop()

# Intercambia la pieza actual con la siguiente de la cola (una vez por pieza)
func try_hold() -> void:
	if bot_enabled or paused_game or level("hold") == 0 or hold_used or next_queue.is_empty():
		return
	var new_type: String = next_queue[0]
	var cells: Array = PieceData.SHAPES[new_type].duplicate()
	var pos := Vector2i(board.width / 2, 0)
	if not board.is_valid(cells, pos):
		return  # no hay espacio arriba para la otra pieza
	next_queue[0] = piece_type
	piece_type = new_type
	piece_cells = cells
	piece_pos = pos
	hold_used = true
	update_ui()
	queue_redraw()

func manual_hold() -> void:
	try_hold()

# --- Controles táctiles ---

func touch_down(action: String) -> void:
	do_touch_action(action)
	if action == "left" or action == "right" or action == "down":
		held[action] = Time.get_ticks_msec() / 1000.0 + TOUCH_REPEAT_DELAY

func touch_up(action: String) -> void:
	held.erase(action)

func do_touch_action(action: String) -> void:
	if bot_enabled or paused_game:
		return
	match action:
		"left": try_move(Vector2i(-1, 0))
		"right": try_move(Vector2i(1, 0))
		"down": try_move(Vector2i(0, 1))   # bajar con el dedo no fija la pieza de golpe
		"rotate": try_rotate()

# Repite el movimiento mientras mantienes IZQ / DER / BAJAR
func process_held() -> void:
	if held.is_empty():
		return
	if bot_enabled:
		held.clear()
		return
	var now := Time.get_ticks_msec() / 1000.0
	for action in held.keys():
		if now >= held[action]:
			do_touch_action(action)
			held[action] = now + TOUCH_REPEAT_INTERVAL

# Gestos sobre el tablero (vertical): arrastrar = mover, toque = girar, desliz rápido hacia abajo = soltar
func handle_board_gesture(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			if bot_enabled or paused_game or shop_open:
				return
			var p := to_local(mb.position)
			var area := Rect2(-10, -10, board.width * cell + 20, board.height * cell + 20)
			if area.has_point(p):
				drag_active = true
				drag_start = p
				drag_acc = Vector2.ZERO
				drag_dist = 0.0
				drag_t0 = Time.get_ticks_msec() / 1000.0
		elif drag_active:
			drag_active = false
			var d := to_local(mb.position) - drag_start
			var dt := Time.get_ticks_msec() / 1000.0 - drag_t0
			if drag_dist < TAP_MAX_MOVE and dt < TAP_MAX_TIME:
				try_rotate()
			elif dt < TAP_MAX_TIME and d.y > cell * 3.0 and absf(d.x) < d.y * 0.6:
				hard_drop()
		return

	var mm := event as InputEventMouseMotion
	if mm and drag_active:
		drag_acc += mm.relative
		drag_dist += mm.relative.length()
		while drag_acc.x >= cell:
			try_move(Vector2i(1, 0))
			drag_acc.x -= cell
		while drag_acc.x <= -cell:
			try_move(Vector2i(-1, 0))
			drag_acc.x += cell
		while drag_acc.y >= cell:
			try_move(Vector2i(0, 1))
			drag_acc.y -= cell
		if drag_acc.y < 0.0:
			drag_acc.y = 0.0

# --- Juego ---

func fill_queue() -> void:
	while next_queue.size() < 5:
		next_queue.append(PieceData.random_type())

func spawn_piece() -> void:
	fill_queue()
	piece_type = next_queue.pop_front()
	fill_queue()
	piece_cells = PieceData.SHAPES[piece_type].duplicate()
	piece_pos = Vector2i(board.width / 2, 0)
	hold_used = false
	if not board.is_valid(piece_cells, piece_pos):
		board.reset()  # game over provisional: conservas el dinero
	if bot_enabled:
		plan_bot()

func try_move(delta: Vector2i) -> bool:
	if board.is_valid(piece_cells, piece_pos + delta):
		piece_pos += delta
		queue_redraw()
		return true
	return false

func try_rotate() -> void:
	var rotated := PieceData.rotate_cells(piece_cells)
	if board.is_valid(rotated, piece_pos):
		piece_cells = rotated
		queue_redraw()

func ghost_pos() -> Vector2i:
	var p := piece_pos
	while board.is_valid(piece_cells, p + Vector2i(0, 1)):
		p.y += 1
	return p

func lock_and_next() -> void:
	var placed: Array = []
	for c in piece_cells:
		placed.append(c + piece_pos)
	board.lock_piece(piece_type, piece_cells, piece_pos)
	var lines := board.clear_lines()
	if lines > 0:
		award_lines(lines)
	else:
		# Aviso de colocación: sonido + resplandor
		flash_cells = placed
		flash_color = Color.WHITE
		flash_time = FLASH_DURATION
		sfx_lock.play()
	spawn_piece()
	update_ui()
	queue_redraw()

func award_lines(lines: int) -> void:
	var base := line_value() * lines * earn_multiplier()
	var total := 0.0
	var crits := 0
	for i in lines:
		if randf() < crit_chance():
			total += base * crit_mult()
			crits += 1
		else:
			total += base
	money += total
	score += float(SCORE_TABLE[mini(lines, 4)]) * rebirth_mult() * earn_multiplier()
	if crits > 0:
		sfx_crit.play()
		crit_flash = CRIT_FLASH_DURATION
		show_notice("¡LÍNEA CRÍTICA! x%.1f  +%d" % [crit_mult(), int(total)], GOLD)
	else:
		sfx_line.play()
		show_notice("+%d" % int(total), Color.WHITE)

func _process(delta: float) -> void:
	autosave_timer += delta
	if autosave_timer >= AUTOSAVE_INTERVAL:
		autosave_timer = 0.0
		save_game()

	# Vence el tiempo de confirmación de la resurrección
	if rebirth_confirm_until > 0.0 and Time.get_ticks_msec() / 1000.0 >= rebirth_confirm_until:
		rebirth_confirm_until = 0.0
		update_ui()

	if paused_game:
		held.clear()
		return

	process_held()

	fall_timer += delta
	if fall_timer >= fall_interval():
		fall_timer = 0.0
		if not try_move(Vector2i(0, 1)):
			lock_and_next()

	if bot_enabled:
		bot_timer += delta
		if bot_timer >= BOT_INTERVAL:
			bot_timer = 0.0
			bot_step()

	if flash_time > 0.0 or crit_flash > 0.0:
		flash_time = maxf(0.0, flash_time - delta)
		crit_flash = maxf(0.0, crit_flash - delta)
		queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if shop_open:
			close_shop()
		else:
			toggle_pause()
		return
	if portrait:
		handle_board_gesture(event)
	if bot_enabled or paused_game:
		return  # con el bot activo o en pausa no se controla a mano
	if event.is_action_pressed("move_left"):
		try_move(Vector2i(-1, 0))
	elif event.is_action_pressed("move_right"):
		try_move(Vector2i(1, 0))
	elif event.is_action_pressed("move_down"):
		if not try_move(Vector2i(0, 1)):
			lock_and_next()
	elif event.is_action_pressed("rotate"):
		try_rotate()
	elif event.is_action_pressed("hard_drop"):
		hard_drop()
	elif event.is_action_pressed("hold"):
		try_hold()

# --- Dibujo ---

# Bloque con relieve (luz arriba/izquierda, sombra abajo/derecha)
func draw_block(p: Vector2, s: float, col: Color, a := 1.0) -> void:
	var c := Color(col, a)
	draw_rect(Rect2(p, Vector2(s, s)), c.darkened(0.45))
	draw_rect(Rect2(p + Vector2(1, 1), Vector2(s - 2, s - 2)), c)
	draw_rect(Rect2(p + Vector2(1, 1), Vector2(s - 2, 3)), c.lightened(0.5))
	draw_rect(Rect2(p + Vector2(1, 1), Vector2(3, s - 2)), c.lightened(0.3))
	draw_rect(Rect2(p + Vector2(s - 4, 4), Vector2(3, s - 5)), c.darkened(0.2))
	draw_rect(Rect2(p + Vector2(4, s - 4), Vector2(s - 5, 3)), c.darkened(0.2))

func _draw() -> void:
	var w := board.width * cell
	var h := board.height * cell

	# Marco y fondo del tablero
	draw_style_box(frame_style, Rect2(-10, -10, w + 20, h + 20))
	draw_rect(Rect2(0, 0, w, h), Color(0.05, 0.06, 0.10))

	for x in range(1, board.width):
		draw_line(Vector2(x * cell, 0), Vector2(x * cell, h), GRID_COLOR)
	for y in range(1, board.height):
		draw_line(Vector2(0, y * cell), Vector2(w, y * cell), GRID_COLOR)

	# Bloques colocados
	for y in board.height:
		for x in board.width:
			var t: String = board.grid[y][x]
			if t != "":
				draw_block(Vector2(x * cell, y * cell), cell, PieceData.COLORS[t])

	var col: Color = PieceData.COLORS[piece_type]

	# Pieza fantasma (dónde caerá)
	var gp := ghost_pos()
	for c in piece_cells:
		var g: Vector2i = c + gp
		var r := Rect2(g.x * cell + 2, g.y * cell + 2, cell - 4, cell - 4)
		draw_rect(r, Color(col, 0.12))
		draw_rect(r, Color(col, 0.6), false, 2.0)

	# Pieza actual
	for c in piece_cells:
		var p: Vector2i = c + piece_pos
		draw_block(Vector2(p.x * cell, p.y * cell), cell, col)

	# Resplandor al colocar una pieza
	if flash_time > 0.0:
		var a := flash_time / FLASH_DURATION
		for p in flash_cells:
			draw_rect(Rect2(p.x * cell - 4, p.y * cell - 4, cell + 8, cell + 8), Color(flash_color, a * 0.3))
			draw_rect(Rect2(p.x * cell, p.y * cell, cell, cell), Color(flash_color, a * 0.8))

	# Destello dorado en línea crítica
	if crit_flash > 0.0:
		draw_rect(Rect2(0, 0, w, h), Color(1.0, 0.85, 0.2, 0.3 * crit_flash / CRIT_FLASH_DURATION))

	# Letrero de pausa
	if paused_game:
		var font := ThemeDB.fallback_font
		var hint := "Toca CONTINUAR" if portrait else "Presiona P para continuar"
		draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.03, 0.06, 0.85))
		draw_string(font, Vector2(0, h / 2.0), "PAUSA", HORIZONTAL_ALIGNMENT_CENTER, w, 44, GOLD)
		draw_string(font, Vector2(0, h / 2.0 + 32.0), hint, HORIZONTAL_ALIGNMENT_CENTER, w, 16, TEXT_DIM)

	draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, 0.18), false, 2.0)
	draw_preview()

func draw_preview() -> void:
	var font := ThemeDB.fallback_font
	var panel_h := preview_head + 3.0 * preview_slot
	var fs := 14 if portrait else 16
	draw_style_box(panel_style, Rect2(side_x, 0, side_w, panel_h))
	draw_string(font, Vector2(side_x + 14, preview_head - 14.0), "SIGUIENTE", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT_DIM)

	var count := mini(level("preview"), next_queue.size())
	if count == 0:
		draw_string(font, Vector2(side_x + 14, preview_head + 30.0), "Bloqueado", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.4, 0.43, 0.55))
		return

	for i in count:
		var t: String = next_queue[i]
		var cells: Array = PieceData.SHAPES[t]
		var min_x := 99
		var max_x := -99
		var min_y := 99
		var max_y := -99
		for c in cells:
			min_x = mini(min_x, c.x)
			max_x = maxi(max_x, c.x)
			min_y = mini(min_y, c.y)
			max_y = maxi(max_y, c.y)
		var pw := float((max_x - min_x + 1) * preview_cell)
		var ph := float((max_y - min_y + 1) * preview_cell)
		var origin := Vector2(
			side_x + (side_w - pw) / 2.0,
			preview_head + i * preview_slot + (preview_slot - 8.0 - ph) / 2.0)
		for c in cells:
			var cell_pos := origin + Vector2((c.x - min_x) * preview_cell, (c.y - min_y) * preview_cell)
			draw_block(cell_pos, preview_cell, PieceData.COLORS[t])

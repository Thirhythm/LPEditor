extends Control
class_name PreviewWindow

# 编辑区悬浮预览窗：4 轨下落式实时预览，跟随 EditorState.scroll_time。
# 无标题栏、只读展示；鼠标用于拖动窗体与拖右下角缩放，不改动任何编辑数据。

const DEFAULT_SIZE := Vector2(360.0, 300.0)
const MIN_SIZE := Vector2(220.0, 200.0)
## 右下角缩放热区边长
const RESIZE_CORNER_SIZE := 16.0

# --- 复用游戏项目（LuoPulse_Adornment）的轨道与相机参数 ---
# 轨道槽位 / 单轨面宽 / 相机位置与朝向 / FOV 来自游戏 Scene/Core/Gameplay.tscn、
# Column.tscn；配色来自 Global.get_track_lane_color()（track.gdshader 默认参数）。
const TRACK_SLOT_X: Array[float] = [-1.5, -0.5, 0.5, 1.5]
const TRACK_LANE_WIDTH: float = 0.98
## 轨道整体左右边界（游戏 Gameplay._calculate_track_screen_bounds 用的 ±2.0）
const TRACK_OUTER_HALF_WIDTH: float = 2.0
## 轨道底色 = 黑底叠 35% 身份色，透明度 0.58
const TRACK_LANE_TINT: float = 0.35
const TRACK_BASE_ALPHA: float = 0.58
## 判定线薄片：每条轨道一块 0.98 × 0.1 的白色半透明条（Column.tscn 的 Judging）
const JUDGE_STRIP_COLOR := Color(1.0, 1.0, 1.0, 0.13725491)
const JUDGE_STRIP_DEPTH: float = 0.1
const JUDGE_STRIP_Y: float = 0.01
## 音符下落速度：游戏公式 note_speed = note_flow_speed / 2 + 13，
## note_flow_speed 取游戏 config.json 默认值 10（Launch.gd default_data["speed"]），
## 固定为 18；预览只跟随游戏缩放，不跟随编辑器轨道缩放（EditorState.px_per_ms）
const GAME_DEFAULT_NOTE_FLOW_SPEED: float = 10.0
const NOTE_SPEED: float = GAME_DEFAULT_NOTE_FLOW_SPEED / 2.0 + 13.0
## 音符 / 长键平面尺寸与抬高，来自 Scene/Core/NoteTemplate/*.tscn
const NOTE_WIDTH: float = 0.8
const NOTE_DEPTH: float = 0.3
const NOTE_Y: float = 0.03
const HOLD_WIDTH: float = 0.8
const HOLD_Y: float = 0.01
## 游戏相机（Gameplay.tscn SubViewport/Node3D/Camera3D）
const CAMERA_ORIGIN := Vector3(0.0, 3.242978, 0.6158583)
const CAMERA_RIGHT := Vector3(1.0, 0.0, 0.0)
const CAMERA_UP := Vector3(0.0, 0.5973439, -0.80198526)
const CAMERA_FORWARD := Vector3(0.0, -0.80198526, -0.5973439)
const CAMERA_FOV_DEG: float = 75.0
const EFFECT_FILL_ALPHA: float = 0.14
const EFFECT_BORDER_ALPHA: float = 0.85

var _allowed_top: float = 0.0
var _dragging: bool = false
var _resizing: bool = false
var _grab_offset: Vector2 = Vector2.ZERO
var _resize_offset: Vector2 = Vector2.ZERO


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


## 顶栏底边：窗体不允许被拖到这条线以上（其余窗口区域都可停靠）
func set_allowed_top(top_y: float) -> void:
	_allowed_top = maxf(top_y, 0.0)
	clamp_to_bounds()


## 首次显示前泊到指定位置（宽矮窗默认尺寸）
func place_at(top_left: Vector2, initial_size: Vector2 = DEFAULT_SIZE) -> void:
	size = Vector2(
		maxf(initial_size.x, MIN_SIZE.x),
		maxf(initial_size.y, MIN_SIZE.y))
	position = top_left
	clamp_to_bounds()


## 窗口尺寸变化后把预览窗收回可用区域，并保证不小于最小尺寸
func clamp_to_bounds() -> void:
	var bounds := _available_rect()
	size = Vector2(
		clampf(size.x, MIN_SIZE.x, maxf(bounds.size.x, MIN_SIZE.x)),
		clampf(size.y, MIN_SIZE.y, maxf(bounds.size.y, MIN_SIZE.y)))
	position.x = clampf(position.x, bounds.position.x,
		maxf(bounds.end.x - size.x, bounds.position.x))
	position.y = clampf(position.y, bounds.position.y,
		maxf(bounds.end.y - size.y, bounds.position.y))


## 可停靠区域：整个窗口去掉顶栏
func _available_rect() -> Rect2:
	var viewport_size := get_viewport_rect().size
	return Rect2(0.0, _allowed_top, viewport_size.x,
		maxf(viewport_size.y - _allowed_top, MIN_SIZE.y))


func _parent_origin() -> Vector2:
	var parent := get_parent() as Control
	return parent.get_global_rect().position if parent != null else Vector2.ZERO


func _is_on_resize_corner(local_pos: Vector2) -> bool:
	return local_pos.x >= size.x - RESIZE_CORNER_SIZE \
		and local_pos.y >= size.y - RESIZE_CORNER_SIZE


func _update_cursor(local_pos: Vector2) -> void:
	mouse_default_cursor_shape = (
		CURSOR_FDIAGSIZE if _is_on_resize_corner(local_pos) else CURSOR_MOVE)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _dragging:
			_drag_to(get_global_mouse_position())
			accept_event()
		elif _resizing:
			_resize_from_corner(get_global_mouse_position() + _resize_offset)
			accept_event()
		else:
			_update_cursor(event.position)
		return

	if not (event is InputEventMouseButton):
		return
	var mouse_button := event as InputEventMouseButton
	if mouse_button.button_index != MOUSE_BUTTON_LEFT:
		return

	if mouse_button.pressed:
		if _is_on_resize_corner(mouse_button.position):
			_resizing = true
			_dragging = false
			var corner_global := global_position + size
			_resize_offset = corner_global - get_global_mouse_position()
			mouse_default_cursor_shape = CURSOR_FDIAGSIZE
		else:
			_dragging = true
			_resizing = false
			_grab_offset = get_global_mouse_position() - global_position
			mouse_default_cursor_shape = CURSOR_MOVE
		accept_event()
	else:
		_dragging = false
		_resizing = false
		_update_cursor(mouse_button.position)
		accept_event()


func _drag_to(mouse_global: Vector2) -> void:
	var target := mouse_global - _grab_offset - _parent_origin()
	var bounds := _available_rect()
	position = Vector2(
		clampf(target.x, bounds.position.x, maxf(bounds.end.x - size.x, bounds.position.x)),
		clampf(target.y, bounds.position.y, maxf(bounds.end.y - size.y, bounds.position.y)))


## 拖右下角：左上角固定，右边与底边跟着鼠标走
func _resize_from_corner(corner_global: Vector2) -> void:
	var local := corner_global - _parent_origin()
	var bounds := _available_rect()
	var left := position.x
	var top := position.y
	var new_right := clampf(local.x, left + MIN_SIZE.x, bounds.end.x)
	var new_bottom := clampf(local.y, top + MIN_SIZE.y, bounds.end.y)
	size = Vector2(maxf(new_right - left, MIN_SIZE.x), maxf(new_bottom - top, MIN_SIZE.y))


# --- 透视几何（与游戏相机一致） ---

func _focal_length() -> float:
	return 0.5 / tan(deg_to_rad(CAMERA_FOV_DEG) * 0.5)


## 世界坐标投影到控件像素坐标：游戏 SubViewport 为正方形，纹理再铺满控件，
## 因此归一化坐标直接乘控件宽高
func _project(world: Vector3) -> Vector2:
	var rel := world - CAMERA_ORIGIN
	var depth := rel.dot(CAMERA_FORWARD)
	var focal := _focal_length()
	var nx := 0.5 + focal * rel.dot(CAMERA_RIGHT) / depth
	var ny := 0.5 - focal * rel.dot(CAMERA_UP) / depth
	return Vector2(nx * size.x, ny * size.y)


## 地面 y=0 上某条屏幕高度比例对应的世界 z（反解透视投影）
func _ground_z_at_screen_ratio(ratio: float) -> float:
	var focal := _focal_length()
	var target := 0.5 - ratio
	var up_const := -CAMERA_ORIGIN.y * CAMERA_UP.y - CAMERA_ORIGIN.z * CAMERA_UP.z
	var depth_const := -CAMERA_ORIGIN.y * CAMERA_FORWARD.y \
		- CAMERA_ORIGIN.z * CAMERA_FORWARD.z
	return (target * depth_const - focal * up_const) \
		/ (focal * CAMERA_UP.z - target * CAMERA_FORWARD.z)


## 当前控件高度下可见的地面 z 范围：x = 近端（屏幕底部），y = 远端（屏幕顶部）
func _visible_z_range() -> Vector2:
	return Vector2(_ground_z_at_screen_ratio(1.0), _ground_z_at_screen_ratio(0.0))


## 音符时间到世界 z：与游戏 NoteBase 一致，z = speed * (master_time - time) / 1000
func _time_to_z(time_ms: float, scroll: float) -> float:
	return NOTE_SPEED * (scroll - time_ms) / 1000.0


func _project_quad(x0: float, x1: float, z_near: float, z_far: float,
		y: float = 0.0) -> PackedVector2Array:
	return PackedVector2Array([
		_project(Vector3(x0, y, z_far)),
		_project(Vector3(x1, y, z_far)),
		_project(Vector3(x1, y, z_near)),
		_project(Vector3(x0, y, z_near)),
	])


## Sutherland–Hodgman：把凸多边形裁到控件矩形内，避免画出预览窗外
func _clip_polygon(points: PackedVector2Array, rect: Rect2) -> PackedVector2Array:
	var result := points
	result = _clip_halfplane(result, 0, rect.position.x, true)
	result = _clip_halfplane(result, 0, rect.end.x, false)
	result = _clip_halfplane(result, 1, rect.position.y, true)
	result = _clip_halfplane(result, 1, rect.end.y, false)
	return result


func _clip_halfplane(points: PackedVector2Array, axis: int, limit: float,
		keep_greater: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	if points.is_empty():
		return out
	var prev := points[points.size() - 1]
	var prev_value := prev.x if axis == 0 else prev.y
	var prev_inside := (prev_value >= limit) if keep_greater else (prev_value <= limit)
	for i in range(points.size()):
		var cur := points[i]
		var cur_value := cur.x if axis == 0 else cur.y
		var cur_inside := (cur_value >= limit) if keep_greater else (cur_value <= limit)
		if cur_inside != prev_inside:
			var delta := cur_value - prev_value
			if absf(delta) > 0.00001:
				out.append(prev.lerp(cur, (limit - prev_value) / delta))
		if cur_inside:
			out.append(cur)
		prev = cur
		prev_value = cur_value
		prev_inside = cur_inside
	return out


# --- 绘制 ---

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 2.0 or h <= 2.0:
		return

	var clip := Rect2(1.0, 1.0, w - 2.0, h - 2.0)
	var scroll := float(EditorState.scroll_time)

	draw_rect(Rect2(Vector2.ZERO, size), SlateTokens.BORDER, true)
	draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), SlateTokens.TRACK_BG, true)

	_draw_track_columns(clip)
	_draw_judge_strip(clip)
	_draw_effects(clip, scroll)
	_draw_notes(clip, scroll)
	_draw_heart_pulse(clip, scroll)
	_draw_resize_grip(w, h)


## 4 条独立梯形轨道面：复用游戏的槽位、面宽与 35% 身份色叠加
func _draw_track_columns(clip: Rect2) -> void:
	var z_range := _visible_z_range()
	var z_near := minf(z_range.x, 1.0)
	var z_far := maxf(z_range.y, -21.0)
	for i in range(ChartDefs.NUM_TRACKS):
		var center: float = TRACK_SLOT_X[i]
		var half := TRACK_LANE_WIDTH * 0.5
		var quad := _clip_polygon(
			_project_quad(center - half, center + half, z_near, z_far), clip)
		if quad.size() < 3:
			continue
		var color: Color = Color(0.0, 0.0, 0.0).lerp(
			ChartDefs.TRACK_COLORS[i], TRACK_LANE_TINT)
		color.a = TRACK_BASE_ALPHA
		draw_colored_polygon(quad, color)


## 判定线：每条轨道一块贴地的半透明白色薄片（游戏 Column 的 Judging 面）
func _draw_judge_strip(clip: Rect2) -> void:
	var z_near := JUDGE_STRIP_DEPTH * 0.5
	var z_far := -JUDGE_STRIP_DEPTH * 0.5
	for i in range(ChartDefs.NUM_TRACKS):
		var center: float = TRACK_SLOT_X[i]
		var half := TRACK_LANE_WIDTH * 0.5
		var quad := _clip_polygon(
			_project_quad(center - half, center + half, z_near, z_far, JUDGE_STRIP_Y),
			clip)
		if quad.size() < 3:
			continue
		draw_colored_polygon(quad, JUDGE_STRIP_COLOR)


## 特效区间色带（背景层）：按投影轨道裁剪，按类型取色
func _draw_effects(clip: Rect2, scroll: float) -> void:
	var z_range := _visible_z_range()
	for effect in ChartData.effects:
		var effect_type := effect.get("type", "") as String
		var color := ChartDefs.effect_color(effect_type)
		var start_ms := float(effect.get("time", 0) as int)
		var end_ms := float(ChartDefs.effect_end_time(effect))
		var z_start := _time_to_z(start_ms, scroll)
		var z_end := _time_to_z(end_ms, scroll)
		var band_near := minf(z_start, z_range.x)
		var band_far := maxf(z_end, z_range.y)
		if band_near <= band_far:
			continue
		var quad := _clip_polygon(_project_quad(-TRACK_OUTER_HALF_WIDTH,
			TRACK_OUTER_HALF_WIDTH, band_near, band_far), clip)
		if quad.size() >= 3:
			draw_colored_polygon(quad,
				Color(color.r, color.g, color.b, EFFECT_FILL_ALPHA))

		var border := Color(color.r, color.g, color.b, EFFECT_BORDER_ALPHA)
		_draw_ground_time_line(z_start, z_range, border, clip)
		_draw_ground_time_line(z_end, z_range, border, clip)


## 在给定世界 z（时间边界）沿轨道宽度画一条屏幕水平线；只在可见范围内绘制
func _draw_ground_time_line(z: float, z_range: Vector2, color: Color,
		clip: Rect2) -> void:
	if z > z_range.x or z < z_range.y:
		return
	var left := _project(Vector3(-TRACK_OUTER_HALF_WIDTH, 0.0, z))
	var right := _project(Vector3(TRACK_OUTER_HALF_WIDTH, 0.0, z))
	var y := left.y
	if y < clip.position.y or y > clip.end.y:
		return
	var x0 := maxf(minf(left.x, right.x), clip.position.x)
	var x1 := minf(maxf(left.x, right.x), clip.end.x)
	if x1 <= x0:
		return
	draw_line(Vector2(x0, y), Vector2(x1, y), color, 2.0)


## 音符下落：越过判定线即消失；长键保留未过线的部分
func _draw_notes(clip: Rect2, scroll: float) -> void:
	var z_range := _visible_z_range()
	for note in ChartData.notes:
		var head_time := float(note.get("time", 0) as int)
		var note_type := note.get("type", "tap") as String
		var is_hold_note := note_type == ChartDefs.NOTE_TYPE_HOLD and note.has("duration")
		var column: int = _mapped_column(note)
		if column < 1 or column > ChartDefs.NUM_TRACKS:
			continue

		var center_x: float = TRACK_SLOT_X[column - 1]
		var color := ChartDefs.note_color(note_type)
		var head_z := _time_to_z(head_time, scroll)
		if is_hold_note:
			var tail_z := _time_to_z(
				head_time + float(note.get("duration", 0) as int), scroll)
			if tail_z >= 0.0 or head_z <= z_range.y:
				continue
			var near := minf(head_z, 0.0)
			var far := maxf(tail_z, z_range.y)
			if near <= far:
				continue
			var quad := _clip_polygon(_project_quad(center_x - HOLD_WIDTH * 0.5,
				center_x + HOLD_WIDTH * 0.5, near, far, HOLD_Y), clip)
			if quad.size() >= 3:
				draw_colored_polygon(quad, color)
		else:
			if head_z > 0.0 or head_z + NOTE_DEPTH * 0.5 < z_range.y:
				continue
			var quad := _clip_polygon(_project_quad(center_x - NOTE_WIDTH * 0.5,
				center_x + NOTE_WIDTH * 0.5, head_z + NOTE_DEPTH * 0.5,
				head_z - NOTE_DEPTH * 0.5, NOTE_Y), clip)
			if quad.size() >= 3:
				draw_colored_polygon(quad, color)


## 轨道变换特效：命中时刻落在特效区间内的音符按 changed 列表映射到新轨道；
## 多个区间重叠时按列表顺序依次复合
func _mapped_column(note: Dictionary) -> int:
	var column := note.get("column", 1) as int
	if column < 1 or column > ChartDefs.NUM_TRACKS:
		return column
	var note_time := note.get("time", 0) as int
	for effect in ChartData.effects:
		if effect.get("type", "") != ChartDefs.EFFECT_TYPE_CHANGE:
			continue
		var start_ms := effect.get("time", 0) as int
		var end_ms := ChartDefs.effect_end_time(effect)
		if note_time < start_ms or note_time > end_ms:
			continue
		var changed := ChartDefs.normalize_changed(effect.get("changed", []))
		column = changed[column - 1]
	return column


## 心跳特效：区间生效期间按拍点做半透明红色脉冲叠加
func _draw_heart_pulse(clip: Rect2, scroll: float) -> void:
	var z_range := _visible_z_range()
	for effect in ChartData.effects:
		if effect.get("type", "") != ChartDefs.EFFECT_TYPE_HEART:
			continue
		var start_ms := float(effect.get("time", 0) as int)
		var end_ms := float(ChartDefs.effect_end_time(effect))
		if scroll < start_ms or scroll > end_ms:
			continue
		var beat := ChartDefs.beat_ms(ChartData.bpm)
		var pulse := 0.5 + 0.5 * sin((scroll - start_ms) / beat * TAU)
		var color := ChartDefs.effect_color(ChartDefs.EFFECT_TYPE_HEART)
		var corners := _clip_polygon(_project_quad(-TRACK_OUTER_HALF_WIDTH,
			TRACK_OUTER_HALF_WIDTH, 0.0, z_range.y), clip)
		if corners.size() < 3:
			continue
		draw_colored_polygon(corners,
			Color(color.r, color.g, color.b, 0.08 + 0.10 * pulse))
		var outline := corners.duplicate()
		outline.append(corners[0])
		draw_polyline(outline,
			Color(color.r, color.g, color.b, 0.35 + 0.45 * pulse), 2.0)


func _draw_resize_grip(w: float, h: float) -> void:
	var color := Color(SlateTokens.TEXT_DISABLED, 0.8)
	for i in range(2):
		var offset := float(i) * 4.0
		draw_line(Vector2(w - 8.0 - offset, h - 3.0),
			Vector2(w - 3.0, h - 8.0 - offset), color, 1.0)
	draw_line(Vector2(1.0, h - 1.0), Vector2(w - 1.0, h - 1.0), SlateTokens.BORDER, 1.0)
	draw_line(Vector2(1.0, 1.0), Vector2(1.0, h - 1.0), SlateTokens.BORDER, 1.0)
	draw_line(Vector2(w - 1.0, 1.0), Vector2(w - 1.0, h - 1.0), SlateTokens.BORDER, 1.0)
	draw_line(Vector2(1.0, 1.0), Vector2(w - 1.0, 1.0), SlateTokens.BORDER, 1.0)

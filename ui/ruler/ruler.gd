extends Control
class_name EditorRuler

# Ruler 组件：编辑器顶部的轨道概览，包含波形、音符缩略图和播放头
# 播放头固定在视口 PLAYHEAD_ANCHOR_RATIO 位置处

const RULER_HEIGHT: float = 76.0
const THUMBNAIL_HEIGHT: float = 68.0
const PLAYHEAD_ANCHOR_RATIO: float = 0.15
const SMOOTH_FACTOR: float = 0.18

var playhead_time: int = 0
var notes: Array[Dictionary] = []
var _smooth_target: int = 0
var _smooth_ready: bool = false
var _smooth_prev_scroll: int = 0

func _ready() -> void:
	_smooth_target = EditorState.scroll_time
	_smooth_prev_scroll = EditorState.scroll_time
	_smooth_ready = true
	queue_redraw()
	set_process_input(true)
	set_process(true)

func _process(delta: float) -> void:
	if not _smooth_ready:
		return

	if EditorState.scroll_time != _smooth_prev_scroll:
		_smooth_target = EditorState.scroll_time
		_smooth_prev_scroll = EditorState.scroll_time

	var diff := _smooth_target - EditorState.scroll_time
	if absi(diff) <= 1:
		if diff != 0:
			EditorState.scroll_time = _smooth_target
			_smooth_prev_scroll = EditorState.scroll_time
			queue_redraw()
		return

	EditorState.scroll_time += int(float(diff) * SMOOTH_FACTOR * 60.0 * delta + signf(float(diff)))
	EditorState.clamp_scroll()
	_smooth_prev_scroll = EditorState.scroll_time
	queue_redraw()

# 将时间转换为 ruler 上的 x 坐标（内建左侧边距，使时间 0 始终位于锚点处）
func time_to_x(time_ms: int) -> float:
	return size.x * PLAYHEAD_ANCHOR_RATIO + (time_ms - EditorState.scroll_time) * EditorState.px_per_ms

# 将 ruler 上的 x 坐标转换为时间
func x_to_time(x: float) -> int:
	return EditorState.scroll_time + int((x - size.x * PLAYHEAD_ANCHOR_RATIO) / EditorState.px_per_ms)

func _draw() -> void:
	var w: float = size.x
	var h: float = RULER_HEIGHT

	draw_rect(Rect2(0, 0, w, h), SlateTokens.SUNKEN, true)
	_draw_waveform(w)
	_draw_track_thumbnail(w)
	_draw_playhead(w, h)
	draw_line(Vector2(0, h), Vector2(w, h), SlateTokens.BORDER, 1.0)

# 绘制音频波形：按缩放选用预聚合档位，每像素列最大峰值聚合，避免逐毫秒扫描
func _draw_waveform(w: float) -> void:
	if ChartData.waveform_samples.is_empty():
		return

	var wave_area_top: float = 4.0
	var wave_h := THUMBNAIL_HEIGHT - 4.0
	var mid_y := wave_area_top + wave_h / 2.0
	var half_h := wave_h / 2.0 - 2.0

	var px_per_ms := maxf(EditorState.px_per_ms, 0.001)
	var scroll_time := EditorState.scroll_time
	var pad := w * PLAYHEAD_ANCHOR_RATIO
	var view_start_ms := scroll_time - int(pad / px_per_ms)
	var view_end_ms := scroll_time + int((w - pad) / px_per_ms)

	# 选最细的、每个波形样本至少覆盖约 1 像素的档位，缩小时不再逐毫秒扫描
	var mip_factor := 1
	if px_per_ms < 1.0:
		for factor in WavReader.WAVEFORM_MIP_FACTORS:
			mip_factor = factor
			if float(factor) * px_per_ms >= 1.0:
				break
	var peaks := ChartData.get_waveform_mip(mip_factor)
	if peaks.is_empty():
		return

	var s0 := clampi(int(floor(float(view_start_ms) / float(mip_factor))), 0, peaks.size() - 1)
	var s1 := clampi(int(ceil(float(view_end_ms) / float(mip_factor))), 0, peaks.size() - 1)
	if s1 <= s0:
		return

	var count := s1 - s0 + 1
	var pts_upper := PackedVector2Array()
	var pts_lower := PackedVector2Array()
	pts_upper.resize(count)
	pts_lower.resize(count)
	for index in range(count):
		var sample_ms := float((s0 + index) * mip_factor)
		var x := pad + (sample_ms - float(scroll_time)) * px_per_ms
		var amp := peaks[s0 + index] * half_h
		pts_upper[index] = Vector2(x, mid_y - amp)
		pts_lower[index] = Vector2(x, mid_y + amp)

	var polygon := PackedVector2Array()
	polygon.resize(count * 2)
	for i in range(count):
		polygon[i] = pts_upper[i]
		polygon[polygon.size() - 1 - i] = pts_lower[i]

	draw_colored_polygon(polygon, Color(SlateTokens.ACCENT, 0.16))
	draw_polyline(pts_upper, Color(SlateTokens.ACCENT, 0.55), 1.0)
	draw_line(Vector2(pts_upper[0].x, mid_y), Vector2(pts_upper[count - 1].x, mid_y),
		Color(SlateTokens.ACCENT, 0.14), 1.0)

# 绘制四条轨道的音符缩略图
func _draw_track_thumbnail(w: float) -> void:
	var track_area_top: float = 4.0
	var track_h: float = THUMBNAIL_HEIGHT / ChartDefs.NUM_TRACKS
	var font := get_theme_default_font()

	for i in range(ChartDefs.NUM_TRACKS):
		var col := i + 1
		var y0: float = track_area_top + i * track_h
		draw_rect(Rect2(0, y0, w, track_h),
			ChartDefs.TRACK_COLORS[i] * Color(0.3, 0.3, 0.3, 0.3), true)
		draw_rect(Rect2(0, y0, w, track_h), ChartDefs.TRACK_COLORS[i], false, 1.0)

		var label := str(col)
		draw_string(font, Vector2(4, y0 + 13), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ChartDefs.TRACK_COLORS[i])

	if not notes.is_empty():
		var pad := w * PLAYHEAD_ANCHOR_RATIO
		var px_per_ms := EditorState.px_per_ms
		var scroll_time := EditorState.scroll_time
		var view_start := scroll_time - int(pad / px_per_ms)
		var view_end := scroll_time + int((w - pad) / px_per_ms)

		for note in notes:
			var t := note.get("time", 0) as int
			if t < view_start or t > view_end:
				continue
			var col := note.get("column", 1) as int - 1
			if col < 0 or col >= ChartDefs.NUM_TRACKS:
				continue

			var nx := pad + (t - scroll_time) * px_per_ms
			if nx < 0 or nx > w:
				continue

			var note_type := note.get("type", "") as String
			var note_color := ChartDefs.note_color(note_type)
			var y0: float = track_area_top + col * track_h
			var mid_y: float = y0 + track_h / 2.0

			if ChartDefs.is_hold(note):
				var end_x := pad + (t + (note.get("duration", 0) as int) - scroll_time) * px_per_ms
				var bar_y := mid_y - 2.0
				draw_rect(Rect2(nx, bar_y, maxf(end_x - nx, 2.0), 4.0), note_color, true)
			else:
				draw_circle(Vector2(nx, mid_y), 3.0, note_color)


# 绘制播放头竖线，固定在锚点位置不随滚动移动
func _draw_playhead(w: float, h: float) -> void:
	var x := w * PLAYHEAD_ANCHOR_RATIO
	draw_line(Vector2(x, 0), Vector2(x, h), SlateTokens.ACCENT, 2.0)

# 滚轮缩放与滚动
func _input(event: InputEvent) -> void:
	if not get_global_rect().has_point(get_global_mouse_position()):
		return

	if event is InputEventMouseButton and event.pressed:
		if not event.ctrl_pressed and not event.meta_pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_smooth_target -= int(200 / EditorState.px_per_ms)
				playhead_time = _smooth_target
				get_viewport().set_input_as_handled()
				return
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_smooth_target += int(200 / EditorState.px_per_ms)
				playhead_time = _smooth_target
				get_viewport().set_input_as_handled()
				return

	if event is InputEventMouseButton:
		if event.ctrl_pressed or event.meta_pressed:
			var local_event := make_input_local(event) as InputEventMouseButton
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(local_event.position.x, 1.2)
				get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(local_event.position.x, 1.0 / 1.2)
				get_viewport().set_input_as_handled()

# 以鼠标位置为锚点缩放
func _zoom_at(anchor_x: float, factor: float) -> void:
	var anchor_time := x_to_time(anchor_x)
	EditorState.px_per_ms = clampf(EditorState.px_per_ms * factor, 0.02, 5.0)
	_smooth_target = anchor_time - int((anchor_x - size.x * PLAYHEAD_ANCHOR_RATIO) / EditorState.px_per_ms)
	playhead_time = _smooth_target
	queue_redraw()

# 点击左键设置播放头目标时间，由 _process 平滑滚动至目标
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		playhead_time = x_to_time(event.position.x)
		_smooth_target = playhead_time
		EditorState.clamp_scroll()
		emit_signal("playhead_moved", playhead_time)

signal playhead_moved(time_ms: int)

func set_notes(data: Array[Dictionary]) -> void:
	notes = data
	queue_redraw()

# 滚动到指定时间位置
func scroll_to(time_ms: int) -> void:
	_smooth_target = clampi(time_ms, 0, ChartData.get_max_scroll_time())
	playhead_time = _smooth_target

# 更新播放头时间
func update_playhead(time_ms: int) -> void:
	playhead_time = time_ms
	queue_redraw()

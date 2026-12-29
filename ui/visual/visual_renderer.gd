class_name VisualRenderer
extends RefCounted

## 轨道编辑区的绘制：轨道底色、BPM 网格线、音符、小节标号、判定线。
##
## 与 visual.gd 的输入 / 编辑逻辑分开：
## 这里只负责「给定几何换算，把当前谱面画出来」，不修改任何状态。
## 全部为静态方法，调用方传入要做画的 CanvasItem。

const MIN_NOTE_HEIGHT: float = 6.0
const MIN_NOTE_WIDTH: float = 8.0
const BACKGROUND_COLOR := SlateTokens.TRACK_BG
const PLAYHEAD_COLOR := Color(SlateTokens.ACCENT, 0.85)
const SELECTION_COLOR := Color(1, 1, 1, 0.85)
## 特效区间的填充 / 边框透明度（颜色按类型取自 ChartDefs.effect_color()）
const EFFECT_FILL_ALPHA: float = 0.14
const EFFECT_BORDER_ALPHA: float = 0.85
## 小节标号字号与水平内边距；小节线间距小于此值时省略，避免文字挤成一片
const BAR_NUMBER_FONT_SIZE: int = 16
const BAR_NUMBER_PADDING_LEFT: float = 8.0
const BAR_NUMBER_MIN_GAP_PX: float = 20.0
const BAR_NUMBER_COLOR := Color(0.75, 0.78, 0.86, 0.75)
## BPM 变化点：橙色横线与文字
const BPM_LINE_COLOR := Color(1.0, 0.55, 0.12, 0.95)
const BPM_TEXT_COLOR := Color(1.0, 0.74, 0.38)
const BPM_LABEL_FONT_SIZE: int = 12
const BPM_VALUE_FONT_SIZE: int = 13


## 画整块轨道区；selected_index / selected_effect_index / editing_bpm_index 为当前选中 / 编辑项（-1 表示无）
static func draw_all(ci: Control, geom: VisualGeometry, selected_index: int,
		selected_effect_index: int = -1, editing_bpm_index: int = -1) -> void:
	var w: float = ci.size.x
	var h: float = ci.size.y

	ci.draw_rect(Rect2(0, 0, w, h), BACKGROUND_COLOR, true)
	_draw_sidebar_backgrounds(ci, geom, w, h)
	_draw_sidebar_separators(ci, geom, h)
	_draw_track_columns(ci, geom, h)
	_draw_effects(ci, geom, h, selected_effect_index)
	_draw_grid_lines(ci, geom, h)
	_draw_notes(ci, geom, h, selected_index)
	_draw_bar_numbers(ci, geom, w, h)
	_draw_bpm_points(ci, geom, h, editing_bpm_index)
	_draw_playhead(ci, geom)


# --- 轨道与网格 ---

## 左右边栏底色与轨道区两旁的空白区域一致（不是轨道底色）
static func _draw_sidebar_backgrounds(ci: Control, geom: VisualGeometry, w: float, h: float) -> void:
	var left := geom.track_left()
	var right := geom.track_right()
	if left > 0.0:
		ci.draw_rect(Rect2(0, 0, left, h), SlateTokens.CANVAS, true)
	if right < w:
		ci.draw_rect(Rect2(right, 0, w - right, h), SlateTokens.CANVAS, true)


## 左右边栏与轨道区之间的分隔线
static func _draw_sidebar_separators(ci: Control, geom: VisualGeometry, h: float) -> void:
	var left := geom.track_left()
	var right := geom.track_right()
	if left > 0.0:
		ci.draw_line(Vector2(left, 0), Vector2(left, h), SlateTokens.BORDER_SUBTLE, 1.0)
	if right > left:
		ci.draw_line(Vector2(right, 0), Vector2(right, h), SlateTokens.BORDER_SUBTLE, 1.0)


## 四条轨道的底色与编号
static func _draw_track_columns(ci: Control, geom: VisualGeometry, h: float) -> void:
	var track_w: float = geom.track_width()
	var left: float = geom.track_left()
	var font := ci.get_theme_default_font()

	for i in range(ChartDefs.NUM_TRACKS):
		var x0: float = left + i * track_w
		var bg_alpha: float = 0.035 if i % 2 == 0 else 0.015
		ci.draw_rect(Rect2(x0, 0, track_w, h), Color(1, 1, 1, bg_alpha), true)

		ci.draw_string(font, Vector2(x0, 19), str(i + 1),
			HORIZONTAL_ALIGNMENT_CENTER, track_w, 15, ChartDefs.TRACK_COLORS[i])

		if i > 0:
			ci.draw_line(Vector2(x0, 0), Vector2(x0, h), SlateTokens.BORDER_SUBTLE, 1.0)


## BPM 节拍线：小节 / 拍 / 子拍三级；存在可变 BPM 时按段绘制。
## 全局网格序号 k 以 1/denom 拍为单位，按连续拍位换算时间，BPM 变化不重置拍位；
## 缩放过小时跳过挤在一起的低级线
static func _draw_grid_lines(ci: Control, geom: VisualGeometry, h: float) -> void:
	var denom := ChartDefs.sanitize_denominator(EditorState.quantize_denominator)
	var bar_denom := denom * 4
	var visible := geom.visible_time_range()
	var view_start := float(visible["start"] as int)
	var view_end := float(visible["end"] as int)
	var px := EditorState.px_per_ms
	var scroll := EditorState.scroll_time
	var judge_y := geom.judge_line_y()
	var left := geom.track_left()
	var right := geom.track_right()
	var segments := ChartDefs.timing_segments(ChartData.timing_points, ChartData.bpm)

	for segment in segments:
		var seg_start := float(segment["start"] as int)
		var seg_end := float(segment["end"] as int)
		if seg_end <= view_start or seg_start > view_end:
			continue
		var beat_ms := float(segment["beat_ms"])
		if beat_ms <= 0.0:
			continue
		var beat_start := float(segment["beat_start"])
		var step_ms := beat_ms / float(denom)
		var minor_gap_px := step_ms * px
		var beat_gap_px := beat_ms * px

		var range_start := maxf(seg_start, view_start - step_ms)
		var range_end := minf(seg_end, view_end + step_ms)
		var beat_lo := beat_start + (range_start - seg_start) / beat_ms
		var beat_hi := beat_start + (range_end - seg_start) / beat_ms
		var k_start := maxi(int(floor(beat_lo * float(denom))) - 1, 0)
		var k_end := int(ceil(beat_hi * float(denom))) + 1

		for k in range(k_start, k_end + 1):
			var t := seg_start + (float(k) / float(denom) - beat_start) * beat_ms
			if t < seg_start or t >= seg_end:
				continue
			var is_bar := k % bar_denom == 0
			var is_beat := k % denom == 0
			if not is_bar:
				if is_beat and beat_gap_px < 3.0:
					continue
				if not is_beat and minor_gap_px < 2.0:
					continue

			var y := judge_y - (t - float(scroll)) * px
			if y < 0.0 or y > h:
				continue

			if is_bar:
				ci.draw_line(Vector2(left, y), Vector2(right, y), Color(0.75, 0.78, 0.86, 0.55), 2.0)
			elif is_beat:
				ci.draw_line(Vector2(left, y), Vector2(right, y), Color(0.55, 0.58, 0.68, 0.42), 1.0)
			else:
				ci.draw_line(Vector2(left, y), Vector2(right, y), Color(0.5, 0.53, 0.62, 0.26), 1.0)


## 小节标号：画在右侧边栏内、紧挨小节线右端（垂直居中对齐该线）；1 起计数。
## 小节线为连续拍位 4 的整数倍处（第 n 根小节线编号 n + 1），按 BPM 分段换算时间；
## BPM 变化只改变拍速，不会把小节线吸附到变化点。
static func _draw_bar_numbers(ci: Control, geom: VisualGeometry, w: float, h: float) -> void:
	var segments := ChartDefs.timing_segments(ChartData.timing_points, ChartData.bpm)
	var px := EditorState.px_per_ms
	var visible := geom.visible_time_range()
	var view_start := float(visible["start"] as int)
	var view_end := float(visible["end"] as int)
	var scroll := EditorState.scroll_time
	var judge_y := geom.judge_line_y()
	var font := ci.get_theme_default_font()
	var sidebar_left := geom.track_right()
	var text_width := maxf(w - sidebar_left - BAR_NUMBER_PADDING_LEFT * 2.0, 0.0)
	var ascent := font.get_ascent(BAR_NUMBER_FONT_SIZE)
	var descent := font.get_descent(BAR_NUMBER_FONT_SIZE)

	for segment in segments:
		var seg_start := float(segment["start"] as int)
		var seg_end := float(segment["end"] as int)
		if seg_end <= view_start or seg_start > view_end:
			continue
		var beat_ms := float(segment["beat_ms"])
		var bar_ms := beat_ms * 4.0
		if beat_ms <= 0.0 or bar_ms * px < BAR_NUMBER_MIN_GAP_PX:
			continue
		var beat_start := float(segment["beat_start"])

		var range_start := maxf(seg_start, view_start - bar_ms)
		var range_end := minf(seg_end, view_end + bar_ms)
		var beat_lo := beat_start + (range_start - seg_start) / beat_ms
		var beat_hi := beat_start + (range_end - seg_start) / beat_ms
		var n_start := maxi(int(floor(beat_lo / 4.0)) - 1, 0)
		var n_end := int(ceil(beat_hi / 4.0)) + 1

		for n in range(n_start, n_end + 1):
			var t := seg_start + (float(n) * 4.0 - beat_start) * beat_ms
			if t < seg_start or t >= seg_end:
				continue
			var y := judge_y - (t - float(scroll)) * px
			if y < 0.0 or y > h:
				continue
			var baseline := y + (ascent - descent) * 0.5
			ci.draw_string(font, Vector2(sidebar_left + BAR_NUMBER_PADDING_LEFT, baseline),
				str(n + 1),
				HORIZONTAL_ALIGNMENT_LEFT, text_width, BAR_NUMBER_FONT_SIZE, BAR_NUMBER_COLOR)


# --- 特效 ---

## 特效区间：横跨全部轨道的时间色带，画在网格线之下作为背景层
static func _draw_effects(ci: Control, geom: VisualGeometry, h: float,
		selected_effect_index: int) -> void:
	var scroll := EditorState.scroll_time
	var px := EditorState.px_per_ms
	var judge_y := geom.judge_line_y()
	var left := geom.track_left()
	var right := geom.track_right()
	var area_w := maxf(right - left, 0.0)
	for index in range(ChartData.effects.size()):
		var effect: Dictionary = ChartData.effects[index]
		var effect_type: String = effect.get("type", "")
		var color := ChartDefs.effect_color(effect_type)
		var fill := Color(color.r, color.g, color.b, EFFECT_FILL_ALPHA)
		var border := Color(color.r, color.g, color.b, EFFECT_BORDER_ALPHA)
		var start_ms := effect.get("time", 0) as int
		var end_ms := ChartDefs.effect_end_time(effect)
		var y_start := judge_y - (float(start_ms) - float(scroll)) * px
		var y_end := judge_y - (float(end_ms) - float(scroll)) * px

		if y_start < 0.0 and y_end < 0.0:
			continue
		if y_start > h and y_end > h:
			continue

		# 区间跨界时截断到视口：y_end 是较早的时间（更靠上），y_start 是较晚的时间
		var top := maxf(y_end, 0.0)
		var bottom := minf(y_start, h)
		if bottom <= top:
			continue

		ci.draw_rect(Rect2(left, top, area_w, bottom - top), fill, true)

		# 开始 / 结束边界线（滚出视口的一侧不画）
		if y_start >= 0.0 and y_start <= h:
			ci.draw_line(Vector2(left, y_start), Vector2(right, y_start), border, 2.0)
		if y_end >= 0.0 and y_end <= h:
			ci.draw_line(Vector2(left, y_end), Vector2(right, y_end), border, 2.0)

		if index == selected_effect_index:
			ci.draw_rect(Rect2(left, top, area_w, bottom - top), SELECTION_COLOR, false, 2.0)


# --- 音符 ---

## 绘制所有可见音符
static func _draw_notes(ci: Control, geom: VisualGeometry, h: float,
		selected_index: int) -> void:
	var track_w: float = geom.track_width()
	var track_left: float = geom.track_left()
	var visible := geom.visible_time_range()
	var view_start := visible["start"] as int
	var view_end := visible["end"] as int
	var scroll := EditorState.scroll_time
	var px := EditorState.px_per_ms
	var judge_y := geom.judge_line_y()
	var notes := ChartData.notes

	for index in range(notes.size()):
		var note: Dictionary = notes[index]
		var head_time := note.get("time", 0) as int
		var note_type := note.get("type", "tap") as String
		var is_hold_note := note_type == ChartDefs.NOTE_TYPE_HOLD and note.has("duration")
		var tail_time := head_time
		if is_hold_note:
			tail_time += note.get("duration", 0) as int

		if tail_time < view_start or head_time > view_end:
			continue

		var column := note.get("column", 1) as int
		if column < 1 or column > ChartDefs.NUM_TRACKS:
			continue

		var y := judge_y - (float(head_time) - float(scroll)) * px
		var mid_x: float = track_left + (column - 1) * track_w + track_w / 2.0
		var color := ChartDefs.note_color(note_type)
		var selected := index == selected_index

		# 普通音符只看头部；长键只要头/尾任一可见，或整条跨越视口，就要绘制
		if is_hold_note:
			var tail_y := judge_y - (float(tail_time) - float(scroll)) * px
			if y < 0.0 and tail_y < 0.0:
				continue
			if y > h and tail_y > h:
				continue
			_draw_hold_note(ci, y, tail_y, h, mid_x, track_w, color, selected)
		else:
			if y < 0.0 or y > h:
				continue
			# 除长键外都是同一种矩形（heart 与 tap 同形状，只有配色不同）
			_draw_single_note(ci, mid_x, y, track_w, color, selected)


static func _draw_single_note(ci: Control, mid_x: float, y: float, track_w: float,
		color: Color, selected: bool) -> void:
	var note_w: float = maxf(track_w * 0.6, MIN_NOTE_WIDTH)
	var note_h: float = maxf(track_w * 0.2, MIN_NOTE_HEIGHT)
	var x0: float = mid_x - note_w / 2.0

	if selected:
		ci.draw_rect(Rect2(x0 - 2, y - note_h / 2.0 - 2, note_w + 4, note_h + 4),
			SELECTION_COLOR, false, 1.5)

	ci.draw_rect(Rect2(x0, y - note_h / 2.0, note_w, note_h), color, true)


static func _draw_hold_note(ci: Control, y: float, tail_y: float, view_h: float,
		mid_x: float, track_w: float, color: Color, selected: bool) -> void:
	var bar_top := maxf(tail_y, 0.0)
	var bar_h := maxf(y - bar_top, MIN_NOTE_HEIGHT)
	var bar_w: float = maxf(track_w * 0.4, MIN_NOTE_WIDTH)
	var x0: float = mid_x - bar_w / 2.0

	ci.draw_rect(Rect2(x0, bar_top, bar_w, bar_h), color, true)

	if y >= 0.0:
		var head_size: float = maxf(bar_w * 1.2, 10.0)
		ci.draw_rect(Rect2(mid_x - head_size / 2.0, y - 3, head_size, 6), Color.WHITE, true)

	if tail_y >= 0.0 and tail_y <= view_h:
		var tail_size: float = maxf(bar_w * 0.8, 8.0)
		ci.draw_rect(Rect2(mid_x - tail_size / 2.0, tail_y - 3, tail_size, 6),
			Color(1, 1, 1, 0.6), true)

	if selected:
		ci.draw_rect(Rect2(x0 - 1, bar_top - 4, bar_w + 2, bar_h + 8),
			SELECTION_COLOR, false, 1.5)


# --- 可变 BPM 标记 ---

## BPM 变化点：横跨轨道的橙色横线、边栏中的「BPM」文字，以及横线左上方的数值
static func _draw_bpm_points(ci: Control, geom: VisualGeometry, h: float,
		editing_bpm_index: int) -> void:
	var points := ChartData.timing_points
	if points.is_empty():
		return
	var left := geom.track_left()
	var right := geom.track_right()
	var font := ci.get_theme_default_font()
	for index in range(points.size()):
		var point: Dictionary = points[index]
		var time_ms := point.get("time", 0) as int
		var y := geom.time_to_y(float(time_ms))
		if y < 0.0 or y > h:
			continue

		ci.draw_line(Vector2(left, y), Vector2(right, y), BPM_LINE_COLOR, 2.0)

		var label_rect := geom.bpm_label_rect(y)
		var label_ascent := font.get_ascent(BPM_LABEL_FONT_SIZE)
		var label_descent := font.get_descent(BPM_LABEL_FONT_SIZE)
		var label_baseline := label_rect.position.y \
			+ (label_rect.size.y + label_ascent - label_descent) * 0.5
		ci.draw_string(font, Vector2(0.0, label_baseline), "BPM",
			HORIZONTAL_ALIGNMENT_CENTER, label_rect.size.x, BPM_LABEL_FONT_SIZE, BPM_TEXT_COLOR)

		if index == editing_bpm_index:
			continue
		var value_rect := geom.bpm_value_rect(y)
		var value_ascent := font.get_ascent(BPM_VALUE_FONT_SIZE)
		var value_descent := font.get_descent(BPM_VALUE_FONT_SIZE)
		var value_baseline := value_rect.position.y \
			+ (value_rect.size.y + value_ascent - value_descent) * 0.5
		ci.draw_string(font, Vector2(value_rect.position.x, value_baseline),
			ChartDefs.format_bpm(float(point.get("bpm", ChartData.bpm))),
			HORIZONTAL_ALIGNMENT_LEFT, value_rect.size.x, BPM_VALUE_FONT_SIZE, BPM_TEXT_COLOR)


# --- 判定线 ---

## 判定线（播放头水平线）
static func _draw_playhead(ci: Control, geom: VisualGeometry) -> void:
	var y := geom.judge_line_y()
	ci.draw_line(Vector2(geom.track_left(), y), Vector2(geom.track_right(), y),
		PLAYHEAD_COLOR, 2.0)

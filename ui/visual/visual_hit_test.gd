class_name VisualHitTest
extends RefCounted

## 轨道编辑区的命中检测：音符 / 长键尾 / 特效本体 / 特效边界。
##
## 从 visual.gd 拆出的只读查询，依赖 ChartData 与 VisualGeometry，便于单独测试，
## 也让交互代码只关心「命中之后做什么」。
## 命中顺序与绘制层级一致：音符优先于特效，后画的优先响应。

## 命中特效开始 / 结束边界线的像素半径（与长键尾部一致的手感）
const EFFECT_EDGE_HIT_RADIUS: float = 8.0
## 长键尾部把手的命中半径（像素）
const HOLD_TAIL_HIT_RADIUS: float = 8.0


## 从后往前搜索点击位置的音符（后绘制在上层，优先响应）
static func note_index_at(geom: VisualGeometry, pos: Vector2, track: int,
		notes: Array[Dictionary]) -> int:
	var track_w: float = geom.track_width()
	# 横向容差覆盖整条轨道；纵向按音符自身的绘制高度给（与 visual_renderer 的 note_h 一致）。
	# 纵向若也取半个轨道宽，轨道随窗口拉宽后容差会大到几百毫秒，同轨道的远处音符会被误命中。
	var hit_x: float = track_w * 0.5
	var hit_y: float = maxf(track_w * 0.2, VisualRenderer.MIN_NOTE_HEIGHT) * 0.5 + 4.0
	var mid_x: float = geom.track_left() + (track - 1) * track_w + track_w / 2.0

	for ni in range(notes.size() - 1, -1, -1):
		var note: Dictionary = notes[ni]
		if note.get("column", 1) as int != track:
			continue

		var nt := note.get("time", 0) as int
		var ny := geom.time_to_y(nt)

		if ChartDefs.is_hold(note):
			var dur := note.get("duration", 0) as int
			var end_y := geom.time_to_y(float(nt + dur))
			if pos.y >= end_y - 4 and pos.y <= ny + 4:
				if absf(pos.x - mid_x) < hit_x:
					return ni
		else:
			if absf(ny - pos.y) < hit_y and absf(pos.x - mid_x) < hit_x:
				return ni
	return -1


## 命中长键尾部把手，返回音符下标；未命中返回 -1
static func hold_tail_index_at(geom: VisualGeometry, pos: Vector2, track: int,
		notes: Array[Dictionary]) -> int:
	var track_w: float = geom.track_width()
	var mid_x: float = geom.track_left() + (track - 1) * track_w + track_w / 2.0
	if absf(pos.x - mid_x) > track_w * 0.5:
		return -1
	for ni in range(notes.size() - 1, -1, -1):
		var note: Dictionary = notes[ni]
		if note.get("column", 1) as int != track:
			continue
		if not ChartDefs.is_hold(note):
			continue
		var nt := note.get("time", 0) as int
		var dur := note.get("duration", 0) as int
		var end_y := geom.time_to_y(float(nt + dur))
		if absf(pos.y - end_y) < HOLD_TAIL_HIT_RADIUS:
			return ni
	return -1


## 特效命中：时间落在区间内即命中（特效区间横跨全部轨道，作为背景层）
static func effect_index_at(time_ms: int, effects: Array[Dictionary]) -> int:
	for ei in range(effects.size() - 1, -1, -1):
		var effect: Dictionary = effects[ei]
		var start := effect.get("time", 0) as int
		var end := ChartDefs.effect_end_time(effect)
		if time_ms >= start and time_ms <= end:
			return ei
	return -1


## 命中特效的开始 / 结束边界线；返回 { index, mode }，未命中返回空字典。
## mode 2 = 起始边，3 = 结束边。
## 两条边都够得着时取更近的那条；落在区间内部时命中半径按区间高度收缩，
## 这样缩得很短（甚至被拖成 1ms）的区间中间仍留得出拖本体平移的余地。
static func effect_edge_at(geom: VisualGeometry, pos: Vector2,
		effects: Array[Dictionary]) -> Dictionary:
	for ei in range(effects.size() - 1, -1, -1):
		var effect: Dictionary = effects[ei]
		var y_start := geom.time_to_y(float(effect.get("time", 0) as int))
		var y_end := geom.time_to_y(float(ChartDefs.effect_end_time(effect)))
		var radius := EFFECT_EDGE_HIT_RADIUS
		if pos.y <= maxf(y_start, y_end) and pos.y >= minf(y_start, y_end):
			radius = minf(EFFECT_EDGE_HIT_RADIUS, absf(y_start - y_end) * 0.35)

		var d_start := absf(pos.y - y_start)
		var d_end := absf(pos.y - y_end)
		if d_start <= radius and d_start <= d_end:
			return {"index": ei, "mode": 2}
		if d_end <= radius:
			return {"index": ei, "mode": 3}
	return {}


## 命中左侧边栏中的「BPM」文字，返回变化点下标；未命中返回 -1
static func bpm_label_index_at(geom: VisualGeometry, pos: Vector2,
		points: Array[Dictionary]) -> int:
	for i in range(points.size() - 1, -1, -1):
		var y := geom.time_to_y(float(points[i].get("time", 0) as int))
		if geom.bpm_label_rect(y).has_point(pos):
			return i
	return -1


## 命中横线上方的 BPM 数值文本，返回变化点下标；未命中返回 -1
static func bpm_value_index_at(geom: VisualGeometry, pos: Vector2,
		points: Array[Dictionary]) -> int:
	for i in range(points.size() - 1, -1, -1):
		var y := geom.time_to_y(float(points[i].get("time", 0) as int))
		if geom.bpm_value_rect(y).has_point(pos):
			return i
	return -1

extends VBoxContainer
class_name EditorVisual

# 轨道编辑区控制器：处理鼠标 / 键盘交互（选中、放置、拖拽、删除、滚动、缩放），
# 并在状态变化时请求重绘。
# 已拆分的部分：坐标换算 → visual_geometry.gd，绘制 → visual_renderer.gd。

## 平滑滚动收敛速率（1/s）：越大越跟手，越小越柔和
const SCROLL_SMOOTH_RATE: float = 14.0
## 判定滚动位置变化 / 平滑收尾的亚毫秒阈值
const SCROLL_EPSILON: float = 0.001

var playhead_time: int = 0
var selected_index: int = -1
var placement_type: String = ""
# --- BPM 变化点 ---
var bpm_placement: bool = false		# 处于「左键单击轨道设置 BPM 变化点」模式
var editing_bpm_index: int = -1		# 正在编辑数值的变化点下标（由主控制器通过 LineEdit 编辑）
# --- 特效放置 ---
var effect_placement: bool = false		# 处于「两次点击定区间」的放置模式
var selected_effect_index: int = -1
var _pending_effect_index: int = -1		# 正在放置的特效下标
var _effect_stage: int = 0				# 0 = 等待开始位置，1 = 等待结束位置
var _scroll_initialized: bool = false
var _prev_scroll_time: float = 0.0

var _drag_note_index: int = -1
var _drag_original_time: int = 0
var _drag_original_column: int = 0
var _drag_original_duration: int = 0
var _drag_mode: int = 0
# 特效拖拽：与长键同构 —— 拖边界改区间大小，拖本体整体平移
var _drag_effect_index: int = -1
var _drag_effect_mode: int = 0			# 1 = 整体移动，2 = 拖起始边界，3 = 拖结束边界
var _drag_effect_original_time: int = 0
var _drag_effect_original_duration: int = 0
var _drag_effect_grab_time: int = 0		# 按下时鼠标所在的时间（整体平移的相对基准）
var _geom: VisualGeometry

func _ready() -> void:
	_geom = VisualGeometry.new(self)
	EditorState.scroll_target_time = EditorState.scroll_time
	_prev_scroll_time = EditorState.scroll_time
	_scroll_initialized = true
	queue_redraw()
	set_process_input(true)
	set_process(true)

# 平滑滚动：唯一的平滑器，按帧率无关的指数收敛逼近目标（亚毫秒精度）
func _process(delta: float) -> void:
	if not _scroll_initialized:
		return

	# 外部（播放 / 缩放 / 重载 / 标尺）直接改了 scroll_time：同步目标，不做二次缓动
	if EditorState.scroll_time != _prev_scroll_time:
		EditorState.scroll_target_time = EditorState.scroll_time

	var diff := EditorState.scroll_target_time - EditorState.scroll_time
	if absf(diff) < SCROLL_EPSILON:
		EditorState.scroll_time = EditorState.scroll_target_time
	else:
		var t := 1.0 - exp(-SCROLL_SMOOTH_RATE * delta)
		EditorState.scroll_time = lerpf(EditorState.scroll_time,
			EditorState.scroll_target_time, t)
	EditorState.clamp_scroll()

	var changed := absf(EditorState.scroll_time - _prev_scroll_time) > SCROLL_EPSILON
	_prev_scroll_time = EditorState.scroll_time

	if changed:
		emit_signal("scroll_changed")
		queue_redraw()

# 坐标换算集中在 VisualGeometry，这里保留同名转发，让交互代码读起来更直接
func time_to_y(time_ms: float) -> float:
	return _geom.time_to_y(time_ms)

func y_to_time(y: float) -> int:
	return _geom.y_to_time(y)

func x_to_track(x: float) -> int:
	return _geom.x_to_track(x)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT \
				and (_drag_note_index >= 0 or _drag_effect_index >= 0):
			_end_drag()
			get_viewport().set_input_as_handled()
			return

	if not get_global_rect().has_point(get_global_mouse_position()):
		return

	if event is InputEventPanGesture:
		# 触控板平移：delta.y > 0 为向下滚（时间回退）
		EditorState.request_scroll_by_pixels(-event.delta.y * EditorState.PAN_STEP_PX)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and event.pressed:
		if not event.ctrl_pressed and not event.meta_pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP \
					or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				# 触摸板 / 精密滚轮的 factor 小于 1，按比例缩放步长才能连续滚动
				var factor: float = event.factor if event.factor > 0.0 else 1.0
				EditorState.request_scroll_by_pixels(
					direction * EditorState.WHEEL_STEP_PX * factor)
				get_viewport().set_input_as_handled()
				return

	if event is InputEventMouseButton:
		if event.ctrl_pressed or event.meta_pressed:
			var local_event := make_input_local(event) as InputEventMouseButton
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(local_event.position.y, 1.2)
				get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(local_event.position.y, 1.0 / 1.2)
				get_viewport().set_input_as_handled()

func _zoom_at(anchor_y: float, factor: float) -> void:
	var anchor_time := _geom.y_to_time_f(anchor_y)
	EditorState.set_zoom(EditorState.px_per_ms * factor)
	EditorState.set_scroll_time(
		anchor_time - (_geom.judge_line_y() - anchor_y) / EditorState.px_per_ms)
	_prev_scroll_time = EditorState.scroll_time
	queue_redraw()
	emit_signal("scroll_changed")

func _draw() -> void:
	VisualRenderer.draw_all(self, _geom, selected_index, selected_effect_index,
		editing_bpm_index)








func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var dragging := _drag_note_index >= 0 or _drag_effect_index >= 0
		if dragging and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_drag_update(event.position)
			get_viewport().set_input_as_handled()
		else:
			_update_cursor(event.position)
		return

	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_on_left_click(event.position,
					event.ctrl_pressed or event.meta_pressed, event.double_click)
			MOUSE_BUTTON_RIGHT:
				_on_right_click(event.position)

func _update_cursor(pos: Vector2) -> void:
	if bpm_placement:
		mouse_default_cursor_shape = CURSOR_CROSS
		return
	if effect_placement:
		mouse_default_cursor_shape = CURSOR_CROSS
		return
	if not placement_type.is_empty():
		mouse_default_cursor_shape = CURSOR_ARROW
		return
	if _hit_test_bpm_value(pos) >= 0 or _hit_test_bpm_label(pos) >= 0:
		mouse_default_cursor_shape = CURSOR_ARROW
		return
	# 顺序必须与 _on_left_click 的实际命中一致：长键尾 → 音符 → 特效边界 → 特效本体，
	# 否则光标会承诺一个按下后并不会发生的动作
	var track := x_to_track(pos.x)
	if _hit_test_hold_tail(pos, track) >= 0:
		mouse_default_cursor_shape = CURSOR_VSIZE	# 拖长键尾改时长
		return
	if _hit_test_note(pos, track) >= 0:
		mouse_default_cursor_shape = CURSOR_ARROW	# 音符优先于特效，按下去拖的是音符
		return
	if not _hit_test_effect_edge(pos).is_empty():
		mouse_default_cursor_shape = CURSOR_VSIZE	# 拖边界改区间端点
		return
	mouse_default_cursor_shape = CURSOR_MOVE if _hit_test_effect(y_to_time(pos.y)) >= 0 else CURSOR_ARROW

# 命中检测的实现集中在 VisualHitTest，这里只保留使用当前几何的快捷入口
func _hit_test_note(pos: Vector2, track: int) -> int:
	return VisualHitTest.note_index_at(_geom, pos, track, ChartData.notes)

func _hit_test_hold_tail(pos: Vector2, track: int) -> int:
	return VisualHitTest.hold_tail_index_at(_geom, pos, track, ChartData.notes)

func _hit_test_effect(time_ms: int) -> int:
	return VisualHitTest.effect_index_at(time_ms, ChartData.effects)

func _hit_test_effect_edge(pos: Vector2) -> Dictionary:
	return VisualHitTest.effect_edge_at(_geom, pos, ChartData.effects)

func _hit_test_bpm_label(pos: Vector2) -> int:
	return VisualHitTest.bpm_label_index_at(_geom, pos, ChartData.timing_points)

func _hit_test_bpm_value(pos: Vector2) -> int:
	return VisualHitTest.bpm_value_index_at(_geom, pos, ChartData.timing_points)

# 左键点击：BPM 标记 / 放置优先，其次特效放置 / 命中音符 / 特效，最后放置新音符或取消选择
func _on_left_click(pos: Vector2, force_place: bool, double_click: bool = false) -> void:
	var track := x_to_track(pos.x)
	var time_ms := y_to_time(pos.y)

	# 每次按下前先把两个拖拽通道清干净：窗口失焦等原因可能让上一次的 mouse-up 丢失，
	# 残留的下标会劫持这次拖拽（还会改写错的音符 / 特效）
	_drag_note_index = -1
	_drag_mode = 0
	_drag_effect_index = -1
	_drag_effect_mode = 0

	# BPM 数值文本：双击进入编辑，单击不穿透到下方轨道
	var bpm_value_idx := _hit_test_bpm_value(pos)
	if bpm_value_idx >= 0:
		if double_click:
			emit_signal("bpm_edit_requested", bpm_value_idx)
		return
	# 左侧「BPM」文字：单击不穿透，右键删除由 _on_right_click 处理
	if _hit_test_bpm_label(pos) >= 0:
		return

	if bpm_placement:
		if pos.x < _geom.track_left():
			return
		_place_bpm_point_at_time(time_ms)
		return

	if effect_placement:
		_apply_effect_placement_click(time_ms)
		return

	if placement_type.is_empty() and not force_place:
		var tail_idx := _hit_test_hold_tail(pos, track)
		if tail_idx >= 0:
			EditorState.push_undo_state()
			select_note(tail_idx)
			_drag_note_index = tail_idx
			_drag_mode = 2
			_drag_original_duration = ChartData.notes[tail_idx].get("duration", 0) as int
			return

		var hit_idx := _hit_test_note(pos, track)
		if hit_idx >= 0:
			EditorState.push_undo_state()
			select_note(hit_idx)
			_drag_note_index = hit_idx
			_drag_mode = 1
			_drag_original_time = ChartData.notes[hit_idx].get("time", 0) as int
			_drag_original_column = ChartData.notes[hit_idx].get("column", 1) as int
			return

		# 音符优先于特效：特效是铺满轨道区的色带，作为背景层响应
		var edge := _hit_test_effect_edge(pos)
		if not edge.is_empty():
			_begin_effect_drag(edge["index"] as int, edge["mode"] as int, time_ms)
			return

		var effect_idx := _hit_test_effect(time_ms)
		if effect_idx >= 0:
			_begin_effect_drag(effect_idx, 1, time_ms)
			return

		var had_effect := selected_effect_index >= 0
		selected_index = -1
		selected_effect_index = -1
		emit_signal("note_deselected")
		if had_effect:
			emit_signal("effect_deselected")
		queue_redraw()
		return

	place_note(track, time_ms)

func _snap_time(time_ms: int) -> int:
	return _geom.snap_time(time_ms)

## 在指定轨道与时间放置一个音符，返回是否真的放下了（同轨同刻已有音符则跳过）。
## 时间会先吸附到量化网格；`note_type` 留空表示用当前工具的类型 —— 鼠标点击走这条，
## 快捷键 d/f/j/k 会显式传 "tap"，这样在「选择」模式下也能直接放蓝键。
func place_note(track: int, time_ms: int, note_type: String = "") -> bool:
	var type := note_type if not note_type.is_empty() else placement_type
	if type.is_empty():
		return false

	time_ms = _snap_time(maxi(time_ms, 0))
	if _note_exists_at(track, time_ms):
		return false

	EditorState.push_undo_state()
	var idx := add_note(ChartDefs.make_note(type, time_ms, track))
	select_note(idx)
	emit_signal("note_placed", idx)
	return true

## 同一轨道同一时刻只允许一个音符
func _note_exists_at(track: int, time_ms: int) -> bool:
	for note in ChartData.notes:
		if int(note.get("time", 0)) == time_ms and int(note.get("column", 1)) == track:
			return true
	return false

# 右键点击：删除边栏 BPM 标记对应的变化点，否则删除音符（音符优先），再删除命中的特效
func _on_right_click(pos: Vector2) -> void:
	var bpm_idx := _hit_test_bpm_label(pos)
	if bpm_idx >= 0:
		_delete_timing_point(bpm_idx)
		return
	if _hit_test_bpm_value(pos) >= 0:
		return

	var track := x_to_track(pos.x)
	var hit_idx := _hit_test_note(pos, track)
	if hit_idx >= 0:
		_delete_note(hit_idx)
		return

	var effect_idx := _hit_test_effect(y_to_time(pos.y))
	if effect_idx >= 0:
		_delete_effect(effect_idx)

# Delete 键删除选中音符 / 选中特效
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_DELETE:
			if selected_index >= 0:
				_delete_note(selected_index)
				get_viewport().set_input_as_handled()
			elif selected_effect_index >= 0:
				_delete_effect(selected_effect_index)
				get_viewport().set_input_as_handled()

func _delete_note(index: int) -> void:
	if index < 0 or index >= ChartData.notes.size():
		return
	EditorState.push_undo_state()
	ChartData.notes.remove_at(index)

	# 删除后下标前移，选中 / 拖拽中的下标同步调整（否则会指到别的音符甚至越界）
	if selected_index == index:
		selected_index = -1
	elif selected_index > index:
		selected_index -= 1

	if _drag_note_index == index:
		_drag_note_index = -1
		_drag_mode = 0
	elif _drag_note_index > index:
		_drag_note_index -= 1

	emit_signal("note_deleted", index)
	queue_redraw()

# --- BPM 变化点 ---

## 进入 BPM 变化点放置模式（左键单击轨道放置，工具保持激活直到切换工具）
func begin_bpm_placement() -> void:
	cancel_effect_placement()
	bpm_placement = true
	mouse_default_cursor_shape = CURSOR_CROSS
	queue_redraw()


## 退出 BPM 变化点放置模式
func cancel_bpm_placement() -> void:
	if not bpm_placement:
		return
	bpm_placement = false
	mouse_default_cursor_shape = CURSOR_ARROW
	queue_redraw()


## 设置正在编辑数值的变化点下标（-1 表示没有）；绘制时隐藏该点的数值文本
func set_editing_bpm_index(index: int) -> void:
	editing_bpm_index = index
	queue_redraw()


## 指定时间处变化点数值框（横线左上方）的局部矩形
func bpm_value_rect_for_time(time_ms: int) -> Rect2:
	return _geom.bpm_value_rect(time_to_y(float(time_ms)))


## 在点击时间放置 BPM 变化点：吸附到分段量化网格，同一时间复用已有变化点
func _place_bpm_point_at_time(time_ms: int) -> void:
	var click_time := _snap_time(maxi(time_ms, 0))
	var index := _timing_point_index_at(click_time)
	var is_new := false
	if index < 0:
		EditorState.push_undo_state()
		ChartData.timing_points.append(
			ChartDefs.make_timing_point(click_time, ChartData.bpm))
		ChartDefs.sort_timing_points(ChartData.timing_points)
		index = _timing_point_index_at(click_time)
		is_new = true
	emit_signal("bpm_point_placed", index, is_new)
	queue_redraw()


func _timing_point_index_at(time_ms: int) -> int:
	for i in range(ChartData.timing_points.size()):
		if int(ChartData.timing_points[i].get("time", 0)) == time_ms:
			return i
	return -1


func _delete_timing_point(index: int) -> void:
	if index < 0 or index >= ChartData.timing_points.size():
		return
	EditorState.push_undo_state()
	ChartData.timing_points.remove_at(index)
	if editing_bpm_index == index:
		editing_bpm_index = -1
	elif editing_bpm_index > index:
		editing_bpm_index -= 1
	emit_signal("bpm_point_deleted", index)
	queue_redraw()


# --- 特效 ---

## 附加一个新特效并返回其下标（由主控制器在「添加特效」时调用）
func add_effect(effect: Dictionary) -> int:
	var idx := ChartData.effects.size()
	ChartData.effects.append(effect)
	queue_redraw()
	return idx

## 进入特效放置模式：先点击轨道区确定开始位置，再点击确定结束位置
func begin_effect_placement(index: int) -> void:
	if index < 0 or index >= ChartData.effects.size():
		return
	effect_placement = true
	_effect_stage = 0
	_pending_effect_index = index
	mouse_default_cursor_shape = CURSOR_CROSS
	select_effect(index)

## 退出特效放置模式（切换工具 / 分类时调用）；已创建的特效保留，可用撤销移除
func cancel_effect_placement() -> void:
	if not effect_placement:
		return
	effect_placement = false
	_effect_stage = 0
	_pending_effect_index = -1
	mouse_default_cursor_shape = CURSOR_ARROW
	queue_redraw()

## 放置模式下的点击：第一次定开始时间，第二次定结束时间
func _apply_effect_placement_click(time_ms: int) -> void:
	if _pending_effect_index < 0 or _pending_effect_index >= ChartData.effects.size():
		cancel_effect_placement()
		return

	var index := _pending_effect_index
	var effect: Dictionary = ChartData.effects[index]
	var click_time := _snap_time(maxi(time_ms, 0))
	EditorState.push_undo_state()

	if _effect_stage == 0:
		effect["time"] = click_time
		_effect_stage = 1
		emit_signal("effect_start_set", index)
	else:
		var start := effect.get("time", 0) as int
		effect["duration"] = maxi(click_time - start, ChartDefs.EFFECT_MIN_DURATION_MS)
		effect_placement = false
		_pending_effect_index = -1
		_effect_stage = 0
		mouse_default_cursor_shape = CURSOR_ARROW
		emit_signal("effect_end_set", index)
	queue_redraw()

func _delete_effect(index: int) -> void:
	if index < 0 or index >= ChartData.effects.size():
		return
	EditorState.push_undo_state()
	ChartData.effects.remove_at(index)

	# 删除后下标前移，选中 / 放置中的下标同步调整
	if selected_effect_index == index:
		selected_effect_index = -1
	elif selected_effect_index > index:
		selected_effect_index -= 1

	if _pending_effect_index == index:
		effect_placement = false
		_effect_stage = 0
		_pending_effect_index = -1
		mouse_default_cursor_shape = CURSOR_ARROW
	elif _pending_effect_index > index:
		_pending_effect_index -= 1

	if _drag_effect_index == index:
		_drag_effect_index = -1
		_drag_effect_mode = 0
	elif _drag_effect_index > index:
		_drag_effect_index -= 1

	emit_signal("effect_deleted", index)
	queue_redraw()

## 与长键同构：按下左键即压一次撤销点并进入拖拽，移动过程中实时改数据。
## grab_time 是按下时鼠标所在的时间，整体平移按它做相对位移（抓色带中间时区间不跳）
func _begin_effect_drag(index: int, mode: int, grab_time: int) -> void:
	if index < 0 or index >= ChartData.effects.size():
		return
	EditorState.push_undo_state()
	select_effect(index)
	_drag_effect_index = index
	_drag_effect_mode = mode
	_drag_effect_grab_time = grab_time
	_drag_effect_original_time = ChartData.effects[index].get("time", 0) as int
	_drag_effect_original_duration = ChartData.effects[index].get("duration", 0) as int

func _drag_update_effect(pos: Vector2) -> void:
	if _drag_effect_index < 0 or _drag_effect_index >= ChartData.effects.size():
		_drag_effect_index = -1
		_drag_effect_mode = 0
		return

	var effect: Dictionary = ChartData.effects[_drag_effect_index]
	var target := maxi(_snap_time(y_to_time(pos.y)), 0)

	match _drag_effect_mode:
		1:	# 整体平移：时长不变，跟随鼠标的相对位移
			var new_time := maxi(_drag_effect_original_time + target - _drag_effect_grab_time, 0)
			if effect.get("time", 0) != new_time:
				effect["time"] = new_time
				queue_redraw()
		2:	# 拖起始边：结束时间固定，区间反向伸缩
			var end_ms := _drag_effect_original_time + _drag_effect_original_duration
			var new_time := maxi(
				mini(target, end_ms - ChartDefs.EFFECT_MIN_DURATION_MS), 0)
			var new_duration := maxi(
				end_ms - new_time, ChartDefs.EFFECT_MIN_DURATION_MS)
			if effect.get("time", 0) != new_time or effect.get("duration", 0) != new_duration:
				effect["time"] = new_time
				effect["duration"] = new_duration
				queue_redraw()
		3:	# 拖结束边：开始时间固定
			var start_ms := effect.get("time", 0) as int
			var new_duration := maxi(target - start_ms, ChartDefs.EFFECT_MIN_DURATION_MS)
			if effect.get("duration", 0) != new_duration:
				effect["duration"] = new_duration
				queue_redraw()

func _end_effect_drag() -> void:
	var index := _drag_effect_index
	_drag_effect_index = -1
	_drag_effect_mode = 0

	if index < 0 or index >= ChartData.effects.size():
		return
	var effect: Dictionary = ChartData.effects[index]
	# 只是点了一下没有真的拖动时不产生额外通知
	if effect.get("time", 0) == _drag_effect_original_time \
			and effect.get("duration", 0) == _drag_effect_original_duration:
		return
	emit_signal("effect_adjusted", index)

func _drag_update(pos: Vector2) -> void:
	if _drag_effect_index >= 0:
		_drag_update_effect(pos)
		return

	var note: Dictionary = ChartData.notes[_drag_note_index]

	if _drag_mode == 1:
		var new_time := _snap_time(y_to_time(pos.y))
		new_time = maxi(new_time, 0)
		var new_column := x_to_track(pos.x)
		new_column = clampi(new_column, 1, ChartDefs.NUM_TRACKS)
		if note["time"] != new_time or note["column"] != new_column:
			note["time"] = new_time
			note["column"] = new_column
			queue_redraw()
	elif _drag_mode == 2:
		var note_time := note.get("time", 0) as int
		var tail_time := y_to_time(pos.y)
		tail_time = _snap_time(tail_time)
		var new_duration := maxi(tail_time - note_time, 1)
		if note.get("duration", 0) != new_duration:
			note["duration"] = new_duration
			queue_redraw()

func _end_drag() -> void:
	# 两个通道各自收尾，不用 early return 跳过另一个，避免残留下标带到下一次拖拽
	if _drag_effect_index >= 0:
		_end_effect_drag()

	if _drag_note_index < 0 or _drag_note_index >= ChartData.notes.size():
		_drag_note_index = -1
		_drag_mode = 0
		return
	var note: Dictionary = ChartData.notes[_drag_note_index]
	if _drag_mode == 1:
		var new_time := note.get("time", 0) as int
		var new_column := note.get("column", 1) as int
		if new_time != _drag_original_time or new_column != _drag_original_column:
			emit_signal("note_moved", _drag_note_index)
	elif _drag_mode == 2:
		if note.get("duration", 0) != _drag_original_duration:
			emit_signal("note_resized", _drag_note_index)
	_drag_note_index = -1
	_drag_mode = 0

signal note_selected(index: int, note: Dictionary)
signal note_deselected()
signal note_deleted(index: int)
signal note_placed(index: int)
signal scroll_changed()
signal note_moved(index: int)
signal note_resized(index: int)
signal effect_selected(index: int, effect: Dictionary)
signal effect_deselected()
signal effect_start_set(index: int)
signal effect_end_set(index: int)
signal effect_adjusted(index: int)
signal effect_deleted(index: int)
signal bpm_point_placed(index: int, is_new: bool)
signal bpm_edit_requested(index: int)
signal bpm_point_deleted(index: int)

func select_note(index: int) -> void:
	selected_index = index
	selected_effect_index = -1
	if index >= 0 and index < ChartData.notes.size():
		emit_signal("note_selected", index, ChartData.notes[index])
	queue_redraw()

func select_effect(index: int) -> void:
	selected_index = -1
	selected_effect_index = index
	if index >= 0 and index < ChartData.effects.size():
		emit_signal("effect_selected", index, ChartData.effects[index])
	queue_redraw()

func deselect() -> void:
	selected_index = -1
	selected_effect_index = -1
	_drag_note_index = -1
	_drag_mode = 0
	_drag_effect_index = -1
	_drag_effect_mode = 0
	emit_signal("note_deselected")
	queue_redraw()

func add_note(note: Dictionary) -> int:
	var idx := ChartData.notes.size()
	ChartData.notes.append(note)
	queue_redraw()
	return idx

func update_playhead(time_ms: int) -> void:
	playhead_time = time_ms

@tool
extends McpTestSuite

## ui/visual/visual_hit_test.gd 的命中检测测试（纯几何计算，不创建场景节点）。

const CONTROL_SIZE := Vector2(800, 400)


func suite_name() -> String:
	return "visual_hit_test"


func setup() -> void:
	ChartData.new_chart()
	EditorState.scroll_time = 0
	EditorState.px_per_ms = 0.3


func test_note_hit_uses_track_and_time_position() -> void:
	ChartData.notes.append(ChartDefs.make_note("tap", 500, 2))
	var geom := _make_geometry()
	# 判定线 y = 340，500ms 在 0.3px/ms 下为 y = 190；2 号轨中心 x = 312
	assert_eq(VisualHitTest.note_index_at(geom, Vector2(312, 190), 2, ChartData.notes), 0)
	assert_eq(VisualHitTest.note_index_at(geom, Vector2(312, 190), 1, ChartData.notes), -1)
	assert_eq(VisualHitTest.note_index_at(geom, Vector2(312, 260), 2, ChartData.notes), -1)


func test_hold_cover_hits_body_and_tail_hits_handle() -> void:
	var note := ChartDefs.make_note("hold", 500, 2)
	note["duration"] = 200
	ChartData.notes.append(note)
	var geom := _make_geometry()
	# 头 y=190，尾（700ms）y=130
	assert_eq(VisualHitTest.note_index_at(geom, Vector2(300, 160), 2, ChartData.notes), 0)
	assert_eq(VisualHitTest.hold_tail_index_at(geom, Vector2(300, 132), 2, ChartData.notes), 0)
	assert_eq(VisualHitTest.hold_tail_index_at(geom, Vector2(300, 190), 2, ChartData.notes), -1)


func test_effect_body_hit_is_inclusive_on_both_ends() -> void:
	ChartData.effects.append(ChartDefs.make_effect("change", 500, 200))
	var geom := _make_geometry()
	assert_eq(VisualHitTest.effect_index_at(600, ChartData.effects), 0)
	assert_eq(VisualHitTest.effect_index_at(500, ChartData.effects), 0, "开始边界算命中")
	assert_eq(VisualHitTest.effect_index_at(700, ChartData.effects), 0, "结束边界算命中")
	assert_eq(VisualHitTest.effect_index_at(701, ChartData.effects), -1)

	# 区间内但远离两条边时既不是起始边也不是结束边（留给整体平移）
	assert_eq(VisualHitTest.effect_edge_at(geom, Vector2(100, 190), ChartData.effects),
		{"index": 0, "mode": 2})
	assert_eq(VisualHitTest.effect_edge_at(geom, Vector2(100, 130), ChartData.effects),
		{"index": 0, "mode": 3})
	assert_true(VisualHitTest.effect_edge_at(geom, Vector2(100, 160), ChartData.effects).is_empty())


func test_latest_note_wins_when_overlapping() -> void:
	ChartData.notes.append(ChartDefs.make_note("tap", 500, 2))
	ChartData.notes.append(ChartDefs.make_note("drag", 500, 2))
	var geom := _make_geometry()
	assert_eq(VisualHitTest.note_index_at(geom, Vector2(312, 190), 2, ChartData.notes), 1,
		"后绘制的音符在上层，命中时优先")


func test_bpm_label_and_value_hit_areas() -> void:
	ChartData.timing_points.append(ChartDefs.make_timing_point(500, 120.0))
	var geom := _make_geometry()
	# 500ms → y = 190；边栏 BPM 文字与横线左上方数值框各自命中
	assert_eq(VisualHitTest.bpm_label_index_at(geom, Vector2(20, 190), ChartData.timing_points), 0)
	assert_eq(VisualHitTest.bpm_value_index_at(geom, Vector2(70, 176), ChartData.timing_points), 0)
	assert_eq(VisualHitTest.bpm_label_index_at(geom, Vector2(70, 176), ChartData.timing_points), -1)
	assert_eq(VisualHitTest.bpm_value_index_at(geom, Vector2(20, 190), ChartData.timing_points), -1)
	assert_eq(VisualHitTest.bpm_label_index_at(geom, Vector2(20, 300), ChartData.timing_points), -1)


func _make_geometry() -> VisualGeometry:
	var control := Control.new()
	control.size = CONTROL_SIZE
	track(control)
	return VisualGeometry.new(control)

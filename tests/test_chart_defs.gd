@tool
extends McpTestSuite

## core/chart_defs.gd 纯函数测试：不依赖场景树，可在编辑器内直接运行。

func suite_name() -> String:
	return "chart_defs"


# --- 拍点与量化 ---

func test_beat_ms_uses_bpm() -> void:
	assert_eq(ChartDefs.beat_ms(60.0), 1000.0, "60 BPM 应为 1000ms/拍")
	assert_eq(ChartDefs.beat_ms(120.0), 500.0, "120 BPM 应为 500ms/拍")


func test_beat_ms_falls_back_on_invalid_bpm() -> void:
	assert_eq(ChartDefs.beat_ms(0.0), ChartDefs.beat_ms(ChartDefs.DEFAULT_BPM))
	assert_eq(ChartDefs.beat_ms(-10.0), ChartDefs.beat_ms(ChartDefs.DEFAULT_BPM))
	assert_eq(ChartDefs.sanitize_bpm("abc"), ChartDefs.DEFAULT_BPM)


func test_beat_ms_supports_decimal_bpm() -> void:
	# 62.5 BPM → 960ms/拍，1/4 量化每格 240ms
	assert_eq(ChartDefs.beat_ms(62.5), 960.0)
	assert_eq(ChartDefs.snap_ms(62.5, 4), 240.0)
	assert_eq(ChartDefs.snap_time(250, 62.5, 4), 240)


func test_snap_time_rounds_to_quantized_grid() -> void:
	# 120 BPM + 1/4 量化 → 每格 125ms
	assert_eq(ChartDefs.snap_time(70, 120.0, 4), 125, "70ms 更靠近 125ms 网格")
	assert_eq(ChartDefs.snap_time(60, 120.0, 4), 0, "60ms 更靠近 0ms 网格")
	assert_eq(ChartDefs.snap_time(190, 120.0, 4), 250)
	assert_eq(ChartDefs.snap_time(0, 120.0, 4), 0)


func test_snap_ms_scales_with_denominator() -> void:
	assert_eq(ChartDefs.snap_ms(120.0, 4), 125.0)
	assert_eq(ChartDefs.snap_ms(120.0, 8), 62.5)


# --- 可变 BPM（TimingPoints）---

func test_make_timing_point_clamps_time_and_sanitizes_bpm() -> void:
	var point := ChartDefs.make_timing_point(-5, 128.5)
	assert_eq(point["time"], 0)
	assert_eq(point["bpm"], 128.5)
	assert_eq(ChartDefs.make_timing_point(100, -1.0)["bpm"], ChartDefs.DEFAULT_BPM)


func test_normalize_timing_points_sorts_dedupes_and_skips_bad_items() -> void:
	var points := ChartDefs.normalize_timing_points([
		{"time": 2000, "bpm": 150},
		{"time": 1000, "bpm": 120},
		{"time": 2000, "bpm": 160},
		{"time": -50, "bpm": 90},
		{"time": "bad", "bpm": 100},
		{"time": 3000, "bpm": 0},
		"not a dict",
	])
	assert_eq(points.size(), 3)
	assert_eq(points[0]["time"], 0)
	assert_eq(points[1]["time"], 1000)
	assert_eq(points[1]["bpm"], 120.0)
	assert_eq(points[2]["time"], 2000)
	assert_eq(points[2]["bpm"], 160.0, "同一时间保留后出现的那个")


func test_bpm_at_uses_last_timing_point_not_after_time() -> void:
	var points: Array[Dictionary] = [
		ChartDefs.make_timing_point(1000, 120.0),
		ChartDefs.make_timing_point(2000, 180.0),
	]
	assert_eq(ChartDefs.bpm_at(points, 999, 80.0), 80.0)
	assert_eq(ChartDefs.bpm_at(points, 1000, 80.0), 120.0, "变化点时刻即生效")
	assert_eq(ChartDefs.bpm_at(points, 1999, 80.0), 120.0)
	assert_eq(ChartDefs.bpm_at(points, 2500, 80.0), 180.0)


func test_snap_with_timing_points_keeps_beat_phase_across_changes() -> void:
	# 前段 120 BPM（一拍 500ms）；1000ms 恰为第 2 拍，60 BPM 段从这里继续拍位
	var points: Array[Dictionary] = [ChartDefs.make_timing_point(1000, 60.0)]
	assert_eq(ChartDefs.snap_time_with_timing_points(190, 120.0, points, 4), 250)
	assert_eq(ChartDefs.snap_time_with_timing_points(1120, 120.0, points, 4), 1000)
	assert_eq(ChartDefs.snap_time_with_timing_points(1380, 120.0, points, 4), 1500)

	# 变化点不在拍线上（1100ms = 第 2.2 拍）：新段仍沿用连续拍位，
	# 1100ms 吸附到第 2.25 拍（1150ms），而不是把变化点自身当成网格
	var off_beat: Array[Dictionary] = [ChartDefs.make_timing_point(1100, 60.0)]
	assert_eq(ChartDefs.snap_time_with_timing_points(1100, 120.0, off_beat, 4), 1150,
		"变化点不重置拍位，网格线不会被吸附到变化点")
	assert_eq(ChartDefs.snap_time_with_timing_points(1130, 120.0, off_beat, 4), 1150)
	assert_eq(ChartDefs.snap_time_with_timing_points(1000, 120.0, off_beat, 4), 1000)


func test_beat_position_and_time_round_trip_across_changes() -> void:
	var points: Array[Dictionary] = [ChartDefs.make_timing_point(3000, 60.0)]
	# 前段 120 BPM：3000ms = 第 6 拍；之后 60 BPM（一拍 1000ms）
	assert_eq(ChartDefs.beat_position_at(points, 120.0, 0.0), 0.0)
	assert_eq(ChartDefs.beat_position_at(points, 120.0, 1000.0), 2.0)
	assert_eq(ChartDefs.beat_position_at(points, 120.0, 3000.0), 6.0)
	assert_eq(ChartDefs.beat_position_at(points, 120.0, 4000.0), 7.0)
	assert_eq(ChartDefs.time_at_beat_position(points, 120.0, 2.0), 1000.0)
	assert_eq(ChartDefs.time_at_beat_position(points, 120.0, 6.0), 3000.0)
	assert_eq(ChartDefs.time_at_beat_position(points, 120.0, 8.0), 5000.0,
		"第 8 拍（第 3 小节线）在变化点之后按新拍速推算，不落在 3000ms 变化点上")


func test_bar_lines_do_not_snap_to_bpm_change() -> void:
	# 120 BPM 下小节线在 0 / 2000ms（拍位 0 / 4）；3000ms 切到 60 BPM 后
	# 下一根小节线仍是连续拍位 8（5000ms），不会被吸附到 3000ms 的变化点
	var points: Array[Dictionary] = [ChartDefs.make_timing_point(3000, 60.0)]
	assert_eq(ChartDefs.time_at_beat_position(points, 120.0, 4.0), 2000.0)
	assert_eq(ChartDefs.time_at_beat_position(points, 120.0, 8.0), 5000.0)

	# 变化点恰好落在小节线上时，小节线仍在原位
	var on_bar: Array[Dictionary] = [ChartDefs.make_timing_point(4000, 60.0)]
	assert_eq(ChartDefs.time_at_beat_position(on_bar, 120.0, 8.0), 4000.0)


func test_timing_segments_split_ranges_left_closed_right_open() -> void:
	var points: Array[Dictionary] = [
		ChartDefs.make_timing_point(1000, 60.0),
		ChartDefs.make_timing_point(3000, 120.0),
	]
	var segments := ChartDefs.timing_segments(points, 80.0)
	assert_eq(segments.size(), 3)
	assert_eq(segments[0]["start"], 0)
	assert_eq(segments[0]["end"], 1000)
	assert_eq(segments[0]["bpm"], 80.0)
	assert_eq(segments[0]["beat_start"], 0.0)
	assert_eq(segments[1]["start"], 1000)
	assert_eq(segments[1]["end"], 3000)
	assert_eq(segments[1]["anchor"], 1000)
	assert_eq(segments[2]["start"], 3000)
	assert_eq(segments[2]["bpm"], 120.0)


func test_timing_segments_carry_continuous_beat_start() -> void:
	# 80 BPM 一拍 750ms；1000ms 处拍位 1000/750，随后 60 BPM（一拍 1000ms）；
	# 3000ms 处拍位再累计 2000/1000
	var points: Array[Dictionary] = [
		ChartDefs.make_timing_point(1000, 60.0),
		ChartDefs.make_timing_point(3000, 120.0),
	]
	var segments := ChartDefs.timing_segments(points, 80.0)
	assert_eq(segments[0]["beat_ms"], 750.0)
	assert_true(absf(float(segments[1]["beat_start"]) - 1000.0 / 750.0) < 0.000001,
		"第二段起点拍位由前一段累计得到")
	assert_eq(segments[1]["beat_ms"], 1000.0)
	assert_true(absf(float(segments[2]["beat_start"]) - (1000.0 / 750.0 + 2.0)) < 0.000001,
		"第三段继续累计拍位，而不是在变化点归零")
	assert_eq(segments[2]["beat_ms"], 500.0)


func test_timing_segments_change_at_zero_keeps_zero_phase() -> void:
	var points: Array[Dictionary] = [ChartDefs.make_timing_point(0, 60.0)]
	var segments := ChartDefs.timing_segments(points, 120.0)
	assert_eq(segments.size(), 2)
	assert_eq(segments[0]["end"], 0)
	assert_eq(segments[1]["beat_start"], 0.0)
	assert_eq(segments[1]["beat_ms"], 1000.0)


func test_format_bpm_always_has_two_decimals() -> void:
	assert_eq(ChartDefs.format_bpm(80.0), "80.00")
	assert_eq(ChartDefs.format_bpm(128.5), "128.50")


func test_quantize_index_mapping_round_trips() -> void:
	for denominator in ChartDefs.QUANTIZE_DENOMINATORS:
		var index := ChartDefs.quantize_index_for(denominator)
		assert_eq(ChartDefs.quantize_denominator_at(index), denominator)


func test_quantize_lookup_falls_back_on_unknown_values() -> void:
	assert_eq(
		ChartDefs.quantize_denominator_at(999),
		ChartDefs.DEFAULT_QUANTIZE_DENOMINATOR,
		"越界索引应回落到默认量化"
	)
	assert_eq(
		ChartDefs.quantize_index_for(3),
		ChartDefs.quantize_index_for(ChartDefs.DEFAULT_QUANTIZE_DENOMINATOR),
		"非法分母应回落到默认量化的索引"
	)


# --- 音符 ---

func test_note_end_time_handles_hold() -> void:
	assert_eq(ChartDefs.note_end_time({"type": "tap", "time": 500}), 500)
	assert_eq(ChartDefs.note_end_time({"type": "hold", "time": 500, "duration": 250}), 750)


func test_is_hold_requires_duration() -> void:
	assert_true(ChartDefs.is_hold({"type": "hold", "duration": 100}))
	assert_false(ChartDefs.is_hold({"type": "hold"}), "缺少 duration 时不视为长键")


func test_make_note_adds_type_specific_fields() -> void:
	var tap := ChartDefs.make_note("tap", 100, 2)
	assert_eq(tap["type"], "tap")
	assert_eq(tap["time"], 100)
	assert_eq(tap["column"], 2)
	assert_false(tap.has("duration"))

	var hold := ChartDefs.make_note("hold", 100, 2)
	assert_eq(hold["duration"], ChartDefs.HOLD_DEFAULT_DURATION_MS)

	var heart := ChartDefs.make_note("heart", 100, 2)
	assert_false(heart.has("map"), "心键不再携带 map 字段")


func test_make_note_defaults_to_tap_for_unknown_type() -> void:
	assert_eq(ChartDefs.make_note("", 0, 1)["type"], "tap")
	assert_eq(ChartDefs.make_note("bogus", 0, 1)["type"], "bogus", "未知类型按原样保留")


func test_note_type_index_and_at_round_trip() -> void:
	for i in range(ChartDefs.NOTE_TYPES.size()):
		assert_eq(ChartDefs.note_type_index(ChartDefs.note_type_at(i)), i)
	assert_eq(ChartDefs.note_type_index("bogus"), 0, "未知类型回退到 tap")
	assert_eq(ChartDefs.note_type_at(999), ChartDefs.NOTE_TYPES[0], "越界索引回退到 tap")


func test_normalize_note_fields_keeps_only_type_specific_fields() -> void:
	var hold := {"type": "hold", "time": 0, "column": 1}
	ChartDefs.normalize_note_fields(hold)
	assert_eq(hold["duration"], ChartDefs.HOLD_DEFAULT_DURATION_MS, "长键补上默认时长")

	var tap := {"type": "tap", "time": 0, "column": 1, "duration": 999}
	ChartDefs.normalize_note_fields(tap)
	assert_false(tap.has("duration"), "非长键不应保留 duration")

	var heart := {"type": "heart", "time": 0, "column": 1, "map": [4, 2, 3, 1]}
	ChartDefs.normalize_note_fields(heart)
	assert_true(ChartDefs.is_heart(heart), "is_heart 应按类型判定，与是否携带附加字段无关")
	assert_false(heart.has("map"), "心键不携带任何附加字段，旧的 map 会被清掉")


func test_tool_note_type_maps_index_zero_to_select_mode() -> void:
	assert_eq(ChartDefs.tool_note_type(0), "", "索引 0 是选择模式")
	assert_eq(ChartDefs.tool_note_type(1), "tap")
	assert_eq(ChartDefs.tool_note_type(ChartDefs.NOTE_TYPES.size()), "heart", "最后一个索引应指向 heart")
	assert_eq(ChartDefs.tool_note_type(999), "", "越界索引返回空串")


func test_note_color_is_stable_and_distinct() -> void:
	assert_eq(ChartDefs.note_color("tap"), ChartDefs.note_color("tap"))
	assert_ne(ChartDefs.note_color("tap"), ChartDefs.note_color("hold"))
	assert_eq(ChartDefs.note_color("unknown"), Color(0.7, 0.7, 0.7), "未知类型使用中性色")


func test_heart_color_is_the_dark_red() -> void:
	assert_eq(ChartDefs.note_color("heart"), Color8(0x70, 0x0F, 0x0F), "心键配色为 #700f0f")
	assert_ne(ChartDefs.note_color("heart"), ChartDefs.note_color("tap"), "与蓝键同形状但不同色")


# --- 到达判定线 ---

func test_note_hits_use_half_open_window() -> void:
	var notes: Array[Dictionary] = [
		{"type": "tap", "time": 100, "column": 1},
		{"type": "tap", "time": 200, "column": 2},
		{"type": "tap", "time": 300, "column": 3},
	]
	assert_eq(ChartDefs.note_hits_in_range(notes, 100, 200), 1, "区间起点自身不算到达")
	assert_eq(ChartDefs.note_hits_in_range(notes, 0, 100), 1, "起点之后的第一个音符算到达")
	assert_eq(ChartDefs.note_hits_in_range(notes, 100, 300), 2, "区间终点算到达")
	assert_eq(ChartDefs.note_hits_in_range(notes, 0, 1000), 3, "一帧跨过多个音符时全部计入")
	assert_eq(ChartDefs.note_hits_in_range(notes, 300, 400), 0)
	assert_eq(ChartDefs.note_hits_in_range(notes, 200, 200), 0, "零宽区间没有到达")
	assert_eq(ChartDefs.note_hits_in_range(notes, 300, 200), 0, "时间倒退不触发")


func test_note_hits_count_hold_head_only() -> void:
	var notes: Array[Dictionary] = [
		{"type": "hold", "time": 100, "column": 1, "duration": 500},
	]
	assert_eq(ChartDefs.note_hits_in_range(notes, 0, 100), 1, "长键头部过线即触发")
	assert_eq(ChartDefs.note_hits_in_range(notes, 100, 600), 0, "尾部结束时间不触发")


# --- 资产路径 ---

func test_asset_path_is_written_relative_to_chart() -> void:
	var chart := "D:/charts/song/song.lp"
	assert_eq(ChartDefs.to_relative_asset_path("D:/charts/song/audio.wav", chart), "audio.wav",
		"同目录下只留文件名")
	assert_eq(ChartDefs.to_relative_asset_path("D:/charts/song/sfx/a.wav", chart), "sfx/a.wav")
	assert_eq(ChartDefs.to_relative_asset_path("D:/charts/a.wav", chart), "../a.wav")
	assert_eq(ChartDefs.to_relative_asset_path("D:/x/y/a.wav", chart), "../../x/y/a.wav")
	assert_eq(ChartDefs.to_relative_asset_path("D:/charts/song2/a.wav", chart), "../song2/a.wav",
		"同名前缀的兄弟目录不能被当成同一层")


func test_asset_path_relative_keeps_foreign_paths_intact() -> void:
	assert_eq(ChartDefs.to_relative_asset_path("", "D:/c/song.lp"), "", "空串保持空")
	assert_eq(ChartDefs.to_relative_asset_path("audio.wav", "D:/c/song.lp"), "audio.wav",
		"本来就相对的不动它")
	assert_eq(ChartDefs.to_relative_asset_path("res://audio/note.wav", "D:/c/song.lp"),
		"res://audio/note.wav", "res:// 本身可移植，不参与相对化")
	assert_eq(ChartDefs.to_relative_asset_path("D:/a.wav", ""), "D:/a.wav", "没有谱面路径可比对")
	assert_eq(ChartDefs.to_relative_asset_path("C:/a.wav", "D:/c/song.lp"), "C:/a.wav",
		"跨盘符不存在相对路径")


func test_asset_path_absolute_resolves_against_chart() -> void:
	var chart := "D:/charts/song.lp"
	assert_eq(ChartDefs.to_absolute_asset_path("audio.wav", chart), "D:/charts/audio.wav")
	assert_eq(ChartDefs.to_absolute_asset_path("sfx/a.wav", chart), "D:/charts/sfx/a.wav")
	assert_eq(ChartDefs.to_absolute_asset_path("../a.wav", chart), "D:/a.wav", "上跳要消掉")
	assert_eq(ChartDefs.to_absolute_asset_path("D:/old/a.wav", chart), "D:/old/a.wav",
		"旧谱面存的绝对路径原样可用")
	assert_eq(ChartDefs.to_absolute_asset_path("res://audio/note.wav", chart),
		"res://audio/note.wav")
	assert_eq(ChartDefs.to_absolute_asset_path("audio.wav", ""), "audio.wav", "没有谱面路径时不猜")
	assert_eq(ChartDefs.to_absolute_asset_path("D:\\charts\\song\\audio.wav", chart),
		"D:\\charts\\song\\audio.wav", "反斜杠的绝对路径也要认出来")


func test_asset_path_round_trip_survives_normalization() -> void:
	var chart := "D:/charts/song/song.lp"
	var asset := "D:/charts/song/sfx/drum.wav"
	assert_eq(
		ChartDefs.to_absolute_asset_path(ChartDefs.to_relative_asset_path(asset, chart), chart),
		asset, "相对化再还原应回到原路径")


# --- 特效 ---

func test_effect_end_time_adds_duration() -> void:
	assert_eq(ChartDefs.effect_end_time({"type": "change", "time": 5000, "duration": 2000}), 7000)
	assert_eq(ChartDefs.effect_end_time({"type": "change", "time": 5000}), 5000, "缺少 duration 时等于开始时间")


func test_effect_type_lookup_falls_back_to_first() -> void:
	assert_eq(ChartDefs.effect_type_index("change"), 0)
	assert_eq(ChartDefs.effect_type_index("bogus"), 0, "未知类型回落到第一个")
	assert_eq(ChartDefs.effect_type_at(0), "change")
	assert_eq(ChartDefs.effect_type_at(99), "change", "越界索引回落到第一个")


func test_make_effect_matches_export_format() -> void:
	var effect := ChartDefs.make_effect("change", 5000, 2000)
	assert_eq(effect["type"], "change")
	assert_eq(effect["time"], 5000)
	assert_eq(effect["duration"], 2000)
	assert_eq(effect["changed"], ChartDefs.EFFECT_DEFAULT_CHANGED)
	assert_eq((effect["changed"] as Array).size(), ChartDefs.EFFECT_CHANGED_SIZE)


func test_make_effect_rejects_invalid_input() -> void:
	var effect := ChartDefs.make_effect("", 100, 0)
	assert_eq(effect["type"], ChartDefs.EFFECT_TYPE_CHANGE, "空类型回落到 change")
	assert_eq(effect["duration"], ChartDefs.EFFECT_MIN_DURATION_MS, "时长不短于下限")


func test_normalize_changed_fixes_size_and_range() -> void:
	var kept := ChartDefs.normalize_changed([2, 3, 4, 1])
	assert_eq(kept.size(), ChartDefs.EFFECT_CHANGED_SIZE)
	assert_eq(kept[0], 2)
	assert_eq(kept[3], 1, "合法列表原样保留")

	var fixed := ChartDefs.normalize_changed([9, 0, 2])
	assert_eq(fixed.size(), ChartDefs.EFFECT_CHANGED_SIZE, "过短的列表补足到 4 项")
	assert_eq(fixed[0], 4, "超过上限取上限")
	assert_eq(fixed[1], 1, "低于下限取下限")
	assert_eq(fixed[2], 2)
	assert_eq(fixed[3], 4, "缺失位取默认值")


func test_effect_type_heart_sits_after_change() -> void:
	assert_eq(ChartDefs.effect_type_index(ChartDefs.EFFECT_TYPE_HEART), 1,
		"索引与属性面板下拉的选项顺序一致")
	assert_eq(ChartDefs.effect_type_at(1), ChartDefs.EFFECT_TYPE_HEART)


func test_make_effect_heart_shares_fields_with_change() -> void:
	var effect := ChartDefs.make_effect(ChartDefs.EFFECT_TYPE_HEART, 500, 200)
	assert_eq(effect["type"], "heart")
	assert_eq(effect["time"], 500)
	assert_eq(effect["duration"], 200)
	assert_eq(effect["changed"], ChartDefs.EFFECT_DEFAULT_CHANGED, "heart 与 change 参数集合相同")


func test_effect_color_differs_per_type() -> void:
	assert_ne(ChartDefs.effect_color(ChartDefs.EFFECT_TYPE_HEART),
		ChartDefs.effect_color(ChartDefs.EFFECT_TYPE_CHANGE), "两类特效在轨道区要能分辨")
	assert_eq(ChartDefs.effect_color("bogus"), ChartDefs.EFFECT_COLOR, "未知类型用默认色")


func test_difficulty_index_falls_back_to_first() -> void:
	assert_eq(ChartDefs.difficulty_index("EZ"), 0)
	assert_eq(ChartDefs.difficulty_index("HD"), 2)
	assert_eq(ChartDefs.difficulty_index("???"), 0)


# --- 导出校验 ---

func test_missing_export_fields_lists_every_gap() -> void:
	var missing := ChartDefs.missing_export_fields({
		"title": "Untitled",
		"audio_path": "",
		"jacket_path": "",
	})
	assert_eq(missing.size(), 3, "标题 / 音频 / 曲绘 都应报告")


func test_missing_export_fields_empty_when_complete() -> void:
	var missing := ChartDefs.missing_export_fields({
		"title": "Song",
		"audio_path": "res://song.wav",
		"jacket_path": "res://cover.png",
	})
	assert_true(missing.is_empty())

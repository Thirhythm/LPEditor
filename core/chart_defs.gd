@tool
class_name ChartDefs
extends RefCounted

## 谱面与轨道的「纯定义」层：常量 + 无副作用的换算函数。
##
## 这里不持有任何状态，也不引用场景树，因此 core / audio / ui 各层都可以安全复用，
## 避免轨道数、配色、量化表、拍点换算在多个控件里各写一份。

# --- 轨道 ---
const NUM_TRACKS: int = 4
const TRACK_COLORS: Array[Color] = [
	Color(0.25, 0.40, 0.70),
	Color(0.70, 0.45, 0.20),
	Color(0.25, 0.65, 0.40),
	Color(0.70, 0.25, 0.45),
]

# --- 音符 ---
const NOTE_TYPES: Array[String] = ["tap", "drag", "release", "hold", "heart"]
const NOTE_TYPE_LABELS: Array[String] = ["Tap", "Drag", "Release", "Hold", "Heart"]
const NOTE_TYPE_TAP: String = "tap"
const NOTE_TYPE_HOLD: String = "hold"
const NOTE_TYPE_HEART: String = "heart"
const HOLD_DEFAULT_DURATION_MS: int = 500
## 已废弃的心键字段名：旧谱面里的 `map` 会在载入与类型归一化时被清掉
const NOTE_LEGACY_MAP_FIELD: String = "map"

# --- 特效 ---
## 可用的特效种类；顺序与属性面板下拉的选项顺序一致。
## 新增种类时同步补上 `EFFECT_TYPE_*` 常量、`effect_color()` 的配色与下拉里的选项文本；
## 各类型的参数集合相同（time / duration / changed），所以 make_effect() 无需按类型分支。
const EFFECT_TYPES: Array[String] = ["change", "heart"]
const EFFECT_TYPE_CHANGE: String = "change"
const EFFECT_TYPE_HEART: String = "heart"
## changed 列表长度固定为轨道数，每项是 1..NUM_TRACKS 的目标轨
const EFFECT_CHANGED_SIZE: int = NUM_TRACKS
const EFFECT_DEFAULT_CHANGED: Array[int] = [1, 2, 3, 4]
const EFFECT_DEFAULT_DURATION_MS: int = 1000
const EFFECT_MIN_DURATION_MS: int = 1
## 轨道区标记特效区间的默认颜色（未知类型回落到这个）
const EFFECT_COLOR: Color = Color(0.62, 0.40, 0.95)

# --- 可变 BPM（TimingPoints）---
## TimingPoints 单项格式：{ "time": 毫秒, "bpm": 值 }
const MAX_TIMING_POINT_TIME_MS: int = 999999999


## 新建一个 BPM 变化点（时间钳制到非负，BPM 非法时回落到默认值）
static func make_timing_point(time_ms: int, bpm: float) -> Dictionary:
	return {
		"time": clampi(time_ms, 0, MAX_TIMING_POINT_TIME_MS),
		"bpm": sanitize_bpm(bpm),
	}


## 整理从谱面读入的 TimingPoints：丢弃非字典 / 非数字 / 非正 BPM 项，
## 按时间升序排列，同一时间保留后出现的那个。
static func normalize_timing_points(raw: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not (raw is Array):
		return result
	for item in raw:
		if not (item is Dictionary):
			continue
		var raw_time = item.get("time")
		var raw_bpm = item.get("bpm")
		if not (raw_time is int or raw_time is float):
			continue
		if not (raw_bpm is int or raw_bpm is float):
			continue
		var bpm_value := float(raw_bpm)
		if bpm_value <= 0.0:
			continue
		var point := {
			"time": sanitize_int(raw_time, 0, 0, MAX_TIMING_POINT_TIME_MS),
			"bpm": bpm_value,
		}
		var existing_index := -1
		for i in range(result.size()):
			if int(result[i].get("time", 0)) == int(point["time"]):
				existing_index = i
				break
		if existing_index >= 0:
			result[existing_index] = point
		else:
			result.append(point)
	sort_timing_points(result)
	return result


## 按时间升序排列（原地排序）
static func sort_timing_points(points: Array[Dictionary]) -> void:
	points.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("time", 0)) < int(b.get("time", 0)))


## time_ms 所在的 BPM 段：{ "time": 段起点, "bpm": 生效 BPM }。
## 段起点是时间不晚于 time_ms 的最后一个变化点；没有变化点时为 0（全局 BPM）。
static func timing_segment_at(points: Array[Dictionary], time_ms: int,
		base_bpm: float) -> Dictionary:
	var anchor := 0
	var bpm := sanitize_bpm(base_bpm)
	for point in points:
		var point_time := int(point.get("time", 0))
		if point_time <= time_ms and point_time >= anchor:
			anchor = point_time
			bpm = sanitize_bpm(point.get("bpm", bpm))
	return {"time": anchor, "bpm": bpm}


## time_ms 时刻生效的 BPM（没有变化点时为全局 BPM）
static func bpm_at(points: Array[Dictionary], time_ms: int, base_bpm: float) -> float:
	return float(timing_segment_at(points, time_ms, base_bpm)["bpm"])


## 连续拍位：以四分音符为一拍，时间 0 为第 0 拍；BPM 变化只改变拍速，不重置拍位。
## 即变化点处的拍位按前一段累计下来，网格线 / 小节线不会因为新增变化点而被吸附过去。
static func beat_position_at(points: Array[Dictionary], base_bpm: float,
		time_ms: float) -> float:
	var bpm := sanitize_bpm(base_bpm)
	var anchor_time := 0.0
	var beat_at_anchor := 0.0
	for point in points:
		var point_time := float(int(point.get("time", 0)))
		if point_time > time_ms:
			break
		beat_at_anchor += (point_time - anchor_time) / beat_ms(bpm)
		anchor_time = point_time
		bpm = sanitize_bpm(point.get("bpm", bpm))
	return beat_at_anchor + (time_ms - anchor_time) / beat_ms(bpm)


## beat_position_at 的逆运算：连续拍位 → 时间（毫秒，浮点）
static func time_at_beat_position(points: Array[Dictionary], base_bpm: float,
		beat_position: float) -> float:
	var bpm := sanitize_bpm(base_bpm)
	var anchor_time := 0.0
	var beat_at_anchor := 0.0
	for point in points:
		var point_time := float(int(point.get("time", 0)))
		var next_beat := beat_at_anchor + (point_time - anchor_time) / beat_ms(bpm)
		if beat_position < next_beat:
			return anchor_time + (beat_position - beat_at_anchor) * beat_ms(bpm)
		beat_at_anchor = next_beat
		anchor_time = point_time
		bpm = sanitize_bpm(point.get("bpm", bpm))
	return anchor_time + (beat_position - beat_at_anchor) * beat_ms(bpm)


## 分段 BPM 下的网格吸附：按连续拍位四舍五入到最近网格，再换算回时间
static func snap_time_with_timing_points(time_ms: int, base_bpm: float,
		points: Array[Dictionary], denominator: int) -> int:
	var denom := sanitize_denominator(denominator)
	var beat_pos := beat_position_at(points, base_bpm, float(time_ms))
	var snapped_beat := roundf(beat_pos * float(denom)) / float(denom)
	return int(roundf(time_at_beat_position(points, base_bpm, snapped_beat)))


## 按时间顺序切分 BPM 段，供网格绘制与小节标号使用。
## 每段 { start, end, anchor, bpm, beat_ms, beat_start }；base 段从 0 到第一个变化点（不含），
## 每个变化点从自身时间开始到下一个变化点（不含）；区间左闭右开。
## beat_start 是段起点处的连续拍位，段内时间 t 的拍位为 beat_start + (t - start) / beat_ms。
static func timing_segments(points: Array[Dictionary], base_bpm: float) -> Array[Dictionary]:
	var segments: Array[Dictionary] = []
	var base := sanitize_bpm(base_bpm)
	var first_time := MAX_TIMING_POINT_TIME_MS + 1
	if not points.is_empty():
		first_time = int(points[0].get("time", 0))
	segments.append({
		"start": 0,
		"end": first_time,
		"anchor": 0,
		"bpm": base,
		"beat_ms": beat_ms(base),
		"beat_start": 0.0,
	})
	var prev_time := 0.0
	var prev_beat := 0.0
	var prev_bpm := base
	for i in range(points.size()):
		var point: Dictionary = points[i]
		var start_time := int(point.get("time", 0))
		var end_time := MAX_TIMING_POINT_TIME_MS + 1
		if i + 1 < points.size():
			end_time = int(points[i + 1].get("time", 0))
		var point_bpm := sanitize_bpm(point.get("bpm", base_bpm))
		prev_beat += (float(start_time) - prev_time) / beat_ms(prev_bpm)
		segments.append({
			"start": start_time,
			"end": end_time,
			"anchor": start_time,
			"bpm": point_bpm,
			"beat_ms": beat_ms(point_bpm),
			"beat_start": prev_beat,
		})
		prev_time = float(start_time)
		prev_bpm = point_bpm
	return segments


## 轨道区显示的 BPM 文本：固定两位小数
static func format_bpm(value: float) -> String:
	return "%.2f" % sanitize_bpm(value)


# --- 谱面元数据 ---
const DEFAULT_TITLE: String = "Untitled"
const DIFFICULTIES: Array[String] = ["EZ", "NM", "HD"]
const DEFAULT_DIFFICULTY: String = "EZ"
const DEFAULT_VERSION: String = "1.0"
const DEFAULT_BPM: float = 80.0
const DEFAULT_CHAPTER: int = 1
## 元数据里几个整数字段的取值范围：属性面板与载入收敛共用同一组，
## 免得出现「文档里是 -3、面板显示 1」这种对不上的情况
const MAX_PREVIEW_MS: int = 99999999
const MAX_CRYSTAL: int = 999999
const MIN_CHAPTER: int = 1
const MAX_CHAPTER: int = 9999


# --- 量化 ---
## OptionButton 的索引顺序，同时也是面板显示顺序
const QUANTIZE_DENOMINATORS: Array[int] = [2, 4, 5, 6, 7, 8, 9, 10, 12, 16, 32, 48]
const DEFAULT_QUANTIZE_DENOMINATOR: int = 4

# --- 视口缩放 ---
const DEFAULT_PX_PER_MS: float = 0.3
const MIN_PX_PER_MS: float = 0.02
const MAX_PX_PER_MS: float = 5.0
## 无音频时，视口至少留出的时间余量
const SCROLL_TAIL_MS: int = 3000
const MIN_SCROLL_TIME_MS: int = 10000


## BPM 允许小数；非数字（如旧文档里的字符串）或非正数回退到默认值
static func sanitize_bpm(value: Variant) -> float:
	if not (value is int or value is float):
		return DEFAULT_BPM
	var bpm := float(value)
	return bpm if bpm > 0.0 else DEFAULT_BPM


static func sanitize_denominator(value: int) -> int:
	return value if value > 0 else DEFAULT_QUANTIZE_DENOMINATOR


## 把从 JSON 读来的值收敛成合法整数：null / 非数字回退到 fallback，浮点先钳制到
## [minimum, maximum] 再截断。不能直接 int()：int(null) 会抛错中断整个载入，
## 而超范围的浮点转 int 会溢出成一个巨大的乱值。
static func sanitize_int(value: Variant, fallback: int, minimum: int, maximum: int) -> int:
	if not (value is int or value is float):
		return fallback
	return clampi(int(clampf(float(value), float(minimum), float(maximum))), minimum, maximum)


## 一拍（四分音符）时长，单位 ms
static func beat_ms(bpm: float) -> float:
	return 60000.0 / sanitize_bpm(bpm)


## 当前量化下的最小吸附步长，单位 ms
static func snap_ms(bpm: float, denominator: int) -> float:
	return beat_ms(bpm) / float(sanitize_denominator(denominator))


## 把时间吸附到量化网格（四舍五入到最近网格线）
static func snap_time(time_ms: int, bpm: float, denominator: int) -> int:
	var step := snap_ms(bpm, denominator)
	return int(round(float(time_ms) / step) * step)


static func quantize_index_for(denominator: int) -> int:
	var idx := QUANTIZE_DENOMINATORS.find(denominator)
	return idx if idx >= 0 else QUANTIZE_DENOMINATORS.find(DEFAULT_QUANTIZE_DENOMINATOR)


static func quantize_denominator_at(index: int) -> int:
	if index < 0 or index >= QUANTIZE_DENOMINATORS.size():
		return DEFAULT_QUANTIZE_DENOMINATOR
	return QUANTIZE_DENOMINATORS[index]


static func difficulty_index(difficulty: String) -> int:
	var idx := DIFFICULTIES.find(difficulty)
	return idx if idx >= 0 else 0


static func is_hold(note: Dictionary) -> bool:
	return note.get("type", "") == NOTE_TYPE_HOLD and note.has("duration")


static func is_heart(note: Dictionary) -> bool:
	return note.get("type", "") == NOTE_TYPE_HEART


## 音符占用的结束时间（hold 为头 + 时长，其余等于头时间）
static func note_end_time(note: Dictionary) -> int:
	var start := note.get("time", 0) as int
	if is_hold(note):
		return start + (note.get("duration", 0) as int)
	return start


## 统计头部在播放推进中跨过判定线的音符数：头时间落在半开区间 (from_ms, to_ms] 内。
##
## 用半开区间是为了「每帧只认本帧新到达的音符」——起点自身不算到达，所以从某个位置
## 开始播放、或把播放头拖到某处，都不会把这一段里的音符一次性补齐。
## 长键只算头部（与渲染一致）：尾部时间不参与判定，头一过线就计一次。
static func note_hits_in_range(notes: Array[Dictionary], from_ms: int, to_ms: int) -> int:
	if to_ms <= from_ms:
		return 0
	var hits := 0
	for note in notes:
		var head := note.get("time", 0) as int
		if head > from_ms and head <= to_ms:
			hits += 1
	return hits


static func note_color(type: String) -> Color:
	match type:
		"tap":     return Color(0.3, 0.6, 1.0)
		"drag":    return Color(1.0, 0.85, 0.2)
		"release": return Color(1.0, 0.3, 0.3)
		"hold":    return Color(0.3, 1.0, 0.5)
		"heart":   return Color8(0x70, 0x0F, 0x0F)	# #700f0f
		_:         return Color(0.7, 0.7, 0.7)


## 工具面板的「音符类型」索引（0 = 选择模式，之后与 NOTE_TYPES 依次对齐）
static func tool_note_type(index: int) -> String:
	var type_index := index - 1
	if type_index < 0 or type_index >= NOTE_TYPES.size():
		return ""
	return NOTE_TYPES[type_index]


## 属性面板「音符类型」下拉的索引（与 NOTE_TYPES 顺序一致，0 = tap）
static func note_type_index(type: String) -> int:
	var idx := NOTE_TYPES.find(type)
	return idx if idx >= 0 else 0


## 属性面板「音符类型」下拉索引对应的类型名（越界回退到 NOTE_TYPES[0]）
static func note_type_at(index: int) -> String:
	if index < 0 or index >= NOTE_TYPES.size():
		return NOTE_TYPES[0]
	return NOTE_TYPES[index]

# 整理音符的「类型专属字段」：
##   * 长键：补上缺失的 duration；
##   * 其余类型：删掉 duration；
##   * 心键：不再有任何专属字段，顺手清掉旧谱面残留的 map。
## 面板与测试共用这条规则，不必各自记一遍。
static func normalize_note_fields(note: Dictionary) -> void:
	if note.get("type", "") == NOTE_TYPE_HOLD:
		if not note.has("duration"):
			note["duration"] = HOLD_DEFAULT_DURATION_MS
	else:
		note.erase("duration")
	if is_heart(note):
		note.erase(NOTE_LEGACY_MAP_FIELD)


#
## 新建一个音符字典（长键额外带上 duration）
static func make_note(type: String, time_ms: int, column: int) -> Dictionary:
	var note := {
		"type": type if not type.is_empty() else NOTE_TYPES[0],
		"time": time_ms,
		"column": column,
	}
	if note["type"] == NOTE_TYPE_HOLD:
		note["duration"] = HOLD_DEFAULT_DURATION_MS
	return note


# --- 特效 ---

## 特效区间的结束时间（特效的 time 是开始，duration 是持续时间）
static func effect_end_time(effect: Dictionary) -> int:
	return (effect.get("time", 0) as int) + (effect.get("duration", 0) as int)


static func effect_type_index(type: String) -> int:
	var idx := EFFECT_TYPES.find(type)
	return idx if idx >= 0 else 0


static func effect_type_at(index: int) -> String:
	if index < 0 or index >= EFFECT_TYPES.size():
		return EFFECT_TYPES[0]
	return EFFECT_TYPES[index]


## 特效区间的标记配色：按类型区分，未知类型回落到 EFFECT_COLOR
static func effect_color(type: String) -> Color:
	match type:
		EFFECT_TYPE_HEART: return Color(0.90, 0.25, 0.40)
		_:                 return EFFECT_COLOR


## 把任意长度 / 越界的轨道变换列表整理成恰好 EFFECT_CHANGED_SIZE 项、取值 1..NUM_TRACKS
static func normalize_changed(values: Array) -> Array[int]:
	var result: Array[int] = []
	for i in range(EFFECT_CHANGED_SIZE):
		if i < values.size():
			result.append(clampi(int(values[i]), 1, NUM_TRACKS))
		else:
			result.append(EFFECT_DEFAULT_CHANGED[i])
	return result


## 新建一个特效字典，字段顺序与导出格式一致
static func make_effect(type: String, time_ms: int,
		duration_ms: int = EFFECT_DEFAULT_DURATION_MS) -> Dictionary:
	return {
		"type": type if not type.is_empty() else EFFECT_TYPES[0],
		"time": time_ms,
		"changed": EFFECT_DEFAULT_CHANGED.duplicate(),
		"duration": maxi(duration_ms, EFFECT_MIN_DURATION_MS),
	}


# --- 资产路径 ---

## 把资产（曲绘 / 音频）路径写成「相对谱面文件」的形式，供存进 JSON 用。
##
## 参数都传**谱面文件的完整路径**而不是目录：分隔符的归一化在这里统一做
## （Windows 原生文件对话框给的是反斜杠，get_base_dir() 认不出），调用方不用自己拆目录。
##
## 原样返回的情形：空串、`res://` 路径（本身就可移植）、本来就不是绝对路径、
## 没有谱面路径可比对，以及跨盘符（Windows 上 C: 与 D: 之间不存在相对路径）。
static func to_relative_asset_path(path: String, chart_path: String) -> String:
	var target := _normalize_path(path)
	var base := _normalize_path(chart_path)
	if target.is_empty() or path.begins_with("res://") or not target.is_absolute_path():
		return path
	if base.is_empty():
		return path

	var target_parts := target.split("/", false)
	var base_parts := base.get_base_dir().split("/", false)
	if target_parts.is_empty() or base_parts.is_empty() or target_parts[0] != base_parts[0]:
		return path

	# 公共前缀最多推进到文件名之前：同名文件不算「同一层」
	var common := 0
	while common < target_parts.size() - 1 and common < base_parts.size() \
			and target_parts[common] == base_parts[common]:
		common += 1

	var parts := PackedStringArray()
	for _i in range(base_parts.size() - common):
		parts.append("..")
	for i in range(common, target_parts.size()):
		parts.append(target_parts[i])
	return "/".join(parts)


## 把谱面里记的资产路径还原成当前机器上可用的路径（载入谱面时用）。
##
## 空串、`res://` 路径与本来就是绝对的路径原样返回 —— 旧谱面存的就是绝对路径，
## 换台机器可能指不到文件，但至少不会因为加了前缀而变得更糟。
static func to_absolute_asset_path(path: String, chart_path: String) -> String:
	if path.is_empty() or path.begins_with("res://") or _normalize_path(path).is_absolute_path():
		return path
	var base_dir := _normalize_path(chart_path).get_base_dir()
	if base_dir.is_empty():
		return path
	return _normalize_path(base_dir.path_join(path))


## 统一分隔符并消掉 `.` / `..` 导航段，让路径比较与拼接不受写法影响。
## 前导斜杠要留着，否则 `/home/x` 会退化成相对路径。
static func _normalize_path(path: String) -> String:
	var unified := path.replace("\\", "/")
	var prefix := ""
	if unified.begins_with("//"):
		prefix = "//"
	elif unified.begins_with("/"):
		prefix = "/"

	var parts := PackedStringArray()
	for part in unified.split("/", false):
		if part == ".":
			continue
		if part == ".." and parts.size() > 0 and parts[parts.size() - 1] != "..":
			parts.remove_at(parts.size() - 1)
			continue
		parts.append(part)
	return prefix + "/".join(parts)


## 校验谱面是否可以导出，返回缺失项的中文说明列表（空表示通过）
static func missing_export_fields(chart: Dictionary) -> Array[String]:
	var missing: Array[String] = []
	var title := chart.get("title", "") as String
	if title.is_empty() or title == DEFAULT_TITLE:
		missing.append("标题")
	if (chart.get("audio_path", "") as String).is_empty():
		missing.append("音频")
	if (chart.get("jacket_path", "") as String).is_empty():
		missing.append("曲绘")
	return missing

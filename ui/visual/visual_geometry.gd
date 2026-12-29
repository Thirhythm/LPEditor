class_name VisualGeometry
extends RefCounted

## 轨道编辑区的坐标换算：时间 ↔ 屏幕 Y、X ↔ 轨道号、可见时间范围、量化吸附。
##
## 只依赖控件尺寸与 `EditorState` / `ChartData` 的公开字段，因此可以脱离场景单独测试。
## 绘制（visual_renderer.gd）与交互（visual.gd）共用这一份换算，避免两处各写一遍。

const JUDGE_LINE_RATIO: float = 0.85
## 轨道区两侧边栏宽度：左侧放 BPM 变化点标记，右侧放小节标号；轨道位于两栏之间
const SIDEBAR_WIDTH: float = 48.0
## 变化点「BPM」标记的可点击 / 绘制高度
const BPM_LABEL_BOX_HEIGHT: float = 20.0
## 变化点 BPM 数值框（在横线左上方）的尺寸与偏移
const BPM_VALUE_BOX_WIDTH: float = 72.0
const BPM_VALUE_BOX_HEIGHT: float = 20.0
const BPM_VALUE_BOX_OFFSET_X: float = 4.0
const BPM_VALUE_BOX_GAP: float = 4.0

var _control: Control


func _init(control: Control) -> void:
	_control = control


func control_size() -> Vector2:
	return _control.size


## 判定线 Y 坐标（轨道底部对齐线，约在控件高度的 85% 处）
func judge_line_y() -> float:
	return _control.size.y * JUDGE_LINE_RATIO


## 时间 → 屏幕 Y（从下往上增长：时间越大越靠上）
func time_to_y(time_ms: float) -> float:
	return judge_line_y() - (time_ms - EditorState.scroll_time) * EditorState.px_per_ms


## 屏幕 Y → 时间（浮点，供缩放锚定等需要亚毫秒精度的场合）
func y_to_time_f(y: float) -> float:
	return EditorState.scroll_time + (judge_line_y() - y) / EditorState.px_per_ms


## 屏幕 Y → 时间
func y_to_time(y: float) -> int:
	return int(y_to_time_f(y))


## 轨道绘制区左边界（左侧窄边栏放 BPM 标记）
func track_left() -> float:
	return minf(SIDEBAR_WIDTH, _control.size.x)


## 轨道绘制区右边界（右侧等宽边栏放小节标号）
func track_right() -> float:
	return maxf(_control.size.x - SIDEBAR_WIDTH, track_left())


func track_width() -> float:
	return maxf(track_right() - track_left(), 0.0) / float(ChartDefs.NUM_TRACKS)


## 轨道 X 范围：{ left, right, mid }
func track_to_x_range(col: int) -> Dictionary:
	var track_w := track_width()
	var x0 := track_left() + (col - 1) * track_w
	return {"left": x0, "right": x0 + track_w, "mid": x0 + track_w / 2.0}


## 屏幕 X → 轨道编号（1..NUM_TRACKS）
func x_to_track(x: float) -> int:
	var track_w := maxf(track_width(), 0.001)
	return clampi(int(floor((x - track_left()) / track_w)) + 1, 1, ChartDefs.NUM_TRACKS)


## 边栏中「BPM」文字（垂直居中于横线）的命中矩形
func bpm_label_rect(line_y: float) -> Rect2:
	return Rect2(0.0, line_y - BPM_LABEL_BOX_HEIGHT / 2.0,
		track_left(), BPM_LABEL_BOX_HEIGHT)


## 横线左上方 BPM 数值文本的命中矩形
func bpm_value_rect(line_y: float) -> Rect2:
	return Rect2(track_left() + BPM_VALUE_BOX_OFFSET_X,
		line_y - BPM_VALUE_BOX_GAP - BPM_VALUE_BOX_HEIGHT,
		BPM_VALUE_BOX_WIDTH, BPM_VALUE_BOX_HEIGHT)


## 当前视口可见的时间范围：{ start, end }
func visible_time_range() -> Dictionary:
	var px := maxf(EditorState.px_per_ms, 0.001)
	var judge_y := judge_line_y()
	return {
		"start": int(floor(EditorState.scroll_time - (_control.size.y - judge_y) / px)),
		"end": int(ceil(EditorState.scroll_time + judge_y / px)),
	}


## 量化吸附（吸附关闭时原样返回）
func snap_time(time_ms: int) -> int:
	return EditorState.snap_time(time_ms)

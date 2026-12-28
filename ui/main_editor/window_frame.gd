extends Node
class_name WindowFrame

## 无边框窗口外框：顶栏空白处拖动、四边 / 四角拖拽缩放、自绘最小化 / 最大化还原 / 关闭。
##
## 从 main_editor.gd 拆出的窗口外壳逻辑，不碰编辑数据：主控制器只需在 `_input`
## 里先交给 `handle_input()`，并响应 `close_requested`（关闭前确认未保存更改）。

signal close_requested()

## 无边框窗口边缘拖拽缩放：感应边宽（像素）、最小窗口尺寸与边标记位
const WINDOW_RESIZE_MARGIN: int = 6
const WINDOW_MIN_SIZE: Vector2i = Vector2i(1024, 640)
const RESIZE_EDGE_LEFT: int = 1
const RESIZE_EDGE_RIGHT: int = 2
const RESIZE_EDGE_TOP: int = 4
const RESIZE_EDGE_BOTTOM: int = 8

const ICON_MAXIMIZE: Texture2D = preload("res://assets/icons/window-maximize.svg")
const ICON_RESTORE: Texture2D = preload("res://assets/icons/window-restore.svg")

var _owner_control: Control
var _toolbar: Control
var _maximize_button: Button
var _window: Window

# 窗口化（非最大化）时的矩形：最大化 / 还原按钮与拖动还原都靠它恢复位置尺寸
var _windowed_rect: Rect2i = Rect2i()
# 手动的边缘缩放状态：按下的边（位标记）、起始鼠标与起始窗口矩形
var _resizing: bool = false
var _resize_edge: int = 0
var _resize_start_mouse: Vector2i = Vector2i.ZERO
var _resize_start_rect: Rect2i = Rect2i()
var _cursor_shape: int = Input.CURSOR_ARROW
# 最大化状态自己维护：无边框窗口运行时设 MODE_MAXIMIZED 只改窗口几何，window.mode 仍报 WINDOWED
var _maximized: bool = false
var _toolbar_drag_pending: bool = false


func setup(owner_control: Control, toolbar: Control, minimize_button: Button,
		maximize_button: Button, close_button: Button) -> void:
	_owner_control = owner_control
	_toolbar = toolbar
	_maximize_button = maximize_button
	_window = owner_control.get_window()

	_toolbar.gui_input.connect(_on_toolbar_gui_input)
	minimize_button.pressed.connect(_minimize_window)
	_maximize_button.pressed.connect(_toggle_maximize)
	close_button.pressed.connect(_on_close_pressed)

	# 启动即最大化时 Windows 记下的“还原矩形”是整屏，所以窗口化矩形由我们自己维护
	_maximized = _window.mode == Window.MODE_MAXIMIZED
	if _maximized:
		_windowed_rect = _default_windowed_rect()
	else:
		_windowed_rect = Rect2i(_window.position, _window.size)
	_window.size_changed.connect(_update_controls)
	_update_controls()


## 处理窗口外框相关的输入（缩放 / 顶栏拖动 / 边缘指针），已消费事件返回 true。
## 必须在主控制器的快捷键分发之前调用，避免边缘按下被当成普通界面输入。
func handle_input(event: InputEvent) -> bool:
	if _resizing and _handle_window_resize_event(event):
		get_viewport().set_input_as_handled()
		return true
	if _toolbar_drag_pending and _handle_toolbar_drag_event(event):
		return true
	# 窗口化时靠近边缘显示对应方向的缩放指针；边缘按下则开始手动缩放
	if event is InputEventMouseMotion:
		_update_window_resize_cursor()
	elif event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		var plain_left_press := (
			mouse_button.pressed and not mouse_button.double_click
			and mouse_button.button_index == MOUSE_BUTTON_LEFT)
		if plain_left_press and _try_begin_window_resize():
			get_viewport().set_input_as_handled()
			return true
	return false


func _default_windowed_rect() -> Rect2i:
	var screen := maxi(_window.current_screen, 0)
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var size := Vector2i(
		int(ProjectSettings.get_setting("display/window/size/viewport_width", 1600)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 1000)))
	size = Vector2i(mini(size.x, usable.size.x), mini(size.y, usable.size.y))
	return Rect2i(usable.position + (usable.size - size) / 2, size)


func _on_close_pressed() -> void:
	close_requested.emit()


func _on_toolbar_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_button := event as InputEventMouseButton
	if mouse_button.button_index != MOUSE_BUTTON_LEFT:
		return
	if mouse_button.double_click:
		_toolbar_drag_pending = false
		_toggle_maximize()
	elif mouse_button.pressed:
		# 按下先挂起、等真的移动了才开始拖动：否则双击的第一下就会先触发拖动 / 还原
		_toolbar_drag_pending = true


func _handle_toolbar_drag_event(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		_toolbar_drag_pending = false
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_begin_window_drag()
			get_viewport().set_input_as_handled()
			return true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
			and not event.pressed:
		_toolbar_drag_pending = false
	return false


## 交给系统拖动窗口（自带贴边分屏）；最大化时先还原，并让窗口停在光标所在的水平比例位置
func _begin_window_drag() -> void:
	if _maximized:
		_maximized = false
		var rect := _windowed_rect
		var mouse := DisplayServer.mouse_get_position()
		var usable := DisplayServer.screen_get_usable_rect(maxi(_window.current_screen, 0))
		var ratio := clampf(
			float(mouse.x - usable.position.x) / maxf(float(usable.size.x), 1.0), 0.0, 1.0)
		_window.mode = Window.MODE_WINDOWED
		_window.size = rect.size
		_window.position = Vector2i(roundi(mouse.x - rect.size.x * ratio), mouse.y - 16)
		_windowed_rect = Rect2i(_window.position, _window.size)
		_update_controls()
	_window.start_drag()
	# start_drag 在松开鼠标后返回：记录拖动后的最终位置；
	# 若被拖到屏幕顶部贴边“最大化”，几何变成整屏，此时保留原来的窗口化矩形
	var final_rect := Rect2i(_window.position, _window.size)
	if _is_rect_maximized(final_rect):
		_maximized = true
		_update_controls()
	else:
		_windowed_rect = final_rect


## 几何是否已铺满当前屏幕的可用区域（无边框窗口被系统贴边最大化时 window.mode 不会更新）
func _is_rect_maximized(rect: Rect2i) -> bool:
	var usable := DisplayServer.screen_get_usable_rect(maxi(_window.current_screen, 0))
	var tolerance := 8
	return (
		rect.position.x <= usable.position.x + tolerance
		and rect.position.y <= usable.position.y + tolerance
		and rect.end.x >= usable.end.x - tolerance
		and rect.end.y >= usable.end.y - tolerance)


func _minimize_window() -> void:
	_window.mode = Window.MODE_MINIMIZED


func _toggle_maximize() -> void:
	if _maximized:
		_maximized = false
		_window.mode = Window.MODE_WINDOWED
		var rect := _windowed_rect
		_window.position = rect.position
		_window.size = rect.size
	else:
		_windowed_rect = Rect2i(_window.position, _window.size)
		_maximized = true
		_window.mode = Window.MODE_MAXIMIZED
	_update_controls()


# 只同步按钮图标：窗口化矩形在缩放 / 拖动结束时显式记录，
# 否则最大化切换过程中触发的 size_changed 会把还原矩形覆盖成整屏尺寸
func _update_controls() -> void:
	_maximize_button.icon = ICON_RESTORE if _maximized else ICON_MAXIMIZE
	_maximize_button.tooltip_text = "还原" if _maximized else "最大化"


## 无边框窗口没有系统缩放边框，这里自己判定鼠标是否落在窗口边缘（仅窗口化时）
func _window_resize_edge(mouse_screen: Vector2i) -> int:
	if _maximized:
		return 0
	var local := mouse_screen - _window.position
	if local.x < 0 or local.y < 0 or local.x >= _window.size.x or local.y >= _window.size.y:
		return 0
	var edge := 0
	if local.x < WINDOW_RESIZE_MARGIN:
		edge |= RESIZE_EDGE_LEFT
	elif local.x >= _window.size.x - WINDOW_RESIZE_MARGIN:
		edge |= RESIZE_EDGE_RIGHT
	if local.y < WINDOW_RESIZE_MARGIN:
		edge |= RESIZE_EDGE_TOP
	elif local.y >= _window.size.y - WINDOW_RESIZE_MARGIN:
		edge |= RESIZE_EDGE_BOTTOM
	return edge


func _try_begin_window_resize() -> bool:
	var mouse := DisplayServer.mouse_get_position()
	var edge := _window_resize_edge(mouse)
	if edge == 0:
		return false
	_resizing = true
	_resize_edge = edge
	_resize_start_mouse = mouse
	_resize_start_rect = Rect2i(_window.position, _window.size)
	_update_window_resize_cursor()
	return true


func _handle_window_resize_event(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		_apply_window_resize()
		return true
	if event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if mouse_button.button_index == MOUSE_BUTTON_LEFT and not mouse_button.pressed:
			_end_window_resize()
			return true
	return false


## 按「起始矩形 + 鼠标总位移」计算新矩形，不逐帧累加，避免取整误差与尺寸漂移
func _apply_window_resize() -> void:
	var delta := DisplayServer.mouse_get_position() - _resize_start_mouse
	var start := _resize_start_rect
	var end := start.end
	var rect := start
	if _resize_edge & RESIZE_EDGE_LEFT:
		rect.position.x = mini(start.position.x + delta.x, end.x - WINDOW_MIN_SIZE.x)
		rect.size.x = end.x - rect.position.x
	elif _resize_edge & RESIZE_EDGE_RIGHT:
		rect.size.x = maxi(start.size.x + delta.x, WINDOW_MIN_SIZE.x)
	if _resize_edge & RESIZE_EDGE_TOP:
		rect.position.y = mini(start.position.y + delta.y, end.y - WINDOW_MIN_SIZE.y)
		rect.size.y = end.y - rect.position.y
	elif _resize_edge & RESIZE_EDGE_BOTTOM:
		rect.size.y = maxi(start.size.y + delta.y, WINDOW_MIN_SIZE.y)
	_window.position = rect.position
	_window.size = rect.size


func _end_window_resize() -> void:
	_resizing = false
	_resize_edge = 0
	_windowed_rect = Rect2i(_window.position, _window.size)
	_update_window_resize_cursor()


## 缩放指针：水平 / 垂直 / 两种对角线；不在边缘或最大化时恢复系统默认箭头
func _update_window_resize_cursor() -> void:
	var edge: int = _resize_edge if _resizing \
		else _window_resize_edge(DisplayServer.mouse_get_position())
	var shape := Input.CURSOR_ARROW
	if edge != 0:
		var horizontal := (edge & (RESIZE_EDGE_LEFT | RESIZE_EDGE_RIGHT)) != 0
		var vertical := (edge & (RESIZE_EDGE_TOP | RESIZE_EDGE_BOTTOM)) != 0
		if horizontal and vertical:
			# 左上 / 右下为“\”对角线，右上 / 左下为“/”对角线
			var back_diagonal := (
				((edge & RESIZE_EDGE_LEFT) != 0 and (edge & RESIZE_EDGE_TOP) != 0)
				or ((edge & RESIZE_EDGE_RIGHT) != 0 and (edge & RESIZE_EDGE_BOTTOM) != 0))
			shape = Input.CURSOR_BDIAGSIZE if back_diagonal else Input.CURSOR_FDIAGSIZE
		elif horizontal:
			shape = Input.CURSOR_HSIZE
		else:
			shape = Input.CURSOR_VSIZE
	if shape == _cursor_shape:
		return
	_cursor_shape = shape
	Input.set_default_cursor_shape(shape)

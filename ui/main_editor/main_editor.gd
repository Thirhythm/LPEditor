extends Control

# 主编辑器控制器：把各控件（工具栏 / 轨道区 / 标尺 / 属性面板 / 音频）的信号接起来，
# 并协调文件 I/O 与播放流程；实现细节按职责分给 ChartIO / AudioManager / ChartData / EditorState。

# 工具栏条目按钮全部由 MainEditor.tscn 节点编排：
#   List  = 音符 / 行为 分类按钮（索引 0 = 音符，1 = 行为）
#   List2 = NoteItems（音符子类型按钮，索引 0..5）与 ActionItems（行为按钮，索引 6..7）
#           两组按当前分类切换可见性
const ACTION_INDEX_SPEED: int = 6
const ACTION_INDEX_ADD_EFFECT: int = 7

# 快捷键：G 切回选择模式，数字键切音符类型。
# 值就是 List2/NoteItems 的条目索引（0 = 选择，1..5 与 ChartDefs.NOTE_TYPES 依次对齐）
const SELECT_TOOL_KEY: int = KEY_G
const NOTE_TOOL_SHORTCUTS: Dictionary = {
	KEY_1: 1,
	KEY_2: 2,
	KEY_3: 3,
	KEY_4: 4,
	KEY_5: 5,
}
# 快捷键：在 1..4 号轨道的判定线位置放一个蓝键
const TRACK_PLACEMENT_SHORTCUTS: Dictionary = {
	KEY_D: 1,
	KEY_F: 2,
	KEY_J: 3,
	KEY_K: 4,
}

# 顶栏播放/暂停按钮的两个状态图标（场景里的初始图标是 play）
const ICON_PLAY: Texture2D = preload("res://assets/icons/play.svg")
const ICON_PAUSE: Texture2D = preload("res://assets/icons/pause.svg")
# 自绘窗口最大化按钮的两个状态图标
const ICON_WINDOW_MAXIMIZE: Texture2D = preload("res://assets/icons/window-maximize.svg")
const ICON_WINDOW_RESTORE: Texture2D = preload("res://assets/icons/window-restore.svg")

## 顶栏下拉菜单的最小宽度（像素）；菜单项内容更宽时按内容自动加宽
const TOP_MENU_MIN_WIDTH: int = 180

## 轨道编辑区的最大宽度 = 窗口总宽度 × 该比例；中间区域比它宽时，
## 多出来的部分左右平分留白，轨道区居中。轨道是编辑工作面而不是越宽越好，
## 超宽屏上放任铺满会让音符被拉得过大，所以留一个上限。
const TRACK_AREA_MAX_WIDTH_RATIO: float = 0.3
## 轨道编辑区的最大高度 = 窗口总高度 × 该比例，超出部分上下平分留白。
const TRACK_AREA_MAX_HEIGHT_RATIO: float = 0.85

## 无边框窗口边缘拖拽缩放：感应边宽（像素）、最小窗口尺寸与边标记位
const WINDOW_RESIZE_MARGIN: int = 6
const WINDOW_MIN_SIZE: Vector2i = Vector2i(1024, 640)
const RESIZE_EDGE_LEFT: int = 1
const RESIZE_EDGE_RIGHT: int = 2
const RESIZE_EDGE_TOP: int = 4
const RESIZE_EDGE_BOTTOM: int = 8

@onready var list: ToolList = $"Panel/VBoxContainer/ParkPanel/HBoxContainer/List"
@onready var list2: ToolList = $"Panel/VBoxContainer/ParkPanel/HBoxContainer/List2"
# 左侧面板底边分隔线所在的边界，轨道区以它（而不是工具按钮右边）为左基准，避免按钮收窄后画布盖住分隔线
@onready var tool_dock: Control = $"Panel/VBoxContainer/ParkPanel/ToolDock"
@onready var note_items: VBoxContainer = $"Panel/VBoxContainer/ParkPanel/HBoxContainer/List2/NoteItems"
@onready var action_items: VBoxContainer = $"Panel/VBoxContainer/ParkPanel/HBoxContainer/List2/ActionItems"
# ToolList 的选中态现在用 toggle 样式表示；「添加特效」是一次性动作不是常驻工具，
# 点击后立即把选中态还给当前分类的默认条目，避免看起来一直处于选中状态
@onready var ruler: EditorRuler = $"Panel/VBoxContainer/Ruler"
@onready var _time_label: Label = $"Panel/VBoxContainer/Toolbar/Transport/HBox/TimeLabel"
@onready var _play_pause_button: Button = $"Panel/VBoxContainer/Toolbar/Transport/HBox/PlayPauseButton"
@onready var _stop_button: Button = $"Panel/VBoxContainer/Toolbar/Transport/HBox/StopButton"
@onready var _toolbar: Control = $"Panel/VBoxContainer/Toolbar"
@onready var _window_minimize_button: Button = $"Panel/VBoxContainer/Toolbar/WindowControls/MinimizeButton"
@onready var _window_maximize_button: Button = $"Panel/VBoxContainer/Toolbar/WindowControls/MaximizeButton"
@onready var _window_close_button: Button = $"Panel/VBoxContainer/Toolbar/WindowControls/CloseButton"
@onready var property_panel: PropertyPanel = $"Panel/VBoxContainer/ParkPanel/Property"
@onready var visual: EditorVisual = $"TrackUI/TrackArea/Visual"
@onready var status_label: Label = $"Panel/HBoxContainer/Label"
@onready var audio: AudioManager = $AudioManager
# 轨道编辑区浮在 Panel 之上，靠 offsets 避开四周的固定控件
@onready var track_ui: Control = $TrackUI
@onready var _status_bar: Control = $"Panel/HBoxContainer"
# 菜单栏 / 标尺 / 工具栏与属性面板所在的列，底边要让开状态栏
@onready var _main_column: VBoxContainer = $"Panel/VBoxContainer"

var _current_note_type: String = ""
var _current_category: int = 0
var _pending_action: Callable = Callable()	# 确认保存后要继续的操作（如退出）
var _time_label_ms: int = -1
var _was_playing: bool = false
var _toolbar_drag_pending: bool = false
# 窗口化（非最大化）时的矩形：最大化 / 还原按钮与拖动还原都靠它恢复位置尺寸
var _windowed_rect: Rect2i = Rect2i()
# 手动边缘缩放状态：按下的边（位标记）、起始鼠标与起始窗口矩形
var _resizing: bool = false
var _resize_edge: int = 0
var _resize_start_mouse: Vector2i = Vector2i.ZERO
var _resize_start_rect: Rect2i = Rect2i()
var _window_cursor_shape: int = Input.CURSOR_ARROW
# 最大化状态自己维护：无边框窗口运行时设 MODE_MAXIMIZED 只改窗口几何，window.mode 仍报 WINDOWED
var _window_maximized: bool = false

# 文件对话框与提示弹窗均为 MainEditor.tscn 场景节点，脚本只负责连接信号与填充内容
@onready var _file_dialog_open: FileDialog = $FileDialogOpen
@onready var _file_dialog_save: FileDialog = $FileDialogSave
@onready var _file_dialog_jacket: FileDialog = $FileDialogJacket
@onready var _file_dialog_audio: FileDialog = $FileDialogAudio
@onready var _file_dialog_export: FileDialog = $FileDialogExport
@onready var _warning_dialog: AcceptDialog = $WarningDialog
@onready var _confirm_dialog: ConfirmationDialog = $ConfirmDialog

func _ready() -> void:
	action_items.visible = false
	_play_pause_button.pressed.connect(_toggle_playback)
	_stop_button.pressed.connect(_stop_playback)
	_update_transport_controls()
	_setup_window_controls()
	list.item_pressed.connect(_on_list_item_pressed)
	list2.item_pressed.connect(_on_list2_item_pressed)

	property_panel.meta_changed.connect(_on_meta_changed)
	property_panel.note_changed.connect(_on_note_changed)
	property_panel.effect_changed.connect(_on_effect_changed)
	property_panel.jacket_browse_requested.connect(_on_jacket_browse)
	property_panel.audio_browse_requested.connect(_on_audio_browse)
	property_panel.preview_capture_requested.connect(_on_preview_capture_requested)

	visual.note_selected.connect(_on_visual_note_selected)
	visual.note_deselected.connect(_on_visual_note_deselected)
	visual.note_deleted.connect(_on_visual_note_deleted)
	visual.note_placed.connect(_on_visual_note_placed)
	visual.scroll_changed.connect(_on_visual_scroll_changed)
	visual.note_moved.connect(_on_visual_note_moved)
	visual.note_resized.connect(_on_visual_note_resized)
	visual.effect_selected.connect(_on_visual_effect_selected)
	visual.effect_deselected.connect(_on_visual_effect_deselected)
	visual.effect_start_set.connect(_on_visual_effect_start_set)
	visual.effect_end_set.connect(_on_visual_effect_end_set)
	visual.effect_adjusted.connect(_on_visual_effect_adjusted)
	visual.effect_deleted.connect(_on_visual_effect_deleted)

	ruler.playhead_moved.connect(_on_playhead_moved)
	
	set_process(true)
	_setup_menus()
	_connect_file_dialogs()
	_setup_confirm_dialog()
	# 关闭窗口改由本场景处理，以便退出前确认未保存的编辑
	get_tree().auto_accept_quit = false
	ruler.set_notes(ChartData.notes)
	_update_status("左键放置音符，右键删除音符，按下空格可以播放/暂停")

	# 轨道区跟着窗口和属性面板折叠实时重排
	property_panel.panel_toggled.connect(_on_panel_toggled)
	resized.connect(_schedule_layout_update)
	_schedule_layout_update()

# 播放时：根据 audio 计时驱动 scroll，使播放头固定于 ruler 锚点处
func _process(_delta: float) -> void:
	if audio.playing:
		if not audio.player.playing:
			audio.mark_finished()
			_update_status("播放结束")
		else:
			_advance_playback()

	_update_time_label()
	if audio.playing != _was_playing:
		_update_transport_controls()

func _advance_playback() -> void:
	var time_ms := audio.elapsed_time_ms()
	ruler.update_playhead(time_ms)

	EditorState.scroll_time = time_ms
	EditorState.clamp_scroll()
	ruler.queue_redraw()

	# 音符头到达判定线时出声（判定线所在时间即当前播放时间，见 VisualGeometry）
	audio.advance_note_sfx(time_ms, ChartData.notes)

## 顶栏居中的时间显示：跟随 EditorState.scroll_time（播放、滚动、缩放、点击定位都会改它）
func _update_time_label() -> void:
	var cur_time := EditorState.scroll_time
	if cur_time == _time_label_ms:
		return
	_time_label_ms = cur_time
	var total_sec := cur_time / 1000
	_time_label.text = "%d:%02d.%03d" % [total_sec / 60, total_sec % 60, cur_time % 1000]

# --- 整体布局 ---

## 重算两处会随窗口变化的几何：主内容列的底边，以及轨道编辑区的矩形。
##
## 主内容列（菜单栏 / 标尺 / 工具栏与属性面板）停在状态栏上方 —— ParkPanel 会随窗口
## 伸展，不停住的话会一直铺到窗口底、被状态栏压住。
##
## 轨道编辑区浮在 Panel 之上，靠 offsets 让开四周的固定控件：上让标尺、左让工具栏、
## 右让属性面板（宽度随折叠变化）、下让状态栏，中间剩下的区域留给轨道。
## 这些基准控件的位置不随窗口缩放，但会随折叠 / 主题字体变化，所以每次窗口尺寸变化时
## 重新量一遍，而不是把像素写死在场景里。
## 中间区域超过 TRACK_AREA_MAX_WIDTH_RATIO / TRACK_AREA_MAX_HEIGHT_RATIO 时，
## 把多出来的部分平分到两侧，形成居中留白。
func _update_layout() -> void:
	var viewport_size := get_viewport_rect().size
	var left := tool_dock.get_global_rect().end.x
	var right := property_panel.get_global_rect().position.x
	var top := ruler.get_global_rect().end.y
	var bottom := _status_bar.get_global_rect().position.y

	_main_column.offset_bottom = bottom - viewport_size.y

	# 轨道自身有最小宽度：把上限压到比它还窄只会把轨道切掉，所以上限有个不低于它的下限
	var cap_width := maxf(viewport_size.x * TRACK_AREA_MAX_WIDTH_RATIO,
		visual.get_combined_minimum_size().x)
	var target_width := minf(right - left, cap_width)

	var inset_x := maxf((right - left - target_width) * 0.5, 0.0)
	var inset_y := maxf((bottom - top - viewport_size.y * TRACK_AREA_MAX_HEIGHT_RATIO) * 0.5, 0.0)

	track_ui.offset_left = left + inset_x
	track_ui.offset_right = right - inset_x - viewport_size.x
	track_ui.offset_top = top + inset_y
	track_ui.offset_bottom = bottom - inset_y - viewport_size.y

## 延后一帧再量：容器的尺寸要等本帧的布局计算跑完才是最新的
func _schedule_layout_update() -> void:
	_update_layout.call_deferred()

func _on_panel_toggled(_expanded: bool) -> void:
	_schedule_layout_update()

# 空格键切换播放/暂停，Ctrl+S 保存，Ctrl+Z 撤销，Ctrl+Y 重做，
# G / 1..5 切工具，d/f/j/k 在四条轨道的判定线位置放蓝键
func _input(event: InputEvent) -> void:
	if _resizing and _handle_window_resize_event(event):
		get_viewport().set_input_as_handled()
		return
	if _toolbar_drag_pending and _handle_toolbar_drag_event(event):
		return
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
			return
	if event is InputEventKey and event.pressed and not event.echo:
		# 焦点在文本框里时不抢按键：否则在标题 / 路径里打字，空格会触发播放、
		# 数字和字母会切工具、放音符。带 Ctrl / Alt / Cmd 的组合键是命令不是文本，
		# 照常放行（这样在输入框里 Ctrl+S 仍然能保存）。
		var has_command_modifier: bool = (
			event.ctrl_pressed or event.alt_pressed or event.meta_pressed)
		if _is_text_input_focused() and not has_command_modifier:
			return

		if event.keycode == KEY_SPACE:
			_toggle_playback()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_S and event.ctrl_pressed:
			# Ctrl+Shift+S 另存为；Ctrl+S 有路径就直接覆盖，没路径才弹另存为
			if event.shift_pressed:
				_file_dialog_save.popup_centered()
			else:
				_save_chart()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_Z and event.ctrl_pressed:
			_undo()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_Y and event.ctrl_pressed:
			_redo()
			get_viewport().set_input_as_handled()
		elif event.keycode == SELECT_TOOL_KEY:
			_select_note_tool(0)
			get_viewport().set_input_as_handled()
		elif NOTE_TOOL_SHORTCUTS.has(event.keycode):
			_select_note_tool(NOTE_TOOL_SHORTCUTS[event.keycode])
			get_viewport().set_input_as_handled()
		elif TRACK_PLACEMENT_SHORTCUTS.has(event.keycode):
			_place_note_on_track(TRACK_PLACEMENT_SHORTCUTS[event.keycode])
			get_viewport().set_input_as_handled()

# --- 快捷键 ---

## 切到「音符」分类并选中第 index 个音符工具（0 = 选择，1..5 与 NOTE_TYPES 对齐）。
## 先切分类是必须的：「行为」分类下音符按钮是隐藏的，直接按索引选中会被当成行为按钮处理。
func _select_note_tool(index: int) -> void:
	list.select(0)
	list2.select(index)


## 在判定线位置放一个蓝键。判定线所在的时间就是视口 / 播放时间（见 VisualGeometry），
## 所以「判定线位置」就是 EditorState.scroll_time，播放中它会跟着播放头走。
## 吸附、同轨去重、压撤销点、选中新音符都交给 EditorVisual.place_note —— 与鼠标点击同一条路径。
func _place_note_on_track(track: int) -> void:
	visual.place_note(track, EditorState.scroll_time, ChartDefs.NOTE_TYPE_TAP)


## 焦点是否在文本输入控件上（标题 / 路径等 LineEdit，以及数字框内部的输入行）
func _is_text_input_focused() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return focused is LineEdit or focused is TextEdit or focused is SpinBox

# 用户关闭窗口（标题栏 × / Alt+F4）：先把退出交给 _request_quit() 处理
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_request_quit()

# --- 无边框窗口 ---

## 窗口去掉了系统标题栏（project.godot: window/size/borderless），顶栏空白处负责拖动窗口，
## 右侧三个按钮自绘最小化 / 最大化还原 / 关闭（关闭与 Alt+F4 一样走未保存确认）
func _setup_window_controls() -> void:
	_toolbar.gui_input.connect(_on_toolbar_gui_input)
	_window_minimize_button.pressed.connect(_minimize_window)
	_window_maximize_button.pressed.connect(_toggle_maximize)
	_window_close_button.pressed.connect(_request_quit)
	# 启动即最大化时 Windows 记下的“还原矩形”是整屏，所以窗口化矩形由我们自己维护
	var window := get_window()
	_window_maximized = window.mode == Window.MODE_MAXIMIZED
	if _window_maximized:
		_windowed_rect = _default_windowed_rect()
	else:
		_windowed_rect = Rect2i(window.position, window.size)
	window.size_changed.connect(_on_window_size_changed)
	_update_window_controls()

func _default_windowed_rect() -> Rect2i:
	var screen := maxi(get_window().current_screen, 0)
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var size := Vector2i(
		int(ProjectSettings.get_setting("display/window/size/viewport_width", 1600)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 1000)))
	size = Vector2i(mini(size.x, usable.size.x), mini(size.y, usable.size.y))
	return Rect2i(usable.position + (usable.size - size) / 2, size)

# 只同步按钮图标：窗口化矩形在缩放 / 拖动结束时显式记录，
# 否则最大化切换过程中触发的 size_changed 会把还原矩形覆盖成整屏尺寸
func _on_window_size_changed() -> void:
	_update_window_controls()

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
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_toolbar_drag_pending = false
	return false

## 交给系统拖动窗口（自带贴边分屏）；最大化时先还原，并让窗口停在光标所在的水平比例位置
func _begin_window_drag() -> void:
	var window := get_window()
	if _window_maximized:
		_window_maximized = false
		var rect := _windowed_rect
		var mouse := DisplayServer.mouse_get_position()
		var usable := DisplayServer.screen_get_usable_rect(maxi(window.current_screen, 0))
		var ratio := clampf(
			float(mouse.x - usable.position.x) / maxf(float(usable.size.x), 1.0), 0.0, 1.0)
		window.mode = Window.MODE_WINDOWED
		window.size = rect.size
		window.position = Vector2i(roundi(mouse.x - rect.size.x * ratio), mouse.y - 16)
		_windowed_rect = Rect2i(window.position, window.size)
		_update_window_controls()
	window.start_drag()
	# start_drag 在松开鼠标后返回：记录拖动后的最终位置；
	# 若被拖到屏幕顶部贴边“最大化”，几何变成整屏，此时保留原来的窗口化矩形
	var final_rect := Rect2i(window.position, window.size)
	if _is_rect_maximized(final_rect):
		_window_maximized = true
		_update_window_controls()
	else:
		_windowed_rect = final_rect

## 几何是否已铺满当前屏幕的可用区域（无边框窗口被系统贴边最大化时 window.mode 不会更新）
func _is_rect_maximized(rect: Rect2i) -> bool:
	var usable := DisplayServer.screen_get_usable_rect(maxi(get_window().current_screen, 0))
	var tolerance := 8
	return (
		rect.position.x <= usable.position.x + tolerance
		and rect.position.y <= usable.position.y + tolerance
		and rect.end.x >= usable.end.x - tolerance
		and rect.end.y >= usable.end.y - tolerance)

func _minimize_window() -> void:
	get_window().mode = Window.MODE_MINIMIZED

func _toggle_maximize() -> void:
	var window := get_window()
	if _window_maximized:
		_window_maximized = false
		window.mode = Window.MODE_WINDOWED
		var rect := _windowed_rect
		window.position = rect.position
		window.size = rect.size
	else:
		_windowed_rect = Rect2i(window.position, window.size)
		_window_maximized = true
		window.mode = Window.MODE_MAXIMIZED
	_update_window_controls()

func _update_window_controls() -> void:
	_window_maximize_button.icon = ICON_WINDOW_RESTORE if _window_maximized else ICON_WINDOW_MAXIMIZE
	_window_maximize_button.tooltip_text = "还原" if _window_maximized else "最大化"

## 无边框窗口没有系统缩放边框，这里自己判定鼠标是否落在窗口边缘（仅窗口化时）
func _window_resize_edge(mouse_screen: Vector2i) -> int:
	if _window_maximized:
		return 0
	var window := get_window()
	var local := mouse_screen - window.position
	if local.x < 0 or local.y < 0 or local.x >= window.size.x or local.y >= window.size.y:
		return 0
	var edge := 0
	if local.x < WINDOW_RESIZE_MARGIN:
		edge |= RESIZE_EDGE_LEFT
	elif local.x >= window.size.x - WINDOW_RESIZE_MARGIN:
		edge |= RESIZE_EDGE_RIGHT
	if local.y < WINDOW_RESIZE_MARGIN:
		edge |= RESIZE_EDGE_TOP
	elif local.y >= window.size.y - WINDOW_RESIZE_MARGIN:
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
	_resize_start_rect = Rect2i(get_window().position, get_window().size)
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
	var window := get_window()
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
	window.position = rect.position
	window.size = rect.size

func _end_window_resize() -> void:
	_resizing = false
	_resize_edge = 0
	var window := get_window()
	_windowed_rect = Rect2i(window.position, window.size)
	_update_window_resize_cursor()

## 缩放指针：水平 / 垂直 / 两种对角线；不在边缘或最大化时恢复系统默认箭头
func _update_window_resize_cursor() -> void:
	var edge: int = _resize_edge if _resizing else _window_resize_edge(DisplayServer.mouse_get_position())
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
	if shape == _window_cursor_shape:
		return
	_window_cursor_shape = shape
	Input.set_default_cursor_shape(shape)

# --- 工具栏信号 ---

func _on_list_item_pressed(index: int) -> void:
	_current_category = index
	note_items.visible = index == 0
	action_items.visible = index != 0
	list2.reset_selection()
	_current_note_type = ""
	visual.placement_type = ""
	visual.cancel_effect_placement()

func _on_list2_item_pressed(index: int) -> void:
	# 换用任何工具都先退出特效放置（已创建的特效保留，可撤销）
	visual.cancel_effect_placement()

	if _current_category != 0:
		_current_note_type = ""
		visual.placement_type = ""
		if index == ACTION_INDEX_ADD_EFFECT:
			_begin_add_effect()
			list2.reset_selection()
		return

	_current_note_type = ChartDefs.tool_note_type(index)
	visual.placement_type = _current_note_type

	if _current_note_type.is_empty():
		_update_status("选择模式")
	else:
		_update_status("放置: %s" % _current_note_type)

## 「添加特效」：先建一个默认特效，再由轨道区的两次点击确定开始 / 结束位置
func _begin_add_effect() -> void:
	var start := EditorState.snap_time(maxi(ruler.playhead_time, 0))
	EditorState.push_undo_state()
	var index := visual.add_effect(ChartDefs.make_effect(ChartDefs.EFFECT_TYPES[0], start))
	visual.begin_effect_placement(index)
	property_panel.set_effect(ChartData.effects[index], index)
	_update_status("点击轨道区设置特效开始位置，再次点击设置结束位置")

# --- Visual 信号 ---

func _on_visual_note_selected(index: int, note: Dictionary) -> void:
	property_panel.set_note(note, index)
	_update_status("选中音符 #%d [%s] %dms" % [index, note.get("type", "?"), note.get("time", 0)])

func _on_visual_note_deselected() -> void:
	property_panel.set_meta_mode()
	_update_status("")

func _on_visual_note_deleted(index: int) -> void:
	property_panel.set_meta_mode()
	ruler.set_notes(ChartData.notes)
	_update_status("已删除音符 #%d" % index)

func _on_visual_note_placed(index: int) -> void:
	ruler.set_notes(ChartData.notes)
	_update_status("已放置音符 #%d" % index)

func _on_visual_note_moved(index: int) -> void:
	ruler.set_notes(ChartData.notes)
	var note: Dictionary = ChartData.notes[index]
	property_panel.update_selected_note(note, index)
	_update_status("音符已移动 #%d" % index)

func _on_visual_note_resized(index: int) -> void:
	ruler.set_notes(ChartData.notes)
	var note: Dictionary = ChartData.notes[index]
	property_panel.update_selected_note(note, index)
	_update_status("长键时长已修改 #%d [%dms]" % [index, note.get("duration", 0)])

func _on_visual_scroll_changed() -> void:
	ruler.playhead_time = EditorState.scroll_time
	ruler.queue_redraw()
	# 与点击 ruler 定位一致：播放结束后手动滚动视口（轨道区/ruler 滚轮、缩放）算用户重新定位，
	# 取消"从头重播"，下次播放从当前播放头位置开始
	if not audio.playing:
		audio.clear_finished()

# --- Property 信号 ---

func _on_meta_changed() -> void:
	ruler.set_notes(ChartData.notes)
	visual.queue_redraw()

func _on_note_changed(index: int) -> void:
	ruler.set_notes(ChartData.notes)
	_update_status("音符已更新 #%d" % index)

func _on_effect_changed(index: int) -> void:
	visual.queue_redraw()
	_update_status("特效已更新 #%d" % index)

# --- Effect 信号 ---

func _on_visual_effect_selected(index: int, effect: Dictionary) -> void:
	property_panel.set_effect(effect, index)
	_update_status("选中特效 #%d [%s] %dms" % [index, effect.get("type", "?"), effect.get("time", 0)])

func _on_visual_effect_deselected() -> void:
	property_panel.set_meta_mode()
	_update_status("")

# 放置过程中用 set_effect（而不是只刷新）把面板拉回特效模式：
# 中途点 ruler 移动播放头等操作会把面板切回元数据模式，此时仍应继续显示正在放置的特效
func _on_visual_effect_start_set(index: int) -> void:
	if index < 0 or index >= ChartData.effects.size():
		return
	property_panel.set_effect(ChartData.effects[index], index)
	_update_status("特效开始位置 %dms，再次点击设置结束位置" % ChartData.effects[index].get("time", 0))

func _on_visual_effect_end_set(index: int) -> void:
	if index < 0 or index >= ChartData.effects.size():
		return
	property_panel.set_effect(ChartData.effects[index], index)
	_update_status("特效区间已设定 #%d [%d → %dms]" % [
		index,
		ChartData.effects[index].get("time", 0),
		ChartDefs.effect_end_time(ChartData.effects[index]),
	])

## 拖动色带（拖边界改大小 / 拖本体平移）结束后同步面板与状态栏
func _on_visual_effect_adjusted(index: int) -> void:
	if index < 0 or index >= ChartData.effects.size():
		return
	var effect: Dictionary = ChartData.effects[index]
	property_panel.set_effect(effect, index)
	_update_status("特效区间已调整 #%d [%d → %dms]" % [
		index, effect.get("time", 0), ChartDefs.effect_end_time(effect),
	])

func _on_visual_effect_deleted(index: int) -> void:
	# 删除后下标整体前移，面板必须按画布当前的下标重新绑定，否则会写回不存在的下标
	var pending := visual.selected_effect_index
	if visual.effect_placement and pending >= 0 and pending < ChartData.effects.size():
		property_panel.set_effect(ChartData.effects[pending], pending)
	else:
		property_panel.set_meta_mode()
	_update_status("已删除特效 #%d" % index)

# --- Ruler 信号 ---

func _on_playhead_moved(time_ms: int) -> void:
	property_panel.set_meta_mode()
	if audio.playing:
		audio.seek(time_ms)
	else:
		# 播放已结束/暂停时手动定位：以新位置为准，不要再从头重播
		audio.clear_finished()
	_update_status("")

# --- 播放控制 ---

func _toggle_playback() -> void:
	if audio.playing:
		audio.pause_playback()
		_update_transport_controls()
		_update_status("已暂停")
		return

	# 播到末尾自然结束后再按空格：先回到开头，再从头播放
	if audio.finished:
		_rewind_to_start()

	if not audio.start_playback(ruler.playhead_time):
		_update_status("无音频文件，无法播放")
		return

	_update_transport_controls()
	_update_status("播放中...")


## 顶栏停止按钮：仅播放中可用，点击后停止播放并回到谱面起点
func _stop_playback() -> void:
	audio.stop_playback()
	_rewind_to_start()
	_update_transport_controls()
	_update_status("已停止")


## 同步顶栏播放控制按钮：播放中显示暂停图标并启用停止，否则相反
func _update_transport_controls() -> void:
	_was_playing = audio.playing
	_play_pause_button.icon = ICON_PAUSE if audio.playing else ICON_PLAY
	_stop_button.disabled = not audio.playing


## 播放头与视口回到开头（重置滚动目标，ruler 会平滑滚回起点）
func _rewind_to_start() -> void:
	ruler.update_playhead(0)
	EditorState.scroll_time = 0
	EditorState.clamp_scroll()
	ruler.queue_redraw()
	visual.queue_redraw()
	_update_time_label()

# --- 菜单栏 ---

func _setup_menus() -> void:
	var file_menu: PopupMenu = $"Panel/VBoxContainer/Toolbar/MenuBar/File"
	file_menu.id_pressed.connect(_on_file_menu)
	var edit_menu: PopupMenu = $"Panel/VBoxContainer/Toolbar/MenuBar/Edit"
	edit_menu.id_pressed.connect(_on_edit_menu)
	_widen_top_menus()

## PopupMenu 每次弹出都会把窗口压回内容宽度，min_size 无效；
## 改为按统一最小宽度追加上菜单项的右侧内边距，把下拉菜单撑宽
func _widen_top_menus() -> void:
	var menu_bar: MenuBar = $"Panel/VBoxContainer/Toolbar/MenuBar"
	for child in menu_bar.get_children():
		if not child is PopupMenu:
			continue
		var extra: int = TOP_MENU_MIN_WIDTH - int(child.get_contents_minimum_size().x)
		if extra > 0:
			var padding: int = child.get_theme_constant("item_end_padding") + extra
			child.add_theme_constant_override("item_end_padding", padding)

func _on_file_menu(id: int) -> void:
	match id:
		0: 	_confirm_unsaved("谱面有未保存的更改，是否保存？", _new_chart)
		1: 	_confirm_unsaved("谱面有未保存的更改，是否保存？", _file_dialog_open.popup_centered)
		2: _save_chart()
		3: _file_dialog_save.popup_centered()
		6: _export_chart()

func _on_edit_menu(id: int) -> void:
	match id:
		0: _undo()
		1: _redo()

func _undo() -> void:
	if EditorState.undo():
		_after_state_restore()
		_update_status("撤销")

func _redo() -> void:
	if EditorState.redo():
		_after_state_restore()
		_update_status("重做")

func _after_state_restore() -> void:
	property_panel.set_meta_mode()
	visual.cancel_effect_placement()
	visual.deselect()
	visual.queue_redraw()
	ruler.set_notes(ChartData.notes)
	ruler.queue_redraw()

# --- 文件对话框 ---

# 对话框节点、原生对话框开关、文件模式、访问权限与过滤器均已由 MainEditor.tscn 编排，
# 脚本只负责连接各自的选择信号
func _connect_file_dialogs() -> void:
	_file_dialog_open.file_selected.connect(_on_open_file_selected)
	_file_dialog_save.file_selected.connect(_on_save_file_selected)
	_file_dialog_jacket.file_selected.connect(_on_jacket_file_selected)
	_file_dialog_audio.file_selected.connect(_on_audio_file_selected)
	_file_dialog_export.file_selected.connect(_on_export_file_selected)

# --- 文件操作 ---

func _new_chart() -> void:
	audio.stop_playback()
	EditorState.push_undo_state()
	ChartData.new_chart()
	EditorState.mark_saved()
	property_panel.set_meta_mode()
	visual.cancel_effect_placement()
	visual.deselect()
	ruler.set_notes(ChartData.notes)
	_update_status("新建谱面")

func _on_open_file_selected(path: String) -> void:
	audio.stop_playback()
	var result := ChartIO.load_chart(path)
	if not result["ok"]:
		_update_status(result["error"])
		return

	EditorState.push_undo_state()
	ChartData.load_from_dict(result["data"], path)
	ChartData.current_file_path = path
	EditorState.mark_saved()	# 刚载入的内容即「已保存」基准
	_after_chart_loaded(path)

## 载入谱面后的统一收尾：重载音频、修正视口、刷新各控件
func _after_chart_loaded(path: String) -> void:
	audio.load_audio()
	var max_time := ChartData.get_max_scroll_time()
	EditorState.scroll_time = clampi(EditorState.scroll_time, 0, max_time)
	ruler.playhead_time = clampi(ruler.playhead_time, 0, max_time)
	ruler.update_playhead(ruler.playhead_time)
	property_panel.set_meta_mode()
	visual.cancel_effect_placement()
	visual.deselect()
	ruler.set_notes(ChartData.notes)
	_update_status("")

## 保存到当前路径；需要另存为时弹出对话框并返回 false（保存异步完成）
func _save_chart() -> bool:
	if ChartData.current_file_path.is_empty():
		_file_dialog_save.popup_centered()
		return false
	return _do_save(ChartData.current_file_path)

func _on_save_file_selected(path: String) -> void:
	_do_save(path)

func _do_save(path: String) -> bool:
	# to_dict 按「保存到哪儿」算资产的相对路径；另存为时目标与 current_file_path 不同，
	# 所以传目标路径，而不是让它去读那个字段
	var result := ChartIO.save_chart(path, ChartData.to_dict(path))
	if not result["ok"]:
		_update_status(result["error"])
		# 保存失败：放弃挂起的操作（如退出），避免带着未保存的改动继续
		_pending_action = Callable()
		return false
	ChartData.current_file_path = path
	EditorState.mark_saved()
	_update_status("已保存")
	_flush_pending_action()
	return true

func _on_jacket_browse() -> void:
	_file_dialog_jacket.popup_centered()

func _on_jacket_file_selected(path: String) -> void:
	EditorState.push_undo_state()
	ChartData.jacket_path = path
	property_panel.refresh()

func _on_audio_browse() -> void:
	_file_dialog_audio.popup_centered()

func _on_audio_file_selected(path: String) -> void:
	audio.pause_playback()
	EditorState.push_undo_state()
	ChartData.audio_path = path
	audio.load_audio()
	var max_time := ChartData.get_max_scroll_time()
	ruler.playhead_time = clampi(ruler.playhead_time, 0, max_time)
	EditorState.scroll_time = clampi(EditorState.scroll_time, 0, max_time)
	ruler.update_playhead(ruler.playhead_time)
	property_panel.refresh()

## 「取播放头」：把播放头当前位置回填成预览开始 / 结束时间
func _on_preview_capture_requested(is_end: bool) -> void:
	var time_ms := maxi(ruler.playhead_time, 0)
	EditorState.push_undo_state()
	if is_end:
		ChartData.preview_end_ms = time_ms
	else:
		ChartData.preview_ms = time_ms
	property_panel.refresh()
	_update_status("预览%s时间已设为 %dms" % ["结束" if is_end else "开始", time_ms])

# --- 导出 ---

func _export_chart() -> void:
	var missing := ChartDefs.missing_export_fields({
		"title": ChartData.title,
		"audio_path": ChartData.audio_path,
		"jacket_path": ChartData.jacket_path,
	})

	if not missing.is_empty():
		var msg := "以下内容未填写完毕:\n"
		for field in missing:
			msg += "  · " + field + "\n"
		msg += "请在属性面板中填写后重试"
		_show_warning(msg)
		return

	_file_dialog_export.current_file = ChartData.title + ChartIO.EXTENSION
	_file_dialog_export.popup_centered()

func _on_export_file_selected(path: String) -> void:
	var final_path := ChartIO.ensure_extension(path)
	# 导出包里 AudioPath / JacketPath 会被剔除（素材随包携带），传目标路径只为保持一致性
	var result := ChartIO.export_lpz(
		final_path, ChartData.to_dict(final_path), ChartData.audio_path, ChartData.jacket_path
	)
	if result["ok"]:
		_update_status("导出成功: %s" % final_path.get_file())
		return
	_show_warning("导出失败：%s" % result["error"])
# 使用场景中的提示弹窗节点，内容按需填充
func _show_warning(text: String) -> void:
	_warning_dialog.dialog_text = text
	_warning_dialog.popup_centered()

# --- 未保存更改确认 ---

# ConfirmDialog 的三个按钮语义：
#   保存   （确定按钮）        → 保存成功后再继续
#   不保存 （custom_action）   → 放弃改动直接继续
#   取消   （取消按钮 / ESC）  → 中止本次操作
func _setup_confirm_dialog() -> void:
	# 第三个按钮只能运行时添加（AcceptDialog 的自定义按钮无法在场景里编排）
	_confirm_dialog.add_button("不保存", true, "discard")
	_confirm_dialog.confirmed.connect(_on_unsaved_save)
	_confirm_dialog.canceled.connect(_on_unsaved_cancel)
	_confirm_dialog.custom_action.connect(_on_unsaved_custom)
	_file_dialog_save.canceled.connect(_on_save_dialog_canceled)

## 有未保存编辑时弹窗询问，确认后才执行 action；无改动时直接执行
func _confirm_unsaved(message: String, action: Callable) -> void:
	if not EditorState.is_dirty():
		action.call()
		return
	_pending_action = action
	_confirm_dialog.dialog_text = message
	_confirm_dialog.popup_centered()

func _on_unsaved_save() -> void:
	_save_chart()	# 走 _do_save()：保存成功即继续，需另存为时由保存对话框收尾

func _on_unsaved_cancel() -> void:
	_pending_action = Callable()

func _on_unsaved_custom(action: StringName) -> void:
	if action != &"discard":
		return
	_confirm_dialog.hide()	# 自定义按钮不像确定/取消那样自动关闭弹窗
	_flush_pending_action()

## 另存为对话框被取消：挂起的操作用户没确认，直接作废
func _on_save_dialog_canceled() -> void:
	_pending_action = Callable()

func _flush_pending_action() -> void:
	var action := _pending_action
	_pending_action = Callable()
	if action.is_valid():
		action.call()

# --- 退出 ---

## 退出前确认：有未保存编辑时询问是否保存
func _request_quit() -> void:
	_confirm_unsaved("谱面有未保存的更改，是否保存？", _quit_now)

func _quit_now() -> void:
	audio.stop_playback()
	get_tree().quit()

# --- 状态栏 ---

func _update_status(text: String) -> void:
	if status_label:
		status_label.text = text

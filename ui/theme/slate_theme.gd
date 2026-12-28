@tool
class_name SlateTheme
extends Theme

# 录音棚静灰（Studio Slate）主题：把 SlateTokens 组装成 Godot Theme。
# 资源本体是 slate_theme.tres（只挂了本脚本），项目通过 gui/theme/custom 全局加载。

func _init() -> void:
	default_font = _build_font()
	default_font_size = SlateTokens.FONT_SIZE_BODY
	_setup_labels()
	_setup_buttons()
	_setup_line_edit()
	_setup_spin_box()
	_setup_option_button()
	_setup_check_box()
	_setup_menus()
	_setup_panels()
	_setup_scroll()
	_setup_windows()
	_setup_tooltips()


func _build_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"Segoe UI Variable Text", "Segoe UI", "Microsoft YaHei UI", "Microsoft YaHei",
		"PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "Noto Sans SC",
		"WenQuanYi Micro Hei", "sans-serif",
	])
	font.allow_system_fallback = true
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return font


func _flat(bg: Color, border: Color = Color.TRANSPARENT, border_width: int = 0,
		radius: int = SlateTokens.RADIUS_SM, pad_h: int = 0, pad_v: int = 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.border_width_left = border_width
	box.border_width_top = border_width
	box.border_width_right = border_width
	box.border_width_bottom = border_width
	box.corner_radius_top_left = radius
	box.corner_radius_top_right = radius
	box.corner_radius_bottom_left = radius
	box.corner_radius_bottom_right = radius
	box.content_margin_left = pad_h
	box.content_margin_right = pad_h
	box.content_margin_top = pad_v
	box.content_margin_bottom = pad_v
	return box


## 焦点环：只画边框、不填充，叠在控件当前状态样式之上
func _focus(radius: int = SlateTokens.RADIUS_SM) -> StyleBoxFlat:
	var box := _flat(Color.TRANSPARENT, SlateTokens.ACCENT, 1, radius)
	box.draw_center = false
	return box


# --- 文本 ---

func _setup_labels() -> void:
	set_color("font_color", "Label", SlateTokens.TEXT_PRIMARY)
	set_font_size("font_size", "Label", SlateTokens.FONT_SIZE_BODY)

	set_type_variation(&"FieldLabel", &"Label")
	set_color("font_color", "FieldLabel", SlateTokens.TEXT_SECONDARY)
	set_font_size("font_size", "FieldLabel", SlateTokens.FONT_SIZE_SMALL)

	set_type_variation(&"StatusLabel", &"Label")
	set_color("font_color", "StatusLabel", SlateTokens.TEXT_SECONDARY)
	set_font_size("font_size", "StatusLabel", SlateTokens.FONT_SIZE_STATUS)


# --- 按钮 ---

func _setup_buttons() -> void:
	_setup_button_styles(&"Button")

	set_type_variation(&"ToolItemButton", &"Button")
	set_font_size("font_size", "ToolItemButton", SlateTokens.FONT_SIZE_BODY)
	set_color("font_color", "ToolItemButton", SlateTokens.TEXT_SECONDARY)
	set_color("font_hover_color", "ToolItemButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_pressed_color", "ToolItemButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_pressed_color", "ToolItemButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_focus_color", "ToolItemButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_disabled_color", "ToolItemButton", SlateTokens.TEXT_DISABLED)
	set_color("icon_normal_color", "ToolItemButton", SlateTokens.TEXT_SECONDARY)
	set_color("icon_hover_color", "ToolItemButton", SlateTokens.TEXT_PRIMARY)
	set_color("icon_pressed_color", "ToolItemButton", SlateTokens.ACCENT)
	set_color("icon_hover_pressed_color", "ToolItemButton", SlateTokens.ACCENT)
	set_color("icon_focus_color", "ToolItemButton", SlateTokens.TEXT_PRIMARY)
	set_color("icon_disabled_color", "ToolItemButton", SlateTokens.TEXT_DISABLED)
	set_constant("h_separation", "ToolItemButton", 8)
	set_constant("icon_max_width", "ToolItemButton", SlateTokens.ICON_SIZE)

	var idle := _flat(SlateTokens.PANEL, Color.TRANSPARENT, 0, SlateTokens.RADIUS_SM,
		SlateTokens.PAD_H, 9)
	var hover := _flat(SlateTokens.RAISED, SlateTokens.BORDER, 1, SlateTokens.RADIUS_SM,
		SlateTokens.PAD_H, 9)
	var selected := _flat(SlateTokens.RAISED, SlateTokens.ACCENT, 0, SlateTokens.RADIUS_SM,
		SlateTokens.PAD_H, 9)
	selected.border_width_left = 3
	set_stylebox("normal", "ToolItemButton", idle)
	set_stylebox("hover", "ToolItemButton", hover)
	set_stylebox("pressed", "ToolItemButton", selected)
	set_stylebox("disabled", "ToolItemButton", idle)
	set_stylebox("focus", "ToolItemButton", _focus())

	# 顶栏播放控制按钮：只有图标的扁平按钮，尺寸由场景里的 custom_minimum_size 决定
	set_type_variation(&"TransportButton", &"Button")
	set_color("icon_normal_color", "TransportButton", SlateTokens.TEXT_PRIMARY)
	set_color("icon_hover_color", "TransportButton", SlateTokens.TEXT_PRIMARY)
	set_color("icon_pressed_color", "TransportButton", SlateTokens.ACCENT)
	set_color("icon_hover_pressed_color", "TransportButton", SlateTokens.ACCENT)
	set_color("icon_focus_color", "TransportButton", SlateTokens.TEXT_PRIMARY)
	set_color("icon_disabled_color", "TransportButton", SlateTokens.TEXT_DISABLED)
	set_constant("h_separation", "TransportButton", 0)
	set_constant("icon_max_width", "TransportButton", 22)
	set_stylebox("normal", "TransportButton",
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 6))
	set_stylebox("hover", "TransportButton",
		_flat(SlateTokens.RAISED_HOVER, Color.TRANSPARENT, 0, 6))
	set_stylebox("pressed", "TransportButton",
		_flat(SlateTokens.ACCENT_TINT, SlateTokens.ACCENT, 1, 6))
	set_stylebox("disabled", "TransportButton",
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 6))
	set_stylebox("focus", "TransportButton", _focus(6))

	# 顶栏右侧自绘窗口控制按钮：无边框窗口的最小化 / 最大化还原 / 关闭
	set_type_variation(&"WindowButton", &"Button")
	set_color("icon_normal_color", "WindowButton", SlateTokens.TEXT_SECONDARY)
	set_color("icon_hover_color", "WindowButton", SlateTokens.TEXT_PRIMARY)
	set_color("icon_pressed_color", "WindowButton", SlateTokens.TEXT_PRIMARY)
	set_color("icon_hover_pressed_color", "WindowButton", SlateTokens.TEXT_PRIMARY)
	set_color("icon_focus_color", "WindowButton", SlateTokens.TEXT_PRIMARY)
	set_constant("h_separation", "WindowButton", 0)
	set_constant("icon_max_width", "WindowButton", 16)
	set_stylebox("normal", "WindowButton",
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 6))
	set_stylebox("hover", "WindowButton",
		_flat(SlateTokens.RAISED_HOVER, Color.TRANSPARENT, 0, 6))
	set_stylebox("pressed", "WindowButton",
		_flat(SlateTokens.SUNKEN, Color.TRANSPARENT, 0, 6))
	set_stylebox("focus", "WindowButton", _focus(6))

	set_type_variation(&"WindowCloseButton", &"WindowButton")
	set_color("icon_hover_color", "WindowCloseButton", Color.WHITE)
	set_color("icon_pressed_color", "WindowCloseButton", Color.WHITE)
	set_color("icon_hover_pressed_color", "WindowCloseButton", Color.WHITE)
	set_stylebox("hover", "WindowCloseButton",
		_flat(SlateTokens.DANGER, Color.TRANSPARENT, 0, 6))
	set_stylebox("pressed", "WindowCloseButton",
		_flat(SlateTokens.DANGER.darkened(0.15), Color.TRANSPARENT, 0, 6))


func _setup_button_styles(type: StringName) -> void:
	set_font_size("font_size", type, SlateTokens.FONT_SIZE_BODY)
	set_color("font_color", type, SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_color", type, SlateTokens.TEXT_PRIMARY)
	set_color("font_pressed_color", type, SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_pressed_color", type, SlateTokens.TEXT_PRIMARY)
	set_color("font_focus_color", type, SlateTokens.TEXT_PRIMARY)
	set_color("font_disabled_color", type, SlateTokens.TEXT_DISABLED)
	set_color("icon_normal_color", type, SlateTokens.TEXT_SECONDARY)
	set_color("icon_hover_color", type, SlateTokens.TEXT_PRIMARY)
	set_color("icon_pressed_color", type, SlateTokens.ACCENT)
	set_color("icon_hover_pressed_color", type, SlateTokens.ACCENT)
	set_color("icon_focus_color", type, SlateTokens.TEXT_PRIMARY)
	set_color("icon_disabled_color", type, SlateTokens.TEXT_DISABLED)
	set_constant("h_separation", type, 8)
	set_constant("icon_max_width", type, SlateTokens.ICON_SIZE)

	var pad_h := SlateTokens.PAD_H
	var pad_v := SlateTokens.PAD_V
	set_stylebox("normal", type,
		_flat(SlateTokens.RAISED, SlateTokens.BORDER, 1, SlateTokens.RADIUS_SM, pad_h, pad_v))
	set_stylebox("hover", type,
		_flat(SlateTokens.RAISED_HOVER, SlateTokens.BORDER, 1, SlateTokens.RADIUS_SM, pad_h, pad_v))
	set_stylebox("pressed", type,
		_flat(SlateTokens.SUNKEN, SlateTokens.ACCENT, 1, SlateTokens.RADIUS_SM, pad_h, pad_v))
	set_stylebox("disabled", type,
		_flat(SlateTokens.SUNKEN, SlateTokens.BORDER_SUBTLE, 1, SlateTokens.RADIUS_SM, pad_h, pad_v))
	set_stylebox("focus", type, _focus())


# --- 输入控件 ---

func _setup_line_edit() -> void:
	set_font_size("font_size", "LineEdit", SlateTokens.FONT_SIZE_BODY)
	set_color("font_color", "LineEdit", SlateTokens.TEXT_PRIMARY)
	set_color("font_selected_color", "LineEdit", SlateTokens.TEXT_PRIMARY)
	set_color("font_uneditable_color", "LineEdit", SlateTokens.TEXT_DISABLED)
	set_color("font_placeholder_color", "LineEdit", SlateTokens.TEXT_DISABLED)
	set_color("caret_color", "LineEdit", SlateTokens.ACCENT)
	set_color("selection_color", "LineEdit", Color(SlateTokens.ACCENT, 0.3))
	set_color("clear_button_color", "LineEdit", SlateTokens.TEXT_SECONDARY)
	set_color("clear_button_color_pressed", "LineEdit", SlateTokens.ACCENT)
	set_constant("caret_width", "LineEdit", 1)
	set_stylebox("normal", "LineEdit",
		_flat(SlateTokens.SUNKEN, SlateTokens.BORDER_SUBTLE, 1, SlateTokens.RADIUS_SM, 12, 7))
	set_stylebox("focus", "LineEdit", _focus())
	set_stylebox("read_only", "LineEdit",
		_flat(SlateTokens.CANVAS, SlateTokens.BORDER_SUBTLE, 1, SlateTokens.RADIUS_SM, 12, 7))


func _setup_spin_box() -> void:
	set_constant("buttons_width", "SpinBox", 24)
	set_constant("field_and_buttons_separation", "SpinBox", 0)
	set_constant("buttons_vertical_separation", "SpinBox", 0)
	set_constant("set_min_buttons_width_from_icons", "SpinBox", false)

	var hover := _flat(SlateTokens.RAISED, Color.TRANSPARENT, 0, SlateTokens.RADIUS_SM)
	var pressed := _flat(SlateTokens.ACCENT_TINT, Color.TRANSPARENT, 0, SlateTokens.RADIUS_SM)
	for prefix in ["up_background", "down_background"]:
		set_stylebox(prefix, "SpinBox", StyleBoxEmpty.new())
		set_stylebox(prefix + "_hovered", "SpinBox", hover)
		set_stylebox(prefix + "_pressed", "SpinBox", pressed)
		set_stylebox(prefix + "_disabled", "SpinBox", StyleBoxEmpty.new())
	for icon in ["up_icon_modulate", "down_icon_modulate"]:
		set_color(icon, "SpinBox", SlateTokens.TEXT_SECONDARY)
		set_color(icon.replace("_icon_modulate", "_hover_icon_modulate"), "SpinBox", SlateTokens.ACCENT)
		set_color(icon.replace("_icon_modulate", "_pressed_icon_modulate"), "SpinBox", SlateTokens.ACCENT)
		set_color(icon.replace("_icon_modulate", "_disabled_icon_modulate"), "SpinBox", SlateTokens.TEXT_DISABLED)
	set_stylebox("field_and_buttons_separator", "SpinBox", StyleBoxEmpty.new())
	set_stylebox("up_down_buttons_separator", "SpinBox", StyleBoxEmpty.new())


func _setup_option_button() -> void:
	set_font_size("font_size", "OptionButton", SlateTokens.FONT_SIZE_BODY)
	set_color("font_color", "OptionButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_color", "OptionButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_pressed_color", "OptionButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_pressed_color", "OptionButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_focus_color", "OptionButton", SlateTokens.TEXT_PRIMARY)
	set_color("font_disabled_color", "OptionButton", SlateTokens.TEXT_DISABLED)
	set_constant("h_separation", "OptionButton", 8)
	set_constant("arrow_margin", "OptionButton", 8)

	var pad_h := SlateTokens.PAD_H
	var pad_v := SlateTokens.PAD_V
	var states := {
		"normal": _flat(SlateTokens.SUNKEN, SlateTokens.BORDER_SUBTLE, 1, SlateTokens.RADIUS_SM, pad_h, pad_v),
		"hover": _flat(SlateTokens.PANEL, SlateTokens.BORDER, 1, SlateTokens.RADIUS_SM, pad_h, pad_v),
		"pressed": _flat(SlateTokens.SUNKEN, SlateTokens.ACCENT, 1, SlateTokens.RADIUS_SM, pad_h, pad_v),
		"disabled": _flat(SlateTokens.SUNKEN, SlateTokens.BORDER_SUBTLE, 1, SlateTokens.RADIUS_SM, pad_h, pad_v),
	}
	for state in states:
		set_stylebox(state, "OptionButton", states[state])
		set_stylebox(state + "_mirrored", "OptionButton", states[state])
	set_stylebox("focus", "OptionButton", _focus())


func _setup_check_box() -> void:
	set_font_size("font_size", "CheckBox", SlateTokens.FONT_SIZE_BODY)
	set_color("font_color", "CheckBox", SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_color", "CheckBox", SlateTokens.TEXT_PRIMARY)
	set_color("font_pressed_color", "CheckBox", SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_pressed_color", "CheckBox", SlateTokens.TEXT_PRIMARY)
	set_color("font_focus_color", "CheckBox", SlateTokens.TEXT_PRIMARY)
	set_color("font_disabled_color", "CheckBox", SlateTokens.TEXT_DISABLED)
	set_color("checkbox_checked_color", "CheckBox", SlateTokens.ACCENT)
	set_color("checkbox_unchecked_color", "CheckBox", SlateTokens.TEXT_SECONDARY)
	set_constant("h_separation", "CheckBox", 10)
	for state in ["normal", "pressed", "disabled", "hover", "hover_pressed", "focus"]:
		set_stylebox(state, "CheckBox", StyleBoxEmpty.new())


# --- 菜单 ---

func _setup_menus() -> void:
	set_font_size("font_size", "MenuBar", SlateTokens.FONT_SIZE_BODY)
	set_color("font_color", "MenuBar", SlateTokens.TEXT_SECONDARY)
	set_color("font_hover_color", "MenuBar", SlateTokens.TEXT_PRIMARY)
	set_color("font_pressed_color", "MenuBar", SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_pressed_color", "MenuBar", SlateTokens.TEXT_PRIMARY)
	set_color("font_focus_color", "MenuBar", SlateTokens.TEXT_PRIMARY)
	set_color("font_disabled_color", "MenuBar", SlateTokens.TEXT_DISABLED)
	set_constant("h_separation", "MenuBar", 4)
	set_stylebox("normal", "MenuBar",
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, SlateTokens.RADIUS_SM, 12, 7))
	set_stylebox("hover", "MenuBar",
		_flat(SlateTokens.RAISED, Color.TRANSPARENT, 0, SlateTokens.RADIUS_SM, 12, 7))
	set_stylebox("pressed", "MenuBar",
		_flat(SlateTokens.ACCENT_TINT, SlateTokens.ACCENT, 1, SlateTokens.RADIUS_SM, 12, 7))
	set_stylebox("disabled", "MenuBar",
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, SlateTokens.RADIUS_SM, 12, 7))

	set_font_size("font_size", "PopupMenu", SlateTokens.FONT_SIZE_BODY)
	set_color("font_color", "PopupMenu", SlateTokens.TEXT_PRIMARY)
	set_color("font_hover_color", "PopupMenu", SlateTokens.TEXT_PRIMARY)
	set_color("font_accelerator_color", "PopupMenu", SlateTokens.TEXT_SECONDARY)
	set_color("font_disabled_color", "PopupMenu", SlateTokens.TEXT_DISABLED)
	set_color("font_separator_color", "PopupMenu", SlateTokens.TEXT_SECONDARY)
	set_constant("v_separation", "PopupMenu", 6)
	set_constant("h_separation", "PopupMenu", 10)
	set_constant("indent", "PopupMenu", 10)
	set_constant("item_start_padding", "PopupMenu", 8)
	set_constant("item_end_padding", "PopupMenu", 8)
	set_stylebox("panel", "PopupMenu",
		_flat(SlateTokens.RAISED, SlateTokens.BORDER, 1, SlateTokens.RADIUS_MD, 6, 6))
	set_stylebox("hover", "PopupMenu",
		_flat(SlateTokens.RAISED_HOVER, Color.TRANSPARENT, 0, SlateTokens.RADIUS_SM, 8, 5))
	var sep := StyleBoxLine.new()
	sep.color = SlateTokens.BORDER
	sep.thickness = 1
	set_stylebox("separator", "PopupMenu", sep)
	set_stylebox("labeled_separator_left", "PopupMenu", sep)
	set_stylebox("labeled_separator_right", "PopupMenu", sep)


# --- 面板与容器 ---

func _setup_panels() -> void:
	set_stylebox("panel", "Panel", _flat(SlateTokens.PANEL, SlateTokens.BORDER, 1))
	set_stylebox("panel", "PanelContainer",
		_flat(SlateTokens.PANEL, SlateTokens.BORDER, 1, SlateTokens.RADIUS_MD, 12, 12))
	set_constant("separation", "VBoxContainer", 6)
	set_constant("separation", "HBoxContainer", 6)
	set_stylebox("panel", "PopupPanel",
		_flat(SlateTokens.RAISED, SlateTokens.BORDER, 1, SlateTokens.RADIUS_MD))

	set_type_variation(&"PropertySurface", &"Panel")
	var property := _flat(SlateTokens.PANEL, SlateTokens.BORDER, 0)
	property.border_width_left = 1
	set_stylebox("panel", "PropertySurface", property)

	set_type_variation(&"ToolDock", &"Panel")
	var dock := _flat(SlateTokens.PANEL, SlateTokens.BORDER, 0)
	dock.border_width_right = 1
	set_stylebox("panel", "ToolDock", dock)

	set_type_variation(&"StatusBarPanel", &"Panel")
	var status := _flat(SlateTokens.PANEL, SlateTokens.BORDER, 0)
	status.border_width_top = 1
	set_stylebox("panel", "StatusBarPanel", status)

	# 顶栏居中播放控制条的底板：圆角胶囊，内部由按钮 / 时间 / 按钮分段排布
	set_type_variation(&"TransportBar", &"PanelContainer")
	set_stylebox("panel", "TransportBar",
		_flat(SlateTokens.RAISED, SlateTokens.BORDER_SUBTLE, 1, 8, 2, 2))

	var line := StyleBoxLine.new()
	line.color = SlateTokens.BORDER
	line.thickness = 1
	set_stylebox("separator", "HSeparator", line)
	set_stylebox("separator", "VSeparator", line)


func _setup_scroll() -> void:
	set_stylebox("panel", "ScrollContainer",
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0, 14, 12))
	set_stylebox("focus", "ScrollContainer", StyleBoxEmpty.new())

	var track := _flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 5, 5, 5)
	var grabber := _flat(SlateTokens.BORDER, Color.TRANSPARENT, 0, 4, 4, 4)
	var grabber_hover := _flat(Color("#4b4c56"), Color.TRANSPARENT, 0, 4, 4, 4)
	var grabber_pressed := _flat(SlateTokens.ACCENT, Color.TRANSPARENT, 0, 4, 4, 4)
	for type in [&"VScrollBar", &"HScrollBar"]:
		set_stylebox("scroll", type, track)
		set_stylebox("scroll_focus", type, track)
		set_stylebox("grabber", type, grabber)
		set_stylebox("grabber_highlight", type, grabber_hover)
		set_stylebox("grabber_pressed", type, grabber_pressed)


# --- 弹窗与提示 ---

func _setup_windows() -> void:
	set_font_size("title_font_size", "Window", SlateTokens.FONT_SIZE_BODY)
	set_color("title_color", "Window", SlateTokens.TEXT_PRIMARY)
	set_constant("title_height", "Window", 40)
	var border := _flat(SlateTokens.PANEL, SlateTokens.BORDER, 1, SlateTokens.RADIUS_MD)
	border.expand_margin_top = 40.0
	set_stylebox("embedded_border", "Window", border)
	var unfocused := _flat(SlateTokens.PANEL, SlateTokens.BORDER_SUBTLE, 1, SlateTokens.RADIUS_MD)
	unfocused.expand_margin_top = 40.0
	set_stylebox("embedded_unfocused_border", "Window", unfocused)

	set_font_size("font_size", "AcceptDialog", SlateTokens.FONT_SIZE_BODY)
	set_stylebox("panel", "AcceptDialog",
		_flat(SlateTokens.PANEL, SlateTokens.BORDER, 1, SlateTokens.RADIUS_MD, 20, 18))
	set_constant("buttons_separation", "AcceptDialog", 10)


func _setup_tooltips() -> void:
	set_font_size("font_size", "TooltipLabel", SlateTokens.FONT_SIZE_SMALL)
	set_color("font_color", "TooltipLabel", SlateTokens.TEXT_PRIMARY)
	set_stylebox("panel", "TooltipPanel",
		_flat(SlateTokens.RAISED, SlateTokens.BORDER, 1, 3, 10, 7))

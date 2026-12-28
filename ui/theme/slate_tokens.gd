@tool
class_name SlateTokens
extends RefCounted

# 录音棚静灰（Studio Slate）设计 token。
# 界面主题（slate_theme.gd）与自绘画布（visual_renderer.gd / ruler.gd）共用同一套值。

# --- 表面层级 ---
const CANVAS := Color("#101012")
const TRACK_BG := Color("#0e0e10")
const SUNKEN := Color("#151518")
const PANEL := Color("#1b1b1f")
const RAISED := Color("#242428")
const RAISED_HOVER := Color("#2c2d32")
const BORDER := Color("#33343a")
const BORDER_SUBTLE := Color("#2a2b30")

# --- 文字 ---
const TEXT_PRIMARY := Color("#e4e4e7")
const TEXT_SECONDARY := Color("#8f9099")
const TEXT_DISABLED := Color("#5f6068")

# --- 强调（仅用于焦点、选中指示与播放头） ---
const ACCENT := Color("#58c4dd")
const ACCENT_HOVER := Color("#72d0e6")
const ACCENT_PRESSED := Color("#42a9c1")
const ACCENT_TINT := Color(0.345, 0.769, 0.867, 0.16)
const DANGER := Color("#e06c75")

# --- 字号 ---
const FONT_SIZE_SMALL: int = 13
const FONT_SIZE_BODY: int = 15
const FONT_SIZE_TITLE: int = 17
const FONT_SIZE_STATUS: int = 14

# --- 形状与间距 ---
const RADIUS_SM: int = 2
const RADIUS_MD: int = 4
const PAD_H: int = 14
const PAD_V: int = 7
const ICON_SIZE: int = 24

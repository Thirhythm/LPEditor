# LPEditor

Godot 4.7 谱面编辑器（4 键下落式）：加载音频、在轨道区摆放音符、编辑谱面元数据，并导出 `.lpz` 谱面包。

## 运行

- 用 Godot 4.7+ 打开本目录（`project.godot`）
- 主场景：`res://ui/main_editor/main_editor.tscn`

常用操作：

| 操作 | 快捷键 / 方式 |
| --- | --- |
| 播放 / 暂停 | `Space` |
| 从开头重播 | 播放结束后按 `Space`：未手动移动视口时跳回开头，移动过则从当前播放头位置播放 |
| 保存 / 另存为 | `Ctrl+S`（已有路径就直接覆盖）/ `Ctrl+Shift+S` |
| 撤销 / 重做 | `Ctrl+Z` / `Ctrl+Y` |
| 删除选中项 | `Delete`（音符或特效） |
| 滚动视口 | 滚轮 |
| 缩放 | `Ctrl` + 滚轮 |
| 切换工具 | `G` 选择模式；`1` ~ `5` 依次切到蓝键 / 黄键 / 红键 / 长键 / 心键 |
| 快速放蓝键 | `D` / `F` / `J` / `K` 在 1 / 2 / 3 / 4 号轨道的判定线位置各放一个蓝键（不用先切到蓝键工具） |
| 放置音符 | 先在工具栏选择类型，再点击轨道区 |
| 移动 / 改长键时长 | 拖拽音符本体 / 拖拽长键尾部 |
| 删除音符 | 右键点击音符 |
| 添加特效 | 在「行为」分类点「添加特效」，再在轨道区点击开始位置，然后点击结束位置 |
| 调整特效区间 | 拖动色带的开始 / 结束边界线改对应端点，拖动色带本体整体平移 |
| 编辑 / 删除特效 | 点击特效色带选中后改右侧面板；右键色带或选中后按 `Delete` 删除 |
| 设置可变 BPM | 在「行为」分类点「曲速」，再左键点击轨道放置变化点：默认值为属性面板 BPM 并立即编辑，Enter 或点击外部应用、Esc 恢复原值；双击数值修改，右键点击左侧「BPM」删除 |
| 退出 | 顶栏右上角 × 按钮或 Alt+F4：有未保存的改动时询问「保存 / 不保存 / 取消」 |
| 移动 / 最大化还原窗口 | 拖动顶栏空白处（最大化时拖动会自动还原）/ 双击顶栏空白处或点右上角按钮（窗口无系统标题栏） |
| 缩放窗口 | 拖动窗口四边或四角（窗口化时，最小 1024×640） |
| 查看预览 | 勾选轨道区右上角「查看预览」：显示 4 轨下落式实时预览悬浮窗（跟随播放头）；拖窗体移动，拖右下角缩放 |

## 目录结构

```
assets/icons/            图标资源
audio/                   音频播放
  audio_manager.gd         播放 / 暂停 / 定位，缓存音频流并把分析结果写入 ChartData
core/                    纯逻辑层：不依赖场景树，可脱离编辑器测试
  chart_defs.gd            常量与纯函数（轨道、量化、配色、导出校验）
  chart_data.gd            谱面文档：元数据 + 音符 + 序列化（全部静态成员）
  chart_io.gd              谱面读写与 .lpz 导出（随包资源分块写入）
  editor_state.gd          编辑会话：视口、量化、选区、撤销（全部静态成员）
  undo_history.gd          通用快照式撤销栈
  wav_reader.gd            WAV(RIFF/PCM) 单次解析、波形降采样与预聚合档位
docs/                    架构说明
tests/                   测试套件（`test_*.gd`，自动发现）
ui/                      界面层，按功能分目录，场景与脚本放在一起
  theme/                   Studio Slate 主题：slate_tokens.gd 设计 token、slate_theme.gd/.tres 全局 Theme
  main_editor/             main_editor.tscn 主场景 + 控制器
                           window_frame.gd 无边框窗口外框（拖动 / 缩放 / 最大化还原 / 关闭）
  visual/                  轨道编辑区
                           visual.gd 交互 / visual_geometry.gd 换算
                           visual_hit_test.gd 命中检测 / visual_renderer.gd 绘制
  ruler/                   顶部标尺：波形（按缩放选预聚合档位）、音符缩略图、播放头
  property_panel/          属性面板（元数据 / 音符 / 特效 / 编辑器设置）
  preview/                 悬浮预览窗：4 轨下落式实时预览（固定速度、模拟轨道变换 / 心跳特效）
  tool_list/               工具栏列表组件
```

## 架构与数据流

```
ui/*  ──读取/写入──>  ChartData（谱面文档）      静态类
  │                   EditorState（编辑会话）    静态类
  └──调用──────────>  AudioManager / VisualRenderer / VisualGeometry / VisualHitTest
                        └──> core 纯逻辑：WavReader / ChartIO / UndoHistory / ChartDefs
```

- `ChartData` 承载「一份谱面」：元数据、音符、特效、可变 BPM 变化点（`TimingPoints`）、音频时长与波形、当前文件路径。
- `EditorState` 承载「一次编辑会话」：滚动位置、缩放、量化与吸附、选区，以及撤销/重做；
  撤销快照 = 文档字段 + 会话设置，所以「撤销一次属性面板改动」不会丢失量化设置。
- 两者都是**类静态成员**（`ChartData.title`、`EditorState.scroll_time`），因此不依赖
  autoload 注册与场景树，可直接被任意层引用，也能在测试里独立驱动。
- `core/` 不反向依赖 `ui/`；`ui/` 之间通过信号与公开方法通信，不直接访问彼此内部状态。

更完整的说明见 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)。

## 测试

测试位于 `res://tests/`，每个文件继承 `McpTestSuite`（需带 `@tool`），方法名以 `test_` 开头。

在 Godot 内通过 Godot AI 插件的 `test_run` 工具运行（可指定套件，例如 `suite: "chart_defs"`）。

当前覆盖 6 个套件 / 109 个用例：

| 套件 | 覆盖内容 |
| --- | --- |
| `chart_defs` | 拍点换算、量化吸附、可变 BPM 变化点整理 / 分段生效 / 分段吸附 / 文本格式、音符构造、颜色、到达判定线的音符统计、资产路径相对化与还原、特效类型与配色、特效构造与 changed 校正、整数收敛、导出校验 |
| `chart_data` | 序列化往返、General 元数据字段（含旧 `Producer` 回退与坏值收敛）、TimingPoints 读写与收敛、资产路径相对化/还原、深拷贝快照、滚动范围计算（音符与特效）、音频分析写入与波形预聚合档位 |
| `editor_state` | 撤销/重做、重做链作废、选区清理、缩放与滚动钳制、分段 BPM 吸附、未保存更改判定 |
| `wav_reader` | 波形降采样峰值、预聚合 mipmap、单次解析同时产出可播放流与分析结果、缺失文件与非 WAV 数据的错误路径 |
| `visual_geometry` | 时间 ↔ Y 换算、轨道命中、左侧边栏与 BPM 标记矩形、可见范围、吸附 |
| `visual_hit_test` | 音符 / 长键 / 特效本体 / 特效边界的命中与层级优先级、BPM 标记与数值命中区 |

## 代码约定

- 缩进用 **Tab**，换行符 **LF**（与 `.gitattributes` 一致）。
- 目录与文件名使用 `snake_case`；一个功能一个目录，场景与其脚本同目录。
- 界面控件一律在场景（`.tscn`）中编排，脚本只做 `@onready` 引用与信号连接，不用 `Control.new()` 搭界面。
- 界面样式统一走 `ui/theme/`：配色、字号、间距取 `SlateTokens`，控件样式在 `SlateTheme` 中按类型或变体定义（如 `ToolItemButton`、`FieldLabel`、`PropertySurface`），`.tscn` 用 `theme_type_variation` 引用，不再写内联 `theme_override_*`。
- `core/` 脚本带 `@tool`，便于编辑器内解析与单元测试。
- 新增 `class_name` 脚本后，让编辑器执行一次文件系统扫描（编辑器重新获得焦点即可）后再引用它。

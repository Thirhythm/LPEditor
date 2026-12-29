# 架构说明

本文说明 LPEditor 的分层、数据流与重构后的目录约定，供后续维护者快速定位代码。

## 1. 分层

```
core/    纯逻辑，无场景树依赖（可单测）
audio/   播放与音频分析，桥接 core 与 Godot 音频 API
ui/      界面：场景 + 控件脚本，按功能分目录
tests/   针对 core 与可测 UI 逻辑的测试套件
```

依赖方向单向向下：`ui/` → `audio/` → `core/`。`core/` 中任何文件都不应 `get_node`、不引用节点路径、不读取场景。

## 2. 两个核心静态类

| 类 | 职责 | 关键成员 |
| --- | --- | --- |
| `core/chart_data.gd`（`ChartData`） | 一份谱面文档 | 元数据（`title` / `artist` / `vocalist` / `illustrator` / `creator` / `difficulty` / `version` / `bpm` / `preview_ms` / `preview_end_ms` / `crystal` / `chapter`）、`timing_points` / `notes` / `effects` / `audio_path` / `jacket_path` / `audio_duration_ms` / `waveform_samples` / `waveform_mips` / `current_file_path`，`to_dict()` / `load_from_dict()` / `get_max_scroll_time()` / `capture_snapshot()` / `set_audio_analysis()` / `get_waveform_mip()` |
| `core/editor_state.gd`（`EditorState`） | 一次编辑会话 | `scroll_time` / `px_per_ms` / `quantize_denominator` / `snap_enabled` / `selected_notes`，`push_undo_state()` / `undo()` / `redo()` / `clamp_scroll()` / `snap_time()` / `mark_saved()` / `is_dirty()` |

选择「类静态成员」而不是 autoload 的原因：

1. 不依赖 `project.godot` 的 autoload 注册，改动后编辑器无需重启即可解析；
2. 不依赖场景树，测试可以直接驱动（`tests/test_editor_state.gd` 完全不创建节点）；
3. 访问形式与 autoload 单例一致（`ChartData.notes`），迁移成本低。

代价：静态状态在编辑器与运行的游戏进程之间不共享（这与 autoload 行为一致，无实际影响）。

## 3. 撤销 / 重做

```
EditorState.push_undo_state()
        │
        ├─ ChartData.capture_snapshot()        文档字段（notes 深拷贝）
        ├─ quantize_denominator / snap_enabled 会话字段
        └─ UndoHistory.push(snapshot)          入栈并清空重做链
```

`undo()` / `redo()` 先捕获当前快照压入对侧栈，再恢复取出的快照；恢复期间 `_is_undoing` 为真，
避免内部写入产生新的撤销点（`tests/test_editor_state.gd::test_undo_does_not_record_its_own_restore` 覆盖该行为）。

## 4. UI 组件与信号

```
MainEditor（ui/main_editor/main_editor.tscn）
├─ AudioManager           播放控制 + 音符音效；缓存 AudioStream，分析结果写入 ChartData
├─ WindowFrame            无边框窗口外框：顶栏拖动、四边 / 四角缩放、最小化 / 最大化还原 / 关闭
│                         （运行时由 MainEditor 创建，不涉及编辑数据）
├─ Panel/…/List, List2    工具列表（ToolList，按钮由场景编排）
├─ Panel/…/Toolbar        顶部工具栏：MenuBar + 居中播放控制条（播放/暂停 + 时间显示 + 停止）
│                          + 右侧自绘窗口控制按钮（窗口无系统标题栏）
├─ Panel/…/Ruler          EditorRuler：波形 + 缩略图 + 播放头
├─ Panel/…/Property       PropertyPanel：元数据 / 音符 / 特效 / 设置，折叠展开
├─ TrackUI/…/Visual       EditorVisual：轨道编辑区
├─ PreviewLayer           「查看预览」勾选框 + PreviewWindow 悬浮预览窗（盖在 TrackUI 之上）
└─ ConfirmDialog          未保存更改确认（保存 / 不保存 / 取消）
```

- `EditorVisual` 通过 `note_selected` / `note_deselected` / `note_placed` / `note_moved` /
  `note_resized` / `note_deleted` / `scroll_changed` 通知主控制器，主控制器再刷新其它面板。
- 特效走同一套模式：`effect_selected` / `effect_deselected` / `effect_start_set` /
  `effect_end_set` / `effect_deleted` 由 `EditorVisual` 发出，`effect_changed` 由 `PropertyPanel` 发出。
- `PropertyPanel` 通过 `meta_changed` / `note_changed` / `effect_changed` 通知内容变化，
  其中 BPM / 量化 / 吸附变化会额外发 `grid_changed`，主控制器据此只重绘轨道区的网格线，
  不再因为每个标题 / 作者按键都全量重绘；
  通过 `jacket_browse_requested` / `audio_browse_requested` / `preview_capture_requested`
  请求主控制器代劳（弹曲绘 / 音频文件对话框、把播放头回填成预览时间）；
  另有 `panel_toggled` 报告折叠状态，目前没有接收方。
- `MainEditor` 的窗口外壳逻辑拆到 `ui/main_editor/window_frame.gd`（`WindowFrame`）：
  `MainEditor._ready()` 创建它并传入顶栏与三个窗口按钮，`_input` 里先交给
  `handle_input()` 处理边缘缩放 / 顶栏拖动 / 指针形状，关闭按钮与 Alt+F4 一样发
  `close_requested` 走未保存确认。
- 主控制器不持有数据副本，所有读写都落到 `ChartData` / `EditorState`。
- 快捷键在 `MainEditor._input` 里集中分发：`Space` 播放/暂停、`Ctrl+S` 保存、`Ctrl+Z` / `Ctrl+Y`
  撤销重做、`G` 与 `1`~`5` 切工具、`D` / `F` / `J` / `K` 在四条轨道的判定线位置放蓝键。
  两条捷径都复用现成路径而不是另写一份：切工具走 `ToolList.select()`（高亮状态与
  `item_pressed` 信号都与点击一致），放音符走 `EditorVisual.place_note()`
  （吸附、同轨去重、压撤销点、选中新音符都在那里）。判定线所在时间就是
  `EditorState.scroll_time`（见 `VisualGeometry.time_to_y()`），播放中它跟着播放头走。
  焦点在文本框里时不抢按键，否则在标题 / 路径里打字会触发播放或放音符 ——
  带 `Ctrl` / `Alt` / `Cmd` 的组合键除外，那是命令不是文本。
- `TrackUI` 是浮在 `Panel` 之上的独立图层（`clip_contents = true`），启动时与每次窗口尺寸变化、
  属性面板折叠时，`MainEditor._update_layout()` 都会按标尺底部 / 工具栏右侧 / 属性面板左侧 /
  状态栏顶部的**实际位置**重算它的 offsets（而不是把像素写死在场景里），所以轨道区既不压到标尺或
  两侧面板，也会跟着窗口一起变。
- 轨道区另有宽高上限：`TRACK_AREA_MAX_WIDTH_RATIO` / `TRACK_AREA_MAX_HEIGHT_RATIO`
  （占窗口总宽 / 总高的比例）。中间区域超过上限时，多出来的部分平分到两侧，轨道区居中 ——
  轨道是编辑工作面，超宽或超高的窗口上放任铺满会把音符拉得过大。
  宽度上限还有个保底：不低于轨道自身的最小宽度之和，否则窄窗口上会把轨道切掉一截。
- 属性面板的四段内容（谱面 / 音符 / 特效 / 设置）叠起来比一屏还高，所以内容装在
  `HBox/ContentScroll`（`ScrollContainer`）里滚动；外层 `HBox` 必须用全屏 anchors 撑满面板 ——
  `ScrollContainer` 的最小高度不包含内容，若让它按最小尺寸定位，整个面板会塌成一条。
- 播放时每帧由 `MainEditor._process` 把播放时间推给 `AudioManager.advance_note_sfx()`：
  头部落在 `(上一帧, 当前帧]` 内的音符响一声 `assets/audio/note.wav`（长键只算头部，尾部不触发）。
  判定区间由纯函数 `ChartDefs.note_hits_in_range()` 给出，可单测。半开区间意味着**区间起点自身
  不算到达** —— 这正是「从某处开始播放」和「拖动播放头跳转」不会把跳过的那一段音符一次性补响
  的原因；游标只在 `start_playback` / `seek` / 暂停 / 停止里随播放计时基准一起重置，
  所以调用方不必自己记「上一帧在哪儿」。一帧跨过多个音符只出一声：同一个播放器重复 `play`
  只会从头重放，而同刻的多个音符本来也该听成一次敲击。
- 预览悬浮窗（`ui/preview/preview_window.gd`）：`PreviewToggle` 勾选后显示，跟随 `EditorState.scroll_time`
  以游戏项目（LuoPulse）的 4 轨槽位、轨道面宽、相机（位置 / 朝向 / FOV 75）和默认流速
  （`speed = 10` → 18 单位/秒）做透视投影绘制，不跟随编辑器轨道缩放（`px_per_ms`）
  （越过判定线即消失，长键保留未过线部分）；`change` 特效按 `changed` 在音符命中时刻
  映射轨道，`heart` 生效期间叠加拍点脉冲。窗口无标题栏、只读，鼠标仅用于拖动窗体与拖右下角缩放，
  位置 / 大小在会话内保留；每次 `_update_layout()` 会把勾选框贴到属性面板左侧，并把预览窗限制在
  除顶栏外的窗口区域内。
- `ParkPanel` 带 `size_flags_vertical = 3`，会吃掉窗口下方的全部余高（最小 470px）：窗口越大
  面板可视区越高、要滚的越少（1080p 下可视 902px，需滚 318px；1440p 下内容全部可见）。
  主内容列的底边由 `_update_layout()` 钉在状态栏上方，否则伸展开后会铺到窗口底被状态栏压住。
- 音频延迟：`AudioManager.load_audio()` 用 `WavReader.parse()` 一次读盘同时得到可播放流与波形，
  把流缓存在 `AudioManager` 里（`start_playback` / `seek` 直接复用，不再每次按播放都重新解析
  整个 WAV），并预先赋给 `AudioStreamPlayer`；换歌 / 新建时由 `unload_audio()` 一起清空。
  `project.godot` 的 `audio/driver/output_latency` 设为 10ms（默认 15ms）。
  `WavReader.downsample()` 在整数域内联处理 PCM，`ChartData.set_audio_analysis()` 同步生成
  4 / 16 / 64ms 的峰值 mipmap，标尺按当前缩放选最细且样本间距约 ≥1px 的档位，缩小时不再逐毫秒扫描。
- 绘制性能：`VisualRenderer` 在缩放过小时跳过挤在一起的低级网格线；绘制循环内复用局部
  `scroll` / `px` / `judge_y` 与已算好的长键尾坐标，命中测试统一放在 `VisualHitTest`。
  播放中 `_on_visual_scroll_changed` 直接返回，不再由标尺与主控制器重复重绘。

## 5. 特效（Effects）

特效是「一段时间内生效的谱面变化」，序列化后与 `HitObjects` 同级：

```json
"Effects": [
    { "type": "change", "time": 5000, "changed": [2, 3, 4, 1], "duration": 2000 },
    { "type": "heart",  "time": 8000, "changed": [1, 2, 3, 4], "duration": 1000 }
]
```

- `type` 目前有 `change`（轨道变换）与 `heart`（心跳）两种。两者的参数集合完全相同
  （`time` / `duration` / `changed`），因此 `make_effect()` 不按类型分支；差别只在属性面板的
  显示名与轨道区的配色，新增种类时补 `EFFECT_TYPES`、`EFFECT_TYPE_*` 常量、`effect_color()`
  与下拉里的选项文本即可（下拉文本硬编码在 `.tscn` 里，顺序须与 `EFFECT_TYPES` 一致）；
- `time` 是开始时间，`duration` 是持续时间；面板上按「开始时间 / 结束时间」两个字段编辑，
  改任一端都保持另一端不动（时长随之伸缩）；
- `changed` 固定 `EFFECT_CHANGED_SIZE`（= 轨道数）项，每项取值 1..`NUM_TRACKS`；
  面板上用逗号分隔填写，
  `ChartDefs.normalize_changed()` 负责把填写的列表补足 / 收敛到合法范围；
- 定义与构造集中在 `ChartDefs` 的「特效」段（`EFFECT_TYPES` / `make_effect()` /
  `effect_end_time()` / `effect_color()`），`ChartData.effects` 与序列化、撤销快照、
  `get_max_scroll_time()` 同步维护。

放置流程（两次点击定区间）：

```
点「行为 → 添加特效」
        │  MainEditor._begin_add_effect()：建默认特效 → ChartData.effects → push_undo
        ▼
EditorVisual.begin_effect_placement(index)     光标变十字，进入放置模式
        │
        ├─ 第 1 次点击 → 写入 time（量化吸附），继续等待
        └─ 第 2 次点击 → 写入 duration = max(点击时间 − time, EFFECT_MIN_DURATION_MS)，退出放置
```

`VisualRenderer._draw_effects()` 把区间画成横跨四条轨道的半透明色带（配色按 `type` 取，
所以 change 与 heart 一眼能分辨），作为背景层画在
网格线与音符**之下**（`draw_all()` 里的顺序是 底色 → 特效 → 网格线 → 音符 → 播放头），
开始 / 结束各有一条边界线，选中时加白色描边。音符命中优先于特效，
因此铺满轨道区的色带不会挡住音符的选中与拖拽。

退出放置的时机：切换工具或分类、删除正在放置的特效、撤销与载入谱面，都会调用
`EditorVisual.cancel_effect_placement()`；已创建的特效保留在文档里，可用撤销移除。

放置完成后区间仍可继续用鼠标调整，规则与长键的拖拽同构：

| 抓取位置 | 行为 | 光标 |
| --- | --- | --- |
| 开始 / 结束边界线 | 只动被抓的那一端，另一端固定；抓起始边越过结束边时时长收敛到 `EFFECT_MIN_DURATION_MS` | `CURSOR_VSIZE` |
| 色带内部 | 整个区间平移，时长不变（按按下时的抓取时间做相对位移，抓中间不会跳） | `CURSOR_MOVE` |

边界命中半径 `VisualHitTest.EFFECT_EDGE_HIT_RADIUS` = 8px，两条边都够得着时取更近的那条；
落在区间内部时半径收缩到带高的 35%，这样被拖短（乃至缩到 1ms）的区间中间仍留得出
拖本体平移的余地。命中顺序与 `_on_left_click` 一致：长键尾 → 音符 → 特效边界 → 特效本体，
所以音符压在色带上时光标提示的仍是拖音符。

按下时压一次撤销点，拖动过程中直接改 `ChartData.effects` 并重绘，松开时用
`effect_adjusted` 通知主控制器刷新面板与状态栏（只是点了一下没真拖动则不通知）。

## 6. 可变 BPM（TimingPoints）

工具栏「行为 → 曲速」进入 BPM 变化点放置模式（工具保持激活直到切换工具），左键点击轨道在吸附后的位置放置变化点并立即进入内联编辑。变化点保存在 `ChartData.timing_points`，序列化为顶层 `TimingPoints`（每项 `{ "time": 毫秒, "bpm": 值 }`，按时间升序、同一时间只保留一个）并纳入撤销快照。

- 分段规则：全局 `General.BPM` 只作用于第一个变化点之前；每个变化点在自身时间处生效，直到下一个变化点（左闭右开）。BPM 变化只改变拍速，**不重置拍位**：每段以连续拍位（四分音符为一拍，时间 0 为第 0 拍）衔接，变化点处的拍位由前一段累计得到，因此网格线 / 小节线不会被吸附到变化点上（`ChartDefs.beat_position_at()` / `time_at_beat_position()` / `timing_segments()` 的 `beat_start`）。
- 生效范围：轨道区网格线、小节标号与音符 / 特效 / 变化点吸附都走连续拍位换算（`ChartDefs.timing_segments()` / `EditorState.snap_time()`）；网格线与小节线取连续拍位为 `1/denom` 拍与 4 拍的整数倍处，小节编号为 `拍位 / 4 + 1`。
- 绘制：`VisualRenderer._draw_bpm_points()` 画橙色横线（只跨轨道区，不压两侧 48px 等宽边栏）、左侧边栏中的「BPM」文字（同一横线高度）以及横线左上方的两位小数数值；右侧边栏放小节标号（垂直居中于小节线、紧挨轨道区右缘）。边栏底色与轨道区两旁空白区域一致（`SlateTokens.CANVAS`），轨道几何由 `VisualGeometry.track_left()` / `track_right()` / `track_width()` 统一扣除左右边栏。
- 交互：点击数值文本（双击）进入 `PreviewLayer/BpmValueEdit` 内联编辑；放置后默认值为 `ChartData.bpm`。Enter 或点击编辑框外区域应用并退出，Esc 或非法 / 非正输入恢复原值；同一时间再次点击会复用已有变化点而不会新增。右键点击边栏「BPM」文字删除该变化点。新变化点放置时压一次撤销点，随后在同一编辑过程中改值不再重复压栈。

## 7. visual 拆分

原 `visual.gd`（530 行）按职责拆为：

| 文件 | 内容 | 依赖 |
| --- | --- | --- |
| `ui/visual/visual.gd` | 交互：滚轮、点击命中、放置、拖拽、删除、平滑滚动 | 转发几何调用 |
| `ui/visual/visual_geometry.gd` | 时间 ↔ Y、X ↔ 轨道、可见时间范围、量化吸附 | `EditorState` / `ChartDefs` |
| `ui/visual/visual_hit_test.gd` | 音符 / 长键尾 / 特效本体 / 特效边界的命中检测（纯查询，可单测） | `ChartData` / `ChartDefs` / `VisualGeometry` |
| `ui/visual/visual_renderer.gd` | 轨道底色、BPM 网格、音符、判定线 | `ChartData` / `ChartDefs` / `VisualGeometry` |

绘制方法全部为静态方法并接收 `Control` 参数（需要 `get_theme_default_font()`，故不是 `CanvasItem`）。

> 音符绘制按类型分派：长键画竖条加头尾把手，其余（tap / drag / release / heart）
> 统一画矩形，彼此只有配色不同 —— heart 用的是 `#700f0f`。

## 8. 文件读写

`core/chart_io.gd`（`ChartIO`）承担 `.lp` 的读写与 `.lpz` 打包，全部返回
`{ ok, error }` / `{ ok, error, data }`，由 `MainEditor` 决定提示方式。
它位于 core 纯逻辑层、不引用任何节点，因此可脱离界面测试与复用；导出随包资源按
`ASSET_CHUNK_SIZE`（1MB）分块写入 zip，不再把整首音频一次性读进内存。

导出包结构：`chart.lp`（去掉 `AudioPath` / `JacketPath` 的 JSON）+ `audio.<ext>` + `cover.<ext>`。

### `General` 段

右侧属性面板的「谱面」区与 `General` 一一对应，`to_dict()` 的输出顺序即下面的顺序：

```
Title / Artist / Vocalist / Illustrator / Creator / Difficulty / Version / BPM /
Preview / PreviewEnd / Crystal / Chapter / JacketPath / AudioPath
```

- `Preview` / `PreviewEnd` 是试听区间的起止毫秒值，面板上各有一个「取播放头」按钮回填；
- `Crystal` 是解锁本曲需要的虚拟货币数，`Chapter` 是所属章节（默认 1）；
- `Difficulty` 是编辑器保留的难度标记；
- `JacketPath` / `AudioPath` 在文件里记的是**相对谱面文件**的路径（素材就在旁边时只写文件名，
  在上级目录则写 `../…`），这样谱面连同素材一起搬走、或换台机器放到别的盘符根目录下都还指得到。
  相对化 / 还原分别由 `ChartDefs.to_relative_asset_path()` 与 `to_absolute_asset_path()` 完成，
  `ChartData.to_dict(chart_path)` / `load_from_dict(data, chart_path)` 负责调用；两边都传
  **谱面文件本身的路径**而不是目录 —— 分隔符归一化（Windows 原生文件对话框给的是反斜杠，
  `get_base_dir()` 认不出）与 `.` / `..` 的消解都在里面统一做。
  撤销指纹 `document_signature()` 走的是不传路径的那条路（不做换算），自比自，不受影响。
  编辑器内存里、面板上、播放器读的始终是还原后的绝对路径。导出时这两个字段会被剔除
  （素材随包携带）。
  无法相对化的情形原样保留：`res://`（本身可移植）、本来就是相对路径、没有谱面路径可比对、
  以及跨盘符（Windows 上 C: 与 D: 之间不存在相对路径）。旧谱面存的绝对路径也照常可用。

保存时传的是**目标**路径而不是 `current_file_path`：另存为的目标可能和当前文件不同，
相对路径要按新的位置算。

载入旧谱面时若没有 `Artist` 字段，会回退读取旧的 `Producer`，重新保存即升级成新格式。
心键（`heart`）的 `map` 字段已废弃：`ChartData.load_from_dict()` 载入时按
`ChartDefs.NOTE_LEGACY_MAP_FIELD` 把它从音符里剔除，`ChartDefs.normalize_note_fields()`
在改变音符类型时还会再清一次；重新保存即完成升级，导出结果不再包含该字段。

### 未保存更改

`EditorState.document_signature()`（`ChartData.to_dict()` 的 JSON 指纹）与上次保存时记下的
`_saved_signature` 比较得出 `is_dirty()`：用整份文档比较，因此撤销回保存点也会变回「已保存」。
`mark_saved()` 在新建、打开、保存成功后调用。

关闭窗口时 `MainEditor` 接管 `NOTIFICATION_WM_CLOSE_REQUEST`（`_ready()` 里把
`get_tree().auto_accept_quit` 置 false），有未保存更改才弹出 `ConfirmDialog`：

| 按钮 | 结果 |
| --- | --- |
| 保存（确定） | 保存成功后继续退出；无路径时先弹另存为，选完文件再退出 |
| 不保存（custom_action `discard`） | 放弃改动直接退出 |
| 取消（取消 / ESC） | 中止退出 |

「保存后继续」通过 `_pending_action` 实现：待续操作在弹窗时挂起，`_do_save()` 成功、
另存为对话框完成时才执行；保存失败或另存为被取消则作废。

## 9. 目录迁移对照（本次重构）

| 旧路径 | 新路径 |
| --- | --- |
| `Script/EditorChartState.gd`（autoload） | `core/chart_data.gd` + `core/editor_state.gd` + `core/undo_history.gd` |
| `Script/Audio/audio_manager.gd` | `audio/audio_manager.gd`（WAV 解析移到 `core/wav_reader.gd`） |
| `Script/Scene/main_editor.gd` | `ui/main_editor/main_editor.gd`（IO 移到 `core/chart_io.gd`，窗口外壳移到 `ui/main_editor/window_frame.gd`） |
| `Script/Widget/visual.gd` | `ui/visual/visual.gd` + `visual_geometry.gd` + `visual_hit_test.gd` + `visual_renderer.gd` |
| `Script/Widget/ruler.gd` | `ui/ruler/ruler.gd` |
| `Script/Widget/property_panel.gd` | `ui/property_panel/property_panel.gd` |
| `Script/Widget/list.gd` | `ui/tool_list/tool_list.gd` |
| `Scene/MainEditor.tscn` | `ui/main_editor/main_editor.tscn` |
| `Scene/Widget/List.tscn` | `ui/tool_list/tool_list.tscn` |
| `Scene/Widget/PropertyPanel.tscn` | `ui/property_panel/property_panel.tscn` |
| `Scene/Widget/Drawer.tscn` | 已删除（无引用） |
| `Asset/Icon/*` | `assets/icons/*` |

脚本 uid 在移动中保持不变，因此场景中的 `ext_resource` 引用依然有效（同时已同步 `path` 字段）。

## 10. 主题与样式（Studio Slate）

界面采用「录音棚静灰」主题：中性深色、低饱和、2–4px 小圆角、1px 硬边框，强调色 `#58c4dd` 只用于焦点、选中指示与播放头，颜色留给轨道区的音符与特效。

| 文件 | 内容 |
| --- | --- |
| `ui/theme/slate_tokens.gd` | 设计 token：表面层级、文字、强调色、字号、圆角与内边距（`SlateTokens`） |
| `ui/theme/slate_theme.gd` | `SlateTheme`（`@tool extends Theme`）：`_init()` 里把 token 组装成完整 Theme |
| `ui/theme/slate_theme.tres` | 全局主题资源，只挂 `slate_theme.gd`，由 `project.godot` 的 `gui/theme/custom` 加载 |

- 控件样式全部通过 Theme 类型或**类型变体**下发，`.tscn` 只写 `theme_type_variation`：
  - `ToolItemButton`（Button 变体）：工具列表按钮；normal 融进左侧 `ToolDock` 面板，hover 提亮为 `RAISED`，选中（pressed）用 3px 左侧强调色条。
  - `FieldLabel`（Label 变体）：属性面板字段标签，11px 次文字色。
  - `StatusLabel`（Label 变体）：底部状态栏文字。
  - `PropertySurface` / `ToolDock` / `StatusBarPanel`（Panel 变体）：属性面板、左侧工具栏、状态栏的背景与单边分隔线。
- 自绘区域（`visual_renderer.gd`、`ruler.gd`）直接引用 `SlateTokens`，不再各自硬编码底色 / 播放头颜色。
- `ToolList` 的选中态改为 `toggle_mode` + `ButtonGroup`，`toggled` 只在按下时派发 `item_pressed`；`disabled` 只留给真正不可用的条目（如「变速」）。「添加特效」是一次性动作，`MainEditor._on_list2_item_pressed` 在触发后调用 `list2.reset_selection()` 归还选中态。
- 背景布局：`ToolDock` 固定贴左 340px（`List` 88 + 间距 6 + `List2` 240 + 右侧留白 6，按钮不压到 1px 右分隔线，面板总宽仍与右侧 340px 的属性面板对齐），属性面板宽 340px，属性面板的 `Background` 铺满其矩形，状态栏由 `StatusBarBg` 垫底；`MainEditor._update_layout()` 以 `ToolDock` 右边缘作为轨道区左基准，轨道区 offsets 照旧。

## 11. 后续可继续拆分的方向

- `property_panel.gd`（约 530 行）可再拆出「元数据段 / 音符段 / 设置段」三个子控件；
- `EditorVisual` 的拖拽状态机（`_drag_mode` / `_drag_note_index`）可抽成 `VisualDragController`；
- 导出格式若要支持更多资源（如难度分层），建议在 `ChartIO` 内新增打包器而不是回到主控制器。

# 开发与接入

专注栏运行在独立的 macOS 辅助应用进程里。SwiftUI 负责内容，AppKit 的非激活面板负责悬浮和窗口位置。运行时不注入 Codex 进程。构建使用系统框架和 SQLite，无需下载 Swift 包。

## 构建与安装

- `Package.swift` 定义主程序 CodexFocus 和命令行辅助程序 focusbar。运行 `bash build.sh` 时，Swift Package Manager 在独立临时目录以 Release 模式编译两个 arm64 目标，不依赖第三方 Swift 包。
- 构建脚本在新目录组装应用，版本和应用标识来自 `Info.plist`。依次对辅助程序、主程序和应用包进行本机临时签名，递归严格校验通过后才替换 `.build/Codex 专注栏.app`。
- `bash install.sh` 先检查安装目标，再调用构建脚本。新应用复制到用户应用目录内的临时位置，再次校验后替换公开版。若移动新包失败，会尝试恢复旧包。无需 sudo，不自动运行。原缓存目录不会被清理。
- 诊断构建问题时请记录 `git rev-parse HEAD`、`git status --short`、`sw_vers` 和 `xcrun swift --version`。签名校验只能检查签名和完整性，不能确认没有恶意软件。遇到系统安全拦截请停止，报告时不要附带账户、私人路径或会话记录。

## 从哪个文件开始

| 文件 | 职责 |
| --- | --- |
| [main.swift](../Sources/main.swift) | 创建窗口和菜单栏入口，监听前台应用变化，处理深链和本地命令。 |
| [Interface.swift](../Sources/Interface.swift) | 会话选择、固定顺序、状态合并、Clear 玻璃界面。 |
| [Running.swift](../Sources/Running.swift) | 只读运行索引，排除已选和本轮已移出的会话，校验勾选结果，处理撤销。 |
| [RailControls.swift](../Sources/RailControls.swift) | 顶部导航、底部管理区、悬停移出按钮和运行中确认清单。 |
| [ManualLayout.swift](../Sources/ManualLayout.swift) | 图钉、手动宽度、窄栏视图和锁定状态恢复。 |
| [Store.swift](../Sources/Store.swift) | 只读查询会话，按文件偏移增量读取生命周期事件。 |
| [Focus.swift](../Sources/Focus.swift)、[Questions.swift](../Sources/Questions.swift) | 续看书签、两条会话间往返、待看队列、结构化问题和回复匹配。 |
| [Notes.swift](../Sources/Notes.swift)、[Checklist.swift](../Sources/Checklist.swift) | 按会话 ID 保存笔记与清单，显示悬停预览和未完成数。 |
| [Quota.swift](../Sources/Quota.swift) | 读取可选的本机 AI Usage 快照，判断过期、重置和缺失。 |
| [Demo.swift](../Sources/Demo.swift) | 生成虚拟场景，复用真实视图，输出图解与 PDF。 |

## 运行与排查

应用默认识别的前台标识为 `com.openai.codex`，跳转使用 `codex://threads/<会话 ID>`。支持本机默认的 `~/.codex` 目录。会话列表依赖 `state_5.sqlite` 中的 threads 和 projects 表。遇到缺少列或表的提示，请先核对本机版本和 Store.swift 中的只读查询，避免修改原库。

会话列表读取失败时保留上次成功的结果，约每 2 秒后台重试。连续失败满 60 秒后显示提醒，恢复后自动清除。只有明确缺表或缺字段时才提示检查版本。详见 [ReadRecovery.swift](../Sources/ReadRecovery.swift)。

后台约每 2 秒检查所选和运行中会话的日志，初次读取每条最多 4 MiB。时间较早的提问可能不在读取范围内。可选的 `.codex-global-state.sqlite` 只用于辅助判断未读。普通会话运行中不会进入完成队列。系统接受深链也不保证目标已加载。

### 运行中清单

1. 只读 `~/.codex/sqlite/codex.db` 的 `active_chat_turns` 表，只取本次 Codex 桌面应用启动后记录的会话。再用 `state_5.sqlite` 筛出未归档的可见主会话。候选不受最近会话条数限制。
2. 顶部的「待看」只统计已加入会话中待答的问题和待看的回复，同一会话计一次。底部的「加入运行中」只统计尚未加入、本轮也没有移出的候选。打开清单时固定候选范围，默认全选。确认时根据最新一次刷新结果检查会话和轮次，跳过已经结束或已加入的会话。新出现的会话留到下次打开清单再选。
3. 通过减号或右键移出后，每条有 6 秒撤销时间。按移出的相反顺序撤销，恢复列表位置和相关续看、待看状态。应用在自己的偏好中保存本轮忽略记录。检测到新轮次或会话退出运行列表后清除该记录。日志缺少轮次标识时，可能要等运行列表刷新后才能重新推荐。
4. 一直显示「正在检查…」时，检查 Codex 是否运行、本地运行库和表结构是否兼容。无法读取索引或同时出现多个账户或启动实例时，暂停加入并自动重试。仍可使用底部「＋」。请勿手动修改 Codex 数据库。

### 手动锁定

图钉保存当前样式。左右箭头在完整栏和上一次使用的窄栏之间切换，双击顶部横条或点「⋯」收放会话列表。锁定状态和最近窄栏宽度写入本应用的本机偏好。解锁清除固定样式，保留窄栏选择。没有选中会话时显示完整栏，方便添加会话。宽度只由用户操作决定，不探测 Codex 窗口或右栏位置。

### 可选的按键联动

可以让支持 Shell 命令的遥控器或快捷键工具调用随应用编译的 [focusbar](../Helper/main.swift)。建议只在 Codex 前台时绑定。下列路径对应安装后的应用。旧版按键若指向缓存目录，更新后请改用此路径。

```bash
tool="$HOME/Applications/Codex 专注栏.app/Contents/MacOS/focusbar"
"$tool" status
"$tool" toggle-previous
"$tool" next-completed
```

- `status` 检查进程、可见性和数量，`resume=true` 表示有自动续看目标，不输出会话内容。
- `toggle-previous` 适合左键。优先回到被打断的会话，返回后恢复最近两条会话间的往返。手动书签不改变左键目标。
- `next-completed` 适合右键。在已勾选会话中先找待答问题，再找待看回复。跳过当前项，空队列留在原处。

通过专注栏或按键打开待答问题或待看回复时，专注栏会记住离开的第一条会话。连续查看其他回复不会覆盖它。例如从 A 连按右键打开 B、C、D，第一次按左键回到 A，再按一次回到 D。直接在 Codex 原生侧栏里切换不会更新这条路径。续看只记录会话，不保存滚动位置。

辅助程序经 CFMessagePort 与本机专注栏通信。专注栏须已运行，选择会话、确认运行中清单或编辑标注时不接受遥控器跳转。

### 可选的额度显示

仅当本机 AI Usage 提供兼容快照时才出现。专注栏可见时约每 10 秒读一次 `com.wojciechmaj.ai-usage` 的 `providerSnapshots` 和 `displayPreferences`。上游刷新频率由 AI Usage 决定。默认路径不读取账户凭据，不额外向模型服务查询余额。

演示中的 Codex 点数百分比按定制版约定，以 62,500 点为参考值。它与周剩余是两个独立指标，不代表所有账户的计划上限。其他基准可调整 Quota.swift 中的 `baseline`。Gemini 对应 antigravity 数据源。缺失、过期、重置后尚未更新的数据用「—」表示。

#### 兼容与可选 Gemini 数据源

- [AI Usage 上游](https://github.com/wojtekmaj/ai-usage) 是独立项目。这里提供读取适配和演示，不复制上游应用。读取端以本地测试过的 0.3.1-gemini.8 定制快照为参考，未验证所有上游发行版。
- Codex 对应 codexCredits.remainingValue 和 codexWeekly.remainingFraction。点数、周额度可以仅有一项。Gemini 对应 geminiFiveHour 和 geminiWeekly 的 remainingFraction。数据源尚未报告的指标显示为「—」。没有快照的提供方不占底栏空间。
- 可选的 [GeminiFallback.swift](../Sources/GeminiFallback.swift) 默认关闭。当没有 antigravity 快照且用户未隐藏此来源时，可以在菜单栏中主动开启。它按顺序在 ~/.local/bin、/opt/homebrew/bin 和 /usr/local/bin 中查找 agy，调用 `agy usage --json`。请先确认该命令在自己的终端能正常返回。CLI 使用本机已有登录，可能联网。额度仅在内存中保留，不保存原始响应。
- 备用查询由面板显示和更新触发，通常至多每分钟一次，约 20 秒后请求终止。若 AI Usage 已提供 Gemini 快照，优先使用该快照，不重复调用。如果上游响应格式改变或未登录，面板会显示缺失值。可在同一菜单关闭备用读取。
- 本机实测兼容快照的四项指标。演示另用虚拟数据测试 CLI 解析及主数据源优先级，不会执行真实 CLI。排查时可以用上文的 status 查看 usage 有效指标数，无需分享原始偏好或账号文件。

## 验证修改

1. 运行 `bash demo.sh`，检查队列、提问、标注、待办和额度自检，以及锁定、手动切换、重启恢复和六张图的排版。运行清单自检使用临时 SQLite 库，覆盖 5 条运行、3 条已选、取消部分勾选、确认前结束、重复记录、跨账户隔离、连续撤销和新轮次。
2. 正常启动后，选择两条测试会话，验证点击跳转、返回、切出隐藏与切回恢复。
3. 写一条笔记和两项待办，勾完一项，退出后重开，确认角标为 1。
4. 若变更演示，请只用虚拟数据，检查 `build/demo/` 输出后再更新 docs 中的文件。勿提交偏好文件、日志、数据库、签名应用或真实截图。

演示验证不覆盖真实账户、实体按键或跨版本的会话跳转。

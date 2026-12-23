# 开发与接入

专注栏运行在独立的 macOS 辅助应用进程里。SwiftUI 负责内容，AppKit 的非激活面板负责悬浮和窗口位置。运行时不注入 Codex 进程。构建使用系统框架和 SQLite，无需下载 Swift 包。

## 从哪个文件开始

| 文件 | 职责 |
| --- | --- |
| [main.swift](../Sources/main.swift) | 创建窗口和菜单栏入口，监听前台应用变化，处理深链和本地命令。 |
| [Interface.swift](../Sources/Interface.swift) | 会话选择、固定顺序、状态合并、Clear 玻璃界面。 |
| [Store.swift](../Sources/Store.swift) | 只读查询会话，按文件偏移增量读取生命周期事件。 |
| [Focus.swift](../Sources/Focus.swift)、[Questions.swift](../Sources/Questions.swift) | 两条会话间往返、待看队列、结构化问题和回复匹配。 |
| [Notes.swift](../Sources/Notes.swift)、[Checklist.swift](../Sources/Checklist.swift) | 按会话 ID 保存笔记与清单，显示悬停预览和未完成数。 |
| [Quota.swift](../Sources/Quota.swift) | 读取可选的本机 AI Usage 快照，判断过期、重置和缺失。 |
| [Demo.swift](../Sources/Demo.swift) | 生成虚拟场景，复用真实视图，输出图解与 PDF。 |

## 运行与排查

应用默认识别的前台标识为 `com.openai.codex`，跳转使用 `codex://threads/<会话 ID>`。支持本机默认的 `~/.codex` 目录。会话列表依赖 `state_5.sqlite` 中的 threads 和 projects 表。遇到缺少列或表的提示，请先核对本机版本和 Store.swift 中的只读查询，避免修改原库。

后台约每 2 秒检查所选会话的日志，初次读取每条最多 4 MiB。时间较早的提问可能不在读取范围内。可选的 `.codex-global-state.sqlite` 只用于辅助判断未读。普通会话运行中不会进入完成队列。系统接受深链也不保证目标已加载。

### 可选的按键联动

可以让支持 Shell 命令的遥控器或快捷键工具调用随应用编译的 [focusbar](../Helper/main.swift)。建议只在 Codex 前台时绑定。下列路径对应刚构建的应用，移动应用后需相应更改。

```bash
tool="$HOME/Library/Caches/io.github.gilwilliams520-hash.codex-focus-bar/Codex 专注栏.app/Contents/MacOS/focusbar"
"$tool" status
"$tool" toggle-previous
"$tool" next-completed
```

- `status` 检查进程、可见性和数量，不输出会话内容。
- `toggle-previous` 适合左键。先通过专注栏打开两条不同的会话，再来回切换。
- `next-completed` 适合右键。在已勾选会话中先找待答问题，再找待看回复。跳过当前项，空队列留在原处。

辅助程序经 CFMessagePort 与本机专注栏通信。专注栏须已运行，选择会话或编辑标注时不接受跳转。

### 可选的额度显示

仅当本机 AI Usage 提供兼容快照时才出现。专注栏可见时约每 10 秒读一次 `com.wojciechmaj.ai-usage` 的 `providerSnapshots` 和 `displayPreferences`。上游刷新频率由 AI Usage 决定。此项目不获取账户凭据，也不主动向模型服务查询余额。

演示中的 Codex 点数百分比按定制版约定，以 62,500 点为参考值。它与周剩余是两个独立指标，不代表所有账户的计划上限。其他基准可调整 Quota.swift 中的 `baseline`。Gemini 对应 antigravity 数据源。缺失、过期、重置后尚未更新的数据用「—」表示。

## 验证修改

1. 运行 `bash demo.sh`，检查队列、提问、标注、待办和额度自检，以及三张图的排版。
2. 正常启动后，选择两条测试会话，验证点击跳转、返回、切出隐藏与切回恢复。
3. 写一条笔记和两项待办，勾完一项，退出后重开，确认角标为 1。
4. 若变更演示，请只用虚拟数据，检查 `build/demo/` 输出后再更新 docs 中的文件。勿提交偏好文件、日志、数据库、签名应用或真实截图。

演示验证不覆盖真实账户、实体按键或跨版本的会话跳转。

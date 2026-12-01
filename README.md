# EncoreNotch

<div align="center">
  <img src="assets/icon.png" width="240" alt="应用图标">
</div>


把 MacBook 的刘海变成一座「灵动岛」：显示正在播放的音乐和同步歌词，暂存拖进来的文件，并实时显示 Claude Code、Codex 和 Antigravity 的会话，还能直接在刘海里批准权限请求、回答选择题；外接显示器支持切换为悬浮灵动岛样式。

> EncoreNotch 修改自 TheBoredTeam 的 [Boring Notch](https://github.com/TheBoredTeam/boring.notch)，以 GPL-3.0 许可证发布。
> 自 2026-11-08 起的修改：删除了日历、镜子、系统 HUD 替换、电池指示、媒体键拦截、XPC 辅助程序、Sparkle 自动更新和手势控制；新增了同步歌词（LRCLIB + QQ 音乐双源）、歌词窗口、非内建屏灵动岛 UI、QQ 音乐独立音源，以及 Claude Code、Codex 与 Antigravity 会话监控和专属动画。

## 功能

### 音乐与歌词
- 支持 Now Playing（所有媒体 App）、Apple Music、Spotify、YouTube Music 和 **QQ 音乐**（定向监听 QQ 音乐客户端，不被网页视频抢占）。
- 从 **QQ 音乐**与 [LRCLIB](https://lrclib.net) 双源自动获取同步歌词：**优先匹配 QQ 音乐（原生解密 QRC 逐字歌词与内嵌中文翻译）**，未命中或仅纯文本时自动回退 LRCLIB；查询结果缓存在本地。
- 支持**跨语言与日语罗马音双向搜索**（自动清理全角括号/书名号等动漫与国内副标题、支持日语汉字/假名 ↔ 罗马音双向回退及简繁中文转换）。
- 支持**随时重新编辑歌词**（所有已加载状态悬浮均提供编辑入口，并在刘海与歌词面板提供右键「编辑歌词 / 移除自定义歌词」；搜索选用后不关窗方便试听切换，粘贴页自动回填当前歌词）。
- 支持**歌词翻译**：
  - **独立歌词窗口**（[Apple Music-like Lyrics](https://github.com/Steve-xmh/applemusic-like-lyrics) 渲染）右下角及**展开态刘海歌词面板**均提供 **「译」** 开关按钮，开启后以 Apple Music 风格在每行下方显示小字翻译（优先使用 QQ 音乐自带翻译，无内置翻译时自动按需批量翻译）。
  - 收起态支持在设置中选择「在收起Notch时显示当前歌词」，并可单选显示 **原文** 或 **翻译**。
- 歌曲暂停播放后默认在岛上**变暗且频谱静止驻留 5 秒**再收起；若暂停时有 Agent 正在执行任务，则立刻切换为 Agent 状态无需等待。
- 点击歌词跳转到对应位置；歌词偏移可以整体调整，也可以每首歌单独调整。

![音乐控制演示](assets/MediaCtrlDemo.gif)

![歌词窗口演示](assets/LyricsWindowDemo.gif)

### 灵动岛外观（非内建屏）
- 在 **设置 → 通用 → 刘海尺寸** 中可将「非内建屏样式」切换为 **灵动岛**：外接显示器上显示连续圆角悬浮胶囊，可自由调节顶部间距（0–36 pt），并支持开启 **「在灵动岛中间显示歌词与提示」**（无需垂直展开胶囊，直接居中行内显示歌词、Agent 提示与切歌信息）；内建屏幕仍保持标准刘海样式。

### 暂存架

- 保留BoringNotch原有的功能：把文件拖到刘海上就会展开暂存架，支持隔空投送和快速分享。

### Agent 监控：Claude Code、Codex 与 Antigravity
- 显示正在运行的 Claude Code、Codex 和 Antigravity 会话、它们的状态、当前在运行的命令或编辑的文件，以及你交给它的任务。三者均默认关闭，在设置的「Agent 监控」里分别开启。

- **Claude Code**：收起的刘海里，Clawd 会在 Claude 工作时敲键盘。需要授权或有问题要问时，岛会变大、闪黄色轮廓，Clawd 带着「!」蹦跳；会话完成时闪绿色轮廓，Clawd 跳一下、挥挥手再离开。

    ![Agent监控演示](assets/ClawdMonitorDemo.gif)

- **Codex**（alpha，尚未经过大量实机测试）：Codex 显示为六瓣花朵里的「>_」，工作时花瓣慢慢旋转、光标闪烁；需要批准或提问时全部变黄、花瓣停住，「_」与「!」或「?」交替；任务完成时变成绿色圆圈和对号，然后消失。你在 Codex 里中途打断的任务不会播放完成动画。

    ![Agent监控演示](assets/CodexMonitorDemo.gif)

- **Antigravity**（alpha）：基于官方拱翼轮廓打造纯 Core Animation 动效，工作时紫蓝极光自下而上流动，右侧为呼吸四角星芒「✦」；等待回答时整体静止变黄，在底部拱洞内亮起脉冲「?」；任务完成时自下而上染绿原形、顺时针绘出绿环与对号后淡出，中途取消则不播放完成动画。

- 多个 Agent 同时有动静时，岛上优先显示更需要你处理的那一个。

- 播放音乐时，可以选择在频谱的位置显示形象（Clawd、Codex 花朵或 Antigravity 图标），还是状态标记（星号 ✻、圆点或四角星 ✦）。

- 开启「在刘海中批准权限请求」/「在刘海中回答选择题」后，可以点击岛直接允许或拒绝请求，也能回答选择题。90 秒内没有回应时，会交回 Agent 自己的流程。
  - Codex 没有让外部程序填写答案的接口：在刘海里回答 Codex 的选择题时，Codex 那边的提问会被跳过，你的答案作为原因交给 Codex。需要自由输入或标记为敏感的问题，仍由 Codex 自己提问。
  - Antigravity 目前没有独立的 `PermissionRequest` 钩子，因此仅拦截 `ask_question` 选择题，绝不干扰 Antigravity 的自动审批模式；超时或点击「回 Antigravity 回答」时会直接弹出 Antigravity 原生问答框。

开启 Claude Code 监控会在 `~/.claude/settings.json` 中加入钩子（hooks），开启 Codex 监控会在 `~/.codex/hooks.json` 中加入钩子（设置了 `CODEX_HOME` 时写在那里），开启 Antigravity 监控会在 `~/.gemini/config/hooks.json` 中写入独立的 `"encore-notch"` 命名钩子。修改前都会先备份原文件，关闭时只删除这里加入的条目。App 没有运行时，钩子什么都不做。

> **Codex 需要先信任钩子才会运行它。** 开启 Codex 监控后，在 Codex 里输入 `/hooks`（Codex App 中是「设置 > Hooks」），信任 EncoreNotch 的钩子。开关「在刘海中批准权限请求」会增减钩子，改动后需要再信任一次。

- 会话列表会显示提示词的第一行，以及正在运行的命令或编辑的文件名，只保存在内存里，不写入文件；工具的输出不会被读取。
- 会话在 App 启动前就已经开始时，会从它的对话记录里读出你给会话起的名字，只解析改名那一行。
- 开启刘海批准后，待批准的命令或工具参数会显示在刘海里，选择题会显示题目和选项。

### 界面语言

- 英文和简体中文。

## 系统要求

- macOS 14 Sonoma 或更高版本
- Apple 芯片或 Intel Mac

## 安装

1. 从 [Releases](../../releases) 下载 `EncoreNotch-<版本>.dmg`。
2. 打开 DMG，把 EncoreNotch 拖进「应用程序」文件夹。
3. 这个 App 没有经过 Apple 公证，第一次打开前可能需要在终端运行：

   ```bash
   xattr -dr com.apple.quarantine /Applications/EncoreNotch.app
   ```

## 从源码编译

需要 Xcode 26 或更高版本。

```bash
git clone https://github.com/LuoKeRenD/EncoreNotch.git
cd EncoreNotch
open boringNotch.xcodeproj
```

在 Xcode 里选择 `boringNotch` scheme，按 ⌘R 运行。

歌词窗口的网页已经打包好并提交在 `boringNotch/Lyrics/LyricsWeb/` 里，编译 App 不需要 Node。修改 `LyricsWeb/src/` 之后才需要重新打包：

```bash
cd LyricsWeb
npm install
npm run build
```

两个本地 Swift 包可以单独测试：

```bash
cd Packages/LyricsKit && swift test
```

```bash
cd Packages/ClaudeMonitorKit && swift test
```

### 打包发布

```bash
scripts/package.sh path/to/EncoreNotch.app
```

它会在 `dist/` 里生成 DMG 和对应的源码压缩包。按照 GPL-3.0 和 AGPL-3.0 的要求，分发 DMG 时需要一起提供源码。

## 许可证

- EncoreNotch 和它修改自的 Boring Notch 以 [GPL-3.0](LICENSE) 发布。
- 歌词窗口打包了 `@applemusic-like-lyrics/core`（AGPL-3.0-only），源码和打包配置在 `LyricsWeb/`，打包进 App 的许可证在 `boringNotch/Lyrics/LyricsWeb/THIRD_PARTY_LICENSES.txt`。
- 其他第三方组件的许可证见 [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES)。

## 致谢

- [Boring Notch](https://github.com/TheBoredTeam/boring.notch)：EncoreNotch 的基础。
- [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter)：让 macOS 15.4 以上仍能读取 Now Playing 信息。
- [NotchDrop](https://github.com/Lakr233/NotchDrop)：暂存架功能最初的来源。
- [Apple Music-like Lyrics](https://github.com/Steve-xmh/applemusic-like-lyrics)：歌词窗口的渲染。
- [LRCLIB](https://lrclib.net)：歌词来源。
- [Atoll](https://github.com/Ebullioscopic/Atoll)：非内建屏悬浮灵动岛（`DynamicIslandPillShape`）设计参考。
- Clawd 是 Anthropic 的 Claude Code 吉祥物，这里的像素形象依照终端里的横幅绘制。

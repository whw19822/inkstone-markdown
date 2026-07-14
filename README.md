# Inkstone

Inkstone 是一个使用 SwiftUI、AppKit 和 WebKit 编写的原生 macOS Markdown 编辑器。它以 Typora 的核心工作流为目标：写作时保持安静，需要时切换源码、实时分屏预览或纯阅读模式。

当前版本：**1.0.4**。分屏模式新增基于 Markdown 源码位置的双向同步滚动；编辑器和阅读器可互相跟随，也可以在“显示”菜单或设置中关闭。

应用图标由内置图像生成工具创建，源文件位于 `Resources/AppIcon.png`，打包脚本会生成 macOS 所需的多分辨率 `.icns`。

## 已实现

- 原生 macOS 三栏工作区与文件树，支持打开文件夹、最近工作区和 Finder 定位
- 多文档标签页、未保存状态、手动保存、另存为和安全关闭确认
- 编辑器 / 实时分屏 / 阅读器三种模式，分屏支持双向语义同步滚动
- 标题、强调、删除线、链接、图片、引用、列表、任务列表、代码块、表格、分隔线、Front Matter 和数学块渲染
- Markdown 语法高亮、拼写检查、行号、字数/字符数、光标位置
- 文档大纲与编辑器/阅读器联动跳转
- 格式工具栏及常用快捷键
- 系统、浅色和深色外观；编辑字体、字号和行距设置
- 带完整样式的离线 HTML 与 PDF 导出
- 图片插入时自动复制到文档旁的 `assets/` 目录
- 使用 Swift Markdown（cmark-gfm）解析；预览和本地图片均可离线工作

## 运行

要求 macOS 14 或更高版本，以及与本机 SDK 匹配的 Xcode 或 Command Line Tools。

```bash
swift run Inkstone
```

## 构建 `.app`

```bash
chmod +x scripts/build_app.sh
./scripts/build_app.sh
open build/Inkstone.app
```

应用会输出到 `build/Inkstone.app`，脚本会自动完成临时签名。若 Swift 报告 SDK 与编译器版本不匹配，请在“系统设置 → 通用 → 软件更新”中更新 Command Line Tools，或安装完整 Xcode 后运行：

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

也可以临时指定已安装的兼容 SDK：

```bash
INKSTONE_SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/build_app.sh
```

## 主要快捷键

| 操作 | 快捷键 |
| --- | --- |
| 新建文档 | `⌘N` |
| 打开文档 | `⌘O` |
| 打开工作区 | `⇧⌘O` |
| 保存 / 另存为 | `⌘S` / `⇧⌘S` |
| 关闭当前标签 | `⌘W` |
| 粗体 / 斜体 / 链接 | `⌘B` / `⌘I` / `⌘K` |
| 切换到第 1～9 个标签 | `⌘1` … `⌘9` |
| 编辑 / 分屏 / 阅读 | `⌃⌘1` / `⌃⌘2` / `⌃⌘3` |
| 显示大纲 | `⌥⌘L` |
| 显示侧边栏 | `⌃⌘S` |
| 查找 | `⌘F` |

## 工程结构

```text
Sources/Inkstone/
├── Editor/      # NSTextView 编辑器、格式化和语法高亮
├── Models/      # 文档、工作区和偏好设置状态
├── Preview/     # WKWebView 实时阅读视图
├── Services/    # Markdown 解析与 HTML/CSS 输出
└── Views/       # SwiftUI 工作区、侧栏、标签、大纲和设置
```

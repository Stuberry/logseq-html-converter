# Logseq 笔记转换 HTML

把 Logseq 页面（.md）批量转换成两种 HTML：

- 现代打印版：适合黑白打印的可读排版
- SuperMemo 兼容版：纯内联样式、旧版 CSS，可直接复制粘贴进 SuperMemo

为避免重复开发和 token 消耗而上传，直接取用即可。

制作：deepseek v4 flash 0731，共消耗三元人民币。
许可证：MIT（推荐，见 LICENSE）。

## 功能

- 批量转换 .md 页面，不限数量
- 同名输出自动加 (n)，不覆盖旧文件
- 源文件只读，先复制到中间暂用文件夹再转换
- Windows GUI / macOS 启动脚本，双平台可用

## 支持的内容格式

- 脚注：Logseq footnote plugin（正文 `[^n]` 标记 + 文末定义列表）
- 表格：Markdown 管道表格（`| … |`）渲染为 HTML 表格
- 嵌入：`{{embed [[页面]]}}` 页面嵌入与 `((uuid))` 块引用渲染为嵌入卡片
- 页面属性（Page Properties）
- 高亮 `==文字==`、加粗 `**`、斜体 `*`、页面链接 `[[页面]]`、标签 `#标签`
- cloze 卡片语法（`{{cloze X}}`、`{{c1 X}}`）与任务标记（TODO/LATER…）
- 图片（assets 相对路径）
- 命名空间层级面包屑；输出文件按全层级命名

## 转换效果示例

- 现代版：[转换效果示例.html](example/转换效果示例.html)
- SuperMemo 版：[转换效果示例_supermemo.html](example/转换效果示例_supermemo.html)
- 源文件：[转换效果示例.md](example/转换效果示例.md)

展示：标题层级、嵌套列表、高亮/粗斜体、页面链接、标签、表格、脚注、页面嵌入、cloze、任务标记、图片、页面属性。

## Windows

1. 解压 Windows 包，放到 `<图库根>\output\2HTML\`
2. 双击 `启动转换器.bat`
3. 在「② 转换选项」设置三个路径（首次设置后自动保存）：
   - 来源文件夹：Logseq pages 目录
   - 输出目标文件夹：output\2HTML 目录（含 template.html）
   - 中间暂用文件夹：工作副本目录
4. （可选）点「更新 UUID 引用索引」刷新块嵌入索引；首次转换时如索引缺失会自动生成
5. 拖入 .md 文件，点「开始转换」

## macOS

两种安装包（从 Releases 下载）：

- 内置版（推荐）：`Logseq-HTML-Converter-macOS.zip`，内含 PowerShell 运行时，解压即用，无需安装任何东西
- Homebrew 版：`Logseq-HTML-Converter-macOS-Homebrew.zip`，需先安装 PowerShell 7：`brew install --cask powershell`

使用步骤：

1. 解压 macOS 包，放到 `<图库根>\output\2HTML\`
2. 双击 `启动转换器_mac.command`
3. 选择 .md 文件（可多选），或把文件拖到脚本图标上

若双击无反应，先执行：`chmod +x 启动转换器_mac.command`

## 输出

- 现代版：`<输出目标>\output`
- SuperMemo 版：`<输出目标>\supermemo`

## 依赖

- Windows：PowerShell 5.1+（系统自带）
- macOS：内置版自带 PowerShell 运行时；Homebrew 版需 PowerShell 7（pwsh）

## 命令行

- `logseq2html.ps1`：md → 现代 HTML。必填 `-GraphRoot`；可选 `-Names` / `-PagesDir` / `-TemplateFile` / `-TempDir` / `-OutDir`
- `supermemo_convert.ps1`：现代 HTML → SuperMemo。`-InDir` / `-OutDir`；`-NoExclude` 表示不套用测试文件排除名单
- `gui_convert.ps1`：批处理入口（GUI/启动脚本调用）。`-Files` 或 `-ListFile` 指定页面；`-SourceDir` / `-OutRoot` / `-TempDir` 指定三个路径
- `check_md_html.ps1`：md↔HTML 覆盖校验。`-GraphRoot` / `-Namespace`
- `update_uuid_index.ps1`：生成/更新 UUID 引用索引（uuid_index.json，`((uuid))` 块嵌入用）。`-GraphRoot`；`-Force` 强制重建；GUI 有对应按钮

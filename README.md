# Logseq 笔记转换 HTML

把 Logseq 页面（.md）批量转换成两种 HTML：

- 现代打印版：适合黑白打印的可读排版，颜色采用易读的蓝色，网页也好看。
- SuperMemo 兼容版：纯内联样式、旧版 CSS，可直接复制粘贴进 SuperMemo

由于我的需求下没找到合适的转换方法，只能让ai手动跑，遂在完成后，为避免重复开发和 token 消耗而上传，直接取用即可，可以自行丢给ai修改样式。

制作：deepseek v4 flash 0731，共消耗两元多人民币，命它测试完我的graph后略de小bug制成。瘫在椅子上。
许可证：MIT。

## 功能

- 批量转换 .md 页面为适合黑白打印的蓝色审美版html（其实也符合网页审美，见[转换效果示例png](example/HTML示例.png)）
- 源文件只读，先复制到中间暂用文件夹再转换。同名输出不覆盖旧文件。转换登记在md文件，方便你看看是什么时候转换的。
- Windows GUI / macOS 启动脚本，双平台可用，都在压缩包里。
- 支持各种内容格式，包括**渲染引用和嵌入**、表格、页面属性、**去除双链和cloze**、脚注 等等。输出的html名包含md中的命名空间。
-    备注，渲染嵌入靠生成 uuid_index.json，脚注我使用了logseq-footnote-plugin+preview-footnote两个插件。
- 兼容supermemo等旧css，单挂一个转换脚本实现，随时取消。

## 内容格式

- 脚注：Logseq footnote plugin（正文 `[^n]` 标记 + 文末定义列表）
- 表格：Markdown 管道表格（`| … |`）渲染为 HTML 表格
- 嵌入：`{{embed [[页面]]}}` 页面嵌入与 `((uuid))` 块引用渲染为嵌入卡片
- 页面属性（Page Properties），为空跳过。
- 高亮 `==文字==`、加粗 `**`、斜体 `*`、页面链接 `[[页面]]`、标签 `#标签`
- cloze 卡片语法（`{{cloze X}}`、`{{c1 X}}`）与任务标记（TODO/LATER…）
- 图片（assets 相对路径）
- 命名空间层级面包屑；输出文件按全层级命名

## 转换效果示例

- 现代版：[图片](example/HTML示例.png)；[网页](example/转换效果示例.html)
- SuperMemo 版：[转换效果示例_supermemo.html](example/转换效果示例_supermemo.html)
- 源文件：[转换效果示例.md](example/转换效果示例.md)

展示：标题层级、嵌套列表、高亮/粗斜体、页面链接、标签、表格、脚注、页面嵌入、cloze、任务标记、图片、页面属性。

## Windows

1. 解压 Windows 包
2. 双击 `启动转换器.bat`
3. 在「② 转换选项」设置三个路径（首次设置后自动保存）：
   - 来源文件夹：图库下pages文件夹
   - 输出目标文件夹
   - 中间暂用文件夹：工作副本目录
4. 如果需要渲染引用，点击更新uuid索引。
4. 拖入 .md 文件，点「开始转换」

## macOS
未测试。可能有块引用等问题，只是一并做了打包。

1. 解压 macOS 包，放到 `<图库根>\output\2HTML\`
2. 用 homebrew 安装 PowerShell 7：`brew install --cask powershell`，或者直接下载内置pwsh的release版本。
3. 双击 `启动转换器_mac.command`
4. 同上。选择 .md 文件（可多选），或把文件拖到脚本图标上

若双击无反应，先赋权，可执行：`chmod +x 启动转换器_mac.command`

## 输出

- 现代版：`<输出目标>\output`
- SuperMemo 版：`<输出目标>\supermemo`

## 依赖

- Windows：PowerShell 5.1+（系统自带）
- macOS：PowerShell 7（pwsh）

## 命令行

- `logseq2html.ps1`：md → 现代 HTML。必填 `-GraphRoot`；可选 `-Names` / `-PagesDir` / `-TemplateFile` / `-TempDir` / `-OutDir`
- `supermemo_convert.ps1`：现代 HTML → SuperMemo。`-InDir` / `-OutDir`；`-NoExclude` 表示不套用测试文件排除名单
- `gui_convert.ps1`：批处理入口（GUI/启动脚本调用）。`-Files` 或 `-ListFile` 指定页面；`-SourceDir` / `-OutRoot` / `-TempDir` 指定三个路径
- `check_md_html.ps1`：md↔HTML 覆盖校验。`-GraphRoot` / `-Namespace`

# Logseq -> HTML（SuperMemo）转换器 GUI
# 用法：双击 启动转换器.bat（或本脚本以 -STA 运行）。
# 拖入任意数量的 .md 页面 -> 点「开始转换」-> 自动输出到
#   output\2HTML\output（现代版）与 output\2HTML\supermemo（SuperMemo 版）。
# 同名输出不覆盖：已存在时命名为 "名称 (1).html"、"名称 (2).html"……
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

[System.Windows.Forms.Application]::EnableVisualStyles()

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:runnerPath = Join-Path $scriptDir 'gui_convert.ps1'
$script:indexRunnerPath = Join-Path $scriptDir 'update_uuid_index.ps1'
$script:graphRoot = Split-Path -Parent (Split-Path -Parent $scriptDir)
$script:defaultSource = ''
$script:defaultOutRoot = ''
$script:defaultTemp = ''
$script:settingsFile = Join-Path $scriptDir 'converter_settings.json'
$script:fileList = New-Object System.Collections.ArrayList
$script:job = $null
$script:jobKind = 'convert'
$script:sawError = $false

# ---------------- helpers ----------------
function Append-Log([string]$text) {
    $line = '[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $text
    $script:logBox.AppendText($line + "`r`n")
    $script:logBox.SelectionStart = $script:logBox.TextLength
    $script:logBox.ScrollToCaret()
    [System.Windows.Forms.Application]::DoEvents()
}

function Refresh-List {
    $script:listBox.Items.Clear()
    foreach ($f in $script:fileList) { [void]$script:listBox.Items.Add($f) }
    $script:lblCount.Text = '共 ' + $script:fileList.Count + ' 个文件'
}

function Add-Files([string[]]$paths) {
    $added = 0
    foreach ($p in $paths) {
        if (-not (Test-Path -LiteralPath $p)) { Append-Log ('忽略（文件不存在）：' + $p); continue }
        $item = Get-Item -LiteralPath $p
        if ($item.PSIsContainer) { Append-Log ('忽略（目录）：' + $p); continue }
        if ($item.Extension -ne '.md') { Append-Log ('忽略（非 .md）：' + $p); continue }
        if (-not $script:fileList.Contains($item.FullName)) {
            [void]$script:fileList.Add($item.FullName)
            $added++
        }
    }
    Refresh-List
    if ($added -gt 0) { Append-Log ('已加入 {0} 个 .md 文件，当前共 {1} 个' -f $added, $script:fileList.Count) }
}

function Load-Settings {
    if (Test-Path -LiteralPath $script:settingsFile) {
        try {
            $cfg = Get-Content -LiteralPath $script:settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($cfg.sourceDir) { $script:txtSource.Text = $cfg.sourceDir }
            if ($cfg.outRoot) { $script:txtOutRoot.Text = $cfg.outRoot }
            if ($cfg.tempDir) { $script:txtTemp.Text = $cfg.tempDir }
            Append-Log '已加载保存的路径设置。'
        } catch { }
    }
}

function Save-Settings {
    try {
        $cfg = [pscustomobject]@{
            sourceDir = $script:txtSource.Text.Trim()
            outRoot   = $script:txtOutRoot.Text.Trim()
            tempDir   = $script:txtTemp.Text.Trim()
        }
        $cfg | ConvertTo-Json | Set-Content -LiteralPath $script:settingsFile -Encoding UTF8
    } catch { }
}

function Set-UiBusy([bool]$busy) {
    $script:btnStart.Enabled  = -not $busy
    $script:btnAdd.Enabled    = -not $busy
    $script:btnRemove.Enabled = -not $busy
    $script:btnClear.Enabled  = -not $busy
    $script:btnSource.Enabled = -not $busy
    $script:btnOutRoot.Enabled = -not $busy
    $script:btnTemp.Enabled   = -not $busy
    $script:btnIndex.Enabled  = -not $busy
    $script:btnExit.Enabled   = -not $busy
    $script:txtSource.Enabled = -not $busy
    $script:txtOutRoot.Enabled = -not $busy
    $script:txtTemp.Enabled   = -not $busy
    $script:cbModern.Enabled  = -not $busy
    $script:cbSupermemo.Enabled    = -not $busy
    $script:cbAuto.Enabled    = -not $busy
    $script:progressBar.Visible = $busy
    if ($busy) { $script:lblStatus.Text = '转换中……' } else { $script:lblStatus.Text = '就绪' }
}

function Start-Conversion {
    if ($script:job -and $script:job.State -eq 'Running') { return }
    if ($script:fileList.Count -eq 0) {
        [void][System.Windows.Forms.MessageBox]::Show(
            '请先拖入或添加 .md 文件。',
            '提示',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }
    $sourceDir = $script:txtSource.Text.Trim()
    $outRoot = $script:txtOutRoot.Text.Trim()
    $tempDir = $script:txtTemp.Text.Trim()
    if (-not $sourceDir -or -not $outRoot -or -not $tempDir) {
        $missing = @()
        if (-not $sourceDir) { $missing += '来源文件夹' }
        if (-not $outRoot) { $missing += '输出目标文件夹' }
        if (-not $tempDir) { $missing += '中间暂用文件夹' }
        [void][System.Windows.Forms.MessageBox]::Show(
            '请先在「② 转换选项」中设置：' + ($missing -join '、'),
            '提示',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    if (-not (Test-Path -LiteralPath $sourceDir)) {
        [void][System.Windows.Forms.MessageBox]::Show(
            '来源文件夹不存在：' + "`r`n" + $sourceDir,
            '提示',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    if (-not (Test-Path -LiteralPath (Join-Path $outRoot 'template.html'))) {
        [void][System.Windows.Forms.MessageBox]::Show(
            '输出目标文件夹无效：该目录下找不到 template.html（格式模板）。' + "`r`n" + $outRoot,
            '提示',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    $graphRoot = Split-Path -Parent (Split-Path -Parent $outRoot)
    Save-Settings
    Set-UiBusy $true
    $script:sawError = $false
    $script:jobKind = 'convert'
    Append-Log '========== 开始转换 =========='
    $files = @($script:fileList.ToArray())
    $doModern = [bool]$script:cbModern.Checked
    $doSupermemo = [bool]$script:cbSupermemo.Checked
    $script:job = Start-Job -ScriptBlock {
        param($runner, $graphRoot, $sourceDir, $outRoot, $tempDir, $files, $doModern, $doSupermemo)
        & $runner -GraphRoot $graphRoot -SourceDir $sourceDir -OutRoot $outRoot -TempDir $tempDir -Files $files -DoModern:$doModern -DoSupermemo:$doSupermemo
    } -ArgumentList $script:runnerPath, $graphRoot, $sourceDir, $outRoot, $tempDir, $files, $doModern, $doSupermemo
    $script:jobTimer.Start()
}

# ---------------- form ----------------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Logseq → HTML（SuperMemo）转换器'
$form.ClientSize = New-Object System.Drawing.Size(980, 768)
$form.MinimumSize = New-Object System.Drawing.Size(900, 700)
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$form.BackColor = [System.Drawing.Color]::FromArgb(245, 246, 248)
$form.AllowDrop = $true

$header = New-Object System.Windows.Forms.Panel
$header.Bounds = New-Object System.Drawing.Rectangle(0, 0, 980, 76)
$header.BackColor = [System.Drawing.Color]::FromArgb(31, 59, 92)
$form.Controls.Add($header)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Bounds = New-Object System.Drawing.Rectangle(20, 12, 760, 32)
$lblTitle.Text = 'Logseq → HTML（SuperMemo）转换器'
$lblTitle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 15, [System.Drawing.FontStyle]::Bold)
$lblTitle.ForeColor = [System.Drawing.Color]::White
$header.Controls.Add($lblTitle)

$lblSub = New-Object System.Windows.Forms.Label
$lblSub.Bounds = New-Object System.Drawing.Rectangle(22, 48, 940, 20)
$lblSub.Text = '拖入 .md 文件批量转换；同名输出自动加 (n)，绝不覆盖旧文件。'
$lblSub.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$lblSub.ForeColor = [System.Drawing.Color]::FromArgb(201, 214, 232)
$header.Controls.Add($lblSub)

# ① 拖入源文件
$grp1 = New-Object System.Windows.Forms.GroupBox
$grp1.Bounds = New-Object System.Drawing.Rectangle(16, 88, 650, 306)
$grp1.Text = '① 拖入源文件（可多选，不限数量）'
$form.Controls.Add($grp1)

$dropPanel = New-Object System.Windows.Forms.Panel
$dropPanel.Bounds = New-Object System.Drawing.Rectangle(12, 24, 626, 66)
$dropPanel.BackColor = [System.Drawing.Color]::FromArgb(234, 242, 251)
$dropPanel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$dropPanel.AllowDrop = $true
$grp1.Controls.Add($dropPanel)

$lblDrop = New-Object System.Windows.Forms.Label
$lblDrop.Bounds = New-Object System.Drawing.Rectangle(0, 10, 626, 46)
$lblDrop.Text = '将 .md 文件拖到此处，松开鼠标即加入列表'
$lblDrop.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$lblDrop.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10.5)
$lblDrop.ForeColor = [System.Drawing.Color]::FromArgb(80, 120, 170)
$dropPanel.Controls.Add($lblDrop)

$script:listBox = New-Object System.Windows.Forms.ListBox
$script:listBox.Bounds = New-Object System.Drawing.Rectangle(12, 100, 486, 194)
$script:listBox.HorizontalScrollbar = $true
$grp1.Controls.Add($script:listBox)

$script:btnAdd = New-Object System.Windows.Forms.Button
$script:btnAdd.Bounds = New-Object System.Drawing.Rectangle(512, 100, 126, 32)
$script:btnAdd.Text = '添加文件…'
$grp1.Controls.Add($script:btnAdd)

$script:btnRemove = New-Object System.Windows.Forms.Button
$script:btnRemove.Bounds = New-Object System.Drawing.Rectangle(512, 142, 126, 32)
$script:btnRemove.Text = '移除选中'
$grp1.Controls.Add($script:btnRemove)

$script:btnClear = New-Object System.Windows.Forms.Button
$script:btnClear.Bounds = New-Object System.Drawing.Rectangle(512, 184, 126, 32)
$script:btnClear.Text = '清空列表'
$grp1.Controls.Add($script:btnClear)

$script:lblCount = New-Object System.Windows.Forms.Label
$script:lblCount.Bounds = New-Object System.Drawing.Rectangle(512, 226, 126, 24)
$script:lblCount.Text = '共 0 个文件'
$script:lblCount.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$script:lblCount.ForeColor = [System.Drawing.Color]::Gray
$grp1.Controls.Add($script:lblCount)

# ② 转换选项
$grp2 = New-Object System.Windows.Forms.GroupBox
$grp2.Bounds = New-Object System.Drawing.Rectangle(678, 88, 286, 404)
$grp2.Text = '② 转换选项'
$form.Controls.Add($grp2)

$script:cbModern = New-Object System.Windows.Forms.CheckBox
$script:cbModern.Bounds = New-Object System.Drawing.Rectangle(14, 26, 258, 24)
$script:cbModern.Text = '现代版 HTML（output\2HTML\output）'
$script:cbModern.Checked = $true
$grp2.Controls.Add($script:cbModern)

$script:cbSupermemo = New-Object System.Windows.Forms.CheckBox
$script:cbSupermemo.Bounds = New-Object System.Drawing.Rectangle(14, 56, 258, 24)
$script:cbSupermemo.Text = 'SuperMemo 兼容版（supermemo\，最终成品）'
$script:cbSupermemo.Checked = $true
$grp2.Controls.Add($script:cbSupermemo)

$script:cbAuto = New-Object System.Windows.Forms.CheckBox
$script:cbAuto.Bounds = New-Object System.Drawing.Rectangle(14, 86, 258, 24)
$script:cbAuto.Text = '拖入后自动开始转换'
$grp2.Controls.Add($script:cbAuto)

$lblSource = New-Object System.Windows.Forms.Label
$lblSource.Bounds = New-Object System.Drawing.Rectangle(14, 118, 258, 18)
$lblSource.Text = '来源文件夹（Logseq pages 目录）：'
$grp2.Controls.Add($lblSource)

$script:txtSource = New-Object System.Windows.Forms.TextBox
$script:txtSource.Bounds = New-Object System.Drawing.Rectangle(14, 138, 178, 24)
$script:txtSource.Text = $script:defaultSource
$grp2.Controls.Add($script:txtSource)

$script:btnSource = New-Object System.Windows.Forms.Button
$script:btnSource.Bounds = New-Object System.Drawing.Rectangle(196, 138, 62, 24)
$script:btnSource.Text = '浏览…'
$grp2.Controls.Add($script:btnSource)

$lblOutRoot = New-Object System.Windows.Forms.Label
$lblOutRoot.Bounds = New-Object System.Drawing.Rectangle(14, 170, 258, 18)
$lblOutRoot.Text = '输出目标文件夹（2HTML 根目录）：'
$grp2.Controls.Add($lblOutRoot)

$script:txtOutRoot = New-Object System.Windows.Forms.TextBox
$script:txtOutRoot.Bounds = New-Object System.Drawing.Rectangle(14, 190, 178, 24)
$script:txtOutRoot.Text = $script:defaultOutRoot
$grp2.Controls.Add($script:txtOutRoot)

$script:btnOutRoot = New-Object System.Windows.Forms.Button
$script:btnOutRoot.Bounds = New-Object System.Drawing.Rectangle(196, 190, 62, 24)
$script:btnOutRoot.Text = '浏览…'
$grp2.Controls.Add($script:btnOutRoot)

$lblTemp = New-Object System.Windows.Forms.Label
$lblTemp.Bounds = New-Object System.Drawing.Rectangle(14, 222, 258, 18)
$lblTemp.Text = '中间暂用文件夹（工作副本）：'
$grp2.Controls.Add($lblTemp)

$script:txtTemp = New-Object System.Windows.Forms.TextBox
$script:txtTemp.Bounds = New-Object System.Drawing.Rectangle(14, 242, 178, 24)
$script:txtTemp.Text = $script:defaultTemp
$grp2.Controls.Add($script:txtTemp)

$script:btnTemp = New-Object System.Windows.Forms.Button
$script:btnTemp.Bounds = New-Object System.Drawing.Rectangle(196, 242, 62, 24)
$script:btnTemp.Text = '浏览…'
$grp2.Controls.Add($script:btnTemp)

$lblOut = New-Object System.Windows.Forms.Label
$lblOut.Bounds = New-Object System.Drawing.Rectangle(14, 276, 258, 120)
$lblOut.Text = '输出子目录：' + "`r`n" +
    '  现代版：<输出目标>\output' + "`r`n" +
    '  SuperMemo：<输出目标>\supermemo' + "`r`n" +
    '' + "`r`n" +
    '转换前源文件先复制到中间暂用文件夹，' + "`r`n" +
    '原始页面只读。'
$lblOut.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$lblOut.ForeColor = [System.Drawing.Color]::Gray
$grp2.Controls.Add($lblOut)

$script:btnIndex = New-Object System.Windows.Forms.Button
$script:btnIndex.Bounds = New-Object System.Drawing.Rectangle(14, 402, 258, 30)
$script:btnIndex.Text = '更新 UUID 引用索引'
$grp2.Controls.Add($script:btnIndex)

# ③ 运行日志
$grp3 = New-Object System.Windows.Forms.GroupBox
$grp3.Bounds = New-Object System.Drawing.Rectangle(16, 502, 948, 220)
$grp3.Text = '③ 运行日志'
$form.Controls.Add($grp3)

$script:logBox = New-Object System.Windows.Forms.TextBox
$script:logBox.Bounds = New-Object System.Drawing.Rectangle(12, 24, 924, 166)
$script:logBox.Multiline = $true
$script:logBox.ReadOnly = $true
$script:logBox.ScrollBars = [System.Windows.Forms.ScrollBars]::Both
$script:logBox.BackColor = [System.Drawing.Color]::White
$script:logBox.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$grp3.Controls.Add($script:logBox)

$script:progressBar = New-Object System.Windows.Forms.ProgressBar
$script:progressBar.Bounds = New-Object System.Drawing.Rectangle(12, 196, 924, 10)
$script:progressBar.Style = [System.Windows.Forms.ProgressBarStyle]::Marquee
$script:progressBar.Visible = $false
$grp3.Controls.Add($script:progressBar)

# 底部按钮
$script:lblStatus = New-Object System.Windows.Forms.Label
$script:lblStatus.Bounds = New-Object System.Drawing.Rectangle(16, 734, 620, 26)
$script:lblStatus.Text = '就绪'
$script:lblStatus.ForeColor = [System.Drawing.Color]::Gray
$form.Controls.Add($script:lblStatus)

$script:btnStart = New-Object System.Windows.Forms.Button
$script:btnStart.Bounds = New-Object System.Drawing.Rectangle(650, 728, 150, 40)
$script:btnStart.Text = '开始转换'
$script:btnStart.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$script:btnStart.BackColor = [System.Drawing.Color]::FromArgb(31, 111, 235)
$script:btnStart.ForeColor = [System.Drawing.Color]::White
$script:btnStart.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 11, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($script:btnStart)

$script:btnOpen = New-Object System.Windows.Forms.Button
$script:btnOpen.Bounds = New-Object System.Drawing.Rectangle(812, 728, 110, 40)
$script:btnOpen.Text = '打开输出目录'
$form.Controls.Add($script:btnOpen)

$script:btnExit = New-Object System.Windows.Forms.Button
$script:btnExit.Bounds = New-Object System.Drawing.Rectangle(924, 728, 42, 40)
$script:btnExit.Text = '退出'
$script:btnExit.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$form.Controls.Add($script:btnExit)

# ---------------- events ----------------
$dragEnterHandler = {
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
        $e.Effect = [System.Windows.Forms.DragDropEffects]::Copy
    } else {
        $e.Effect = [System.Windows.Forms.DragDropEffects]::None
    }
}
$dragDropHandler = {
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
        $paths = @($e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop))
        Add-Files $paths
        if ($script:cbAuto.Checked -and $script:fileList.Count -gt 0) { Start-Conversion }
    }
}
$dropPanel.Add_DragEnter($dragEnterHandler)
$dropPanel.Add_DragDrop($dragDropHandler)
$form.Add_DragEnter($dragEnterHandler)
$form.Add_DragDrop($dragDropHandler)

$script:btnAdd.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = '选择 Logseq 页面（.md）'
    $dlg.Filter = 'Logseq 页面 (*.md)|*.md|所有文件 (*.*)|*.*'
    $dlg.Multiselect = $true
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        Add-Files @($dlg.FileNames)
    }
})
$script:btnRemove.Add_Click({
    $sel = @($script:listBox.SelectedItems)
    foreach ($s in $sel) { [void]$script:fileList.Remove($s) }
    Refresh-List
})
$script:btnClear.Add_Click({
    $script:fileList.Clear()
    Refresh-List
    Append-Log '已清空列表'
})
$script:btnStart.Add_Click({ Start-Conversion })
$script:btnOpen.Add_Click({
    $out = $script:txtOutRoot.Text.Trim()
    if (Test-Path -LiteralPath $out) {
        Start-Process explorer.exe $out
    } else {
        [void][System.Windows.Forms.MessageBox]::Show('输出目录不存在：' + $out, '提示')
    }
})
$script:btnExit.Add_Click({ $form.Close() })
$script:btnSource.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = '选择来源文件夹（Logseq pages 目录）'
    if ($script:txtSource.Text -and (Test-Path -LiteralPath $script:txtSource.Text)) {
        $dlg.SelectedPath = $script:txtSource.Text
    }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:txtSource.Text = $dlg.SelectedPath
    }
})
$script:btnOutRoot.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = '选择输出目标文件夹（2HTML 根目录，含 template.html）'
    if ($script:txtOutRoot.Text -and (Test-Path -LiteralPath $script:txtOutRoot.Text)) {
        $dlg.SelectedPath = $script:txtOutRoot.Text
    }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:txtOutRoot.Text = $dlg.SelectedPath
    }
})
$script:btnTemp.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = '选择中间暂用文件夹（工作副本）'
    if ($script:txtTemp.Text -and (Test-Path -LiteralPath $script:txtTemp.Text)) {
        $dlg.SelectedPath = $script:txtTemp.Text
    }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:txtTemp.Text = $dlg.SelectedPath
    }
})
$script:btnIndex.Add_Click({
    if ($script:job -and $script:job.State -eq 'Running') { return }
    $outRoot = $script:txtOutRoot.Text.Trim()
    if (-not $outRoot) {
        [void][System.Windows.Forms.MessageBox]::Show(
            '请先在「② 转换选项」设置输出目标文件夹。',
            '提示',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    $graphRoot = Split-Path -Parent (Split-Path -Parent $outRoot)
    if (-not (Test-Path -LiteralPath (Join-Path $graphRoot 'pages'))) {
        [void][System.Windows.Forms.MessageBox]::Show(
            '无法定位图库：输出目标文件夹的上级不是图库根。' + "`r`n" + $graphRoot,
            '提示',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    Set-UiBusy $true
    $script:sawError = $false
    $script:jobKind = 'index'
    Append-Log '========== 更新 UUID 引用索引（全库扫描）=========='
    $script:job = Start-Job -ScriptBlock {
        param($runner, $graphRoot, $outRoot)
        & $runner -GraphRoot $graphRoot -OutDir (Join-Path $outRoot 'output') -Force
    } -ArgumentList $script:indexRunnerPath, $graphRoot, $outRoot
    $script:jobTimer.Start()
})

$script:jobTimer = New-Object System.Windows.Forms.Timer
$script:jobTimer.Interval = 400
$script:jobTimer.Add_Tick({
    if ($null -eq $script:job) { $script:jobTimer.Stop(); return }
    $out = Receive-Job -Job $script:job -ErrorAction SilentlyContinue
    foreach ($o in $out) {
        if ($o.ToString() -match '^GUI_CONVERT_ERROR') { $script:sawError = $true }
        Append-Log ($o.ToString())
    }
    if ($script:job.State -ne 'Running') {
        $script:jobTimer.Stop()
        $out2 = Receive-Job -Job $script:job -ErrorAction SilentlyContinue
        foreach ($o in $out2) {
            if ($o.ToString() -match '^GUI_CONVERT_ERROR') { $script:sawError = $true }
            Append-Log ($o.ToString())
        }
        if ($script:sawError) {
            Append-Log '========== 转换失败（详见上方错误信息）=========='
        } elseif ($script:jobKind -eq 'index') {
            Append-Log '========== UUID 引用索引更新完成 =========='
        } else {
            Append-Log '========== 转换完成 =========='
        }
        Remove-Job -Job $script:job -Force
        $script:job = $null
        $script:jobKind = 'convert'
        Set-UiBusy $false
    }
})

# 启动时回填已保存的路径设置（用户设定的参数）
Load-Settings

# ---------------- run ----------------
if ($env:CODEX_GUI_SMOKE -eq '1') {
    $smokeTimer = New-Object System.Windows.Forms.Timer
    $smokeTimer.Interval = 2500
    $smokeTimer.Add_Tick({ $form.Close(); $smokeTimer.Stop() })
    $smokeTimer.Start()
}
[void]$form.ShowDialog()

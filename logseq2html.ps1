# Logseq -> template HTML batch converter (PowerShell, no Python)
# Follows the logseq-html-template skill: skeleton, CSS, content conventions.
# Usage:
#   powershell -ExecutionPolicy Bypass -File logseq2html.ps1 -GraphRoot "<图库根>" -NameFilter "民法*" -NamespaceOnly
#   powershell -ExecutionPolicy Bypass -File logseq2html.ps1 -GraphRoot "<图库根>" -Names "民法___物权___宅基地使用权","知产"
# 安全规则：转换前会把涉及的源 md（含 {{embed [[页面]]}} 引用页与图片）复制到 output/2HTML/temp/，
#           之后所有读取都基于副本，原始 pages/ 目录绝不被修改。
param(
    [Parameter(Mandatory = $true)][string]$GraphRoot,
    [string]$NameFilter = "民法*",
    [string]$OutDir = "",
    [string]$TempDir = "",
    [string]$Namespace = "",
    [string[]]$Names = @(),
    [string]$PagesDir = "",
    [string]$TemplateFile = ""
)

$ErrorActionPreference = 'Stop'

if (-not $OutDir) { $OutDir = Join-Path $GraphRoot "output/2HTML/output" }
if (-not $TemplateFile) { $TemplateFile = Join-Path $GraphRoot "output/2HTML/template.html" }
$IndexFile = Join-Path $OutDir "uuid_index.json"
$AssetsOut = Join-Path $OutDir "assets"
New-Item -ItemType Directory -Force -Path $AssetsOut | Out-Null
# 工作副本目录默认放在图库同级目录：logseq2html_work（相对图库根推导，不写入图库内部）
if (-not $TempDir) { $TempDir = Join-Path (Split-Path $GraphRoot -Parent) "logseq2html_work" }
$TempPages = Join-Path $TempDir "pages"
$TempAssets = Join-Path $TempDir "assets"
if (-not $PagesDir) { $PagesDir = Join-Path $GraphRoot "pages" }
$RealPages = $PagesDir
$RealAssets = Join-Path $GraphRoot "assets"

# ---------- template CSS ----------
$templateHtml = Get-Content -LiteralPath $TemplateFile -Raw -Encoding UTF8
$cssMatch = [regex]::Match($templateHtml, '(?s)<style>(.*?)</style>')
if (-not $cssMatch.Success) { throw "Cannot find <style> in template" }
$baseCss = $cssMatch.Groups[1].Value

$footnoteBlock = @'
    /* 脚注区样式（模板扩展）：与正文章节区分，弱化层级 */
    li.footnotes-heading {
        margin-top: 24px;
    }
    h2.footnotes-title {
        font-size: 13px;
        font-weight: bold;
        color: #666666;
        border-top: 1px solid #e0e0e0;
        padding-top: 10px;
        margin: 0 0 6px 0;
    }
    ul.footnotes-list {
        border-left: none;
        padding-left: 0;
        margin: 0;
        font-size: 12px;
        color: #666666;
        line-height: 1.5;
    }
    ul.footnotes-list li.bullet-item {
        margin-bottom: 3px;
    }
    ul.footnotes-list li.bullet-item::before {
        content: none;
    }
    
    @media print
'@
$footnoteBlock = $footnoteBlock.TrimEnd("`n")

$titleBlock = @'
    /* 嵌入来源标题（模板扩展）：页面名置于卡片左上角 */
    .embed-source-title {
        font-size: 13px;
        font-weight: bold;
        color: #333333;
        margin-bottom: 6px;
    }
    
    @media print
'@
$titleBlock = $titleBlock.TrimEnd("`n")

$tableBlock = @'
    /* 表格样式（模板扩展） */
    .logseq-table {
        border-collapse: collapse;
        width: 100%;
        margin: 8px 0;
    }
    .logseq-table th,
    .logseq-table td {
        border: 1px solid #cccccc;
        padding: 4px 8px;
        text-align: left;
        font-size: 13px;
    }
    .logseq-table th {
        background-color: #f0f0f0;
        font-weight: bold;
    }
    
    @media print
'@
$tableBlock = $tableBlock.TrimEnd("`n")

# ---------- uuid index ----------
$uuidIndex = @{}
if (Test-Path -LiteralPath $IndexFile) {
    $idx = Get-Content -LiteralPath $IndexFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $idx.index.PSObject.Properties) { $uuidIndex[$p.Name] = $p.Value }
    Write-Host ("Loaded {0} block refs from index" -f $uuidIndex.Count)
} else {
    Write-Host "WARNING: uuid index not found; block embeds will stay unresolved"
}

# ---------- helpers ----------
function Escape-Html([string]$s) {
    return $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
}

function Resolve-Label([string]$pageRel) {
    $label = $pageRel -replace '^pages/', ''
    return ($label -replace '___', ' - ')
}

function Get-TabLevel([string]$line) {
    return ([regex]::Match($line, '^\t*')).Value.Length
}

# ---------- properties ----------
function Split-Properties($lines) {
    $props = [ordered]@{}
    $i = 0
    while ($i -lt $lines.Count) {
        $line = $lines[$i]
        if ($line -match '^\s*([^:]+?)::\s*(.*)$') {
            $key = $Matches[1].Trim()
            $val = $Matches[2].Trim()
            $val = $val -replace '\[\[([^\]]+)\]\]', '$1'
            if ($val -ne '') { $props[$key] = $val }
            $i++
        }
        else { break }
    }
    $body = @()
    if ($i -lt $lines.Count) { $body = @($lines[$i..($lines.Count - 1)]) }
    return ,@($props, $body)
}

# ---------- block items ----------
function Parse-Items($bodyLines) {
    $items = New-Object System.Collections.ArrayList
    foreach ($line in $bodyLines) {
        if ($line.Trim() -eq '') { continue }
        if ($line -match '^(\s*)- (.*)$') {
            $level = Get-TabLevel $line
            [void]$items.Add([pscustomobject]@{ level = $level; content = $Matches[2] })
        }
        elseif ($line -match '^(\s*)([^:]+?)::\s*(.*)$') {
            $key = $Matches[2].Trim()
            $val = $Matches[3].Trim()
            if ($key -eq 'id') { continue }
            $level = 0
            if ($items.Count -gt 0) { $level = [int]$items[$items.Count - 1].level + 1 }
            [void]$items.Add([pscustomobject]@{ level = $level; content = $val })
        }
        else {
            if ($items.Count -gt 0) {
                $items[$items.Count - 1].content += "`n" + $line
            }
        }
    }
    return $items
}

function Build-Tree($items) {
    $root = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.ArrayList
    foreach ($it in $items) {
        while ($stack.Count -gt 0 -and [int]$stack[$stack.Count - 1].level -ge [int]$it.level) {
            [void]$stack.RemoveAt($stack.Count - 1)
        }
        $node = [pscustomobject]@{ content = $it.content; children = (New-Object System.Collections.ArrayList) }
        if ($stack.Count -eq 0) { [void]$root.Add($node) }
        else { [void]$stack[$stack.Count - 1].node.children.Add($node) }
        [void]$stack.Add([pscustomobject]@{ level = $it.level; node = $node })
    }
    return $root
}

# ---------- inline content ----------
function New-EmbedCard($uuid, $ctx) {
    if ($ctx.Depth -ge 3) { return '' }
    $b = $ctx.UuidIndex[$uuid]
    if (-not $b) { return '<span class="unresolved-embed">((' + $uuid + '))</span>' }
    $ctx.Depth++
    $content = Convert-BlockText $b.content $ctx
    $ctx.Depth--
    $label = Resolve-Label $b.page
    return '<div class="logseq-embed-resolved"><div class="embed-source-title">' + $label + '</div><div class="embed-resolved-text">' + $content + '</div><div class="embed-source-label">来自：' + $label + '</div></div>'
}

function New-PageEmbedCard($pageName, $ctx) {
    if ($ctx.Depth -ge 3) { return '<span class="logseq-page-link">' + $pageName + '</span>' }
    $fileStem = $pageName -replace '/', '___'
    $path = Join-Path $ctx.SourcePagesDir ($fileStem + '.md')
    if (-not (Test-Path -LiteralPath $path)) {
        return '<span class="logseq-page-link">' + $pageName + '</span>'
    }
    $lines = @(Get-Content -LiteralPath $path -Encoding UTF8)
    $split = Split-Properties $lines
    $nodes = Build-Tree (Parse-Items $split[1])
    $ctx.Depth++
    $inner = Render-Nodes $nodes $ctx ($ctx.Depth)
    $ctx.Depth--
    return '<div class="logseq-embed-resolved"><div class="embed-source-title">' + $pageName + '</div><div class="embed-resolved-text">' + $inner + '</div><div class="embed-source-label">来自：' + $pageName + '</div></div>'
}

function Is-SeparatorRow($cells) {
    foreach ($c in $cells) {
        if ($c -notmatch '^:?-+:?$') { return $false }
    }
    return $true
}

function New-TableHtml($rows) {
    $parsed = New-Object System.Collections.ArrayList
    foreach ($r in $rows) {
        $c = $r.Trim().TrimStart('|').TrimEnd('|')
        $cells = @($c -split '(?<!\\)\|' | ForEach-Object { ($_ -replace '\\\|', '|').Trim() })
        [void]$parsed.Add(@($cells))
    }
    $header = $parsed[0]
    $body = New-Object System.Collections.ArrayList
    if ($parsed.Count -gt 1 -and (Is-SeparatorRow $parsed[1])) {
        if ($parsed.Count -gt 2) { for ($k = 2; $k -lt $parsed.Count; $k++) { [void]$body.Add($parsed[$k]) } }
    }
    else {
        for ($k = 1; $k -lt $parsed.Count; $k++) { [void]$body.Add($parsed[$k]) }
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<table class="logseq-table"><thead><tr>')
    foreach ($h in $header) { [void]$sb.Append('<th>' + $h + '</th>') }
    [void]$sb.Append('</tr></thead>')
    if ($body.Count -gt 0) {
        [void]$sb.Append('<tbody>')
        foreach ($row in $body) {
            [void]$sb.Append('<tr>')
            foreach ($cell in $row) { [void]$sb.Append('<td>' + $cell + '</td>') }
            [void]$sb.Append('</tr>')
        }
        [void]$sb.Append('</tbody>')
    }
    [void]$sb.Append('</table>')
    return $sb.ToString()
}

function Convert-MarkdownTables([string]$text, $ctx) {
    $lines = $text -split "`n"
    $out = New-Object System.Collections.ArrayList
    $i = 0
    while ($i -lt $lines.Count) {
        $trim = $lines[$i].Trim()
        $isRow = ($trim -match '^\|.*\|\s*$') -and ([regex]::Matches($trim, '\|').Count -ge 2)
        if ($isRow) {
            $j = $i
            while ($j -lt $lines.Count) {
                $t2 = $lines[$j].Trim()
                if (($t2 -match '^\|.*\|\s*$') -and ([regex]::Matches($t2, '\|').Count -ge 2)) { $j++ } else { break }
            }
            [void]$out.Add((New-TableHtml $lines[$i..($j - 1)]))
            $ctx.HasTable = $true
            $i = $j
        }
        else {
            [void]$out.Add($lines[$i])
            $i++
        }
    }
    return ($out -join "`n")
}

function Convert-BlockText([string]$text, $ctx) {
    $text = Escape-Html $text

    # images
    $text = [regex]::Replace($text, '!\[([^\]]*)\]\(([^)]+)\)', {
        param($mm)
        $alt = $mm.Groups[1].Value
        $src = $mm.Groups[2].Value
        if ($src -match '^https?://') { return $mm.Value }
        $file = [System.IO.Path]::GetFileName(($src -replace '\\', '/'))
        $cand = Join-Path $ctx.SourceAssetsDir $file
        $resolved = $null
        try { $resolved = (Resolve-Path -LiteralPath $cand -ErrorAction Stop).Path } catch { }
        if (-not $resolved) {
            $cand2 = Join-Path (Join-Path $ctx.GraphRoot 'assets') $file
            try { $resolved = (Resolve-Path -LiteralPath $cand2 -ErrorAction Stop).Path } catch { }
        }
        if ($resolved) {
            Copy-Item -LiteralPath $resolved -Destination (Join-Path $ctx.AssetsOut $file) -Force
            return '<img src="assets/' + $file + '" alt="' + $alt + '" style="max-width:100%;">'
        }
        return $mm.Value
    })

    # Markdown 管道表格 -> <table class="logseq-table">
    $text = Convert-MarkdownTables $text $ctx

    # cloze strips to inner text ({{cloze X}}, {{c1 X}}, {{c2 X}} ...)
    $text = [regex]::Replace($text, '\{\{(?:cloze|c\d+)\s+(.+?)[ \t]*\}\}', '$1')
    # 未闭合的 cloze（源文件笔误）也剥掉开口标记
    $text = [regex]::Replace($text, '\{\{(?:cloze|c\d+)\s+', '')
    # {{namespace [[页面]]}} 宏 -> 页面链接
    $text = [regex]::Replace($text, '\{\{\s*namespace\s*\[\[([^\]]+)\]\]\s*\}\}', '<span class="logseq-page-link">$1</span>')
    # task markers
    $text = [regex]::Replace($text, '^\s*(?:LATER|TODO|DOING|NOW|DONE|WAITING|CANCELED|IN-PROGRESS)\s+', '')

    # inline block ref with display text -> page-link only
    $text = [regex]::Replace($text, '\[([^\]]*)\]\(\(\(([0-9a-f-]{8,})\)\)\)', '<span class="logseq-page-link">$1</span>')
    # page embeds {{embed [[page]]}} first (tolerate space before }})
    $text = [regex]::Replace($text, '\{\{\s*embed\s*\[\[([^\]]+)\]\][ \t]*\}\}', {
        param($mm) New-PageEmbedCard $mm.Groups[1].Value $ctx
    })
    # block embeds {{embed ((uuid))}} or plain ((uuid))
    $text = [regex]::Replace($text, '\{\{\s*embed\s*\(\(([0-9a-f-]{8,})\)\)[ \t]*\}\}|\(\(([0-9a-f-]{8,})\)\)', {
        param($mm)
        if ($mm.Groups[1].Value) { return New-EmbedCard $mm.Groups[1].Value $ctx }
        return New-EmbedCard $mm.Groups[2].Value $ctx
    })

    # inline formatting
    $text = [regex]::Replace($text, '==(.+?)==', '<span class="logseq-highlight">$1</span>')
    $text = [regex]::Replace($text, '\*\*\*(.+?)\*\*\*', '<strong><em>$1</em></strong>')
    # 归一化不平衡的加粗斜体标记（***X** / **X***），避免残留星号跨标签配对
    $text = [regex]::Replace($text, '\*\*\*(.+?)\*\*', '<strong><em>$1</em></strong>')
    $text = [regex]::Replace($text, '\*\*(.+?)\*\*\*', '<strong><em>$1</em></strong>')
    # 不跨已插入标签匹配，防止残余星号把 <strong>/<em> 包进去造成标签错配
    $text = [regex]::Replace($text, '\*\*((?:(?!<[^>]*>).)+?)\*\*', '<strong>$1</strong>')
    $text = [regex]::Replace($text, '\*((?:(?!<[^>]*>).)+?)\*', '<em>$1</em>')
    # 清理格式处理后的残余星号（源文件笔误所致）
    $text = [regex]::Replace($text, '\*+', '')
    # 折叠嵌套页面链接 [[A[[B]]C]] -> [[ABC]]
    for ($ni = 0; $ni -lt 3; $ni++) {
        $text = [regex]::Replace($text, '\[\[([^\]]*)\[\[([^\]]+)\]\]([^\]]*)\]\]', '[[$1$2$3]]')
    }
    $text = [regex]::Replace($text, '\[\[([^\]]+)\]\]', '<span class="logseq-page-link">$1</span>')
    $text = [regex]::Replace($text, '#([^\s#.,;:!?，。；：！？、]+)', '<span class="logseq-tag">$1</span>')
    return $text
}

# ---------- tree render ----------
function Render-Nodes($nodes, $ctx, $depth) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<ul class="bullet-list">')
    foreach ($node in $nodes) {
        [void]$sb.Append((Render-Node $node $ctx $depth))
    }
    [void]$sb.Append('</ul>')
    return $sb.ToString()
}

function Render-Node($node, $ctx, $depth) {
    $content = [string]$node.content
    if ($content.Trim() -eq '---') { return '' }

    $childrenHtml = ''
    if ($node.children.Count -gt 0) {
        $childrenHtml = Render-Nodes $node.children $ctx ($depth + 1)
    }

    $firstLine = ($content -split "`n")[0]
    $heading = [regex]::Match($firstLine, '^#{1,6}[ \t]+(.*)$')
    if ($heading.Success) {
        $hLevel = ([regex]::Match($firstLine, '^#+')).Value.Length + 1
        if ($hLevel -gt 6) { $hLevel = 6 }
        $hText = Convert-BlockText $heading.Groups[1].Value $ctx
        $rest = ($content -split "`n", 2)[1]
        $restHtml = ''
        if ($rest) { $restHtml = '<div class="text-paragraph">' + (Convert-BlockText $rest $ctx) + '</div>' }
        if ($heading.Groups[1].Value.Trim() -eq 'Footnotes' -and -not $rest) {
            $ctx.Footnotes = $true
            $fnChildren = [regex]::Replace($childrenHtml, '<ul class="bullet-list">', {
                param($mm) '<ul class="bullet-list footnotes-list">'
            }, 1)
            return '<li class="heading-item footnotes-heading"><div class="bullet-content"><h2 class="footnotes-title">Footnotes</h2></div>' + $fnChildren + '</li>'
        }
        return '<li class="heading-item"><div class="bullet-content"><h' + $hLevel + ' class="section-title">' + $hText + '</h' + $hLevel + '>' + $restHtml + '</div>' + $childrenHtml + '</li>'
    }

    # 独立成块的 [文字](((uuid)))：链接文字 + 嵌入卡片
    $standalone = [regex]::Match($content, '^\[([^\]]+)\]\(\(\(([0-9a-f-]{8,})\)\)\)$')
    if ($standalone.Success) {
        $link = '<span class="logseq-page-link">' + (Escape-Html $standalone.Groups[1].Value) + '</span>'
        $card = New-EmbedCard $standalone.Groups[2].Value $ctx
        return '<li class="bullet-item"><div class="bullet-content">' + $link + $card + '</div>' + $childrenHtml + '</li>'
    }

    $body = Convert-BlockText $content $ctx
    return '<li class="bullet-item"><div class="bullet-content">' + $body + '</div>' + $childrenHtml + '</li>'
}

# ---------- main ----------
New-Item -ItemType Directory -Force -Path $TempPages, $TempAssets | Out-Null

$pages = Get-ChildItem -LiteralPath $RealPages -Filter '*.md' | Sort-Object Name
if ($Namespace) {
    $pages = $pages | Where-Object { $_.BaseName -eq $Namespace -or $_.BaseName -like ($Namespace + '___*') }
} elseif ($Names.Count -gt 0) {
    $matched = @($pages | Where-Object { $Names -contains $_.BaseName })
    $matchedBases = @($matched | ForEach-Object { $_.BaseName })
    foreach ($n in $Names) {
        if ($matchedBases -notcontains $n) {
            $cand = Join-Path $TempPages ($n + '.md')
            if (Test-Path -LiteralPath $cand) {
                $matched += Get-Item -LiteralPath $cand
            }
        }
    }
    $pages = @($matched | Sort-Object Name)
} elseif ($NameFilter) {
    $pages = $pages | Where-Object { $_.Name -like $NameFilter }
}
if ($Namespace) {
    Write-Host ("Found {0} pages in namespace {1}" -f $pages.Count, $Namespace)
} elseif ($Names.Count -gt 0) {
    Write-Host ("Found {0} pages by exact names" -f $pages.Count)
} else {
    Write-Host ("Found {0} pages matching {1}" -f $pages.Count, $NameFilter)
}

# 安全规则：先把涉及的源文件复制到 temp，再对副本操作，原始 pages/ 绝不被修改
$toCopy = New-Object System.Collections.ArrayList
$copiedNames = @{}
$queue = New-Object System.Collections.Queue
foreach ($p in $pages) {
    [void]$toCopy.Add($p.FullName)
    $copiedNames[$p.Name] = $true
    $queue.Enqueue($p.FullName)
}
$guard = 0
while ($queue.Count -gt 0 -and $guard -lt 1000) {
    $guard++
    $srcPath = $queue.Dequeue()
    $content = Get-Content -LiteralPath $srcPath -Raw -Encoding UTF8
    foreach ($m in [regex]::Matches($content, '\{\{\s*embed\s*\[\[([^\]]+)\]\][ \t]*\}\}')) {
        $fileStem = ($m.Groups[1].Value -replace '/', '___')
        $mdName = $fileStem + '.md'
        if (-not $copiedNames.ContainsKey($mdName)) {
            $cand = Join-Path $RealPages $mdName
            if (Test-Path -LiteralPath $cand) {
                $copiedNames[$mdName] = $true
                [void]$toCopy.Add($cand)
                $queue.Enqueue($cand)
            }
        }
    }
    foreach ($m in [regex]::Matches($content, '!\[[^\]]*\]\(([^)]+)\)')) {
        $src = $m.Groups[1].Value
        if ($src -match '^https?://') { continue }
        $file = [System.IO.Path]::GetFileName(($src -replace '\\', '/'))
        $imgCand = Join-Path $RealAssets $file
        if (Test-Path -LiteralPath $imgCand) {
            Copy-Item -LiteralPath $imgCand -Destination (Join-Path $TempAssets $file) -Force
        }
    }
}
foreach ($src in $toCopy) {
    $dest = Join-Path $TempPages ([System.IO.Path]::GetFileName($src))
    if (-not (Test-Path -LiteralPath $dest) -or (Resolve-Path -LiteralPath $src).Path -ne (Resolve-Path -LiteralPath $dest).Path) {
        Copy-Item -LiteralPath $src -Destination $dest -Force
    }
}
$SourcePagesDir = $TempPages
$SourceAssetsDir = $TempAssets
Write-Host ("Temp prepared: {0} source files copied to {1}" -f $toCopy.Count, $TempPages)

$titleCounts = @{}
foreach ($p in $pages) {
    $t = ($p.BaseName -split '___')[-1]
    if ($titleCounts.ContainsKey($t)) { $titleCounts[$t]++ } else { $titleCounts[$t] = 1 }
}

$done = 0
foreach ($page in $pages) {
    $stem = $page.BaseName
    $parts = @($stem -split '___')
    $title = $parts[-1]
    $crumbs = @()
    if ($parts.Count -gt 1) { $crumbs = $parts[0..($parts.Count - 2)] }

    $ctx = @{
        GraphRoot       = $GraphRoot
        SourcePagesDir  = $SourcePagesDir
        SourceAssetsDir = $SourceAssetsDir
        AssetsOut       = $AssetsOut
        UuidIndex       = $uuidIndex
        Depth           = 0
        Footnotes       = $false
        HasTable        = $false
    }

    $lines = @(Get-Content -LiteralPath (Join-Path $SourcePagesDir $page.Name) -Encoding UTF8)
    $split = Split-Properties $lines
    $props = $split[0]
    $nodes = Build-Tree (Parse-Items $split[1])
    $bodyHtml = Render-Nodes $nodes $ctx 0

    $css = $baseCss
    $css = $css.Replace("`n    `n    @media print", "`n" + $titleBlock)
    if ($ctx.HasTable) {
        $css = $css.Replace("`n    `n    @media print", "`n" + $tableBlock)
    }
    if ($ctx.Footnotes) {
        $css = $css.Replace("`n    `n    @media print", "`n" + $footnoteBlock)
    }
    $crumbsHtml = (($crumbs | ForEach-Object { Escape-Html $_ }) -join ' <span>&gt;</span> ')
    $headerLeft = ($crumbs -join '__')
    if (-not $crumbsHtml) { $crumbsHtml = $title; $headerLeft = $title }
    $counter = 0
    $css = [regex]::Replace($css, 'content:\s*"[^"]*";', {
        param($mm)
        $script:counter++
        if ($script:counter -eq 1) { return 'content: "' + $headerLeft + '";' }
        if ($script:counter -eq 2) { return 'content: "' + $title + '";' }
        return $mm.Value
    })

    $propsRows = ''
    foreach ($k in $props.Keys) {
        $propsRows += '<tr><th>' + (Escape-Html $k) + '</th><td>' + (Escape-Html $props[$k]) + '</td></tr>'
    }
    $bodyHtml = [regex]::Replace($bodyHtml, '</li></ul>', "`n</li></ul>")
    $bodyHtml = $bodyHtml -replace '</li>', "`n</li>" -replace '</ul>', "`n</ul>"
    $bodyHtml = $bodyHtml -replace '<ul class="bullet-list', "`n<ul class=""bullet-list"
    $bodyHtml = $bodyHtml -replace '<li ', "`n<li "
    $bodyHtml = $bodyHtml.TrimStart("`n", "`r")

    $html = '<!DOCTYPE html>' + "`n" +
        '<html lang="zh-CN">' + "`n" +
        '<head>' + "`n" +
        '  <meta charset="UTF-8">' + "`n" +
        '  <title>' + (Escape-Html $title) + '</title>' + "`n" +
        '  <style>' + $css + '</style>' + "`n" +
        '</head>' + "`n" +
        '<body>' + "`n" +
        '  <div class="container">' + "`n" +
        '    <div class="title-wrapper">' + "`n" +
        '      <div class="breadcrumbs">' + $crumbsHtml + '</div>' + "`n" +
        '      <h1 class="page-title">' + (Escape-Html $title) + '</h1>' + "`n" +
        '      <div class="title-underline"></div>' + "`n" +
        '    </div>' + "`n" +
        '    <div class="page-properties"><h3>Page Properties</h3><table>' + $propsRows + '</table></div>' + "`n" +
        '    <div class="page-body">' + "`n" +
        '      ' + $bodyHtml + "`n" +
        '    </div>' + "`n" +
        '  </div>' + "`n" +
        '</body>' + "`n" +
        '</html>'

    $outName = ($stem -replace '___', '__')
    $outPath = Join-Path $OutDir ($outName + '.html')
    [System.IO.File]::WriteAllText($outPath, $html, (New-Object System.Text.UTF8Encoding $false))
    $done++
}
Write-Host ("Done: {0} pages converted to {1}" -f $done, $OutDir)

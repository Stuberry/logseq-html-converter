# md 源文件 vs 生成 HTML 的内容覆盖检查
# 用法: powershell -File check_md_html.ps1 -GraphRoot <图库> -Namespace <命名空间>
param(
    [Parameter(Mandatory = $true)][string]$GraphRoot,
    [Parameter(Mandatory = $true)][string]$Namespace
)
$ErrorActionPreference = 'Stop'
$pagesDir = Join-Path $GraphRoot 'pages'
$outDir = Join-Path $GraphRoot 'output/2HTML/output'

$global:Blocks = New-Object System.Collections.ArrayList

function Get-HtmlText($html) {
    $t = [regex]::Replace($html, '(?s)<style>.*?</style>', '')
    $t = [System.Net.WebUtility]::HtmlDecode([regex]::Replace($t, '(?s)<[^>]+>', ''))
    $t = [regex]::Replace($t, '\[\^\d+\]', '')
    $t = [regex]::Replace($t, '\[([^\]]*)\]\([^)]*\)', '$1')
    $t = $t -replace '`', ''
    return ([regex]::Replace($t, '\s', ''))
}

function Norm-MdText($b) {
    $b = $b -replace '^\s*-\s*', ''
    $b = $b -replace '(?m)^\s*#{1,6}\s*', ''
    $b = [regex]::Replace($b, '(?m)^\s*(?:LATER|TODO|DOING|NOW|DONE|WAITING|CANCELED|IN-PROGRESS)[ \t]*', '')
    $b = [regex]::Replace($b, '(?m)^\s*id::.*$', '')
    $b = [regex]::Replace($b, '(?m)^\s*id::\s*[0-9a-f-]+', '')
    $b = [regex]::Replace($b, '(?m)^\s*([^:]+?)::\s*(.*)$', '$2')
    $b = [regex]::Replace($b, '\{\{(?:cloze|c\d+)\s+(.+?)[ \t]*\}\}', '$1')
    $b = [regex]::Replace($b, '\{\{[^}]*\}\}', '')
    $b = [regex]::Replace($b, '\{\{[^}]*$', '')
    $b = [regex]::Replace($b, '\[([^\]]*)\]\(\(\([0-9a-f-]{8,}\)\)\)', '$1')
    $b = [regex]::Replace($b, '!\[[^\]]*\]\([^)]*\)', '')
    $b = [regex]::Replace($b, '\[([^\]]*)\]\([^)]*\)', '$1')
    $b = [regex]::Replace($b, '\(\([0-9a-f-]{8,}\)\)', '')
    for ($k = 0; $k -lt 3; $k++) { $b = [regex]::Replace($b, '\[\[([^\]]*)\[\[([^\]]+)\]\]([^\]]*)\]\]', '[[$1$2$3]]') }
    $b = [regex]::Replace($b, '\[\[([^\]]+)\]\]', '$1')
    $b = [regex]::Replace($b, '#([^\s#.,;:!?，。；：！？、]+)', '$1')
    $b = [regex]::Replace($b, '\[\^\d+\]', '')
    $b = $b -replace '\*\*', '' -replace '\*', '' -replace '==', '' -replace '`', ''
    $b = $b -replace '(?m)^\s*#{1,6}\s*', ''
    $b = [System.Net.WebUtility]::HtmlDecode($b)
    return ([regex]::Replace($b, '\s', ''))
}

function Add-BlockSegments($raw) {
    $segs = [regex]::Split($raw, '\(\([0-9a-f-]{8,}\)\)|\{\{embed[^}]*\}\}|\[[^\]]*\]\(\(\([0-9a-f-]{8,}\)\)\)')
    foreach ($seg in $segs) {
        $n = Norm-MdText $seg
        if ($n.Length -ge 5) { [void]$global:Blocks.Add($n) }
    }
}

function Get-MdBlocksNorm($mdPath) {
    $global:Blocks = New-Object System.Collections.ArrayList
    $lines = @(Get-Content -LiteralPath $mdPath -Encoding UTF8)
    $cur = $null
    $seenBullet = $false
    foreach ($line in $lines) {
        if ($line -match '^\s*- ') {
            $seenBullet = $true
            if ($null -ne $cur) { Add-BlockSegments $cur }
            $cur = $line
        }
        elseif ($line.Trim() -ne '' -and $seenBullet) {
            if ($null -eq $cur) { $cur = $line } else { $cur += "`n" + $line }
        }
    }
    if ($null -ne $cur) { Add-BlockSegments $cur }
    return $global:Blocks
}

function Test-BlockInHtml($n, $ht) {
    if ($ht.Contains($n)) { return $true }
    $head = $n.Substring(0, [Math]::Min(18, $n.Length))
    return $ht.Contains($head)
}

$srcs = Get-ChildItem -LiteralPath $pagesDir -Filter *.md |
    Where-Object { $_.BaseName -eq $Namespace -or $_.BaseName -like ($Namespace + '___*') }
$bad = New-Object System.Collections.ArrayList
$total = 0; $ok = 0
foreach ($s in $srcs) {
    $total++
    $name = (($s.BaseName -replace '___', '__')) + '.html'
    $htmlPath = Join-Path $outDir $name
    if (-not (Test-Path -LiteralPath $htmlPath)) {
        [void]$bad.Add([pscustomobject]@{ Page = $s.BaseName; Missing = 'HTML缺失' })
        continue
    }
    $html = Get-Content -LiteralPath $htmlPath -Raw -Encoding UTF8
    $ht = Get-HtmlText $html
    $blocks = Get-MdBlocksNorm $s.FullName
    $missing = @($blocks | Where-Object { -not (Test-BlockInHtml $_ $ht) })
    if ($missing.Count -gt 0) {
        $srcMtime = $s.LastWriteTime
        $outMtime = (Get-Item -LiteralPath $htmlPath).LastWriteTime
        $stale = if ($srcMtime -gt $outMtime) { 'STALE' } else { 'OK' }
        [void]$bad.Add([pscustomobject]@{
            Page    = $s.BaseName
            State   = $stale
            Missing = $missing.Count
            Total   = $blocks.Count
            Ex1     = $missing[0].Substring(0, [Math]::Min(60, $missing[0].Length))
        })
    }
    else { $ok++ }
}
Write-Output ("命名空间 {0}: 共 {1} 页，全覆盖 {2} 页，有缺 {3} 页" -f $Namespace, $total, $ok, $bad.Count)
$bad | Format-Table -Wrap -AutoSize

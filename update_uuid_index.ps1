# 生成/更新 UUID 引用索引（uuid_index.json）
# 移植自 logseq2html_scan.py 的 build_uuid_index 逻辑，保持输出结构一致：
#   {"index": {uuid: {content, page}}, "graph_mtime": <pages 最大 mtime 秒数>}
# 扫描图库下所有 .md（含 logseq/bak），解析 "- " 块与其 id:: 块属性。
# 用法：
#   powershell -ExecutionPolicy Bypass -File update_uuid_index.ps1 -GraphRoot "<图库根>" [-OutDir <输出目录>] [-Force]
param(
    [Parameter(Mandatory = $true)][string]$GraphRoot,
    [string]$OutDir = "",
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

function Get-GraphMtime([string]$graphRoot) {
    $max = 0.0
    $pagesDir = Join-Path $graphRoot 'pages'
    if (Test-Path -LiteralPath $pagesDir) {
        $epoch = [DateTime]'1970-01-01T00:00:00Z'
        Get-ChildItem -LiteralPath $pagesDir -Recurse -Filter '*.md' -File -ErrorAction SilentlyContinue | ForEach-Object {
            $t = ($_.LastWriteTime.ToUniversalTime() - $epoch).TotalSeconds
            if ($t -gt $max) { $max = $t }
        }
    }
    return $max
}

function Build-UuidIndex([string]$graphRoot) {
    $index = @{}
    $utf8 = [System.Text.Encoding]::UTF8
    $mdFiles = Get-ChildItem -LiteralPath $graphRoot -Recurse -Filter '*.md' -File -ErrorAction SilentlyContinue
    foreach ($md in $mdFiles) {
        $pageRel = $md.FullName.Substring($graphRoot.Length).TrimStart('\', '/') -replace '\\', '/'
        $pageRel = $pageRel -replace '\.md', ''
        $lines = [System.IO.File]::ReadAllLines($md.FullName, $utf8)
        $current = $null
        $blockId = $null
        foreach ($line in $lines) {
            $trimmed = $line.TrimEnd()
            $lt = $trimmed.TrimStart()
            if ($lt.StartsWith('- ')) {
                if ($blockId -and $null -ne $current) {
                    $index[$blockId] = @{ content = $current.content; page = $pageRel }
                }
                $current = @{ content = $lt.Substring(2); indent = $trimmed.Length - $lt.Length }
                $blockId = $null
            }
            elseif ($trimmed.Contains('id::')) {
                $m = [regex]::Match($trimmed, 'id::\s*([a-f0-9-]+)')
                if ($m.Success -and $null -ne $current) { $blockId = $m.Groups[1].Value }
            }
        }
        if ($blockId -and $null -ne $current) {
            $index[$blockId] = @{ content = $current.content; page = $pageRel }
        }
    }
    return $index
}

if (-not $OutDir) { $OutDir = Join-Path $GraphRoot 'output/2HTML/output' }
$cacheFile = Join-Path $OutDir 'uuid_index.json'

if (-not $Force -and (Test-Path -LiteralPath $cacheFile)) {
    $data = Get-Content -LiteralPath $cacheFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $count = @($data.index.PSObject.Properties).Count
    Write-Host ('从缓存加载了 {0} 个块引用' -f $count)
    if ((Get-GraphMtime $GraphRoot) -gt ([double]$data.graph_mtime + 1)) {
        Write-Host '图库已更新，建议重新更新索引（-Force 或 GUI 按钮）。'
    }
    exit 0
}

Write-Host '开始全库扫描...'
$index = Build-UuidIndex $GraphRoot
$payload = [ordered]@{
    index       = $index
    graph_mtime = Get-GraphMtime $GraphRoot
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $cacheFile) | Out-Null
$json = $payload | ConvertTo-Json -Depth 5
[System.IO.File]::WriteAllText($cacheFile, $json, (New-Object System.Text.UTF8Encoding $false))
Write-Host ('索引已更新：{0} 个块 -> {1}' -f @($index.Keys).Count, $cacheFile)

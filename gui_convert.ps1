# Logseq -> HTML (SuperMemo) headless batch runner, used by Logseq2HTML_GUI.ps1
# 输入用户拖入的 .md 页面，经 logseq2html.ps1 + supermemo_convert.ps1 转换，
# 输出到标准目录（output\2HTML\output 与 output\2HTML\supermemo）。
# 同名输出不覆盖：已存在时自动命名为 "名称 (1).html"、"名称 (2).html"……
# 源文件保护：先复制到图库同级工作副本 logseq2html_work，绝不直接修改 pages/。
param(
    [Parameter(Mandatory = $true)][string]$GraphRoot,
    [string[]]$Files = @(),
    [switch]$DoModern,
    [switch]$DoSupermemo,
    [string]$TempDir = "",
    [string]$ListFile = "",
    [string]$SourceDir = "",
    [string]$OutRoot = ""
)

$ErrorActionPreference = 'Stop'

function Write-Info([string]$m) {
    Write-Host $m
}

function Get-UniqueOutPath([string]$dir, [string]$baseName) {
    $cand = Join-Path $dir ($baseName + '.html')
    if (-not (Test-Path -LiteralPath $cand)) { return $cand }
    $n = 1
    while ($true) {
        $cand = Join-Path $dir ($baseName + " ($n).html")
        if (-not (Test-Path -LiteralPath $cand)) { return $cand }
        $n++
    }
}

try {
    $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $converter = Join-Path $scriptDir 'logseq2html.ps1'
    $supermemoScript = Join-Path $scriptDir 'supermemo_convert.ps1'
    $indexBuilder = Join-Path $scriptDir 'update_uuid_index.ps1'
    if (-not $OutRoot) { $OutRoot = Join-Path $GraphRoot 'output/2HTML' }
    $outRoot = $OutRoot
    $modernDir = Join-Path $outRoot 'output'
    $supermemoDir = Join-Path $outRoot 'supermemo'
    New-Item -ItemType Directory -Force -Path $modernDir, $supermemoDir | Out-Null
    if (-not $TempDir) { $TempDir = Join-Path (Split-Path $GraphRoot -Parent) 'logseq2html_work' }
    if (-not $SourceDir) { $SourceDir = Join-Path $GraphRoot 'pages' }
    $tempPages = Join-Path $TempDir 'pages'
    $tempAssets = Join-Path $TempDir 'assets'

    if (-not $DoModern -and -not $DoSupermemo) { throw '请至少选择现代版或 SuperMemo 版之一' }

    # macOS 启动脚本用 -ListFile 传入文件清单（每行一个绝对路径），避免 shell 转义问题
    if ($ListFile) {
        if (-not (Test-Path -LiteralPath $ListFile)) { throw ('列表文件不存在：' + $ListFile) }
        $fromList = @(Get-Content -LiteralPath $ListFile -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
        $Files = @($Files) + $fromList
    }

    $mdFiles = @()
    foreach ($f in $Files) {
        if (-not (Test-Path -LiteralPath $f)) { Write-Info ('跳过（文件不存在）：' + $f); continue }
        $item = Get-Item -LiteralPath $f
        if ($item.PSIsContainer) { Write-Info ('跳过（目录）：' + $f); continue }
        if ($item.Extension -ne '.md') { Write-Info ('跳过（非 .md）：' + $f); continue }
        $mdFiles += $item.FullName
    }
    $mdFiles = @($mdFiles | Sort-Object -Unique)
    if ($mdFiles.Count -eq 0) { throw '没有可转换的 .md 文件' }

    Write-Info ('待转换：{0} 个文件' -f $mdFiles.Count)

    # 1) 源文件保护：先把拖入的文件复制到工作副本，之后一切读取基于副本
    New-Item -ItemType Directory -Force -Path $tempPages, $tempAssets | Out-Null
    foreach ($f in $mdFiles) {
        $dest = Join-Path $tempPages ([System.IO.Path]::GetFileName($f))
        Copy-Item -LiteralPath $f -Destination $dest -Force
    }
    Write-Info ('工作副本已更新：' + $tempPages)

    # 2) 暂存目录（转换完成后清理）
    $staging = Join-Path $outRoot ('.gui_staging_' + [guid]::NewGuid().ToString('N'))
    $stagingModern = Join-Path $staging 'modern'
    $stagingSupermemo = Join-Path $staging 'supermemo'
    New-Item -ItemType Directory -Force -Path $stagingModern, $stagingSupermemo | Out-Null

    # 保留块嵌入索引，使 ((uuid)) 嵌入照常解析；缺失时自动生成，过期时提示
    $indexSrc = Join-Path $modernDir 'uuid_index.json'
    if (-not (Test-Path -LiteralPath $indexSrc)) {
        if (Test-Path -LiteralPath $indexBuilder) {
            Write-Info 'uuid_index.json 不存在，自动生成…'
            & $indexBuilder -GraphRoot $GraphRoot -OutDir $modernDir -Force
        } else {
            Write-Info 'WARNING: 找不到 update_uuid_index.ps1，块嵌入将保持未解析。'
        }
    } else {
        try {
            $idxData = Get-Content -LiteralPath $indexSrc -Raw -Encoding UTF8 | ConvertFrom-Json
            $cachedMtime = [double]$idxData.graph_mtime
            $epoch = [DateTime]'1970-01-01T00:00:00Z'
            $currentMax = 0.0
            $pagesDir = Join-Path $GraphRoot 'pages'
            if (Test-Path -LiteralPath $pagesDir) {
                Get-ChildItem -LiteralPath $pagesDir -Recurse -Filter '*.md' -File -ErrorAction SilentlyContinue | ForEach-Object {
                    $t = ($_.LastWriteTime.ToUniversalTime() - $epoch).TotalSeconds
                    if ($t -gt $currentMax) { $currentMax = $t }
                }
            }
            if ($currentMax -gt ($cachedMtime + 1)) {
                Write-Info 'WARNING: 图库有更新，uuid_index.json 可能过期；可在 GUI 点「更新 UUID 引用索引」刷新。'
            }
        } catch { }
        Copy-Item -LiteralPath $indexSrc -Destination (Join-Path $stagingModern 'uuid_index.json') -Force
    }

    $names = @($mdFiles | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_) })

    Write-Info ('[1/2] 现代版转换（中间产物）：{0} 个页面' -f $names.Count)
    $templateFile = Join-Path $outRoot 'template.html'
    if (-not (Test-Path -LiteralPath $templateFile)) { $templateFile = '' }
    & $converter -GraphRoot $GraphRoot -Names $names -OutDir $stagingModern -TempDir $TempDir -PagesDir $SourceDir -TemplateFile $templateFile
    $modernOut = @(Get-ChildItem -LiteralPath $stagingModern -Filter '*.html' | Sort-Object Name)
    Write-Info ('现代版中间产物：{0} 个' -f $modernOut.Count)

    if ($DoModern) {
        # 先合并图片资源，保持相对链接有效
        $stagingAssets = Join-Path $stagingModern 'assets'
        if (Test-Path -LiteralPath $stagingAssets) {
            $finalAssets = Join-Path $modernDir 'assets'
            New-Item -ItemType Directory -Force -Path $finalAssets | Out-Null
            foreach ($a in Get-ChildItem -LiteralPath $stagingAssets -File) {
                Copy-Item -LiteralPath $a.FullName -Destination (Join-Path $finalAssets $a.Name) -Force
            }
        }
        foreach ($f in $modernOut) {
            $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
            $target = Get-UniqueOutPath $modernDir $base
            Copy-Item -LiteralPath $f.FullName -Destination $target -Force
            Write-Info ('现代版输出：' + $target)
        }
    }

    if ($DoSupermemo) {
        Write-Info '[2/2] SuperMemo 转换'
        & $supermemoScript -InDir $stagingModern -OutDir $stagingSupermemo -NoExclude
        $supermemoOut = @(Get-ChildItem -LiteralPath $stagingSupermemo -Filter '*.html' | Sort-Object Name)
        foreach ($f in $supermemoOut) {
            $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
            $target = Get-UniqueOutPath $supermemoDir $base
            Copy-Item -LiteralPath $f.FullName -Destination $target -Force
            Write-Info ('SuperMemo 输出：' + $target)
        }
    }

    Write-Info ('GUI_CONVERT_OK: {0} 个页面 -> {1}' -f $names.Count, $outRoot)
}
catch {
    Write-Host ('GUI_CONVERT_ERROR: ' + $_.Exception.Message)
    Write-Host ($_.ScriptStackTrace)
    exit 1
}
finally {
    if (Test-Path -LiteralPath $staging) {
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    }
}

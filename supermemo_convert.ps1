# Convert the modern template HTML to SuperMemo (SuperMemo) compatible HTML.
# Rules: inline styles only (no <style>/class), no pseudo elements, no
# border-radius / max-width / flex / grid, native list markers (disc/circle),
# h2-h4 become styled divs, footnote markers become superscripts.
# Usage:
#   powershell -ExecutionPolicy Bypass -File supermemo_convert.ps1 -InDir "C:\...\output\2HTML\output" -OutDir "C:\...\output\2HTML\supermemo"
param(
    [Parameter(Mandatory = $true)][string]$InDir,
    [Parameter(Mandatory = $true)][string]$OutDir,
    [switch]$NoExclude
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$files = Get-ChildItem -LiteralPath $InDir -Filter "*.html" |
    Where-Object { $NoExclude -or $_.Name -notin @('template.html', 'preview_test.html', 'test.html', '横向知识体系.html', '横向知识体系1.html') }

foreach ($f in $files) {
    $html = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8

    # rule 1: drop all <style> blocks (incl. @page)
    $html = [regex]::Replace($html, '(?s)<style>.*?</style>', '')

    # body base style
    $html = $html -replace '<body>', '<body style="font-family: Arial, sans-serif; color: #111111; background-color: #ffffff; line-height: 1.6; margin: 0; padding: 0; font-size: 14px;">'

    # skeleton
    $html = $html -replace '<div class="container">', '<div style="margin: 0 auto; padding: 20px;">'
    $html = $html -replace '<div class="title-wrapper">', '<div style="margin-bottom: 24px; text-align: left;">'
    $html = $html -replace '<div class="breadcrumbs">', '<div style="font-size: 13px; color: #666666; margin-bottom: 8px;">'
    $html = $html -replace '<span>&gt;</span>', '<span style="margin: 0 4px;">&gt;</span>'
    $html = $html -replace '<h1 class="page-title">', '<h1 style="font-size: 28px; font-weight: bold; color: #000000; margin: 0 0 12px 0;">'
    $html = $html -replace '<div class="title-underline"></div>', '<div style="height: 2px; background-color: #000000; width: 100%;"></div>'
    $html = $html -replace '<div class="page-properties">', '<div style="background-color: #eef7ff; border: 1px solid #bce0ff; padding: 12px 16px; margin-bottom: 24px; font-size: 13px;">'
    $html = $html -replace '<h3>Page Properties</h3>', '<div style="margin: 0 0 8px 0; font-size: 14px; border-bottom: 1px dashed #bce0ff; padding-bottom: 4px; color: #0056b3;">Page Properties</div>'
    # 内容表格（logseq-table）-> 内联样式（先于通用 th/td 处理）
    $html = $html -replace '<table class="logseq-table">', '<table style="border-collapse: collapse; width: 100%; margin: 8px 0;">'
    $html = [regex]::Replace($html, '<table style="border-collapse: collapse; width: 100%; margin: 8px 0;">.*?</table>', {
        param($m)
        $seg = $m.Value
        $seg = $seg -replace '<th>', '<th style="border: 1px solid #cccccc; padding: 4px 8px; text-align: left; font-size: 13px; background-color: #f0f0f0; font-weight: bold;">'
        $seg = $seg -replace '<td>', '<td style="border: 1px solid #cccccc; padding: 4px 8px; text-align: left; font-size: 13px;">'
        return $seg
    })
    $html = $html -replace '<table>', '<table style="width: 100%; border-collapse: collapse;">'
    $html = $html -replace '<th>', '<th style="text-align: left; width: 120px; color: #555555; padding: 3px 0; vertical-align: top;">'
    $html = $html -replace '<td>', '<td style="padding: 3px 0; color: #111111;">'
    $html = $html -replace '<div class="page-body">', '<div>'

    # lists: depth-aware native markers; footnotes list gets its own fixed style
    $script:ulDepth = 0
    $html = [regex]::Replace($html, '<ul\b[^>]*>|</ul>', {
        param($mm)
        $tag = $mm.Value
        if ($tag -eq '</ul>') {
            if ($script:ulDepth -gt 0) { $script:ulDepth-- }
            return '</ul>'
        }
        $isFn = $tag -match 'footnotes-list'
        $script:ulDepth++
        if ($isFn) {
            return '<ul style="padding-left: 0; margin: 0; list-style-type: none; font-size: 12px; color: #666666; border-left: none;">'
        }
        # depth-aware native markers: 1=disc, 2=circle, 3+=square
        $marker = 'disc'
        if ($script:ulDepth -eq 2) { $marker = 'circle' }
        elseif ($script:ulDepth -gt 2) { $marker = 'square' }
        return '<ul style="padding-left: 20px; margin: 4px 0; border-left: 1px solid #e0e0e0; list-style-type: ' + $marker + ';">'
    })

    # list items
    $html = $html -replace '<li class="heading-item footnotes-heading">', '<li style="list-style-type: none; margin: 24px 0 8px 0; padding: 0;">'
    $html = $html -replace '<li class="heading-item">', '<li style="list-style-type: none; margin: 14px 0 8px 0; padding: 0;">'
    $html = $html -replace '<li class="bullet-item">', '<li style="margin-bottom: 6px;">'

    # headings h2/h3/h4 -> styled divs (rule 5)
    $html = $html -replace '<h2 class="section-title">', '<div style="background-color: #f0f0f0; border-left: 4px solid #333333; padding: 6px 12px; font-weight: bold; font-size: 18px;">'
    $html = $html -replace '<h3 class="section-title">', '<div style="background-color: #f0f0f0; border-left: 4px solid #333333; padding: 6px 12px; font-weight: bold; font-size: 16px;">'
    $html = $html -replace '<h4 class="section-title">', '<div style="background-color: #f0f0f0; border-left: 4px solid #333333; padding: 6px 12px; font-weight: bold; font-size: 14px;">'
    $html = $html -replace '<h5 class="section-title">', '<div style="background-color: #f0f0f0; border-left: 4px solid #333333; padding: 6px 12px; font-weight: bold; font-size: 12px;">'
    $html = $html -replace '<h6 class="section-title">', '<div style="background-color: #f0f0f0; border-left: 4px solid #333333; padding: 6px 12px; font-weight: bold; font-size: 11px;">'
    $html = $html -replace '<h2 class="footnotes-title">', '<div style="font-size: 13px; font-weight: bold; color: #666666; border-top: 1px solid #e0e0e0; padding-top: 10px; margin: 0 0 6px 0;">'
    $html = $html -replace '</h2>', '</div>'
    $html = $html -replace '</h3>', '</div>'
    $html = $html -replace '</h4>', '</div>'
    $html = $html -replace '</h5>', '</div>'
    $html = $html -replace '</h6>', '</div>'

    # content classes -> inline styles
    $html = $html -replace '<div class="bullet-content">', '<div>'
    $html = $html -replace '<div class="text-paragraph">', '<div style="margin: 8px 0 8px 18px;">'
    $html = $html -replace '<span class="logseq-highlight">', '<span style="background-color: #e0e0e0; border-bottom: 1.5px solid #333333; color: #000000; padding: 1px 3px; font-weight: bold;">'
    $html = $html -replace '<span class="logseq-page-link">', '<span style="color: #000000; text-decoration: underline;">'
    $html = $html -replace '<span class="logseq-tag">', '<span style="background-color: #f0f0f0; border: 1px solid #dddddd; padding: 1px 4px; font-size: 11px; color: #444444;">'
    $html = $html -replace '<div class="logseq-embed-resolved">', '<div style="border: 1px solid #e0e0e0; border-left: 4px solid #0056b3; background-color: #fcfdfe; padding: 12px 16px; margin: 8px 0;">'
    $html = $html -replace '<div class="embed-source-title">', '<div style="font-size: 13px; font-weight: bold; color: #333333; margin-bottom: 6px;">'
    $html = $html -replace '<div class="embed-resolved-text">', '<div style="color: #222222; margin-bottom: 6px;">'
    $html = $html -replace '<div class="embed-source-label">', '<div style="font-size: 11px; color: #666666; text-align: right; font-style: italic;">'

    # images: drop modern max-width style
    $html = [regex]::Replace($html, '<img([^>]*?)\sstyle="[^"]*"[^>]*>', {
        param($mm)
        $inner = $mm.Value
        $inner = [regex]::Replace($inner, '\sstyle="[^"]*"', '')
        return $inner
    })

    # footnote markers [^n] -> superscript (skip definitions [^n]:...)
    $html = [regex]::Replace($html, '\[\^(\d+)\](?!:)', '<span style="vertical-align: super; font-size: 11px;">[$1]</span>')

    # rule 1: drop remaining class attributes (all presentational)
    $html = [regex]::Replace($html, '\s+class="[^"]*"', '')

    $outPath = Join-Path $OutDir $f.Name
    [System.IO.File]::WriteAllText($outPath, $html, (New-Object System.Text.UTF8Encoding $false))
}
Write-Host ("SuperMemo conversion done: {0} files -> {1}" -f $files.Count, $OutDir)

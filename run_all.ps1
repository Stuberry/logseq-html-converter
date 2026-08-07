# 批量转换全部已处理的命名空间：民法 + 法律史 + 知产 + 宪法
# 工作副本输出到图库同级目录：logseq2html_work（不写入图库内部）
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$converter = Join-Path $root 'output\2HTML\logseq2html.ps1'

& powershell -ExecutionPolicy Bypass -File $converter -GraphRoot $root -Namespace '民法'
& powershell -ExecutionPolicy Bypass -File $converter -GraphRoot $root -Namespace '法律史'
& powershell -ExecutionPolicy Bypass -File $converter -GraphRoot $root -Namespace '知产'
& powershell -ExecutionPolicy Bypass -File $converter -GraphRoot $root -Namespace '宪法'

Write-Host "All conversions done. Temp working copies are in:"
Write-Host (Join-Path (Split-Path $root -Parent) 'logseq2html_work')

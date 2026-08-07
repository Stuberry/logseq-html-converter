#!/bin/bash
# Logseq → HTML（SuperMemo）转换器 —— macOS（Apple 芯片 / M 系列）启动脚本
#
# 用法：
#   1) 双击本文件（首次需在终端中允许运行）。
#   2) 弹出文件选择框后，可多选 .md 页面；
#      也可以直接把 .md 文件拖到本文件图标上（Finder 会把它们作为参数传入）。
#   3) 自动转换：现代版 -> output/2HTML/output，SuperMemo 版 -> output/2HTML/supermemo。
#      同名输出自动命名为 "名称 (1).html"，绝不覆盖旧文件。
#
# 运行环境：优先使用包内自带的 pwsh/ 运行时（无需安装）；
# 没有则使用系统 PowerShell 7（brew install --cask powershell）。
# 位置：请放在 <图库根>/output/2HTML/ 目录下（与 gui_convert.ps1 同级）。

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
GRAPH_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

if [ ! -d "$GRAPH_ROOT/pages" ]; then
  echo "找不到图库根目录：$GRAPH_ROOT"
  echo "请把本脚本放在 <图库根>/output/2HTML/ 目录下运行。"
  read -r -p "按回车键退出…"
  exit 1
fi

CONVERTER="$SCRIPT_DIR/gui_convert.ps1"
if [ ! -f "$CONVERTER" ]; then
  echo "找不到转换脚本：$CONVERTER"
  read -r -p "按回车键退出…"
  exit 1
fi

PWSH=""
if [ -x "$SCRIPT_DIR/pwsh/pwsh" ]; then
  PWSH="$SCRIPT_DIR/pwsh/pwsh"
  chmod +x "$PWSH" 2>/dev/null || true
fi
if [ -z "$PWSH" ]; then PWSH="$(command -v pwsh 2>/dev/null || true)"; fi
if [ -z "$PWSH" ] && [ -x /opt/homebrew/bin/pwsh ]; then PWSH="/opt/homebrew/bin/pwsh"; fi
if [ -z "$PWSH" ] && [ -x /usr/local/bin/pwsh ]; then PWSH="/usr/local/bin/pwsh"; fi
if [ -z "$PWSH" ]; then
  echo "未找到 PowerShell 7（pwsh）。请先安装："
  echo "  brew install --cask powershell"
  echo "（或使用「内置版」macOS 安装包，解压即用，无需安装）"
  read -r -p "按回车键退出…"
  exit 1
fi

FILES=("$@")

if [ "${#FILES[@]}" -eq 0 ]; then
  echo "请选择要转换的 .md 页面（可多选）……"
  CHOICES="$(osascript <<'OSA_PICK' 2>/dev/null || true
set f to choose file with prompt "选择 Logseq 页面（.md，可多选）" with multiple selections allowed
set out to ""
repeat with p in f
  set out to out & POSIX path of p & linefeed
end repeat
return out
OSA_PICK
)"
  if [ -z "$CHOICES" ]; then
    echo "未选择文件，已取消。"
    read -r -p "按回车键退出…"
    exit 0
  fi
  while IFS= read -r line; do
    [ -n "$line" ] && FILES+=("$line")
  done <<< "$CHOICES"
fi

VALID=()
for f in "${FILES[@]}"; do
  [ -f "$f" ] || continue
  case "${f##*.}" in
    md|markdown) VALID+=("$f") ;;
  esac
done

if [ "${#VALID[@]}" -eq 0 ]; then
  echo "没有可转换的 .md 文件。"
  read -r -p "按回车键退出…"
  exit 1
fi

LIST_FILE="$(mktemp /tmp/logseq2html.XXXXXX)"
: > "$LIST_FILE"
for f in "${VALID[@]}"; do
  printf '%s\n' "$f" >> "$LIST_FILE"
done

echo "图库根目录：$GRAPH_ROOT"
echo "待转换：${#VALID[@]} 个文件"
echo "----------------------------------------"

"$PWSH" -NoProfile -File "$CONVERTER" -GraphRoot "$GRAPH_ROOT" -ListFile "$LIST_FILE" -DoModern -DoSupermemo
RC=$?
rm -f "$LIST_FILE"

echo "----------------------------------------"
if [ "$RC" -eq 0 ]; then
  echo "转换完成。输出位置："
  echo "  现代版：$GRAPH_ROOT/output/2HTML/output"
  echo "  SuperMemo ：$GRAPH_ROOT/output/2HTML/supermemo"
else
  echo "转换失败，请查看上方错误信息。"
fi

APP_PATH="$SCRIPT_DIR/Logseq转换器.app"
if [ "$RC" -eq 0 ] && [ ! -d "$APP_PATH" ]; then
  echo ""
  read -r -p "是否生成可拖放 .md 文件的「Logseq转换器.app」？（y/N，直接回车跳过）" MAKE_APP
  if [ "$MAKE_APP" = "y" ] || [ "$MAKE_APP" = "Y" ]; then
    SRC="$(mktemp /tmp/logseq2html_droplet.XXXXXX)"
    cat > "$SRC" <<'OSA_DROPLET'
-- Logseq → HTML（SuperMemo）转换器 Droplet（macOS）
-- 把 .md 文件拖到本应用图标上即可批量转换。

on run
	display dialog "把 .md 页面拖到「Logseq转换器」图标上即可批量转换。" & return & return & "输出：output/2HTML/output（现代版）、output/2HTML/supermemo（SuperMemo 版）；同名文件自动加 (n)。" buttons {"好"} default button 1 with title "Logseq 转换器"
end run

on open droppedItems
	set mdFiles to {}
	repeat with f in droppedItems
		set p to POSIX path of f
		if p ends with ".md" or p ends with ".markdown" then set end of mdFiles to p
	end repeat
	if (count of mdFiles) is 0 then
		display dialog "没有找到 .md 文件。" buttons {"好"} default button 1 with title "Logseq 转换器"
		return
	end if
	set appBundle to POSIX path of (path to me)
	set scriptDir to do shell script "dirname " & quoted form of appBundle
	set graphRoot to do shell script "cd " & quoted form of (scriptDir & "/../..") & " && pwd"
	set listFile to (POSIX path of (path to temporary folder)) & "logseq2html_list.txt"
	do shell script "rm -f " & quoted form of listFile
	set fh to open for access listFile with write permission
	repeat with p in mdFiles
		write (p & linefeed) to fh as «class utf8»
	end repeat
	close access fh
	set bundled to quoted form of (scriptDir & "/pwsh/pwsh")
	set pwshBin to do shell script "if [ -x " & bundled & " ]; then chmod +x " & bundled & " 2>/dev/null; echo " & bundled & "; else command -v pwsh 2>/dev/null || /opt/homebrew/bin/pwsh 2>/dev/null || /usr/local/bin/pwsh 2>/dev/null || true; fi"
	if pwshBin is "" then
		display dialog "未找到 PowerShell 7（pwsh）。请先安装：brew install --cask powershell，或改用内置版 macOS 安装包。" buttons {"好"} default button 1 with title "Logseq 转换器"
		return
	end if
	set cmd to quoted form of pwshBin & " -NoProfile -File " & quoted form of (scriptDir & "/gui_convert.ps1") & " -GraphRoot " & quoted form of graphRoot & " -ListFile " & quoted form of listFile & " -DoModern -DoSupermemo"
	try
		set output to do shell script cmd
		display dialog "转换完成（" & (count of mdFiles) & " 个页面）。" & return & output buttons {"好"} default button 1 with title "Logseq 转换器"
	on error errMsg
		display dialog "转换出错：" & return & errMsg buttons {"好"} default button 1 with title "Logseq 转换器"
	end try
	do shell script "rm -f " & quoted form of listFile
end open
OSA_DROPLET
    osacompile -o "$APP_PATH" "$SRC" 2>/dev/null && echo "已生成：$APP_PATH" || echo "生成 Droplet 失败（请手动编译：osacompile -o ...）"
    rm -f "$SRC"
  fi
fi

read -r -p "按回车键退出…"
exit "$RC"

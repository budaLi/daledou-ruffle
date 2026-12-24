#!/bin/bash
# 渲染 HTML → PNG。用法: ./render.sh <input.html> <output.png> <height> [width] [scale]
IN="$1"; OUT="$2"; H="${3:-600}"; W="${4:-900}"; SC="${5:-2}"
DIR="C:/Users/1/Documents/ChatGPT/q充大乐斗安卓移植/promo/qq-bot"
"/c/Program Files/Google/Chrome/Application/chrome.exe" \
  --headless --disable-gpu --no-sandbox --hide-scrollbars \
  --force-device-scale-factor=$SC \
  --user-data-dir="$DIR/_ud" \
  --window-size=$W,$H \
  --screenshot="$DIR/$OUT" \
  "file:///C:/Users/1/Documents/ChatGPT/q充大乐斗安卓移植/promo/qq-bot/$IN" 2>&1 | tail -1
ls -la "$DIR/$OUT" 2>&1
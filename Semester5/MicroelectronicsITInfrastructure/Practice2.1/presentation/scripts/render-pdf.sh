#!/usr/bin/env bash
# Рендер презентации (HTML) в PDF: каждый слайд — страница 16:9 (960x540 pt).
# Работает с любым Chromium-браузером в headless-режиме:
# Helium (macOS) -> Google Chrome -> Chromium.
# Использование: bash scripts/render-pdf.sh [путь_к_html] [путь_к_pdf]
set -euo pipefail

cd "$(dirname "$0")/.."
HTML="${1:-../presentation.html}"
PDF="${2:-../presentation.pdf}"
HTML_ABS="$(cd "$(dirname "$HTML")" && pwd)/$(basename "$HTML")"

BROWSER=""
for candidate in \
  "/Applications/Helium.app/Contents/MacOS/Helium" \
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  "/Applications/Chromium.app/Contents/MacOS/Chromium" \
  "$(command -v google-chrome || true)" \
  "$(command -v chromium || true)" \
  "$(command -v chromium-browser || true)"; do
  if [ -n "$candidate" ] && [ -x "$candidate" ]; then
    BROWSER="$candidate"
    break
  fi
done

if [ -z "$BROWSER" ]; then
  echo "Не найден Chromium-браузер (Helium/Chrome/Chromium) для рендера PDF." >&2
  exit 1
fi

echo "Браузер: $BROWSER"
echo "HTML:    $HTML_ABS"
echo "PDF:     $PDF"

"$BROWSER" \
  --headless=new \
  --disable-gpu \
  --no-sandbox \
  --allow-file-access-from-files \
  --virtual-time-budget=10000 \
  --no-pdf-header-footer \
  --print-to-pdf="$PDF" \
  "file://$HTML_ABS" 2>/dev/null || \
"$BROWSER" \
  --headless \
  --disable-gpu \
  --no-sandbox \
  --allow-file-access-from-files \
  --virtual-time-budget=10000 \
  --no-pdf-header-footer \
  --print-to-pdf="$PDF" \
  "file://$HTML_ABS"

echo "Готово: $PDF"
ls -lh "$PDF"

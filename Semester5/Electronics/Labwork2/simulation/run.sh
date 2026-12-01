#!/bin/bash
# Пакетный запуск LTspice 26 для macOS. Требуется однажды открыть установленное приложение.
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
wine="/Applications/LTspice.app/Contents/SharedSupport/ltspice/bin/wine"
exe='C:\Program Files\ADI\LTspice\LTspice.exe'
run_dir=$(mktemp -d)
trap 'rm -rf "$run_dir"' EXIT
windows_dir=$(printf '%s' "$run_dir" | tr '/' '\\\\')

for scheme in "$src"/*.asc "$src"/equilibrium.cir; do
    file=$(basename "$scheme")
    cp "$scheme" "$run_dir/$file"
    "$wine" --bottle=ltspice --wait-children "$exe" -b "Z:$windows_dir\\$file"
    if ! grep -q 'Total elapsed time:' "$run_dir/${file%.*}.log"; then
        cat "$run_dir/${file%.*}.log" >&2
        exit 1
    fi
done

python3 "$src/export.py" "$run_dir" --out "${1:-$src/data}"

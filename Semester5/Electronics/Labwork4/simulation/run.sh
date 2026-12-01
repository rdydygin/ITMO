#!/bin/bash
# Пакетный запуск установленного LTspice 26 для macOS.
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
wine='/Applications/LTspice.app/Contents/SharedSupport/ltspice/bin/wine'
exe='C:\Program Files\ADI\LTspice\LTspice.exe'
run_dir=$(mktemp -d)
trap 'rm -rf "$run_dir"' EXIT
win_dir=$(printf '%s' "$run_dir" | tr '/' '\\\\')
out=${1:-"$src/data"}

for name in transfer output; do
    cp "$src/$name.asc" "$run_dir"
    "$wine" --bottle=ltspice --wait-children "$exe" -b "Z:$win_dir\\$name.asc"
    if ! grep -q 'Total elapsed time:' "$run_dir/$name.log"; then
        cat "$run_dir/$name.log" >&2
        exit 1
    fi
    python3 "$src/export.py" "$run_dir/$name.raw" "$run_dir/$name.csv"
    echo "$name: $(head -n 1 "$run_dir/$name.log")"
done

mkdir -p "$out"
cp "$run_dir"/{transfer,output}.csv "$out"

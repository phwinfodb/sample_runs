#!/usr/bin/env bash
set -euo pipefail

src_root="${1:-extracted_dts}"
dst_root="${2:-vendor_pairs}"

dump_dts() {
  local dts="$1"
  local out="$2"

  grep -oE 'compatible[[:space:]]*=[[:space:]]*[^;]+;' "$dts" \
    | grep -oE '"[^"]*,[^"]*"' \
    | tr -d '"' \
    | LC_ALL=C sort -u > "$out" || true
}

shopt -s nullglob
rom_dirs=("$src_root"/*/)
total="${#rom_dirs[@]}"
count=0

for rom_dir in "${rom_dirs[@]}"; do
  count=$((count + 1))
  rom=$(basename "$rom_dir")
  out_dir="$dst_root/$rom"
  mkdir -p "$out_dir"

  echo "[ $count / $total ] $rom"

  for dts in "$rom_dir"/*.dts; do
    name=$(basename "$dts")
    echo "$name"
    dump_dts "$dts" "$out_dir/$name.dump"
  done
done

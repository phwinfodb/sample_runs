#!/usr/bin/env bash
set -euo pipefail

dts_root="${1:-extracted_dts}"
out_root="${2:-vendor_pairs}"

[[ -d "$dts_root" ]] || { echo "DTS directory not found: $dts_root" >&2; exit 1; }
command -v grep >/dev/null 2>&1 || { echo "grep is required" >&2; exit 1; }

mkdir -p "$out_root"

shopt -s nullglob
for codename_dir in "$dts_root"/*; do
  [[ -d "$codename_dir" ]] || continue
  codename="$(basename "$codename_dir")"
  out_file="${out_root}/${codename}.txt"

  dts_files=( "$codename_dir"/*.dts )
  if (( ${#dts_files[@]} == 0 )); then
    : > "$out_file"
    printf '[empty] %s\n' "$codename"
    continue
  fi

  grep -h -oE '"[a-z0-9][a-z0-9-]*,[a-z0-9._-]+"' "${dts_files[@]}" 2>/dev/null \
    | tr -d '"' \
    | sort -u \
    > "${out_file}.tmp"
  mv "${out_file}.tmp" "$out_file"

  count="$(wc -l < "$out_file")"
  printf '[done] %s (%s)\n' "$codename" "$count"
done

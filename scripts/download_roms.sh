#!/usr/bin/env bash
set -euo pipefail

MAP_FILE="${1:-fastboot_global.json}"
OUT_ROOT="rom_download"

command -v jq >/dev/null 2>&1 || { echo "jq is required" >&2; exit 1; }
command -v wget >/dev/null 2>&1 || { echo "wget is required" >&2; exit 1; }
[[ -f "$MAP_FILE" ]] || { echo "Map file not found: $MAP_FILE" >&2; exit 1; }

mkdir -p "$OUT_ROOT"

strip_region_suffix() {
  local s="$1"
  local prev=""
  while [[ "$s" != "$prev" ]]; do
    prev="$s"
    s="${s%_(global|eea|in|ru|id|tw|jp|tr|kr|cn|lm|mx|cl)}"
  done
  printf '%s' "$s"
}

shopt -s extglob

while IFS=$'\t' read -r raw_codename url; do
  [[ -n "$raw_codename" && -n "$url" ]] || continue

  codename="$(strip_region_suffix "$raw_codename")"
  [[ -n "$codename" ]] || continue

  dest_dir="${OUT_ROOT}/${codename}"
  mkdir -p "$dest_dir"

  filename="${url##*/}"
  filename="${filename%%\?*}"
  [[ "$filename" == *.tgz ]] || filename="${codename}.tgz"
  dest_file="${dest_dir}/${filename}"

  if compgen -G "${dest_dir}/*.tgz" >/dev/null 2>&1; then
    skip=0
    for existing in "${dest_dir}"/*.tgz; do
      if [[ -s "$existing" ]]; then
        echo "[skip] ${codename}: ${existing}"
        skip=1
        break
      fi
    done
    ((skip)) && continue
  fi

  echo "[start] ${codename} (${raw_codename}) -> ${dest_file}"
  wget -c \
    --tries=5 \
    --waitretry=5 \
    --timeout=30 \
    --user-agent="Mozilla/5.0" \
    -O "$dest_file" \
    "$url" || echo "[fail] ${codename}: ${url}" >&2
done < <(jq -r 'to_entries[] | "\(.key)\t\(.value)"' "$MAP_FILE")

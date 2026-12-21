#!/usr/bin/env bash
set -euo pipefail

base_dir="${1:-rom_untar}"
extract_root="${2:-images_unpacked}"

[[ -d "$base_dir" ]] || { echo "Base directory not found: $base_dir" >&2; exit 1; }
command -v unpack_bootimg >/dev/null 2>&1 || { echo "unpack_bootimg is required" >&2; exit 1; }

DTBO_TOOL=""
if command -v mkdtboimg >/dev/null 2>&1; then
  DTBO_TOOL="mkdtboimg"
elif command -v mkdtboimg.py >/dev/null 2>&1; then
  DTBO_TOOL="mkdtboimg.py"
fi

mapfile -t img_files < <(find "$base_dir" -type f -name '*.img' | sort)

total="${#img_files[@]}"
idx=0
skipped=0
unpacked=0
errors=()

get_rel_label() {
  local img="$1"
  local rel="${img#"$base_dir"/}"
  local dir
  dir="$(dirname "$rel")"

  if [[ "$(basename "$dir")" == "images" ]]; then
    dir="$(dirname "$dir")"
  fi

  printf '%s' "$dir"
}

unpack_boot() {
  local img="$1"
  local out_dir="$2"
  local err_log="$out_dir/.err.log"

  mkdir -p "$out_dir"
  if unpack_bootimg --boot_img "$img" --out "$out_dir" >"$out_dir/.unpack.log" 2>"$err_log"; then
    rm -f "$err_log"
    return 0
  fi

  tail -n 1 "$err_log" 2>/dev/null || true
  return 1
}

unpack_dtbo() {
  local img="$1"
  local out_dir="$2"
  local err_log="$out_dir/.err.log"

  mkdir -p "$out_dir"
  if [[ -z "$DTBO_TOOL" ]]; then
    echo "mkdtboimg / mkdtboimg.py not found in PATH" >&2
    return 1
  fi

  if "$DTBO_TOOL" dump "$img" -b "${out_dir}/dtbo.dtb" >"$out_dir/.unpack.log" 2>"$err_log"; then
    rm -f "$err_log"
    return 0
  fi

  tail -n 1 "$err_log" 2>/dev/null || true
  return 1
}

for img in "${img_files[@]}"; do
  idx=$((idx + 1))
  fname="$(basename "$img")"
  stem="${fname%.img}"
  label="$(get_rel_label "$img")"
  out_dir="${extract_root}/${label}/${stem}"
  marker="${out_dir}/.extract_done"

  mode=""
  case "$fname" in
    *dtbo*.img)
      mode="dtbo"
      ;;
    *boot*.img|recovery.img)
      mode="boot"
      ;;
    *)
      skipped=$((skipped + 1))
      continue
      ;;
  esac

  if [[ -f "$marker" ]]; then
    printf '[ %d / %d ] [skip-done] %s/%s\n' "$idx" "$total" "$label" "$fname"
    skipped=$((skipped + 1))
    continue
  fi

  printf '[ %d / %d ] [%s] %s/%s -> %s/\n' "$idx" "$total" "$mode" "$label" "$fname" "$out_dir"

  ok=0
  err_msg=""
  if [[ "$mode" == "dtbo" ]]; then
    err_msg="$(unpack_dtbo "$img" "$out_dir")" && ok=1 || ok=0
  else
    err_msg="$(unpack_boot "$img" "$out_dir")" && ok=1 || ok=0
  fi

  if (( ok )); then
    : > "$marker"
    unpacked=$((unpacked + 1))
  else
    errors+=("${label}/${fname}${err_msg:+ ($err_msg)}")
  fi
done

printf '\nDone: %d unpacked, %d skipped, %d errors (total scanned: %d)\n' \
  "$unpacked" "$skipped" "${#errors[@]}" "$total"

if (( ${#errors[@]} > 0 )); then
  printf 'Errors (%d):\n' "${#errors[@]}"
  printf '  %s\n' "${errors[@]}"
fi

#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CARVER_PY="${SCRIPT_DIR}/carve_dtb.py"

extract_root="${1:-images_unpacked}"
dts_root="${2:-extracted_dts}"

[[ -d "$extract_root" ]] || { echo "Extract directory not found: $extract_root" >&2; exit 1; }
[[ -f "$CARVER_PY" ]] || { echo "carve_dtb.py not found: $CARVER_PY" >&2; exit 1; }
command -v dtc >/dev/null 2>&1 || { echo "dtc is required" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "python3 is required" >&2; exit 1; }

mapfile -t codename_dirs < <(find "$extract_root" -mindepth 1 -maxdepth 1 -type d | sort)

total="${#codename_dirs[@]}"
idx=0
errors=()

strip_region_suffix() {
  local s="$1"
  local prev=""
  while [[ "$s" != "$prev" ]]; do
    prev="$s"
    s="${s%_(global|eea|in|ru|id|tw|jp|tr|kr|cn|lm|mx|cl)}"
  done
  printf '%s' "$s"
}

carve_kernel_dtbs_to_dts() {
  local kernel_file="$1"
  local out_dir="$2"
  local tmp_dir="$3"

  [[ -f "$kernel_file" ]] || return 1

  python3 "$CARVER_PY" "$kernel_file" "$tmp_dir" || return 1

  local f ok=0
  shopt -s nullglob
  local carved=( "$tmp_dir"/kernel.dtb.* )
  shopt -u nullglob
  for f in "${carved[@]}"; do
    [[ -f "$f" ]] || continue
    local base
    base="$(basename "$f")"
    if dtc -I dtb -O dts -q "$f" >"${out_dir}/${base}.dts" 2>/dev/null; then
      ok=$((ok + 1))
    else
      rm -f "${out_dir}/${base}.dts"
    fi
  done
  return $(( ok > 0 ? 0 : 1 ))
}

decompile_blob() {
  local blob="$1"
  local out_dts="$2"
  if dtc -I dtb -O dts -q "$blob" >"$out_dts" 2>/dev/null; then
    return 0
  fi
  rm -f "$out_dts"
  return 1
}

process_codename() {
  local ext_dir="$1"
  local raw_codename codename
  raw_codename="$(basename "$ext_dir")"
  codename="$(strip_region_suffix "$raw_codename")"

  local out_dir="${dts_root}/${codename}"
  local marker="${out_dir}/.dts_done"
  local dtb_ok=0

  local has_inputs=0
  local d
  for d in "${ext_dir}"/*boot* "${ext_dir}"/recovery* "${ext_dir}"/*dtbo*; do
    [[ -d "$d" ]] && { has_inputs=1; break; }
  done
  (( has_inputs )) || { printf '[skip-empty] %s\n' "$raw_codename"; return 0; }

  if [[ -f "$marker" ]]; then
    printf '[skip-done] %s\n' "$codename"
    return 0
  fi

  mkdir -p "$out_dir"
  local tmp_carve
  tmp_carve="$(mktemp -d)"

  # 1. Decompile vendor/boot DTBs and carve kernel DTBs directly from images_unpacked
  local f saw_vendor_dtb=0 saw_kernel=0
  for d in "${ext_dir}"/*boot* "${ext_dir}"/recovery*; do
    [[ -d "$d" ]] || continue
    if (( ! saw_vendor_dtb )) && [[ -f "${d}/dtb" ]]; then
      decompile_blob "${d}/dtb" "${out_dir}/vendor.dtb.dts" && dtb_ok=$((dtb_ok + 1)) || true
      saw_vendor_dtb=1
    fi
    if (( ! saw_kernel )) && [[ -f "${d}/kernel" ]]; then
      carve_kernel_dtbs_to_dts "${d}/kernel" "$out_dir" "$tmp_carve" && dtb_ok=$((dtb_ok + 1)) || true
      saw_kernel=1
    fi
  done

  # 2. Decompile DTBO blobs directly from images_unpacked
  shopt -s nullglob
  local dtbo_blobs=( "${ext_dir}"/*dtbo*/dtbo.dtb* "${ext_dir}"/*dtbo*/*.dtb )
  shopt -u nullglob
  for f in "${dtbo_blobs[@]}"; do
    [[ -f "$f" ]] || continue
    local base
    base="$(basename "$f")"
    decompile_blob "$f" "${out_dir}/${base}.dts" && dtb_ok=$((dtb_ok + 1)) || true
  done

  rm -rf "$tmp_carve"

  if (( dtb_ok > 0 )); then
    : > "$marker"
    return 0
  fi

  rmdir "$out_dir" 2>/dev/null || true
  return 1
}

for ext_dir in "${codename_dirs[@]}"; do
  idx=$((idx + 1))
  raw_codename="$(basename "$ext_dir")"
  printf '[ %d / %d ] %s\n' "$idx" "$total" "$raw_codename"

  if ! process_codename "$ext_dir"; then
    errors+=("$raw_codename")
  fi
done

if (( ${#errors[@]} > 0 )); then
  printf 'Warnings/Errors (%d):\n' "${#errors[@]}"
  printf '  %s\n' "${errors[@]}"
else
  printf 'Done.\n'
fi

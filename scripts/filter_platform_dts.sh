#!/usr/bin/env bash
set -euo pipefail

src_root="${1:-extracted_dts}"
dst_root="${2:-platform_dts}"
allow_re="${ALLOW_RE:-qcom,(sm6150|sdmmagpie)}"
deny_re="${DENY_RE:-qcom,(qcs410|qcs610|sa6155|apq8016|msm8916|rumi|atp|idp|qrd|adp-|iot|sbc)}"

if [[ ! -d "$src_root" ]]; then
  printf 'error: directory not found: %s\n' "$src_root" >&2
  exit 1
fi

shopt -s nullglob
rom_dirs=("$src_root"/*/)
total="${#rom_dirs[@]}"
if (( total == 0 )); then
  printf 'no codename directories under %s\n' "$src_root" >&2
  exit 1
fi

extract_root_prop() {
  local dts="$1"
  local prop="$2"
  grep -m 1 -E "^[[:space:]]*${prop}[[:space:]]*=" "$dts" 2>/dev/null \
    | sed -E 's/^[[:space:]]*[^=]+=[[:space:]]*//; s/;[[:space:]]*$//; s/[[:space:]]+/ /g' \
    || true
}

rom_idx=0
for rom_dir in "${rom_dirs[@]}"; do
  rom_idx=$((rom_idx + 1))
  codename=$(basename "$rom_dir")
  out_dir="$dst_root/$codename"
  mkdir -p "$out_dir"

  manifest="$out_dir/manifest.tsv"
  keep_list="$out_dir/keep.list"
  review_list="$out_dir/review.list"
  : > "$manifest"
  : > "$keep_list"
  : > "$review_list"

  printf 'status\tfile\tmsm_id\tboard_id\tpmic_id\tmodel\tcompat\n' > "$manifest"
  printf '[ %d / %d ] %s\n' "$rom_idx" "$total" "$codename"

  dts_files=("$rom_dir"/*.dts)
  kept=0
  reviewed=0
  dropped=0

  for dts in "${dts_files[@]}"; do
    base=$(basename "$dts")

    msm_id=$(extract_root_prop "$dts" 'qcom,msm-id')
    [[ -z "$msm_id" ]] && msm_id=$(extract_root_prop "$dts" 'qcom,soc-id')
    board_id=$(extract_root_prop "$dts" 'qcom,board-id')
    pmic_id=$(extract_root_prop "$dts" 'qcom,pmic-id')
    model=$(extract_root_prop "$dts" 'model')
    compat=$(extract_root_prop "$dts" 'compatible')

    has_allow=0
    has_deny=0
    has_xiaomi=0
    grep -qE "$allow_re" "$dts" && has_allow=1
    grep -qE "$deny_re" "$dts" && has_deny=1
    grep -q 'xiaomi,' "$dts" && has_xiaomi=1

    if [[ "$base" == "vendor.dtb.dts" ]]; then
      status="BASE"
      printf '%s\n' "$base" >> "$keep_list"
      kept=$((kept + 1))
    elif (( has_allow && !has_deny )); then
      status="KEEP"
      printf '%s\n' "$base" >> "$keep_list"
      kept=$((kept + 1))
    elif (( has_xiaomi && !has_deny )) || { (( !has_allow && !has_deny )) && [[ -z "$msm_id$board_id$compat" ]]; }; then
      status="REVIEW"
      printf '%s\n' "$base" >> "$review_list"
      reviewed=$((reviewed + 1))
    else
      status="DROP"
      dropped=$((dropped + 1))
    fi

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$status" "$base" "${msm_id:--}" "${board_id:--}" "${pmic_id:--}" "${model:--}" "${compat:--}" \
      >> "$manifest"
  done

  printf '  BASE/KEEP=%d  REVIEW=%d  DROP=%d  -> %s\n' \
    "$kept" "$reviewed" "$dropped" "$manifest"
done

#!/usr/bin/env bash
set -euo pipefail

src="${1:-rom_untar}"
dst="${2:-extracted_table}"

if [[ ! -d "$src" ]]; then
  printf 'error: directory not found: %s\n' "$src" >&2
  exit 1
fi

shopt -s nullglob
rom_dirs=("$src"/*/)
total="${#rom_dirs[@]}"
if (( total == 0 )); then
  printf 'no codename directories under %s\n' "$src" >&2
  exit 1
fi

read_be32_hex() {
  local file="$1" offset="$2"
  local hex
  hex=$(od -An -tx1 -j"$offset" -N4 "$file" | tr -d ' \n')
  printf '0x%s' "$hex"
}

read_be32_dec() {
  local file="$1" offset="$2"
  local hex
  hex=$(od -An -tx1 -j"$offset" -N4 "$file" | tr -d ' \n')
  printf '%u' "0x$hex"
}

idx=0
for rom_dir in "${rom_dirs[@]}"; do
  idx=$((idx + 1))
  codename=$(basename "$rom_dir")
  printf '[ %d / %d ] %s\n' "$idx" "$total" "$codename"

  dtbo=""
  for cand in "$rom_dir/images/dtbo.img" "$rom_dir/dtbo.img"; do
    if [[ -f "$cand" ]]; then
      dtbo="$cand"
      break
    fi
  done

  if [[ -z "$dtbo" ]]; then
    printf '  -> no dtbo.img found\n'
    continue
  fi

  magic=$(read_be32_hex "$dtbo" 0)
  if [[ "$magic" != "0xd7b7ab1e" ]]; then
    printf '  -> invalid DTBO header: %s\n' "$dtbo"
    continue
  fi

  entry_size=$(read_be32_dec "$dtbo" 12)
  entry_count=$(read_be32_dec "$dtbo" 16)
  entries_offset=$(read_be32_dec "$dtbo" 20)

  out_dir="$dst/$codename"
  mkdir -p "$out_dir"
  out_file="$out_dir/dtbo_table.tsv"

  printf 'index\tid\trev\tcustom0\tcustom1\tcustom2\tcustom3\tdt_offset\tdt_size\n' > "$out_file"

  for ((i = 0; i < entry_count; i++)); do
    off=$((entries_offset + i * entry_size))
    dt_size=$(read_be32_dec "$dtbo" "$off")
    dt_offset=$(read_be32_dec "$dtbo" $((off + 4)))
    dt_id=$(read_be32_hex "$dtbo" $((off + 8)))
    rev=$(read_be32_hex "$dtbo" $((off + 12)))
    c0=$(read_be32_hex "$dtbo" $((off + 16)))
    c1=$(read_be32_hex "$dtbo" $((off + 20)))
    c2=$(read_be32_hex "$dtbo" $((off + 24)))
    c3=$(read_be32_hex "$dtbo" $((off + 28)))

    printf '%d\t%s\t%s\t%s\t%s\t%s\t%s\t%u\t%u\n' \
      "$i" "$dt_id" "$rev" "$c0" "$c1" "$c2" "$c3" "$dt_offset" "$dt_size" >> "$out_file"
  done

  printf '  -> %s (%d entries)\n' "$out_file" "$entry_count"
done

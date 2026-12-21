#!/usr/bin/env bash
set -euo pipefail

SRC_ROOT="${1:-rom_download}"
DST_ROOT="${2:-rom_untar}"

command -v tar >/dev/null 2>&1 || { echo "tar is required" >&2; exit 1; }
[[ -d "$SRC_ROOT" ]] || { echo "Source directory not found: $SRC_ROOT" >&2; exit 1; }

mkdir -p "$DST_ROOT"

# Patterns matched against the tar entry path (e.g. .../images/boot.img)
# Override via env: INCLUDE_PATTERNS='*/images/boot.img */images/dtbo.img'
INCLUDE_PATTERNS="${INCLUDE_PATTERNS:-
  */images/boot*.img
  */images/init_boot*.img
  */images/vendor_boot*.img
  */images/vendor_kernel_boot*.img
  */images/recovery*.img
  */images/dtbo*.img
  */images/dtb*.img
  */images/vendor_dtb*.img
  */images/odm_dtb*.img
  */images/dt*.img
  */images/ramdisk*.img
  */images/kernel*.img
}"

# Build tar --wildcards include args
TAR_INCLUDES=()
for pat in $INCLUDE_PATTERNS; do
  TAR_INCLUDES+=( "$pat" )
done

shopt -s nullglob

for codename_dir in "$SRC_ROOT"/*; do
  [[ -d "$codename_dir" ]] || continue
  codename="$(basename "$codename_dir")"

  archives=( "$codename_dir"/*.tgz "$codename_dir"/*.tar.gz )
  (( ${#archives[@]} > 0 )) || continue

  dest_dir="${DST_ROOT}/${codename}"
  marker="${dest_dir}/.untar_done"

  if [[ -f "$marker" ]]; then
    printf '[skip] %s: already extracted\n' "$codename"
    continue
  fi

  mkdir -p "$dest_dir"
  tmp_dir="$(mktemp -d "${DST_ROOT}/.${codename}.XXXXXX")"

  ok=1
  extracted_any=0
  for archive in "${archives[@]}"; do
    [[ -s "$archive" ]] || { printf '[warn] %s: empty archive %s\n' "$codename" "$archive" >&2; ok=0; continue; }
    printf '[start] %s: %s -> %s (filtered)\n' "$codename" "$(basename "$archive")" "$dest_dir"

    # --occurrence is NOT used so all matching variants (e.g. boot_a/boot_b) are pulled;
    # --wildcards lets tar skip super.img / system.img / vendor.img on the fly.
    if tar -xzvf "$archive" -C "$tmp_dir" --wildcards --no-anchored "${TAR_INCLUDES[@]}" 2>"${tmp_dir}/.tar.err" \
      | while IFS= read -r entry; do
          [[ "$entry" == */ ]] || printf '  [extract] %s: %s\n' "$codename" "$entry"
        done; then
      extracted_any=1
    else
      # GNU tar exits non-zero if a pattern matches nothing in some versions; check if anything landed
      if find "$tmp_dir" -type f ! -name '.tar.err' | grep -q .; then
        extracted_any=1
      else
        printf '[fail] %s: no matching images or tar error in %s\n' "$codename" "$archive" >&2
        tail -n 3 "${tmp_dir}/.tar.err" >&2 || true
        ok=0
      fi
    fi
    rm -f "${tmp_dir}/.tar.err"
  done

  if (( ok && extracted_any )); then
    # Flatten <wrapper>/images/<file>.img -> rom_untar/<codename>/images/<file>.img
    # (or <wrapper>/<file>.img -> rom_untar/<codename>/<file>.img)
    entries=( "$tmp_dir"/* )
    if (( ${#entries[@]} == 1 )) && [[ -d "${entries[0]}" ]]; then
      shopt -s dotglob
      mv "${entries[0]}"/* "$dest_dir"/
      shopt -u dotglob
      rmdir "${entries[0]}"
    else
      shopt -s dotglob
      mv "$tmp_dir"/* "$dest_dir"/
      shopt -u dotglob
    fi
    rmdir "$tmp_dir"
    : > "$marker"
    printf '[done] %s\n' "$codename"
  else
    rm -rf "$tmp_dir"
    rmdir "$dest_dir" 2>/dev/null || true
  fi
done

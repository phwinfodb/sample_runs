#!/usr/bin/env bash
set -Eeuo pipefail

MAP_FILE="${1:-fastboot_global.json}"
OUT_ROOT="${OUT_ROOT:-rom_download}"
MAX_ATTEMPTS="${DOWNLOAD_MAX_ATTEMPTS:-3}"
HEARTBEAT_SECONDS="${DOWNLOAD_HEARTBEAT_SECONDS:-30}"

command -v jq >/dev/null 2>&1 || { echo "jq is required" >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }
command -v gzip >/dev/null 2>&1 || { echo "gzip is required" >&2; exit 1; }
[[ -f "$MAP_FILE" ]] || { echo "Map file not found: $MAP_FILE" >&2; exit 1; }

mkdir -p "$OUT_ROOT"

strip_region_suffix() {
  local s="$1" prev=""
  while [[ "$s" != "$prev" ]]; do
    prev="$s"
    s="${s%_(global|eea|in|ru|id|tw|jp|tr|kr|cn|lm|mx|cl)}"
  done
  printf '%s' "$s"
}

format_bytes() {
  awk -v n="${1:-0}" 'BEGIN {
    split("B KiB MiB GiB TiB", u, " ");
    i=1;
    while (n >= 1024 && i < 5) { n /= 1024; i++ }
    printf "%.2f %s", n, u[i]
  }'
}

# Best-effort HEAD lookup. Some CDNs omit Content-Length or reject HEAD;
# progress still reports bytes and speed when total size is unknown.
remote_size() {
  local url="$1" headers size
  headers="$(curl --silent --show-error --location --head \
    --connect-timeout 20 --max-time 60 "$url" 2>/dev/null || true)"
  size="$(printf '%s\n' "$headers" |
    awk 'tolower($1) == "content-length:" {gsub("\r","",$2); n=$2} END {if (n ~ /^[0-9]+$/) print n}')"
  printf '%s' "${size:-0}"
}

download_with_heartbeat() {
  local codename="$1" url="$2" tmp_file="$3" expected="$4"
  local pid status started last_bytes current delta rate elapsed pct eta remaining

  rm -f "$tmp_file"
  started=$SECONDS
  last_bytes=0

  curl --fail --location --silent --show-error \
    --retry 2 --retry-all-errors --retry-connrefused \
    --retry-delay 5 --retry-max-time 900 \
    --connect-timeout 30 \
    --speed-limit 1024 --speed-time 300 \
    --output "$tmp_file" "$url" &
  pid=$!

  while kill -0 "$pid" 2>/dev/null; do
    sleep "$HEARTBEAT_SECONDS"
    if kill -0 "$pid" 2>/dev/null; then
      current=0
      [[ -f "$tmp_file" ]] && current="$(stat -c%s "$tmp_file")"
      elapsed=$((SECONDS - started))
      delta=$((current - last_bytes))
      rate=0
      (( HEARTBEAT_SECONDS > 0 )) && rate=$((delta / HEARTBEAT_SECONDS))

      if (( expected > 0 )); then
        pct="$(awk -v n="$current" -v t="$expected" 'BEGIN {printf "%.1f", (n/t)*100}')"
        if (( rate > 0 && current < expected )); then
          remaining=$(((expected - current) / rate))
          eta="${remaining}s"
        else
          eta="calculating"
        fi
        printf '[progress] %s | %s / %s | %s%% | %s/s | ETA %s | elapsed %ss\n' \
          "$codename" "$(format_bytes "$current")" "$(format_bytes "$expected")" \
          "$pct" "$(format_bytes "$rate")" "$eta" "$elapsed"
      else
        printf '[progress] %s | %s downloaded | %s/s | elapsed %ss | total size unavailable\n' \
          "$codename" "$(format_bytes "$current")" "$(format_bytes "$rate")" "$elapsed"
      fi
      last_bytes="$current"
    fi
  done

  status=0
  wait "$pid" || status=$?
  return "$status"
}

failed=0
total=0
succeeded=0

while IFS=$'\t' read -r raw_codename url; do
  [[ -n "$raw_codename" && -n "$url" ]] || continue
  ((total += 1))

  codename="$(strip_region_suffix "$raw_codename")"
  if [[ -z "$codename" ]]; then
    echo "[error] Empty codename for $raw_codename" >&2
    failed=1
    continue
  fi

  dest_dir="${OUT_ROOT}/${codename}"
  mkdir -p "$dest_dir"

  filename="${url##*/}"
  filename="${filename%%\?*}"
  [[ "$filename" == *.tgz ]] || filename="${codename}.tgz"
  dest_file="${dest_dir}/${filename}"
  tmp_file="${dest_file}.download"

  # Reuse only complete, validated archives already present in this same run.
  if [[ -s "$dest_file" ]] && gzip -t "$dest_file" 2>/dev/null; then
    echo "[skip] ${codename}: validated archive already present ($(format_bytes "$(stat -c%s "$dest_file")"))"
    ((succeeded += 1))
    continue
  fi
  rm -f "$dest_file" "$tmp_file"

  echo "[download] ${codename}: probing remote size"
  expected="$(remote_size "$url")"
  if (( expected > 0 )); then
    echo "[download] ${codename}: expected size $(format_bytes "$expected"); heartbeat every ${HEARTBEAT_SECONDS}s"
  else
    echo "[download] ${codename}: remote size unavailable; heartbeat every ${HEARTBEAT_SECONDS}s"
  fi

  success=0
  attempt=1
  while (( attempt <= MAX_ATTEMPTS )); do
    if (( attempt > 1 )); then
      echo "[retry] ${codename}: attempt ${attempt}/${MAX_ATTEMPTS} (restarting this download)"
    fi

    if download_with_heartbeat "$codename" "$url" "$tmp_file" "$expected"; then
      if gzip -t "$tmp_file" 2>/dev/null; then
        mv -f "$tmp_file" "$dest_file"
        echo "[done] ${codename}: $(format_bytes "$(stat -c%s "$dest_file")"); gzip validation passed"
        success=1
        ((succeeded += 1))
        break
      else
        echo "[warn] ${codename}: downloaded file failed gzip validation" >&2
      fi
    else
      status=$?
      echo "[warn] ${codename}: curl failed with exit ${status}" >&2
    fi

    rm -f "$tmp_file"
    ((attempt += 1))
    if (( attempt <= MAX_ATTEMPTS )); then sleep 10; fi
  done

  if (( success == 0 )); then
    echo "[fail] ${codename}: failed after ${MAX_ATTEMPTS} attempts" >&2
    failed=1
  fi
done < <(jq -r 'to_entries[] | "\(.key)\t\(.value)"' "$MAP_FILE")

echo "[summary] ${succeeded}/${total} ROM archives downloaded and validated"
if (( failed != 0 )); then
  echo "[error] One or more ROM downloads failed." >&2
  exit 1
fi

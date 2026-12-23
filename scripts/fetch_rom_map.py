#!/usr/bin/env python3
"""Fetch a codename -> latest ROM URL map from XiaomiFirmwareUpdater's tracker."""

import argparse
import datetime
import json
import sys
import urllib.request
import yaml

FEED_URL = (
    "https://raw.githubusercontent.com/XiaomiFirmwareUpdater/"
    "miui-updates-tracker/master/data/latest.yml"
)


def fetch_feed(url: str) -> list[dict]:
  with urllib.request.urlopen(url, timeout=30) as resp:
    data = yaml.safe_load(resp.read().decode("utf-8"))
  return [item for item in (data or []) if isinstance(item, dict)]


def normalize_date(value) -> str:
  if isinstance(value, (datetime.date, datetime.datetime)):
    return value.isoformat()
  return str(value or "")


def build_rom_map(
    entries: list[dict],
    method: str = "Recovery",
    region: str = "",
    branch: str = "",
) -> dict[str, str]:
  want_method = method.strip().lower()
  want_region = region.strip().lower()
  want_branch = branch.strip().lower()

  latest_by_codename: dict[str, tuple[str, str]] = {}

  for item in entries:
    item_method = str(item.get("method") or item.get("type") or "").strip().lower()
    if want_method and item_method != want_method:
      continue

    item_branch = str(item.get("branch") or "").strip().lower()
    if want_branch and want_branch != item_branch:
      continue

    item_name = str(item.get("name") or "").strip().lower()
    if want_region and want_region not in item_name:
      continue

    codename = str(item.get("codename") or "").strip()
    link = str(item.get("link") or "").strip()
    if not codename or not link:
      continue

    date = normalize_date(item.get("date"))
    prev = latest_by_codename.get(codename)
    if prev is None or date >= prev[0]:
      latest_by_codename[codename] = (date, link)

  return {
      codename: link for codename, (_, link) in sorted(latest_by_codename.items())
  }


def main() -> int:
  parser = argparse.ArgumentParser(
      description="Output JSON mapping codename -> latest ROM URL."
  )
  parser.add_argument(
      "-t",
      "--method",
      "--type",
      dest="method",
      default="Recovery",
      help="ROM method: Recovery or Fastboot (default: Recovery)",
  )
  parser.add_argument(
      "-r",
      "--region",
      default="",
      help="Case-insensitive match against entry name (e.g. Global, China, EEA, India)",
  )
  parser.add_argument(
      "-b",
      "--branch",
      default="",
      help="Exact case-insensitive branch match (e.g. Stable, Weekly)",
  )
  parser.add_argument(
      "--url",
      default=FEED_URL,
      help="Override tracker YAML feed URL",
  )
  args = parser.parse_args()

  entries = fetch_feed(args.url)
  rom_map = build_rom_map(
      entries,
      method=args.method,
      region=args.region,
      branch=args.branch,
  )
  json.dump(rom_map, sys.stdout, indent=2)
  sys.stdout.write("\n")
  return 0


if __name__ == "__main__":
  raise SystemExit(main())

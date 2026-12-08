#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Samogon
#
# External 12-hour exchange-rate fetcher invoked by launchd.
# Runs strictly one-shot outbound HTTPS (TLS 1.2+), compacts to ~2 KB JSON,
# atomically replaces the cache, and exits (0 MB resident RAM, 0 open ports).
set -eu

DEST_DIR="$HOME/Library/Application Support/Samogon"
DEST="$DEST_DIR/exchange-rates.json"

mkdir -p "$DEST_DIR"
chmod 700 "$DEST_DIR"

TMP_RAW="$(mktemp "$DEST_DIR/exchange-rates.raw.XXXXXX")"
TMP_OUT="$(mktemp "$DEST_DIR/exchange-rates.tmp.XXXXXX")"

cleanup() {
    rm -f "$TMP_RAW" "$TMP_OUT"
}
trap cleanup EXIT INT TERM HUP

fetch_url() {
    /usr/bin/curl \
        --silent \
        --show-error \
        --fail \
        --proto '=https' \
        --tlsv1.2 \
        --max-time 10 \
        --max-filesize 65536 \
        "$1" \
        -o "$TMP_RAW" >/dev/null 2>&1
}

if ! fetch_url "https://open.er-api.com/v6/latest/USD"; then
    if ! fetch_url "https://api.frankfurter.dev/v1/latest?base=USD"; then
        # Offline or upstream unreachable: keep any existing cache intact.
        exit 0
    fi
fi

/usr/bin/python3 - "$TMP_RAW" "$TMP_OUT" <<'PY'
import json
import math
import sys
import time

raw_path, out_path = sys.argv[1], sys.argv[2]
with open(raw_path, "r", encoding="utf-8") as f:
    data = json.load(f)

raw_rates = data.get("rates")
if not isinstance(raw_rates, dict):
    sys.exit(1)

base = str(data.get("base") or data.get("base_code") or "USD").upper()
rates = {}
for k, v in raw_rates.items():
    code = str(k).upper()
    if len(code) == 3 and code.isascii() and code.isalpha():
        try:
            val = float(v)
        except (TypeError, ValueError):
            continue
        if math.isfinite(val) and val > 0:
            rates[code] = val

if base not in rates:
    rates[base] = 1.0

if len(rates) < 2:
    sys.exit(1)

updated_at = data.get("time_last_update_unix")
if not isinstance(updated_at, (int, float)):
    updated_at = int(time.time())

date_str = data.get("date")
if not isinstance(date_str, str) or len(date_str) != 10:
    date_str = time.strftime("%Y-%m-%d", time.gmtime(updated_at))

compact = {
    "base": base,
    "date": date_str,
    "updatedAt": int(updated_at),
    "rates": dict(sorted(rates.items())),
}

with open(out_path, "w", encoding="utf-8") as f:
    json.dump(compact, f, separators=(",", ":"))
PY

chmod 600 "$TMP_OUT"
mv -f "$TMP_OUT" "$DEST"

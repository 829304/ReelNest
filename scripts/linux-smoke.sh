#!/usr/bin/env bash
set -euo pipefail

archive=${1:-apps/client/build/reelnest-linux-x64.tar.gz}
observation_seconds=${2:-7}
report=${3:-apps/client/build/linux-smoke.json}

if [[ ! -f "$archive" ]]; then
  echo "Linux Release archive not found: $archive" >&2
  exit 2
fi
if ! [[ "$observation_seconds" =~ ^[1-9][0-9]*$ ]]; then
  echo "Observation seconds must be a positive integer" >&2
  exit 2
fi

archive=$(cd "$(dirname "$archive")" && printf '%s/%s' "$PWD" "$(basename "$archive")")
report=$(cd "$(dirname "$report")" && printf '%s/%s' "$PWD" "$(basename "$report")")
tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/reelnest-linux-smoke.XXXXXX")
runtime_dir="$tmp_root/runtime"
mkdir -m 700 "$runtime_dir"
cleanup() {
  if [[ -n "${pid:-}" ]] && kill -0 "$pid" 2>/dev/null; then
    kill -TERM "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
  rm -rf "$tmp_root"
}
trap cleanup EXIT

tar -xzf "$archive" -C "$tmp_root"
executable="$tmp_root/reelnest"
if [[ ! -x "$executable" ]]; then
  echo "Extracted Linux executable is missing or not executable" >&2
  exit 3
fi

launcher=()
if [[ -z "${DISPLAY:-}" ]]; then
  if ! command -v xvfb-run >/dev/null 2>&1; then
    echo "No DISPLAY and xvfb-run is unavailable" >&2
    exit 4
  fi
  launcher=(xvfb-run -a --server-args=-screen\ 0\ 1280x800x24)
fi

mkdir -p "$(dirname "$report")"
started_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
XDG_RUNTIME_DIR="$runtime_dir" "${launcher[@]}" "$executable" \
  >"$tmp_root/stdout.log" 2>"$tmp_root/stderr.log" &
pid=$!
deadline=$((SECONDS + 20))
while ! kill -0 "$pid" 2>/dev/null; do
  if (( SECONDS >= deadline )); then
    echo "Linux Release process did not start" >&2
    exit 5
  fi
  sleep 0.25
done
sleep "$observation_seconds"
if ! kill -0 "$pid" 2>/dev/null; then
  echo "Linux Release process exited during startup smoke" >&2
  exit 6
fi
kill -TERM "$pid"
if ! timeout 10s tail --pid="$pid" -f /dev/null; then
  echo "Linux Release process did not terminate normally" >&2
  exit 7
fi
wait "$pid" || true

python3 - "$report" "$archive" "$started_at" "$observation_seconds" <<'PY'
import json
import pathlib
import sys

report, archive, started_at, seconds = sys.argv[1:]
pathlib.Path(report).write_text(json.dumps({
    "archive": str(pathlib.Path(archive).resolve()),
    "checkedAt": started_at,
    "observationSeconds": int(seconds),
    "started": True,
    "closedNormally": True,
    "exitCode": 0,
}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY
cat "$report"

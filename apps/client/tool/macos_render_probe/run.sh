#!/bin/bash
set -eu
: "${PROBE_DIR:?Set PROBE_DIR to the output of build.sh}"
app="$PROBE_DIR/build/macos/Build/Products/Release/RenderProbe.app"
[[ -f "$PROBE_DIR/.render-probe" ]] && [[ -x "$app/Contents/MacOS/RenderProbe" ]] || exit 2
export PROBE_ROUNDS="${PROBE_ROUNDS:-3}"
[[ "$PROBE_ROUNDS" =~ ^([1-9]|[1-9][0-9])$ ]] || exit 2
case "${PROBE_CACHE:-off}" in
  off) ;;
  verify)
    [[ "$(cat "$PROBE_DIR/.engine")" == a85e30c61f7e317a151edc4451686511a595c353 ]] || exit 2
    exec "$app/Contents/MacOS/RenderProbe" -ApplePersistenceIgnoreState YES ;;
  guard|observe|model)
    [[ "$(cat "$PROBE_DIR/.engine")" == 692136cb6582dbfc5af3fb33c2515a069f2f66d0 ]] ||
      { echo 'Review the engine ABI before enabling cache instrumentation.' >&2; exit 2; }
    if [[ "$PROBE_CACHE" == model ]]; then
      exec "$app/Contents/MacOS/RenderProbe" -ApplePersistenceIgnoreState YES
    fi ;;
  *) exit 2 ;;
esac
logs=$(mktemp -d "$PROBE_DIR/run.XXXXXX")
echo "Logs: $logs"
for mode in ${MODES:-flutter texture decode video}; do
  case "$mode" in flutter|texture|decode|video) ;; *) exit 2 ;; esac
  for resize in ${SIZES:-fixed burst}; do
    case "$resize" in fixed|burst|aspect|alternate) ;; *) exit 2 ;; esac
    log="$logs/$mode-$resize.log"
    rc=0
    PROBE_MODE="$mode" PROBE_RESIZE="$resize" "$app/Contents/MacOS/RenderProbe" \
      -ApplePersistenceIgnoreState YES >"$log" 2>&1 || rc=$?
    echo "$mode $resize rc=$rc mismatches=$(grep -c '^PROBE mismatch' "$log") rounds=$(grep -c '^PROBE done=' "$log")"
    if [[ $rc != 0 ]] || ! grep -q '^PROBE passed' "$log" ||
       [[ $(grep -c '^PROBE done=' "$log") != "$PROBE_ROUNDS" ]] ||
       grep -q 'Impeller validation:' "$log"; then
      tail -8 "$log"
      exit 1
    fi
  done
done

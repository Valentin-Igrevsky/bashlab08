#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/image.env"
TARGET_URL=${TARGET_URL:-http://127.0.0.1:8080}
PHASE=${PHASE:?Set PHASE=before or after}
[[ "$PHASE" == before || "$PHASE" == after ]]
REPORT_DIR="$SCRIPT_DIR/reports/$PHASE"
mkdir -p "$REPORT_DIR"
set +e
docker run --rm --network host --user "$(id -u):$(id -g)" \
  -e HOME=/tmp -v "$REPORT_DIR:/zap/wrk:rw" "$ZAP_IMAGE" \
  zap-baseline.py -t "$TARGET_URL" -r zap-report.html -J zap-report.json -x zap-report.xml -I \
  -z "-silent" \
  2>&1 | tee "$REPORT_DIR/scan.log"
status=${PIPESTATUS[0]}
set -e
printf '%s\n' "$status" > "$REPORT_DIR/exit-code.txt"
(( status == 0 || status == 2 )) || exit "$status"
test -s "$REPORT_DIR/zap-report.json"
"$SCRIPT_DIR/../venv/bin/python" "$SCRIPT_DIR/convert_reports.py" "$REPORT_DIR/zap-report.json"

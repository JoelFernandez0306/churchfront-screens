#!/bin/zsh
# Runs the app's development self-tests against a throwaway library, then prints what failed.
# Usage: Tools/dev/run_selftests.sh [SUITE ...]   (default: BUGFIX, the main regression suite). LIMIT=<seconds> stops a suite that runs longer (300).
# Each suite opens a debug copy of the app with every screen's output off, writes a JSON report and quits.
set -e
cd "${0:A:h}/../.."
swift build
BIN=$(swift build --show-bin-path)/CueScreens
WORK=$(mktemp -d -t screens-selftests)
suites=(${@:-BUGFIX})
fail=0
# A stand-in Planning Center for the import checks; the app's debug build talks to it instead of the real one.
python3 Tools/dev/pco_mock.py >"$WORK/pco.log" 2>&1 &
mock=$!
trap 'kill $mock 2>/dev/null' EXIT
export CUESCREENS_PCO_BASE=http://127.0.0.1:57190 CUESCREENS_PCO_TOKEN=test:test
for s in $suites; do
  lib="$WORK/$s-library"; out="$WORK/$s.json"; mkdir -p "$lib"
  env CUESCREENS_LIBRARY="$lib" "CUESCREENS_${s}TEST=$out" "$BIN" >"$WORK/$s.log" 2>&1 &
  pid=$!
  for i in {1..${LIMIT:-300}}; do kill -0 $pid 2>/dev/null || break; sleep 1; done
  if kill -0 $pid 2>/dev/null; then kill $pid; echo "$s: still running after ${LIMIT:-300} s, stopped"; fail=1; continue; fi
  if [[ ! -f "$out" ]]; then
    # The app quit before it could report, so its last output is what says why.
    wait $pid && code=0 || code=$?
    echo "$s: no report, exit code $code (log: $WORK/$s.log). Its last lines:"; tail -n 60 "$WORK/$s.log"
    fail=1; continue
  fi
  python3 - "$s" "$out" "$WORK/$s.log" <<'PY' || fail=1
import json, sys
name, path = sys.argv[1], sys.argv[2]
r = json.load(open(path))
checks = {k: v for k, v in r.items() if isinstance(v, bool)}
failed = r.get("failed") or [k for k, v in checks.items() if v is False]
print(f"{name}: {len(checks) - len(failed)} of {len(checks)} passed" + (f"; failed: {', '.join(failed)}" if failed else ""))
# What a failed check printed about itself: lines that start with its group, such as "adjust.".
groups = tuple({k.split(".")[0] for k in failed if "." in k})
if groups:
    print("".join(l[:2000] + ("\n" if len(l) > 2000 else "") for l in open(sys.argv[3], errors="replace") if l.startswith(groups)), end="")
sys.exit(1 if failed else 0)
PY
done
echo "Reports and logs: $WORK"
exit $fail

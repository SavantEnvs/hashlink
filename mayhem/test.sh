#!/usr/bin/env bash
#
# mayhem/test.sh — HashLink known-answer tests, run on the VM build.sh built with upstream's normal flags.
# Upstream's own tests (other/tests/*.hx) need the Haxe compiler, which is not in the image, so the
# Haxe programs in mayhem/tests/*.hx are committed together with their compiled bytecode (*.hl,
# haxe 4.3.6 -hl) and the expected stdout (*.out). Each test runs `hl <prog>.hl` and diffs stdout.
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

HL="$SRC/mayhem/out/test/hl"
[ -x "$HL" ] || { echo "missing $HL — mayhem/build.sh did not build the test VM" >&2; emit_ctrf hl-golden 0 1; exit 1; }
T="$SRC/mayhem/tests"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
passed=0; failed=0
for hl in "$T"/*.hl; do
  name=$(basename "$hl" .hl)
  if "$HL" "$hl" > "$tmp/$name.out" 2>&1 && diff -u "$T/$name.out" "$tmp/$name.out"; then
    echo "PASS $name"; passed=$((passed+1))
  else
    echo "FAIL $name"; failed=$((failed+1))
  fi
done
# the bytecode reader must reject a file with a bad magic, with its own message and exit code 1
printf 'HLX\x05\x00\x00' > "$tmp/bad.hl"
"$HL" "$tmp/bad.hl" > "$tmp/bad.out" 2>&1; rc=$?
if [ "$rc" -eq 1 ] && grep -qx 'Invalid HL bytecode header' "$tmp/bad.out"; then
  echo "PASS bad_header"; passed=$((passed+1))
else
  echo "FAIL bad_header (rc=$rc)"; cat "$tmp/bad.out"; failed=$((failed+1))
fi
emit_ctrf hl-golden "$passed" "$failed" 0

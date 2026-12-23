#!/usr/bin/env bash
# Tests for spex/scripts/spex-compliance-gate.sh (spec 065) and for the verify
# command that uses it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
GATE="$REPO_ROOT/spex/scripts/spex-compliance-gate.sh"
RECORD="$REPO_ROOT/spex/scripts/spex-verify-record.sh"
VERIFY_MD="$REPO_ROOT/spex/extensions/spex-gates/commands/speckit.spex-gates.verify.md"

# Isolate from the developer's git config (global ignores, signing, hooks)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset SPEX_COMPLIANCE_STRICT

PASS=0
FAIL=0
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }
assert_eq() { # description expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (expected '$2', got '$3')"; fi
}
assert_has() { # description text needle
  case "$2" in *"$3"*) pass "$1" ;; *) fail "$1 (missing: $3, got: $2)" ;; esac
}
assert_lacks() { # description text needle
  case "$2" in *"$3"*) fail "$1 (unwanted: $3)" ;; *) pass "$1" ;; esac
}

git init -q "$WORK/repo"
cd "$WORK/repo" || exit 1
git config user.email test@example.com
git config user.name "Test User"
mkdir -p src specs/x specs/y
echo 'echo hi' > src/app.sh
git add src
git commit -q -m initial

spec() { cat > specs/x/spec.md; }
result() { cat > specs/x/COMPLIANCE.md; }
default_spec() {
  spec <<'SPEC'
# Feature

- **FR-001**: The app MUST start.
- **FR-002**: The app MUST stop.
- **FR-003**: The app MUST log. See FR-001.
SPEC
}
good_result() {
  result <<'RESULT'
# Compliance: x

FR-001: The app starts
  Status: IMPLEMENTED
  Evidence: src/app.sh:1

FR-002: The app stops
  Status: IMPLEMENTED
  Evidence: src/app.sh:2

FR-003: The app logs
  Status: IMPLEMENTED
  Evidence: src/app.sh:3
RESULT
}
gate() { # [args]: sets RC, OUT (stdout) and ERR (stderr)
  RC=0
  OUT=$(sh "$GATE" "$@" 2>"$WORK/err") || RC=$?
  ERR=$(cat "$WORK/err")
}
expect() { # description exit first-line-of-stdout; runs the gate on specs/x
  gate specs/x
  assert_eq "$1: exit $2" "$2" "$RC"
  assert_eq "$1: output" "$3" "$(printf '%s\n' "$OUT" | sed -n 1p)"
}
edit() { # sed expression on the result
  sed "$1" specs/x/COMPLIANCE.md > "$WORK/edited" && cp "$WORK/edited" specs/x/COMPLIANCE.md
}
record_file() { sh "$RECORD" path; }
recorded() { if [ -f "$(record_file)" ]; then echo yes; else echo no; fi; }

echo "=== Usage ==="
gate
assert_eq "no argument: exit 2" 2 "$RC"
gate specs/none
assert_eq "missing directory: exit 2" 2 "$RC"
gate specs/y
assert_eq "no spec.md: exit 2" 2 "$RC"
gate --bogus specs/x
assert_eq "unknown option: exit 2" 2 "$RC"

echo "=== A complete result passes ==="
default_spec
good_result
expect "all implemented" 0 "COMPLIANCE_PASS total=3 implemented=3"
assert_eq "no warnings" "" "$ERR"
gate "$WORK/repo/specs/x/"
assert_eq "absolute path with a slash at the end" 0 "$RC"

echo "=== Failure mode: invented status ==="
for status in "IMPLEMENTED (known limitation)" "PARTIAL" "COMPLIANT" "implemented" "IMPLEMENTED | MISSING" ""; do
  good_result
  edit "4s/Status:.*/Status: $status/"
  expect "status '$status'" 1 "COMPLIANCE_FAIL missing=0 invalid=1 unmapped=0"
  assert_has "status '$status': names the requirement" "$ERR" "FR-001"
done

echo "=== Failure mode: dropped row ==="
good_result
edit '/^FR-002/,/Evidence/d'
expect "dropped row" 1 "COMPLIANCE_FAIL missing=0 invalid=0 unmapped=1"
assert_has "names the requirement" "$ERR" "FR-002"
result < /dev/null
expect "empty result" 1 "COMPLIANCE_FAIL missing=0 invalid=0 unmapped=3"

echo "=== A row without a requirement ==="
good_result
printf '\nFR-009: Invented\n  Status: IMPLEMENTED\n' >> specs/x/COMPLIANCE.md
expect "unknown requirement" 1 "COMPLIANCE_FAIL missing=0 invalid=0 unmapped=1"
assert_has "names the row" "$ERR" "FR-009"
good_result
edit '1a\
Status: IMPLEMENTED'
expect "status before the first row" 1 "COMPLIANCE_FAIL missing=0 invalid=0 unmapped=1"
assert_has "names the line" "$ERR" "line 2"

echo "=== Failure mode: totals that contradict the rows ==="
good_result
edit '8s/IMPLEMENTED/MISSING/'
cat >> specs/x/COMPLIANCE.md <<'RESULT'

SPEC_COMPLIANCE_RESULT:
  total: 3
  implemented: 3
  missing: 0
  gate: PASS
RESULT
expect "MISSING with gate: PASS" 1 "COMPLIANCE_FAIL missing=1 invalid=0 unmapped=0"
assert_has "names the requirement" "$ERR" "FR-002"
edit 's/MISSING/IMPLEMENTED/; s/gate: PASS/gate: FAIL/'
expect "gate: FAIL does not count either" 0 "COMPLIANCE_PASS total=3 implemented=3"

echo "=== Rows that contradict themselves ==="
good_result
printf '\nFR-001: Again\n  Status: IMPLEMENTED\n' >> specs/x/COMPLIANCE.md
expect "two rows for one requirement" 1 "COMPLIANCE_FAIL missing=0 invalid=1 unmapped=0"
good_result
edit '4a\
  Status: MISSING'
expect "two statuses in a row" 1 "COMPLIANCE_FAIL missing=0 invalid=1 unmapped=0"
good_result
edit '4d'
expect "no status in a row" 1 "COMPLIANCE_FAIL missing=0 invalid=1 unmapped=0"

echo "=== All failures at once ==="
result <<'RESULT'
FR-001: x
  Status: MISSING
FR-002: x
  Status: DONE
FR-007: x
  Status: IMPLEMENTED
RESULT
expect "every kind is counted" 1 "COMPLIANCE_FAIL missing=1 invalid=1 unmapped=2"

echo "=== Other ways to write a row ==="
result <<'RESULT'
### FR-001: The app starts
**Status:** IMPLEMENTED
- **FR-002**: The app stops
  - **Status**: **IMPLEMENTED**
1. **FR-003: The app logs**
   - Status: `IMPLEMENTED`
RESULT
expect "headings, lists and bold" 0 "COMPLIANCE_PASS total=3 implemented=3"
good_result
for file in specs/x/COMPLIANCE.md specs/x/spec.md; do
  awk '{ printf "%s\r\n", $0 }' "$file" > "$WORK/crlf" && cp "$WORK/crlf" "$file"
done
expect "Windows line endings" 0 "COMPLIANCE_PASS total=3 implemented=3"
default_spec
good_result
edit 's/Evidence: .*/&, also needed by FR-002: see there/'
expect "an ID inside the evidence is no row" 0 "COMPLIANCE_PASS total=3 implemented=3"

echo "=== Requirements of the spec ==="
spec <<'SPEC'
<!--
- **FR-100**: from the template
-->
Text that mentions `<!--` and FR-200.
- FR-201 is only mentioned here.
- **FR-001**: Live.
- **FR-002**: Old. **SUPERSEDED by FR-004**
- **FR-003**: Dropped, and
  written on two lines. **RETIRED**
- **FR-004**: New. Items marked `**RETIRED**` stay.
- **FR-004a** (added later): Live.
- **NFR-001**: Fast.
- **FR-S1**: With a letter.
- **FR-005**: Has a list:
  - a part **RETIRED**
````markdown
```
- **FR-101**: in a nested example
```
- **FR-102**: in an example
````
SPEC
rows() { for id in "$@"; do printf '%s: x\n  Status: IMPLEMENTED\n' "$id"; done; }
rows FR-001 FR-004 FR-004a NFR-001 FR-S1 FR-005 | result
expect "only live requirements need a row" 0 "COMPLIANCE_PASS total=6 implemented=6"
{ rows FR-001 FR-004 FR-004a NFR-001 FR-S1 FR-005; printf 'FR-002: x\n  Status: MISSING\n'; } | result
expect "a superseded requirement cannot be missing" 0 "COMPLIANCE_PASS total=6 implemented=6"
edit 's/MISSING/PARTIAL/'
expect "but an unknown status fails there too" 1 "COMPLIANCE_FAIL missing=0 invalid=1 unmapped=0"
while IFS= read -r line; do
  printf -- '- **FR-001**: a\n%s\n- **FR-900**: last\n' "$line" | spec
  rows FR-001 FR-900 | result
  expect "not dropped: $line" 1 "COMPLIANCE_FAIL missing=0 invalid=0 unmapped=1"
done <<'LINES'
- **FR-002 [US1]**: b
- **FR-AUTH-001**: b
- **FR-003A**: b
- **FR-1.2**: b
- [ ] **FR-005**: b
- **FR-006 Title**: b
- **FR-007.** b
- __FR-008__: b
FR-009: b
| FR-010 | b |
LINES
while IFS= read -r line; do
  printf -- '- **FR-001**: a\n%s\n- **FR-900**: last\n' "$line" | spec
  rows FR-001 | result
  expect "hides nothing: $line" 1 "COMPLIANCE_FAIL missing=0 invalid=0 unmapped=1"
done <<'LINES'
```foo``` is inline code
Text with `<!--` in code
<!-- a whole comment -->
LINES
printf -- '- **FR-001**: a <!-- note\n- **FR-100**: old\n-->\n- **FR-002**: b **RETIRED** (2026-12-01)\n- **FR-003**: c\n\n  More. **SUPERSEDED by FR-004**\n- **FR-004**: d\n' | spec
rows FR-001 FR-004 | result
expect "late comments and markers" 0 "COMPLIANCE_PASS total=2 implemented=2"
{ rows FR-001; echo '<!--'; rows FR-004; echo '-->'; } | result
expect "a row in a comment does not count" 1 "COMPLIANCE_FAIL missing=0 invalid=0 unmapped=1"
unfound=""
for file in "$REPO_ROOT"/specs/*/spec.md; do
  mkdir -p "$WORK/all"
  cp "$file" "$WORK/all/spec.md"
  : > "$WORK/all/COMPLIANCE.md"
  # Every requirement without a row is counted, so an empty result gives the number
  got=$(sh "$GATE" "$WORK/all" 2>/dev/null | sed -n 's/.*unmapped=//p')
  want=$(sed -n 's/^ *- \*\*\(N*FR-[A-Z]*[0-9][0-9]*[a-z]*\)\*\*.*/\1/p' "$file" | sort -u | wc -l | tr -d ' ')
  [ "${got:-0}" = "$want" ] || unfound="$unfound $(basename "$(dirname "$file")"):${got:-0}/$want"
done
assert_eq "finds the requirements in every spec of this repository" "" "$unfound"

echo "=== No result ==="
default_spec
rm -f specs/x/COMPLIANCE.md
expect "no result" 0 "COMPLIANCE_SKIP"
assert_has "it warns" "$ERR" "WARNING"
SPEX_COMPLIANCE_STRICT=1 expect "no result, strict" 1 "COMPLIANCE_STRICT_FAIL"

echo "=== No numbered requirements ==="
spec <<'SPEC'
# Feature
The app MUST start.
SPEC
result <<'RESULT'
Starts:
  Status: IMPLEMENTED
Stops:
  Status: IMPLEMENTED
RESULT
expect "valid statuses" 0 "COMPLIANCE_PASS total=2 implemented=2"
assert_has "it warns" "$ERR" "WARNING"
SPEX_COMPLIANCE_STRICT=1 expect "strict" 1 "COMPLIANCE_STRICT_FAIL"
edit '2s/IMPLEMENTED/MISSING/; 4s/IMPLEMENTED/PARTIAL/'
expect "the statuses still count" 1 "COMPLIANCE_FAIL missing=1 invalid=1 unmapped=0"
printf 'FR-001: x\n  Status: IMPLEMENTED\nFR-002: x\n' | result
expect "a row with an ID needs a status" 1 "COMPLIANCE_FAIL missing=0 invalid=1 unmapped=0"
echo "nothing" | result
expect "no status at all is no result" 0 "COMPLIANCE_SKIP"

echo "=== The record ==="
default_spec
good_result
sh "$RECORD" clear >/dev/null
gate specs/x
assert_eq "without --record nothing is recorded" no "$(recorded)"
sh "$RECORD" begin >/dev/null
touch specs/x/COMPLIANCE.md
gate --record specs/x
assert_eq "a pass is recorded: exit 0" 0 "$RC"
assert_eq "a pass is recorded" yes "$(recorded)"
assert_has "and reported" "$OUT" "VERIFY_RECORDED"
assert_eq "for the feature" specs/x "$(jq -r .feature "$(record_file)")"
edit '4s/IMPLEMENTED/MISSING/'
cp specs/x/spec.md specs/y/spec.md
cp specs/x/COMPLIANCE.md specs/y/COMPLIANCE.md
gate specs/y
assert_eq "a failure of another feature: exit 1" 1 "$RC"
assert_eq "it keeps the record" yes "$(recorded)"
gate specs/x
assert_eq "a failure removes the record" no "$(recorded)"
make_record() { # a recorded pass for specs/x
  good_result
  sh "$RECORD" begin >/dev/null
  touch specs/x/COMPLIANCE.md
  gate --record specs/x
  [ "$(recorded)" = yes ] || fail "setup: no record"
}
make_record
rm -f specs/x/COMPLIANCE.md
gate specs/x
assert_eq "no result removes the record" no "$(recorded)"
make_record
rm -f specs/x/COMPLIANCE.md
SPEX_COMPLIANCE_STRICT=1 gate specs/x
assert_eq "so does a strict failure" no "$(recorded)"
make_record
edit '4s/IMPLEMENTED/MISSING/'
echo 'echo other' > src/app.sh
gate specs/x
git checkout -q src/app.sh
assert_eq "a failure on other code removes it too" no "$(recorded)"

echo "=== Failure mode: a record without a verdict ==="
gate --record specs/x
assert_eq "failing result: exit 1" 1 "$RC"
assert_eq "failing result: no record" no "$(recorded)"
rm -f specs/x/COMPLIANCE.md
gate --record specs/x
assert_eq "no result: passes" 0 "$RC"
assert_eq "no result: no record" no "$(recorded)"
good_result
touch -t 202001010000 specs/x/COMPLIANCE.md
sh "$RECORD" begin >/dev/null
gate --record specs/x
assert_eq "old result: counts as none" COMPLIANCE_SKIP "$OUT"
assert_eq "old result: no record" no "$(recorded)"
SPEX_COMPLIANCE_STRICT=1 gate --record specs/x
assert_eq "old result, strict: exit 1" 1 "$RC"
edit '4s/IMPLEMENTED/MISSING/'
touch -t 202001010000 specs/x/COMPLIANCE.md
gate --record specs/x
assert_eq "old result with a failure: exit 1" 1 "$RC"

echo "=== A pass that cannot be recorded ==="
good_result
sh "$RECORD" begin >/dev/null
echo 'echo changed' > src/app.sh
touch specs/x/COMPLIANCE.md
gate --record specs/x
assert_eq "code changed: exit 3" 3 "$RC"
assert_has "code changed: says why" "$OUT" "reason=code-changed"
assert_eq "code changed: no record" no "$(recorded)"
gate --record specs/x
assert_eq "a second try: exit 3" 3 "$RC"
assert_has "a second try: says why" "$OUT" "reason=no-start"
assert_eq "a second try: no record" no "$(recorded)"
sh "$RECORD" begin >/dev/null
sed '2s/.*/0/' "$(git rev-parse --git-path spex-verify-start)" > "$WORK/start"
cp "$WORK/start" "$(git rev-parse --git-path spex-verify-start)"
touch specs/x/COMPLIANCE.md
gate --record specs/x
assert_eq "spex updated: exit 3" 3 "$RC"
assert_has "spex updated: says why" "$OUT" "reason=fingerprint-version"
mkdir "$WORK/alone"
cp "$GATE" "$WORK/alone/"
RC=0
OUT=$(sh "$WORK/alone/spex-compliance-gate.sh" --record specs/x 2>/dev/null) || RC=$?
assert_eq "no record script: exit 4" 4 "$RC"
assert_has "no record script: the verdict is there" "$OUT" "COMPLIANCE_PASS"

echo "=== The verify command ==="
TEXT=$(cat "$VERIFY_MD")
assert_lacks "asks for no gate field" "$TEXT" "gate: PASS"
assert_lacks "asks for no result block" "$TEXT" "SPEC_COMPLIANCE_RESULT"
assert_lacks "never records past the gate" "$TEXT" '"$RECORD" record'
direct=$(grep -rnE 'verify-record\.sh"? +record|"\$RECORD" +record|touch .*spex-verified' "$REPO_ROOT/spex/extensions" --include='*.md' || true)
assert_eq "neither does another command" "" "$direct"
# Run the code blocks as an agent does, from a project with the installed script
block() { # needle: the first bash block with this text, without its indentation
  awk -v n="$1" '/^ *```bash$/ { on = 1; b = ""; next }
    /^ *```$/ { if (on && index(b, n)) { printf "%s", b; exit } on = 0; next }
    on { sub(/^  /, ""); b = b $0 "\n" }' "$VERIFY_MD"
}
mkdir -p .specify/extensions/spex-gates/scripts
cp "$REPO_ROOT"/spex/extensions/spex-gates/scripts/* .specify/extensions/spex-gates/scripts/
CHECK=$(block 'sh "$COMPLIANCE_GATE" "$FEATURE_DIR"')
STORE=$(block 'sh "$COMPLIANCE_GATE" --record "$FEATURE_DIR"')
BEGIN=$(block 'sh "$RECORD" begin')
FEATURE_DIR=specs/x bash -c "$BEGIN" >/dev/null 2>&1
good_result
OUT=$(FEATURE_DIR=specs/x bash -c "$CHECK" 2>&1)
assert_has "the check in step 3 works" "$OUT" "COMPLIANCE_PASS total=3"
OUT=$(FEATURE_DIR=specs/x bash -c "$STORE" 2>&1)
assert_has "the recording in step 7 works" "$OUT" "VERIFY_RECORDED"
# The template of the result has to be readable for the gate
awk '/^```markdown$/ { on = 1; b = ""; next } /^```$/ { if (on && b ~ /FR-001/) { printf "%s", b; exit } on = 0; next } on { b = b $0 "\n" }' "$VERIFY_MD" > "$WORK/template"
printf -- '- **FR-001**: a\n- **FR-002**: b\n' | spec
sed 's/Status: .*/Status: IMPLEMENTED/' "$WORK/template" | result
expect "the template in step 3 is valid" 0 "COMPLIANCE_PASS total=2 implemented=2"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]

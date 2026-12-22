#!/bin/bash
# spex-flow-state.sh - Manage flow state file for step-by-step SDD workflow
#
# Usage:
#   spex-flow-state.sh create [--spec-dir <dir>]  # Create/update flow state
#   spex-flow-state.sh running <phase>            # Set active phase
#   spex-flow-state.sh running done               # Clear active phase
#   spex-flow-state.sh clarified                  # Mark clarification complete
#   spex-flow-state.sh implemented                # Mark implementation complete
#   spex-flow-state.sh gate <name>                # Mark quality gate passed
#   spex-flow-state.sh invalidate                 # Reset clarify + review gates (after a spec amendment)
#   spex-flow-state.sh cleanup                    # Remove state file and nested marker
#   spex-flow-state.sh nested-implement begin     # Evolve starts an implementation inside a review
#   spex-flow-state.sh nested-implement active    # Exit 0 and a message while it runs, else exit 1
#   spex-flow-state.sh nested-implement end       # It ended, or the marker is a leftover
#
# `gate` prints a confirmation. `nested-implement active` prints one line while the
# marker is active, and exits 1 without output otherwise. All other actions are
# silent unless an error occurs.
# Must be run from the project root.

set -euo pipefail

STATE_FILE="${SHIP_STATE_FILE:-.specify/.spex-state}"

# Marker of an implementation run that evolve started inside a code review. It
# holds the start time in epoch seconds. The review hooks of that run are
# skipped while it is there, so the review does not call itself. The name
# matches the `/.*-state*` pattern that spex-worktree.sh excludes when it copies
# the configuration, so the marker never reaches another worktree. These remove
# it by name: speckit.spex.clear.md, spex-init.sh --clear, spex-ship-state.py.
NESTED_FILE="$(dirname "$STATE_FILE")/.spex-nested-state"
NESTED_MAX_AGE=7200 # seconds; a leftover of an interrupted run expires

is_flow() {
  [ -f "$STATE_FILE" ] && jq -e '.mode == "flow"' "$STATE_FILE" >/dev/null 2>&1
}

is_ship() {
  [ -f "$STATE_FILE" ] && jq -e '.mode == "ship"' "$STATE_FILE" >/dev/null 2>&1
}

ensure_flow() {
  if [ ! -f "$STATE_FILE" ]; then
    do_create
  fi
}

update_state() {
  local expr="$1"
  ensure_flow
  if is_flow; then
    local tmp
    tmp=$(mktemp)
    jq "$expr" "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"
  fi
}

do_create() {
  # Ship mode takes precedence
  if is_ship; then
    exit 0
  fi

  local spec_dir=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --spec-dir) shift; spec_dir="${1:-}" ;;
      *) ;;
    esac
    shift
  done

  local branch
  branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
  spec_dir="${spec_dir:-specs/$branch}"

  mkdir -p "$(dirname "$STATE_FILE")"

  if is_flow; then
    # Merge: preserve gate fields, update branch and spec_dir
    local tmp
    tmp=$(mktemp)
    jq --arg branch "$branch" --arg dir "$spec_dir" \
      '.feature_branch = $branch | .spec_dir = $dir' \
      "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"
  else
    # Check if spex-collab extension is enabled
    local collab_enabled=false
    local registry=".specify/extensions/.registry"
    if [ -f "$registry" ] && jq -e '.extensions["spex-collab"].enabled == true' "$registry" >/dev/null 2>&1; then
      collab_enabled=true
    fi

    if [ "$collab_enabled" = true ]; then
      cat > "$STATE_FILE" <<EOF
{
  "mode": "flow",
  "started_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "feature_branch": "$branch",
  "spec_dir": "$spec_dir",
  "implemented": false,
  "clarified": false,
  "triage_spec_passed": false,
  "triage_impl_passed": false
}
EOF
    else
      cat > "$STATE_FILE" <<EOF
{
  "mode": "flow",
  "started_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "feature_branch": "$branch",
  "spec_dir": "$spec_dir",
  "implemented": false,
  "clarified": false
}
EOF
    fi
  fi
}

do_running() {
  local phase="${1:-}"
  if [ "$phase" = "done" ]; then
    update_state '.running = ""'
  elif [ -n "$phase" ]; then
    update_state "$(printf '.running = "%s"' "$phase")"
  fi
}

do_clarified() {
  update_state '.clarified = true | .running = ""'
}

do_implemented() {
  update_state '.implemented = true | .running = ""'
}

do_gate() {
  local gate="${1:-}"
  local field=""
  case "$gate" in
    review-spec) field="review_spec_passed" ;;
    review-plan) field="review_plan_passed" ;;
    review-code) field="review_code_passed" ;;
    triage-spec) field="triage_spec_passed" ;;
    triage-impl) field="triage_impl_passed" ;;
    *) exit 0 ;;
  esac
  ensure_flow
  if is_flow; then
    update_state "$(printf '."%s" = true | .running = ""' "$field")"
    echo "$gate gate: updated"
  elif [ -f "$STATE_FILE" ]; then
    echo "$gate gate: skipped (mode=$(jq -r '.mode // "unknown"' "$STATE_FILE" 2>/dev/null))" >&2
  fi
}

do_invalidate() {
  # Called by speckit-spex-evolve after a requirement-changing spec amendment
  # (FR-029). Resets the clarify and review gates so the status line no longer
  # claims checks that ran against the old spec. Never creates a state file and
  # never touches ship state; `implemented` and the triage gates are unchanged.
  if ! is_flow; then
    exit 0
  fi
  local tmp
  tmp=$(mktemp)
  jq '.clarified = false | .review_spec_passed = false | .review_plan_passed = false | .review_code_passed = false' \
    "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"
  echo "gates invalidated"
}

do_cleanup() {
  rm -f "$STATE_FILE" "$NESTED_FILE"
}

nested_active() {
  local started now
  started=$(head -n 1 "$NESTED_FILE" 2>/dev/null) || return 1
  # A plain number only: anything else must not reach the arithmetic below
  case "$started" in
    ''|*[!0123456789]*|0*) return 1 ;;
  esac
  [ "${#started}" -le 12 ] || return 1
  now=$(date +%s)
  [ "$started" -le "$now" ] && [ $((now - started)) -le "$NESTED_MAX_AGE" ]
}

do_nested_implement() {
  case "${1:-}" in
    begin)
      mkdir -p "$(dirname "$NESTED_FILE")"
      date +%s > "$NESTED_FILE"
      ;;
    active)
      nested_active || exit 1
      echo "Review skipped: evolve is running an implementation inside a code review. If that run was interrupted, clear the marker with /speckit-spex-clear or: bash $0 nested-implement end"
      ;;
    end)
      rm -f "$NESTED_FILE"
      ;;
    *)
      echo "Usage: spex-flow-state.sh nested-implement {begin|active|end}" >&2
      exit 2
      ;;
  esac
}

case "${1:-}" in
  create)
    shift
    do_create "$@"
    ;;
  running)
    shift
    do_running "${1:-}"
    ;;
  clarified)
    do_clarified
    ;;
  implemented)
    do_implemented
    ;;
  gate)
    shift
    do_gate "${1:-}"
    ;;
  invalidate)
    do_invalidate
    ;;
  cleanup)
    do_cleanup
    ;;
  nested-implement)
    shift
    do_nested_implement "${1:-}"
    ;;
  *)
    echo "Usage: spex-flow-state.sh {create|running|clarified|implemented|gate|invalidate|cleanup|nested-implement}" >&2
    exit 2
    ;;
esac

#!/usr/bin/env bash
# Sourceable, leg-neutral verdict helpers for drill/rehearsal.sh.

# rehearsal_verdict_record STATUS_FILE <ok|skip|incomplete|fail> [reason]
# Append instead of overwriting: a later pass must never erase an earlier
# failure from the same leg.
rehearsal_verdict_record() {
  local status_file="$1" verdict="$2" reason="${3:-}"
  [ -n "$status_file" ] || return 0
  printf '%s %s %s\n' "${ROLE:-unknown}" "$verdict" "$reason" \
    >>"$status_file" 2>/dev/null || true
  return 0
}

# rehearsal_worst_verdict VERDICT_TEXT
# Print "<verdict> <reason>" for the worst recorded line. No input returns 1;
# an unknown token is evidence of a broken report and therefore grades fail.
# `incomplete` (#917) ranks above skip and below fail: a reading GitHub kept
# the round from taking is worse than one the operator chose to skip, and is
# never as bad as a defect found.
rehearsal_worst_verdict() {
  local _role verdict reason rank best="" best_reason="" best_rank=0
  while read -r _role verdict reason; do
    [ -n "$verdict" ] || continue
    case "$verdict" in
      ok)   rank=1 ;;
      skip) rank=2 ;;
      incomplete) rank=3 ;;
      *)    rank=4; verdict=fail ;;
    esac
    if [ "$rank" -gt "$best_rank" ]; then
      best_rank="$rank"; best="$verdict"; best_reason="$reason"
    fi
  done <<<"$1"
  [ -n "$best" ] || return 1
  printf '%s %s\n' "$best" "$best_reason"
}

# rehearsal_lane_skipped_on_github REPO LANE LOG_TEXT — the engine's own line
# saying LANE skipped this tick because a GitHub read failed, printed without
# its timestamp; returns 1 when the tick says no such thing (#917).
#
# The engine's designed answer to a failed listing is to skip the lane and try
# at the next tick (duty-builder.sh: "<repo>: resume detection failed (a
# listing errored); skipping resume this tick"). A tick that says so graded
# nothing about the lane, so a check reading it is owed the next tick, not a
# FAIL. Scoped to REPO and LANE: another repository's or another lane's
# failure says nothing about this one.
rehearsal_lane_skipped_on_github() {
  local repo="$1" lane="$2" line
  line="$(grep -F -- "$repo: $lane detection failed (a listing errored)" <<<"$3" | tail -1)" || true
  [ -n "$line" ] || return 1
  printf '%s\n' "${line#*Z }"
}

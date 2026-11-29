#!/usr/bin/env bash
# Sourceable resume-drill helpers. The live leg runs only from rehearsal.sh's
# authenticated builder block; the log predicates stay here so CI can mutate
# their inputs without a drill host.

if ! declare -F rehearsal_verdict_record >/dev/null 2>&1; then
  # shellcheck source=drill/rehearsal-verdict.sh
  . "$(dirname "${BASH_SOURCE[0]}")/rehearsal-verdict.sh"
fi

REHEARSAL_RESUME_NOOP_SET=0

rehearsal_resume_verdict() {
  rehearsal_verdict_record "${REHEARSAL_RESUME_STATUS:-}" "$@"
}

rehearsal_resume_load_installed_threshold() {
  local threshold
  REHEARSAL_RESUME_THRESHOLD=""
  # Read the value the installed lane adapter actually passes to the breaker.
  # Keeping the number out of the drill means an engine threshold change moves
  # the assertion with the engine instead of silently changing its subject.
  threshold="$(bx "
    sed -n '/^_resume_lane_breaker()/,/^}/p' ~/duty/lib/duty-builder.sh |
      sed -n 's/.*breaker=\([0-9][0-9]*\).*/\1/p' | head -1
  ")" || threshold=""
  case "$threshold" in
    ''|*[!0-9]*|0)
      fail "resume: installed zero-action threshold resolves"
      return 1 ;;
  esac
  REHEARSAL_RESUME_THRESHOLD="$threshold"
  ok "resume: installed zero-action threshold resolves"
}

# One row per tick whose negative assertion depends on the sandbox holding no
# other resume work. It carries its own verdict so a polluted fixture is never
# silent, and never rides the engine rows' verdict either.
rehearsal_resume_sole_duty_row() {
  local repo="$1" pr="$2" log_text="$3" phase="$4"
  if rehearsal_resume_unrelated_duty_from_log "$repo" "$pr" "$log_text"; then
    fail "resume: no unrelated resume duty in the sandbox at $phase"
    rehearsal_resume_roll_call_from_log "$repo" "$log_text"
    rehearsal_resume_verdict fail "the sandbox bought a resume session this leg did not account for at $phase"
  else
    ok "resume: no unrelated resume duty in the sandbox at $phase"
  fi
}

rehearsal_resume_tick_log() {
  local first_line="$1"
  bx "tail -n +$first_line ~/duty/duty.log"
}

# rehearsal_resume_rollup_state_from_json CONTEXT JSON — the state the PR's
# statusCheckRollup gives CONTEXT, upper-case (SUCCESS, PENDING, …), or nothing.
# That is the engine's own read of a head (`gh pr list/view --json
# statusCheckRollup`, duty-builder.sh), and it is GraphQL: it can lag a REST
# `statuses` write by seconds. On the rc16 round the wake tick read the head
# still pending 3 s after the drill set it green, and the next tick resumed it
# (#853).
rehearsal_resume_rollup_state_from_json() {
  jq -r --arg c "$1" '[.statusCheckRollup[]? | select((.context // .name // "") == $c)
    | (.state // .conclusion // "")] | last // empty' <<<"$2" 2>/dev/null
}

# rehearsal_resume_rollup_is REPO PR CONTEXT STATE — the engine's read agrees.
rehearsal_resume_rollup_is() {
  local json
  json="$(gh pr view "$2" -R "$1" --json statusCheckRollup 2>/dev/null)" || return 1
  [ "$(rehearsal_resume_rollup_state_from_json "$3" "$json")" = "$4" ]
}

rehearsal_resume_tick() {
  # shellcheck disable=SC2016  # HOME expands inside the drill box
  bx '$HOME/duty/bin/tick.sh'
}

# rehearsal_resume_graded_tick REPO — the tick a resume row grades, its own
# duty.log lines in REHEARSAL_RESUME_TICK_LOG (#917). A tick whose resume lane
# skipped on a failed GitHub read graded nothing: the engine's answer is the
# next tick, so the drill gives it that, at most REHEARSAL_GH_RETICKS (2)
# times, and the skipped tick is not counted against the lane's threshold
# (nothing was dispatched in it). REHEARSAL_RESUME_GH_SKIP holds the skip line
# when the last tick given still skipped, else nothing.
REHEARSAL_RESUME_TICK_LOG="" REHEARSAL_RESUME_GH_SKIP=""
rehearsal_resume_graded_tick() {
  local repo="$1" first reticks=0
  while :; do
    first="$(( $(bx "wc -l < ~/duty/duty.log") + 1 ))"
    rehearsal_resume_tick || true
    REHEARSAL_RESUME_TICK_LOG="$(rehearsal_resume_tick_log "$first")"
    REHEARSAL_RESUME_GH_SKIP="$(rehearsal_lane_skipped_on_github "$repo" resume "$REHEARSAL_RESUME_TICK_LOG")" \
      || REHEARSAL_RESUME_GH_SKIP=""
    [ -n "$REHEARSAL_RESUME_GH_SKIP" ] || return 0
    [ "$reticks" -lt "${REHEARSAL_GH_RETICKS:-2}" ] || return 0
    reticks=$((reticks + 1))
    echo "  resume: the tick skipped its resume lane on a failed GitHub read ($REHEARSAL_RESUME_GH_SKIP) — the next tick, $reticks of ${REHEARSAL_GH_RETICKS:-2} (#917)"
  done
}

# rehearsal_resume_missed ROW REASON — a resume row that missed. INCOMPLETE
# when the last tick it was given still skipped its lane on a failed GitHub
# read (the reading was never taken), FAIL otherwise, exactly as before (#917).
rehearsal_resume_missed() {
  if [ -n "${REHEARSAL_RESUME_GH_SKIP:-}" ]; then
    incomplete "$1" "the resume lane skipped on a failed GitHub read in every tick given it — $REHEARSAL_RESUME_GH_SKIP"
    rehearsal_resume_verdict incomplete "GitHub did not answer the ticks grading it: $2"
  else
    fail "$1"
    rehearsal_resume_verdict fail "$2"
  fi
}

# rehearsal_resume_pr_dispatched_from_log REPO PR LOG — true when this tick's
# own roll-call names PR among the PRs resume dispatched a session for. The
# engine writes one such line per repository per tick:
#
#   <repo>: resume duty (drafts: …; orphaned claims: …; unsignalled ready PRs:
#   …; of those, signals that missed the wire: …, green heads owed a signal: …;
#   drafts owed a flip: …)
#
# THE NEGATIVE ASSERTIONS BELOW ASK THIS, AND NOT "DID A SESSION START" (#725).
# They used to grep `SESSION START kind=resume key=<repo>`, which is true of
# every resume this repository buys for any reason — an orphaned claim left by
# an earlier pass, a second authored PR, a scheduled tick landing inside the
# leg's window. None of those is evidence about the head under test, and the
# `0.1.3-rc2` round could not tell them apart from the defect the row names: it
# reported `pending head resumed before check conclusion` on a reading that
# cannot distinguish the two. This predicate is scoped to the one PR the leg
# drives, which is the whole of what the row claims.
#
# ORPHANED CLAIMS ARE ISSUE NUMBERS and are cut before the scan: the leg's own
# fixture issue is claimed for the length of the leg, and matching its number
# against a PR number is the same conflation in miniature.
rehearsal_resume_pr_dispatched_from_log() {
  local repo="$1" pr="$2" log_text="$3" line fields rest
  while IFS= read -r line; do
    fields="${line#*resume duty (}"
    # Cut to the FIRST `;` after the field and no further: a `*` glob here is
    # greedy and would swallow every field after it, which reads as a clean
    # tick on exactly the line that names a dispatch.
    case "$fields" in
      *"orphaned claims:"*)
        rest="${fields#*orphaned claims:}"
        fields="${fields%%orphaned claims:*}${rest#*;}" ;;
    esac
    if grep -Eq "(^|[^0-9])$pr([^0-9]|$)" <<<"$fields"; then return 0; fi
  done < <(grep -F "$repo: resume duty (" <<<"$log_text")
  return 1
}

# rehearsal_resume_unrelated_duty_from_log REPO PR LOG — true when a resume
# session started in this sandbox that this PR's own lanes did not buy.
#
# THE OLD READING IS KEPT, AS ITS OWN ROW (#725). Scoping the two negative rows
# to the PR would otherwise throw away a real fact: a resume session nobody
# accounted for means the leg's fixture is not what the leg thinks it is — an
# orphaned claim from an earlier pass, a second authored PR, a scheduled tick
# inside the window. That is worth a red. What it is not worth is being reported
# as the engine resuming a pending head, which is what the `0.1.3-rc2` round
# recorded and what cost this issue a second candidate cause. Same evidence,
# named for what it actually shows.
rehearsal_resume_unrelated_duty_from_log() {
  local repo="$1" pr="$2" log_text="$3"
  grep -Fq "SESSION START kind=resume key=$repo" <<<"$log_text" \
    && ! rehearsal_resume_pr_dispatched_from_log "$repo" "$pr" "$log_text"
}

# The roll-call lines themselves, for the record a failing row leaves behind. A
# verdict string naming a defect is not evidence of it; the next round should
# read which lane named the PR, which this prints and the round that minted
# #725 did not have.
rehearsal_resume_roll_call_from_log() {
  local repo="$1" log_text="$2"
  grep -F "$repo: resume duty (" <<<"$log_text" || grep -F "$repo: no resume duty" <<<"$log_text" || true
}

rehearsal_resume_pending_tick_from_log() {
  local repo="$1" pr="$2" log_text="$3"
  # The two lane-level lines the engine writes per dispatch, and then the
  # roll-call. The DRAFT lane is deliberately not a third alternative: it logs
  # no per-dispatch line at all — only a trip warning at the threshold — so a
  # pattern for one would be a branch no real log can take, and the roll-call's
  # `drafts:` field is where a draft dispatch is actually visible.
  ! grep -Fq "$repo#$pr: green head owed a signal" <<<"$log_text" \
    && ! grep -Eq "$repo#$pr: (near-miss|stranded) resume dispatch" <<<"$log_text" \
    && ! rehearsal_resume_pr_dispatched_from_log "$repo" "$pr" "$log_text"
}

rehearsal_resume_wake_tick_from_log() {
  local repo="$1" pr="$2" head="$3" log_text="$4"
  grep -Fq "$repo#$pr: green head owed a signal" <<<"$log_text" \
    && grep -Fq "at $head (#384)" <<<"$log_text" \
    && grep -Fq "SESSION START kind=resume key=$repo" <<<"$log_text"
}

rehearsal_resume_near_miss_tick_from_log() {
  local repo="$1" pr="$2" head="$3" comment_id="$4" log_text="$5"
  grep -Fq "$repo#$pr: comment $comment_id opens with an unrendered marker slot and names head $head" <<<"$log_text" \
    && grep -Fq "$repo#$pr: near-miss resume dispatch" <<<"$log_text" \
    && grep -Fq "SESSION START kind=resume key=$repo" <<<"$log_text"
}

# Both halves, and neither alone: the lane must SAY it stopped — a suppression
# nobody can see is #59's failure and not a fix — and this PR must be absent
# from the tick's dispatch roll-call, for the reason
# rehearsal_resume_pr_dispatched_from_log states.
rehearsal_resume_suppressed_tick_from_log() {
  local repo="$1" pr="$2" head="$3" threshold="$4" log_text="$5"
  grep -Fq "no resume duty: $repo#$pr near-miss lane suppressed at $head after $threshold zero-action dispatches" <<<"$log_text" \
    && ! rehearsal_resume_pr_dispatched_from_log "$repo" "$pr" "$log_text"
}

rehearsal_resume_noop_cli() {
  # The override is deliberately last in the builder role profile, which is
  # sourced after the agent profile. It makes a real resume session perform no
  # board or git action, the condition the breaker is meant to bound.
  if bx "cat >> ~/duty/conf/roles/builder.conf <<'EOF'
# rehearsal-resume-noop begin
BOT_CLI_CMD=(true)
# rehearsal-resume-noop end
EOF"; then
    REHEARSAL_RESUME_NOOP_SET=1
    return 0
  fi
  return 1
}

rehearsal_resume_restore_cli() {
  if bx "sed -i '/^# rehearsal-resume-noop begin$/,/^# rehearsal-resume-noop end$/d' ~/duty/conf/roles/builder.conf"; then
    REHEARSAL_RESUME_NOOP_SET=0
    return 0
  fi
  return 1
}

rehearsal_resume_advance_fixture_head() {
  local repo="$1" pr="$2" branch head_repo path sha content
  branch="$(gh api "repos/$repo/pulls/$pr" --jq .head.ref)" || return
  head_repo="$(gh api "repos/$repo/pulls/$pr" --jq .head.repo.full_name)" || return
  path=drill-build.txt
  sha="$(bx "gh api 'repos/$head_repo/contents/$path?ref=$branch' --jq .sha")" || return
  content="$(printf 'resume drill %s\n' "$(date -u +%s)" | base64 -w0)"
  bx "gh api -X PUT 'repos/$head_repo/contents/$path' \
    -f message='drill: advance resume fixture head' -f branch='$branch' \
    -f content='$content' -f sha='$sha' --jq .commit.sha"
}

rehearsal_resume_drill() {
  local repo="$1" pr="$2" context head old_head new_head log_text comment_id
  local attempt threshold wake_asserted=0 stop_asserted=0
  context=drill/resume-head-settle

  if [ "${REHEARSAL_RESUME_DRILL:-1}" -eq 0 ]; then
    skip "resume: check-conclusion wake and zero-action stop (--no-resume-drill)"
    rehearsal_resume_verdict skip "--no-resume-drill"
    return 0
  fi
  if [ -z "$pr" ]; then
    skip "resume: check-conclusion wake and zero-action stop (builder fixture PR unavailable)"
    rehearsal_resume_verdict skip "builder fixture PR unavailable"
    return 0
  fi
  if ! rehearsal_resume_load_installed_threshold; then
    rehearsal_resume_verdict fail "installed zero-action threshold does not resolve"
    return 1
  fi
  threshold="$REHEARSAL_RESUME_THRESHOLD"

  if ! old_head="$(gh api "repos/$repo/pulls/$pr" --jq .head.sha)"; then
    rehearsal_resume_verdict fail "fixture head could not be read"
    return 1
  fi
  if ! new_head="$(rehearsal_resume_advance_fixture_head "$repo" "$pr")" \
      || [ -z "$new_head" ]; then
    fail "resume: fixture head advances"
    rehearsal_resume_verdict fail "fixture head did not advance"
    return 1
  fi
  if [ "$new_head" = "$old_head" ]; then
    fail "resume: fixture head advances"
    rehearsal_resume_verdict fail "fixture head did not advance"
    return 1
  fi
  if ! wait_for 60 "resume: fixture head advances" \
      rehearsal_builder_head_is "$repo" "$pr" "$new_head"; then
    rehearsal_resume_verdict fail "fixture head did not settle"
    return 1
  fi
  head="$new_head"
  if rehearsal_set_builder_head_status "$repo" "$head" "$context" pending \
      'drill holds resume until the next check-conclusion tick'; then
    ok "resume: pending head status established"
    wait_for 60 "resume: pending head status visible to the engine's read (#853)" \
      rehearsal_resume_rollup_is "$repo" "$pr" "$context" PENDING || true
  else
    fail "resume: pending head status established"
    rehearsal_resume_verdict fail "pending head status could not be established"
    return 1
  fi
  if rehearsal_resume_noop_cli; then
    ok "resume: zero-action session fixture installed"
  else
    fail "resume: zero-action session fixture installed"
    rehearsal_resume_verdict fail "zero-action session fixture could not be installed"
    return 1
  fi

  rehearsal_resume_graded_tick "$repo"
  log_text="$REHEARSAL_RESUME_TICK_LOG"
  if rehearsal_resume_pending_tick_from_log "$repo" "$pr" "$log_text"; then
    ok "resume: pending head remains unresumed for its tick"
  else
    # The roll-call, not the verdict string, is what the next round can act on:
    # it names the lane that bought the session (#725).
    rehearsal_resume_roll_call_from_log "$repo" "$log_text"
    rehearsal_resume_missed "resume: pending head remains unresumed for its tick" \
      "pending head resumed before check conclusion"
  fi
  rehearsal_resume_sole_duty_row "$repo" "$pr" "$log_text" "the pending tick"

  if rehearsal_set_builder_head_status "$repo" "$head" "$context" success \
      'drill releases the check-conclusion wake'; then
    ok "resume: green head status established"
    # Before the wake tick, the engine's own read must say green; otherwise the
    # tick grades GitHub's lag, not the lane (#853).
    if ! wait_for 60 "resume: green head status visible to the engine's read (#853)" \
        rehearsal_resume_rollup_is "$repo" "$pr" "$context" SUCCESS; then
      rehearsal_resume_verdict fail "the green head status never reached the PR's statusCheckRollup"
    fi
  else
    fail "resume: green head status established"
    rehearsal_resume_verdict fail "green head status could not be established"
  fi
  rehearsal_resume_graded_tick "$repo"
  log_text="$REHEARSAL_RESUME_TICK_LOG"
  if rehearsal_resume_wake_tick_from_log "$repo" "$pr" "$head" "$log_text"; then
    ok "resume: first tick after green resumes the parked PR"
    wake_asserted=1
  else
    rehearsal_resume_missed "resume: first tick after green resumes the parked PR" \
      "check-conclusion wake was not observed"
  fi

  comment_id="$(bx "gh api 'repos/$repo/issues/$pr/comments' -f body='{{MARK_ANSWERED}} $head' --jq .id")" || comment_id=""
  if [ -n "$comment_id" ]; then
    ok "resume: unrendered-marker fixture comment posted"
  else
    fail "resume: unrendered-marker fixture comment posted"
    rehearsal_resume_verdict fail "unrendered-marker fixture comment could not be posted"
  fi

  attempt=1
  while [ "$attempt" -le "$threshold" ]; do
    rehearsal_resume_graded_tick "$repo"
    log_text="$REHEARSAL_RESUME_TICK_LOG"
    if [ "$attempt" -eq 1 ]; then
      if rehearsal_resume_near_miss_tick_from_log \
          "$repo" "$pr" "$head" "$comment_id" "$log_text"; then
        ok "resume: unrendered marker warns with its comment and wakes next tick"
      else
        rehearsal_resume_missed "resume: unrendered marker warns with its comment and wakes next tick" \
          "unrendered-marker near-miss wake was not observed"
      fi
    fi
    attempt=$(( attempt + 1 ))
  done

  rehearsal_resume_graded_tick "$repo"
  log_text="$REHEARSAL_RESUME_TICK_LOG"
  if rehearsal_resume_suppressed_tick_from_log \
      "$repo" "$pr" "$head" "$threshold" "$log_text"; then
    ok "resume: unchanged head stops after the installed zero-action threshold"
    stop_asserted=1
  else
    rehearsal_resume_roll_call_from_log "$repo" "$log_text"
    rehearsal_resume_missed "resume: unchanged head stops after the installed zero-action threshold" \
      "zero-action stop was not observed"
  fi
  rehearsal_resume_sole_duty_row "$repo" "$pr" "$log_text" "the stop tick"

  if [ "$REHEARSAL_RESUME_NOOP_SET" -eq 1 ] && rehearsal_resume_restore_cli; then
    ok "resume: normal builder CLI restored"
  else
    fail "resume: normal builder CLI restored"
    rehearsal_resume_verdict fail "normal builder CLI was not restored"
  fi
  if [ "$wake_asserted" -eq 1 ] && [ "$stop_asserted" -eq 1 ]; then
    rehearsal_resume_verdict ok "wake + zero-action stop"
  fi
  return 0
}

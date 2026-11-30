#!/usr/bin/env bash
# .github/ci/shellcheck.sh — ci-shell's lint: every shell file, shellcheck -x.
#
# Run from the repository root, exactly as the workflow does:
#   .github/ci/shellcheck.sh            every file, one per CPU at a time
#   .github/ci/shellcheck.sh FILE...    just those
#
# Each file is named, timed and bounded (600 s): a file that stalls fails with
# its name in a log GitHub keeps, instead of the job hitting its limit and
# losing the log (the 46-minute stalls after #787).
#
# The suites (shared/test/, fleet-floor/test/) are linted with
# --extended-analysis=false. ShellCheck 0.10's data-flow analysis is what grew
# shared/test/common.sh (11,000 lines) past 5 GiB and the runner's 16 GB: the
# runner's agent was killed mid-file ("The runner has received a shutdown
# signal") on main from #918 on, and lint read 28 minutes and more before that.
# Without it the file takes 15 s and about 530 MiB. The product files keep the
# full analysis. The suites lose only what data-flow adds there, mostly the
# suppression of findings on constants it can prove safe (it found two such,
# both quoted now).
set -uo pipefail

files=("$@")
if [ "${#files[@]}" -eq 0 ]; then
  shopt -s nullglob
  files=(install.sh dist/*.sh shared/bin/*.sh shared/lib/*.sh shared/lib/common/*.sh
         shared/install.sh shared/test/*.sh shared/test/common/*.sh cli/crew drill/*.sh
         fleet-floor/server/probe.sh fleet-floor/test/*.sh fleet-floor/test/stub-box
         shared/conf/fleet.defaults.conf examples/fleet.conf shared/conf/agents/*.conf
         shared/conf/roles/*.conf .github/ci/*.sh)
fi

# shellcheck disable=SC2317  # called through xargs, by name
lint_one() { # FILE — one file's lint, its output printed in one piece
  local f="$1" start=$SECONDS out rc
  local -a args=(-x)
  case "$f" in shared/test/*|fleet-floor/test/*) args+=(--extended-analysis=false) ;; esac
  out="$(timeout 600 shellcheck "${args[@]}" "$f" 2>&1)"; rc=$?
  {
    echo "::group::shellcheck $f: $((SECONDS - start))s"
    [ -z "$out" ] || printf '%s\n' "$out"
    echo "::endgroup::"
    [ "$rc" -eq 0 ] || echo "::error file=$f::shellcheck rc=$rc after $((SECONDS - start))s (124 = timed out)"
  } | flock -x "${TMPDIR:-/tmp}/crew-shellcheck.lock" cat
  return "$rc"
}
export -f lint_one

shellcheck --version | head -2
start=$SECONDS
# shellcheck disable=SC2016  # $1 is the child shell's, not this one's
printf '%s\0' "${files[@]}" | xargs -0 -P "$(nproc)" -n 1 bash -c 'lint_one "$1"' _
rc=$?
echo "shellcheck: ${#files[@]} files in $((SECONDS - start))s on $(nproc) CPUs"
exit "$rc"

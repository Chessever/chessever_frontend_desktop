#!/usr/bin/env bash
# Runs the full test suite for the current branch on GitHub (not on this
# machine), waits, and prints the failures that main does not already have.
#
#   scripts/ci_tests.sh              start a run for the pushed branch and wait
#   scripts/ci_tests.sh --run <id>   wait for, or show, an existing run
#
# It never pushes: commit and push first. A new run cancels an older one of the
# same branch. Stopping this script leaves the run going; attach with --run.
#
# Exit: 0 no new failures
#       1 new failures, or a run that did not finish properly
#       2 no answer: not pushed, cancelled, or GitHub could not be reached
set -euo pipefail

WORKFLOW=tests.yml
POLL_SECONDS=20

die() { echo "ci_tests: $*" >&2; exit 2; }

# Bash reads a script while it runs. Inside a function it is read whole first,
# so editing or rebasing this file during the wait cannot break it.
main() {
  cd "$(git rev-parse --show-toplevel)"
  command -v gh >/dev/null || die "the GitHub CLI (gh) is required"

  # gh, repeated through short network failures.
  retry() {
    local attempt
    for attempt in 1 2 3 4 5 6; do
      if "$@" 2>/dev/null; then return 0; fi
      sleep $((attempt * 5))
    done
    "$@"
  }

  run_id=""
  started=""
  case "${1:-}" in
    "") ;;
    --run) run_id="${2:-}"; [[ "$run_id" =~ ^[0-9]+$ ]] || die "--run needs a run id" ;;
    *) sed -n '2,13p' "$0" >&2; exit 2 ;;
  esac

  if [[ -z "$run_id" ]]; then
    branch="$(git symbolic-ref --quiet --short HEAD)" || die "check out a branch first"
    head="$(git rev-parse HEAD)"
    remote="$(retry git ls-remote origin "refs/heads/$branch" | cut -f1)" || die "cannot reach origin"
    [[ -n "$remote" ]] || die "branch $branch is not pushed: git push -u origin $branch"
    [[ "$remote" == "$head" ]] || die "origin/$branch is at ${remote:0:9}, you are at ${head:0:9}: push or pull first"
    [[ -f ".github/workflows/$WORKFLOW" ]] || die "this branch predates the test workflow: merge origin/main first"
    [[ -z "$(git status --porcelain)" ]] || echo "Note: uncommitted changes are not part of this run." >&2

    started="$head"
    request="$(date +%s)-$$"
    gh workflow run "$WORKFLOW" --ref "$branch" -f request_id="$request" >/dev/null || die "GitHub did not accept the run"
    for _ in $(seq 1 30); do
      sleep 3
      run_id="$(gh run list --workflow "$WORKFLOW" --branch "$branch" --limit 20 --json databaseId,displayTitle \
        --jq "map(select(.displayTitle | endswith(\"[$request]\")))[0].databaseId // empty" 2>/dev/null || true)"
      [[ -z "$run_id" ]] || break
    done
    [[ -n "$run_id" ]] || die "the run was requested but did not appear; see: gh run list --workflow $WORKFLOW"
  fi

  fields="$(retry gh run view "$run_id" --json url,headSha,headBranch,workflowName --jq '[.url,.headSha,.headBranch,.workflowName]|@tsv')" \
    || die "cannot read run $run_id"
  IFS=$'\t' read -r url sha branch workflow <<<"$fields"
  [[ "$workflow" == Tests ]] || die "run $run_id is \"$workflow\", not a test run"
  [[ -z "$started" || "$sha" == "$started" ]] || die "$branch moved to ${sha:0:9} while starting; this run is not your commit: $url"
  here="$(git rev-parse HEAD)"
  echo "Testing $branch at ${sha:0:9}: $url"
  echo "Attach again with: scripts/ci_tests.sh --run $run_id"

  last=""
  while :; do
    state="$(retry gh run view "$run_id" --json status,conclusion,jobs \
      --jq '[.status, (.conclusion | if . == null or . == "" then "-" else . end), ([.jobs[]|select(.status=="completed")]|length), (.jobs|length)]|@tsv')" \
      || die "lost contact with GitHub; attach again with --run $run_id"
    IFS=$'\t' read -r status conclusion finished jobs <<<"$state"
    [[ "$status" != completed ]] || break
    line="$status, $finished of $jobs jobs finished"
    [[ "$line" == "$last" ]] || echo "$(date +%H:%M:%S) $line"
    last="$line"
    sleep "$POLL_SECONDS"
  done

  [[ "$conclusion" != cancelled ]] || die "the run was cancelled, usually by a newer run of $branch: $url"

  folder="$(mktemp -d)"
  trap 'rm -rf "$folder"' EXIT
  echo
  if retry gh run download "$run_id" --name test-report --dir "$folder" >/dev/null && [[ -s "$folder/report.txt" ]]; then
    # The known failures close the report; the full list is behind the link.
    sed '/^Known failures (/,$d' "$folder/report.txt"
    verdict="$(head -n 1 "$folder/report.txt")"
  elif [[ "$conclusion" == success ]]; then
    die "the run passed but its report could not be downloaded: $url"
  else
    echo "FAIL: the run produced no report"
    verdict=""
  fi
  echo "$url"
  [[ "$sha" == "$here" ]] || echo "NOTE: this run tested ${sha:0:9}, but you were at ${here:0:9}."
  [[ "$conclusion" == success && "$verdict" == PASS* ]] || exit 1
}

main "$@"
exit

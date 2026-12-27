#!/usr/bin/env bash
# Passes when the description of pull request $PR links an open issue of the
# same organisation. It reads the pull request live and not from the event, so
# a re-run judges what the description says now. It also warns when the section
# "Proof" is missing or empty, which fails nothing.
set -euo pipefail

owner=${GITHUB_REPOSITORY%%/*}

pass() {
  echo "$1"
  exit 0
}

fail() {
  echo "::error title=No open ticket::$1"
  cat >>"$GITHUB_STEP_SUMMARY" <<'EOF'
Write `Closes #12` or `Part of #12` in the description of the pull request, with the number of an open issue. `Closes` also closes it when this merges. Then press **Re-run failed jobs** on this run: only this last job runs again, not the tests.

A closed issue does not count. An issue in another repository (`Part of owner/repo#12`) counts only when that repository is public, because this check cannot read a private one.
EOF
  exit 1
}

# A run without a pull request reports the same check on its commit. On main that
# is fine; anywhere else it could turn a pull request green that has no ticket.
if [ -z "$PR" ]; then
  if [ "$GITHUB_REF" = refs/heads/main ]; then
    pass "On main there is no pull request to check"
  fi
  if [ "$GITHUB_EVENT_NAME" = release ]; then
    status=$(gh api "repos/$GITHUB_REPOSITORY/compare/main...$GITHUB_SHA" --jq .status)
    case "$status" in identical | behind) pass "This release is made from main" ;; esac
  fi
  echo "::error title=No pull request::A run started by hand on a branch cannot pass this check. Use the run of the pull request, or push to the branch."
  exit 1
fi

pull=$(gh api "repos/$GITHUB_REPOSITORY/pulls/$PR")

# GitHub signs what Dependabot commits, and the merge that "Update branch"
# makes. Any other commit on its branch is somebody's work and needs a ticket.
# A merge whose conflict was solved in the browser looks the same and passes.
if [ "$(jq -r .user.login <<<"$pull")" = "dependabot[bot]" ]; then
  others=$(gh api --paginate "repos/$GITHUB_REPOSITORY/pulls/$PR/commits?per_page=100" | jq -s '
    [.[][] | select((.commit.verification.verified and .committer.login == "web-flow"
      and (.author.login == "dependabot[bot]" or (.parents | length) == 2)) | not)] | length')
  [ "$others" -gt 0 ] || pass "Dependabot needs no ticket"
fi

# Comments, as in a template, and code are not text to who reads the
# description. One pattern, so that whichever starts first wins.
hidden='<!--[\s\S]*?(?:-->|\z)'
hidden+='|(?<![^\n])[ \t>]*(?<fence>```+|~~~+)[^`\n]*\n[\s\S]*?(?:(?<![^\n])[ \t>]*\k<fence>[ \t\r]*(?=\n|\z)|\z)'
hidden+='|(?<!`)(?<ticks>`+)(?!`)[^\n]*?(?<!`)\k<ticks>(?!`)'

# What a bot opens, such as a release, was proven in the pull requests it
# carries. Code counts as something written: a log can be the proof.
proof=$(jq -r --arg hidden "$hidden" '
  .user.type == "Bot" or (
    [.body // "" | gsub($hidden; if .fence or .ticks then "code" else "" end) | split("\n")[]]
    | (map(test("^ {0,3}#{1,6}\\s+\\W*proof\\b"; "i")) | index(true)) as $at
    | $at != null and (.[$at + 1:]
      | .[:(map(test("^ {0,3}#{1,2}\\s")) | index(true)) // length]
      | any(test("\\S"))))' <<<"$pull" || echo true)
if [ "$proof" != true ]; then
  echo "::warning title=No proof::Add a section 'Proof' to the description: what was tried and what came out, as a screenshot, a video, logs or test output. With nothing to show, write 'Nothing to show:' and why."
fi

links=$(jq -r --arg owner "$owner" --arg repo "${GITHUB_REPOSITORY#*/}" --arg hidden "$hidden" '
  .body // ""
  | gsub($hidden; " ")
  | [scan("(?i)\\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?|part of):?\\s+(?:https://github\\.com/([\\w.-]+)/([\\w.-]+)/issues/(\\d+)|(?:([\\w.-]+)/([\\w.-]+))?#(\\d+))\\b")
    | [.[0] // .[3] // $owner, .[1] // .[4] // $repo, .[2] // .[5]]
    | select(.[0] | ascii_downcase == ($owner | ascii_downcase))
    | "\(.[0])/\(.[1]) \(.[2])"]
  | unique | .[:10][]' <<<"$pull")

[ -n "$links" ] || fail "The description links no ticket"

says=
while read -r repo number; do
  if ! issue=$(gh api "repos/$repo/issues/$number" 2>/dev/null); then
    says+="$repo#$number does not exist, or this check cannot read it. "
  elif ! jq -e --arg owner "$owner" '.repository_url | test("/repos/\($owner)/"; "i")' <<<"$issue" >/dev/null; then
    says+="$repo#$number moved to another organisation. "
  elif jq -e .pull_request <<<"$issue" >/dev/null; then
    says+="$repo#$number is a pull request, not a ticket. "
  elif [ "$(jq -r .state <<<"$issue")" != open ]; then
    says+="$repo#$number is closed. "
  else
    pass "Ticket $repo#$number"
  fi
done <<<"$links"

fail "${says% }"

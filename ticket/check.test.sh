#!/usr/bin/env bash
# Runs check.sh against a fake `gh` that answers from files. Prints each case
# that goes wrong and exits 1 when there is one.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/api"

cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
for path; do :; done
path=${path%%\?*}
path=${path,,}
[ "$path" = .status ] && { echo "$COMPARED"; exit; }
cat "$FAKE_API/${path//\//_}" 2>/dev/null
EOF
chmod +x "$work/bin/gh"

issue() { # owner/repo number state [extra json]
  jq -n --arg r "$1" --arg s "$3" --argjson x "${4:-{\}}" \
    '{state: $s, repository_url: "https://api.github.com/repos/\($r)"} + $x' >"$work/api/repos_${1//\//_}_issues_$2"
}
issue acme/app 1 open
issue acme/app 2 closed
issue acme/app 3 open '{"pull_request": {}}'
issue acme/other 4 open
issue stranger/app 5 open
cp "$work/api/repos_stranger_app_issues_5" "$work/api/repos_acme_app_issues_5"

failed=0
check() { # expected author body [commits json]
  jq -n --arg a "$2" --arg b "$3" '{user: {login: $a}, body: $b, head: {sha: "abc"}}' >"$work/api/repos_acme_app_pulls_9"
  echo "${4:-[]}" >"$work/api/repos_acme_app_pulls_9_commits"
  local out code=pass
  out=$(PATH="$work/bin:$PATH" FAKE_API="$work/api" GITHUB_REPOSITORY=acme/app PR="${PR-9}" GITHUB_SHA=abc \
    GITHUB_REF="${REF:-refs/heads/main}" GITHUB_EVENT_NAME="${EVENT:-pull_request_target}" COMPARED="${COMPARED:-}" GITHUB_STEP_SUMMARY=/dev/null bash "$here/check.sh" 2>&1) || code=fail
  if [ "$code" != "$1" ]; then
    failed=1
    printf 'expected %s, got %s: %s\n  %s\n' "$1" "$code" "$3" "$out"
  fi
}

check pass me 'Closes #1'
check pass me 'closes: acme/app#1'
check pass me 'Part of https://github.com/acme/app/issues/1.'
check pass me 'Fixes #2, part of Acme/other#4'
check fail me ''
check fail me 'See #1'
check fail me 'Discloses #1'
check fail me 'Closes #2'
check fail me 'Closes #3'
check fail me 'Closes #5'
check fail me 'Closes #6'
check fail me 'Closes stranger/app#5'
check fail me '<!-- Closes #1 -->'
check fail me '<!-- Closes #1'
check fail me '`Closes #1`'
check fail me $'text\r\n```md\r\nCloses #1\r\n```\r\n'
check pass me $'```md\r\nCloses #2\r\n```\r\nCloses #1'
check pass me 'Strip `<!--` from it. Closes #1'
check pass me $'```\n<!-- open\n```\nCloses #1'
check pass me '```x``` is renamed. Closes #1'
check fail me '``Closes #1``'
check fail me $'> ```\n> Closes #1\n> ```'
check fail me $'```md\n```js\nCloses #1\n```'

commit() { # author committer verified parents
  jq -nc --arg a "$1" --arg c "$2" --argjson v "$3" --argjson p "$4" \
    '{author: {login: $a}, committer: {login: $c}, commit: {verification: {verified: $v}}, parents: [range($p)]}'
}
own=$(commit 'dependabot[bot]' web-flow true 1)
check pass 'dependabot[bot]' '' "[$own]"
check pass 'dependabot[bot]' '' "[$own,$(commit me web-flow true 2)]"
check fail 'dependabot[bot]' '' "[$own,$(commit me me true 1)]"
check fail 'dependabot[bot]' '' "[$own,$(commit 'dependabot[bot]' 'dependabot[bot]' false 1)]"
check pass 'dependabot[bot]' 'Closes #1' "[$own,$(commit me me true 1)]"
check fail 'renovate[bot]' ''

# The warning about proof, which never changes the result.
warns() { # yes|no body [author type]
  jq -n --arg b "$2" --arg t "${3:-User}" '{user: {login: "me", type: $t}, body: $b}' >"$work/api/repos_acme_app_pulls_9"
  local out said=no
  out=$(PATH="$work/bin:$PATH" FAKE_API="$work/api" GITHUB_REPOSITORY=acme/app PR=9 GITHUB_STEP_SUMMARY=/dev/null bash "$here/check.sh" 2>&1) || { failed=1; echo "failed on proof: $out"; }
  grep -q 'title=No proof' <<<"$out" && said=yes
  [ "$said" = "$1" ] || { failed=1; printf 'expected warning %s, got %s: %s\n' "$1" "$said" "$2"; }
}
warns yes 'Closes #1'
warns yes $'Closes #1\n## Proof\n\n## Details\nx'
warns yes $'Closes #1\r\n## Proof\r\n\r\n<!--\r\nWhat was tried.\r\n-->\r\n\r\n## Details\r\nx'
warns yes $'Closes #1\n<!--\n## Proof\nx\n-->'
warns no $'Closes #1\r\n## Proof\r\n\r\nThe page loads.\r\n'
warns no $'Closes #1\n### proof\n### Before\n![shot](x)\n## Details'
warns no $'Closes #1\n## Proof\nNothing to show: documentation.'
warns no $'Closes #1\nStrip `<!--` first.\n## Proof\nran it'
warns no $'Closes #1\n```\n<!-- x\n```\n## Proof\n```\n3 pass\n```'
warns yes $'Closes #1\n```\n## Proof\nx\n```'
warns no $'Closes #1\n ## **Proof**\nran it'
warns no 'Closes #1' Bot
warns yes "$(sed 's/<!-- Closes #12, or .*-->/Closes #1/' "$here/../.github/PULL_REQUEST_TEMPLATE.md")"

# Runs without a pull request.
PR='' EVENT=push check pass '' ''
PR='' EVENT=workflow_dispatch REF=refs/heads/topic check fail '' ''
PR='' EVENT=release REF=refs/tags/v1 COMPARED=behind check pass '' ''
PR='' EVENT=release REF=refs/tags/v1 COMPARED=ahead check fail '' ''

[ "$failed" = 0 ] && echo "all cases pass"
exit "$failed"

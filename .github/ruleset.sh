#!/usr/bin/env bash
set -euo pipefail

ruleset="$(cd "$(dirname "$0")" && pwd)/main-ruleset.json"
repo="${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"

check() {
  gh api "repos/$repo/rules/branches/main" | jq -e --slurpfile want "$ruleset" '
    [.[] | {type, parameters: (.parameters // {})}] as $live
    | [$want[0].rules[] | {type, parameters: (.parameters // {})}] as $file
    | [$file[] | . as $w
        | select(any($live[]; .type == $w.type
            and (.parameters as $p | $w.parameters | to_entries | all(.value == $p[.key]))) | not)
        | .type] as $differ
    | ([$live[].type] - [$file[].type]) as $extra
    | if ($differ + $extra) == [] then true
      else "main on \(env.repo) differs from main-ruleset.json. Not applied as written: \($differ). Live but not in the file: \($extra)\n" | halt_error(1)
      end' >/dev/null
  echo "main on $repo matches main-ruleset.json"
}

apply() {
  local login id
  login=$(gh api user --jq .login)
  if [ "$(gh api "repos/$repo" --jq .permissions.admin)" != true ]; then
    echo "$login is not an admin on $repo; run this with the repo owner's credentials" >&2
    exit 1
  fi
  echo "Applying main-ruleset.json to $repo as $login"
  id=$(gh api "repos/$repo/rulesets" --jq '.[] | select(.name == "main") | .id')
  if [ -n "$id" ]; then
    gh api -X PUT "repos/$repo/rulesets/$id" --input "$ruleset" >/dev/null
  else
    gh api -X POST "repos/$repo/rulesets" --input "$ruleset" >/dev/null
  fi
  gh api -X DELETE "repos/$repo/branches/main/protection" --silent 2>/dev/null || true
  check
}

export repo
case "${1:-}" in
  apply) apply ;;
  check) check ;;
  *) echo "usage: $0 apply|check" >&2; exit 2 ;;
esac

#!/usr/bin/env bash
# Builds profile/README.md: every repo in the organization, with its open pull requests listed under it.
# Needs GH_TOKEN with read access to the organization's repositories and pull requests.
set -euo pipefail
ORG="${ORG:-AI-Builder-Organization}"
OUT="${OUT:-profile/README.md}"
STATE="${PR_STATE:-open}"   # only changed for local testing
case "${GITHUB_REPOSITORY:-}" in *.github-private) WHO="Only organization members see this page." ;; *) WHO="This page is public: anyone on the internet can see it." ;; esac
NOW="$(TZ=Asia/Dubai date '+%d %b %Y, %H:%M') Dubai time"
MERGE_BADGE="https://img.shields.io/badge/Merge-%E2%86%92-2ea44f?style=for-the-badge"
REVIEW_BADGE="https://img.shields.io/badge/Review-%E2%86%92-6e7781?style=for-the-badge"

ci_state() { # $1 repo, $2 sha
  local runs
  runs=$(gh api "repos/$ORG/$1/commits/$2/check-runs?per_page=100" \
    --jq '[.check_runs[] | (.conclusion // .status)] | join(" ")' 2>/dev/null) || { echo "⚪ CI unknown"; return; }
  if [ -z "$runs" ]; then echo "⚪ No CI"
  elif grep -qE 'failure|cancelled|timed_out|action_required' <<<"$runs"; then echo "🔴 CI failing"
  elif grep -qE 'queued|in_progress|pending|waiting' <<<"$runs"; then echo "🟡 CI running"
  else echo "🟢 CI passing"; fi
}

merge_state() { # $1 repo, $2 number -> words for GitHub's mergeable_state
  local s
  s=$(gh api "repos/$ORG/$1/pulls/$2" --jq '.mergeable_state' 2>/dev/null || echo unknown)
  case "$s" in
    clean)    echo "✅ Ready to merge" ;;
    unstable) echo "⚠️ Mergeable, checks not all green" ;;
    blocked)  echo "⛔ Blocked (review or rule)" ;;
    behind)   echo "↻ Behind base, update branch" ;;
    dirty)    echo "❌ Merge conflict" ;;
    draft)    echo "📝 Draft" ;;
    *)        echo "… Being checked" ;;
  esac
}

REPOS="${REPOS_LIST:-$(gh api "orgs/$ORG/repos?per_page=100&sort=full_name" --paginate --jq '.[] | select(.archived|not) | .name')}"
TOTAL=0
BODY=""
for r in $REPOS; do
  meta=$(gh api "repos/$ORG/$r" --jq '[(.description // "" | gsub("\\|";"/")), .default_branch, .pushed_at[0:10]] | @tsv')
  IFS=$'\t' read -r desc branch pushed <<<"$meta"
  prs=$(gh api "repos/$ORG/$r/pulls?state=$STATE&per_page=100" \
    --jq '.[] | [.number, (.title|gsub("\\|";"/")), .base.ref, .head.ref, .user.login, .head.sha, .created_at[0:10]] | @tsv')
  n=$(grep -c . <<<"$prs" || true)
  TOTAL=$((TOTAL + n))
  BODY+=$'\n'"### 📁 [$r](https://github.com/$ORG/$r)"$'\n\n'
  BODY+="${desc:-No description} · default branch \`$branch\` · last push $pushed · [all PRs](https://github.com/$ORG/$r/pulls)"$'\n\n'
  if [ "$n" -eq 0 ]; then
    BODY+="_No open pull requests._"$'\n'
    continue
  fi
  BODY+="| Pull request | Into ← from | Status | Merge |"$'\n'
  BODY+="| --- | --- | --- | --- |"$'\n'
  while IFS=$'\t' read -r num title base head author sha created; do
    ci=$(ci_state "$r" "$sha")
    ms=$(merge_state "$r" "$num")
    url="https://github.com/$ORG/$r/pull/$num"
    case "$ms" in
      "✅"*|"⚠️"*) btn="[![Merge]($MERGE_BADGE)]($url#partial-pull-merging)" ;;
      *)          btn="[![Review]($REVIEW_BADGE)]($url)" ;;
    esac
    BODY+="| [#$num $title]($url)<br><sub>by $author · opened $created</sub> | \`$base\` ← \`$head\` | $ci<br>$ms | $btn |"$'\n'
  done <<<"$prs"
done

{
  echo "# AI-Builder-Organization"
  echo
  echo "**$TOTAL open pull request(s)** across all repositories. Updated about every 10 minutes, last at **$NOW**. $WHO"
  echo
  echo "> **Merge** opens the pull request at GitHub's merge box; the merge itself is one more click there, because GitHub does not allow a working merge button on this page. **Review** shows instead when a PR is not ready (conflict, failing checks, draft or blocked)."
  echo
  echo "## Repositories"
  printf '%s' "$BODY"
  echo
  echo "## Before you merge"
  echo
  echo "- Merge only when CI is 🟢 and the PR says what was tested on the CEO's PC."
  echo "- Feature work goes into \`develop\`. Only \`release/x.y.z\` and \`hotfix/x.y.z\` go into \`main\` (Policy 6.3)."
  echo "- Anything marked *pending CEO approval* in a PR needs a recorded CEO approval, not just a merge."
  echo
  echo "Governance: [policy](https://github.com/$ORG/applications-root/blob/main/docs/governance/organization-policy.md) · [architecture](https://github.com/$ORG/applications-root/blob/main/docs/architecture/high-level-architecture.md)"
} > "$OUT"
echo "Wrote $OUT ($TOTAL open PRs)"

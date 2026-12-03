#!/usr/bin/env bash
set -euo pipefail

# 检查覆盖上游的 skill 是否与上游最新版保持一致。
#
# 拉取上游 main（或第一个参数指定的 ref），逐行核对实际差异与预期覆盖。

REPO="$(cd "$(dirname "$0")/.." && pwd)"
UPSTREAM="mattpocock/skills"
REF="${1:-main}"

paths=(
  implement/SKILL.md
  implement/agents/openai.yaml
  implement-spec/SKILL.md
  implement-spec/agents/openai.yaml
)

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 同时记录上游原文和本地替换内容，以发现上游对同一行的更新。
cat > "$TMP/expected.diff" <<'DIFF'
--- upstream/implement/SKILL.md
+++ local/implement/SKILL.md
@@
-Once done, commit your work to the current branch.
+Once done, spawn one read-only subagent with the ticket context that calls the Skill tool with "open-code-review-delegate" to review the work. If the `ocr` CLI is missing, stop and report that review is blocked. Validate its findings, fix the valid ones, and rerun the affected tests.
@@
-Then call the Skill tool with "code-review" to review the work. Commit any fixes on top.
+Commit your work to the current branch, first running `git switch -c issue-<n>` (`<n>` being the ticket) when that is the default branch or a detached `HEAD`. Then call the Skill tool with "to-pr", passing the ticket reference, to deliver it as a pull request.
--- upstream/implement-spec/SKILL.md
+++ local/implement-spec/SKILL.md
@@
-7. Once all tickets are complete, call the Skill tool with `code-review` on the integration branch. Fix all issues raised by the code review in a single fresh **implementer subagent**.
+7. Once all tickets are complete, spawn one read-only subagent that calls the Skill tool with `open-code-review-delegate` on the integration branch. If the `ocr` CLI is missing, stop and report that review is blocked. Fix all valid issues raised by the code review in a single fresh **implementer subagent**.
@@
-8. If a draft PR exists, mark it ready for review. Otherwise, resolve each ticket the way the issue tracker closes work, and report the integration branch.
+8. If a draft PR exists, call the Skill tool with `to-pr` to verify the tickets and decide whether the PR stays a draft or goes ready. Otherwise, resolve each ticket the way the issue tracker closes work, and report the integration branch.
DIFF

# 依次精确匹配分支、标签；都不是则视为提交 SHA
sha="$(git ls-remote "https://github.com/$UPSTREAM" "refs/heads/$REF" "refs/tags/$REF" | cut -f1 | head -n1)"
sha="${sha:-$REF}"
[[ -n "$sha" ]] || { echo "✗ 无法解析上游 $REF"; exit 1; }

: > "$TMP/actual.diff"
for path in "${paths[@]}"; do
  upstream="$TMP/${path//\//_}"
  curl -fsSL "https://raw.githubusercontent.com/$UPSTREAM/$sha/skills/engineering/$path" -o "$upstream"

  if diff -U0 --label "upstream/$path" --label "local/$path" "$upstream" "$REPO/$path" > "$TMP/file.diff"; then
    continue
  else
    status=$?
    (( status == 1 )) || exit "$status"
  fi
  # 上游和本地同步增删其他行时，覆盖段落的行号可能变化。
  sed -E 's/^@@ .* @@$/@@/' "$TMP/file.diff" >> "$TMP/actual.diff"
done

if diff -u --label '预期覆盖' --label '实际覆盖' "$TMP/expected.diff" "$TMP/actual.diff"; then
  echo "通过：上游 $REF（${sha:0:7}）与本地的差异符合预期覆盖。"
else
  status=$?
  echo "✗ 上游 $REF（${sha:0:7}）与本地的差异偏离预期覆盖。" >&2
  exit "$status"
fi

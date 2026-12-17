#!/usr/bin/env bash
# Rebase this fork's commits onto the newest upstream release and (optionally) push.
#
# Upstream marks releases with "chore: release X.Y.Z" commits on main, not git
# tags, so this script tracks those commits. Fork main therefore only ever
# contains "newest upstream release + audited fork commits", never upstream
# main's in-between commits.
#
# Usage:
#   scripts/sync-upstream.sh           rebase onto the release, run tests locally
#   scripts/sync-upstream.sh --push    also force-push main to origin
set -euo pipefail
cd "$(dirname "$0")/.."

UPSTREAM=${UPSTREAM:-upstream}
BRANCH=${BRANCH:-main}
PUSH=false
if [ "${1:-}" = "--push" ]; then PUSH=true; fi

git fetch "$UPSTREAM"

# Newest release commit reachable from upstream main.
BASE=$(git rev-list --grep="^chore: release" -1 "$UPSTREAM/main" || true)
if [ -z "$BASE" ]; then
	echo "No upstream release commit found; falling back to upstream/main tip." >&2
	BASE="$UPSTREAM/main"
fi
BASE_VERSION=$(git show "$BASE":package.json | grep -m1 '"version"' | sed 's/[^0-9.]//g')
echo "Syncing ${BRANCH} onto upstream release ${BASE_VERSION} ($(git rev-parse --short "$BASE"))"

# Fork commits are everything between the merge base with upstream main and our branch.
FORK_POINT=$(git merge-base "$BRANCH" "$UPSTREAM/main")
COUNT=$(git rev-list --count "$FORK_POINT..$BRANCH")
if [ "$COUNT" -eq 0 ]; then
	echo "No fork commits to rebase; ${BRANCH} follows upstream releases exactly."
	exit 0
fi
echo "Replaying ${COUNT} fork commit(s) on top of ${BASE_VERSION}:"
git log --oneline "$FORK_POINT..$BRANCH"

# Stops on conflicts; resolve, `git rebase --continue`, then rerun this script.
git rebase --onto "$BASE" "$FORK_POINT" "$BRANCH"

echo "Running tests before publishing..."
npm test
npm run typecheck

echo "Result: $(git log --oneline "$BASE..$BRANCH" | head -5)"
if $PUSH; then
	git push --force-with-lease origin "$BRANCH"
	echo "Pushed ${BRANCH} to origin."
else
	echo "Dry run only. Review, then run with --push."
fi

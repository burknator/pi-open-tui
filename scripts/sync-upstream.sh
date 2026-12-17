#!/usr/bin/env bash
# Rebase this fork's commits onto the newest upstream release and (optionally) push.
#
# A release is the newest commit on upstream main carrying the highest
# package.json version. Upstream's release commit message has changed several
# times ("chore: release", "chore: bump version to", bare versions), so the
# version field is the only stable signal. Fork main therefore only ever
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

# Highest package.json version on upstream main; on equal versions the newest
# commit wins (rev-list is newest-first). Fails loudly instead of falling back
# to the upstream tip, which would silently track unreleased commits.
BASE=""
BASE_VERSION=""
for sha in $(git rev-list "$UPSTREAM/main" -- package.json); do
	version=$(git show "$sha":package.json 2>/dev/null | grep -m1 '"version"' | sed 's/[^0-9.]//g') || true
	if [ -n "$version" ] && { [ -z "$BASE_VERSION" ] || [ "$(printf '%s\n%s\n' "$version" "$BASE_VERSION" | sort -V | head -1)" = "$BASE_VERSION" ]; }; then
		BASE=$sha
		BASE_VERSION=$version
	fi
done
if [ -z "$BASE" ]; then
	echo "Could not find a package.json version on $UPSTREAM/main; aborting." >&2
	exit 1
fi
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

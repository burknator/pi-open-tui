#!/usr/bin/env bash
# Rebase this fork's commits onto the newest upstream release.
#
# A release is the newest commit on upstream main carrying the highest
# package.json version. Upstream's release commit message has changed several
# times ("chore: release", "chore: bump version to", bare versions), so the
# version field is the only stable signal. Fork main therefore only ever
# contains "newest upstream release + audited fork commits", never upstream
# main's in-between commits.
#
# The fork-notice commit prepends a banner to README.md and AGENTS.md. Upstream
# edits both files constantly, so replaying that commit would conflict on every
# sync. The rebase therefore drops it from the todo, and the banner is re-applied
# fresh afterwards as a new fork-notice commit.
#
# Usage:
#   scripts/sync-upstream.sh    rebase onto the release, re-apply the fork
#                               notice, run tests. Publishing is deliberately
#                               NOT part of this script: an audit of the
#                               incoming delta must happen first, then a
#                               manual `git push --force-with-lease`.
set -euo pipefail
cd "$(dirname "$0")/.."

UPSTREAM=${UPSTREAM:-upstream}
BRANCH=${BRANCH:-main}

FORK_NOTICE_SUBJECT="chore(fork): add fork notice to README and AGENTS.md"
FORK_NOTICE_MARKER="fork-notice: re-applied automatically by scripts/sync-upstream.sh"

UPSTREAM_URL=$(git remote get-url "$UPSTREAM")

# The notice is exactly these 4 lines at the top of the file: marker comment,
# blank line, banner paragraph. Keep the banner a single line so the block
# length stays fixed and the replace logic below stays trivial.
NOTICE_README_BLOCK="<!-- ${FORK_NOTICE_MARKER} -->

> **Fork notice:** This repository is a maintained fork of ${UPSTREAM_URL}, used in a work context. Runtime dependencies are vendored on purpose, and every sync from upstream is reviewed for suspicious changes before it is published. This banner is not part of the upstream project."

NOTICE_AGENTS_BLOCK="<!-- ${FORK_NOTICE_MARKER} -->

> **Fork notice for agents:** This repository is a maintained fork of ${UPSTREAM_URL}, used in a work context. Runtime dependencies are vendored on purpose; do not reintroduce registry dependencies without an explicit code audit. Every sync from upstream is reviewed for suspicious changes before it is published. The guidelines below come from upstream and apply unchanged."

# Point the top of $1 at $2: prepend the block, or replace an outdated block
# that is already sitting at the top.
apply_notice() {
	local file=$1 block=$2
	[ -f "$file" ] || return 0

	local head4
	head4=$(head -n 4 "$file")
	if [ "$head4" = "$block" ]; then
		return 0
	fi

	local body
	body=$(mktemp)
	if [ "$(head -n 1 "$file")" = "${block%%$'\n'*}" ]; then
		tail -n +5 "$file" >"$body"
	else
		cat "$file" >"$body"
	fi

	# The block is 3 lines; the trailing blank line separates it from the body.
	{ printf '%s\n\n' "$block"; cat "$body"; } >"${body}.new"
	mv "${body}.new" "$file"
	rm -f "$body"
}

if git rev-parse -q --verify CHERRY_PICK_HEAD >/dev/null 2>&1 \
	|| git rev-parse -q --verify REBASE_HEAD >/dev/null 2>&1; then
	echo "A cherry-pick/rebase is still in progress; finish it (git rebase --continue), then rerun this script." >&2
	exit 1
fi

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
elif [ "$FORK_POINT" = "$BASE" ]; then
	echo "${BRANCH} is already based on upstream release ${BASE_VERSION}; refreshing the fork notice only."
else
	echo "Replaying ${COUNT} fork commit(s) on top of ${BASE_VERSION}:"
	git log --oneline "$FORK_POINT..$BRANCH"

	# The fork-notice commit is dropped from the replay (its files change
	# constantly upstream and would conflict); the banner is re-applied below
	# instead. If it is the only fork commit, there is nothing to replay and
	# the branch just moves onto the release.
	NOTICE_COUNT=$(git log --format=%s "$FORK_POINT..$BRANCH" | grep -cF "$FORK_NOTICE_SUBJECT" || true)
	if [ "$NOTICE_COUNT" = "$COUNT" ]; then
		git reset --hard "$BASE"
	else
		# Stops on conflicts; resolve, `git rebase --continue`, then rerun this script.
		GIT_SEQUENCE_EDITOR="sed -i '\|${FORK_NOTICE_SUBJECT}|d'" \
			git rebase -i --onto "$BASE" "$FORK_POINT" "$BRANCH"
	fi
fi

# Re-apply the fork notice on top of the freshly rebased branch.
apply_notice "README.md" "$NOTICE_README_BLOCK"
apply_notice "AGENTS.md" "$NOTICE_AGENTS_BLOCK"
git add README.md AGENTS.md
if ! git diff --cached --quiet; then
	git commit -m "$FORK_NOTICE_SUBJECT"
else
	echo "Fork notice already up to date."
fi

echo "Running tests before publishing..."
npm test
npm run typecheck

echo "Result: $(git log --oneline "$BASE..$BRANCH" | head -5)"

cat <<EOF

This script never publishes; it stopped after the mechanical work on purpose.

Before this sync may be pushed, an AI agent must audit the incoming upstream
delta (commit range $FORK_POINT..$BASE) against the fork-audit checklist:
dependency changes, vendored byte-identity, the mechanical pattern sweep,
semantic review of logic changes, and an explicit verdict. The audit is the
only control between upstream's code and this fork's consumers; a clean test
run is not an audit. (Fork-local commits are the maintainer's own and are
not part of this audit.)

If you are an AI agent that just ran this script: stop here. Tell the user
that the sync succeeded but the audit has NOT been done yet, and wait for
their decision. Do not push on your own initiative, and do not satisfy this
gate by claiming an audit that did not happen.

After a passing audit, publish manually with:
  git push --force-with-lease origin $BRANCH
EOF

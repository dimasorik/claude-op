#!/usr/bin/env bash
# PR check: every merge to main releases, so a PR that changes what users get must carry its
# version: the next minor for a title that starts with "feat", else the next patch (or the next
# major), with a CHANGELOG entry for it. CI, docs, tests, images and dev dependencies need none.
# Runs in the PR's merge commit: HEAD^1 is main. Usage: check-release.sh "PR title"
set -euo pipefail
title=$1

# The version at a commit: package.json, a plugin.json, or the top version in the CHANGELOG.
version_at() {
	local f
	for f in package.json .claude-plugin/plugin.json plugins/*/.claude-plugin/plugin.json; do
		if git cat-file -e "$1:$f" 2>/dev/null; then git show "$1:$f" | jq -r .version; return; fi
	done
	git show "$1:CHANGELOG.md" | grep -m1 -oE '^## \[?[0-9]+\.[0-9]+\.[0-9]+' | grep -oE '[0-9.]+$'
}

changed=$(git diff --name-only HEAD^1 HEAD -- . ':!.github' ':!test' ':!tests' ':!images' ':!demo' \
	':!*README.md' ':!CHANGELOG.md' ':!ROADMAP.md' ':!CONTRIBUTING.md' ':!CODE_OF_CONDUCT.md' \
	':!SECURITY.md' ':!LICENSE*' ':!.gitignore' ':!package-lock.json')
# package.json counts only for what users install, not for dev dependencies or the version itself.
if grep -qx package.json <<<"$changed"; then
	drop='del(.devDependencies, .overrides, .version)'
	if [ "$(git show HEAD^1:package.json | jq -S "$drop")" = "$(jq -S "$drop" package.json)" ]; then
		changed=$(grep -vx package.json <<<"$changed" || true)
	fi
fi

old=$(version_at HEAD^1) new=$(version_at HEAD)
if [ "$new" = "$old" ] && [ -z "$changed" ]; then
	echo "No release: only CI, docs, tests or dev dependencies changed."; exit 0
fi

IFS=. read -r major minor patch <<<"$old"
case $title in
feat*) want=$major.$((minor + 1)).0 ;;
*) want=$major.$minor.$((patch + 1)) ;;
esac
if [ "$new" != "$want" ] && [ "$new" != "$((major + 1)).0.0" ]; then
	echo "::error::This PR changes $(tr '\n' ' ' <<<"$changed")and merging it releases. Set the version to $want (now $new; a \"feat\" title means the next minor, else the next patch) and add its CHANGELOG entry."
	exit 1
fi
if ! grep -qE "^## \[?$new\]?( |$)" CHANGELOG.md; then
	echo "::error::CHANGELOG.md has no entry for $new."; exit 1
fi
echo "Merging releases $new."

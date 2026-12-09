#!/usr/bin/env bash
# Bumps the patch version, commits `chore: bump version to X [skip ci]`, tags vX and pushes both to main in one
# atomic push, as the old Forgejo job did before publishing. release_token (fine-grained PAT: contents) is the only
# secret here; only npm (`npm version --ignore-scripts`, which runs no package script) and git run.
# Safe to re-run: the bump is skipped when
#   - PUBLISH_ONLY is set (the recovery run only publishes),
#   - the commit is not the tip of main (a newer push has its own pipeline, and this push could not fast-forward),
#   - the commit is itself a bump commit.
# The bump starts from the highest of package.json's version, the newest vX.Y.Z tag and the version npm has published:
# the Forgejo job published and tagged on Forgejo and sometimes never pushed its bump commit, so package.json can sit behind
# the registry (it did: main at 1.1.27, npm at 1.1.28), and a bump from package.json alone would aim at a version npm
# already holds. An existing tag for the new version is still an error.
# A DRY_RUN run does everything locally and checks write access with `git push --dry-run`.
set -euo pipefail
. .woodpecker/scripts/lib.sh
: "${GH_TOKEN:?the release_token secret is empty}"
if [ "$CI_PIPELINE_EVENT" = manual ] && ! dry_run && ! publish_only; then
  echo "FATAL: a manual run needs DRY_RUN=1 or PUBLISH_ONLY=1" >&2
  exit 1
fi
if ! dry_run && [ "$CI_COMMIT_BRANCH" != main ]; then
  echo "FATAL: a real release runs on branch main (this is $CI_COMMIT_BRANCH); use DRY_RUN=1 elsewhere" >&2
  exit 1
fi
if publish_only; then echo "PUBLISH_ONLY: no version bump"; exit 0; fi

url="$(authed_url "$GH_TOKEN")"
g() { git -c core.hooksPath=/dev/null -c core.fsmonitor=false -c credential.helper= "$@"; }

if ! dry_run; then
  tip="$(g ls-remote "$url" refs/heads/main | cut -f1)"
  if [ "$tip" != "$CI_COMMIT_SHA" ]; then
    echo "main is at ${tip:-nothing}, not at $CI_COMMIT_SHA: a newer push bumps and publishes; no bump here"
    exit 0
  fi
  case "$(g log -1 --format=%s)" in
    "chore: bump version to "*) echo "this commit is a version bump: no bump"; exit 0 ;;
  esac
fi

g config user.name "woodpecker-ci"
g config user.email "woodpecker@spare-cycles"
current="$(node -p "require('./package.json').version")"
name="$(node -p "require('./package.json').name")"
newest_tag="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n 1)"
published="$(npm view "$name" version 2>/dev/null || true)"
base="$(printf '%s\n' "$current" "${newest_tag#v}" "$published" | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1)"
if [ "$base" != "$current" ]; then
  echo "package.json is at $current; the newest tag is ${newest_tag:-none} and npm has ${published:-nothing}: bumping from $base"
  current="$base"
  npm version "$current" --no-git-tag-version --allow-same-version --ignore-scripts >/dev/null
fi
npm version patch --no-git-tag-version --ignore-scripts >/dev/null
new="$(node -p "require('./package.json').version")"
echo "version: $current -> $new"
if g ls-remote --exit-code --tags "$url" "refs/tags/v$new" >/dev/null 2>&1; then
  echo "FATAL: tag v$new already exists on origin although package.json is at $current" >&2
  exit 1
fi
g add package.json package-lock.json
g commit -q -m "chore: bump version to $new [skip ci]"
g tag "v$new"
if dry_run; then
  g push --dry-run --atomic "$url" HEAD:refs/heads/main "refs/tags/v$new"
  echo "dry run: would push the bump commit and tag v$new to main"
else
  g push --atomic "$url" HEAD:refs/heads/main "refs/tags/v$new"
  echo "pushed the bump commit and tag v$new to main"
fi

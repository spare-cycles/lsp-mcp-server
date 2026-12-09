#!/usr/bin/env bash
# Sourced by the release scripts. DRY_RUN and PUBLISH_ONLY are the variables of a manual run: empty, 0 and
# false are off, anything else is on.
flag() { case "${1:-}" in ''|0|false) return 1 ;; *) return 0 ;; esac; }
dry_run() { flag "${DRY_RUN:-}"; }
publish_only() { flag "${PUBLISH_ONLY:-}"; }
# The repository's clone URL with the token as credentials, for a git push that bypasses the clone's own remote.
authed_url() { printf 'https://x-access-token:%s@%s' "$1" "${CI_REPO_CLONE_URL#https://}"; }

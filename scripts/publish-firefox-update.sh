#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
XPI_PATH="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
REMOTE="$2"
FEED_REF="refs/heads/firefox-updates"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT

for attempt in 1 2 3; do
  feed_repo="$TEMP_DIR/$attempt"
  git init --quiet "$feed_repo"
  git -C "$feed_repo" config user.name "github-actions[bot]"
  git -C "$feed_repo" config user.email "41898282+github-actions[bot]@users.noreply.github.com"

  previous=""
  if git ls-remote --exit-code "$REMOTE" "$FEED_REF" >/dev/null; then
    git -C "$feed_repo" fetch --quiet "$REMOTE" "$FEED_REF"
    git -C "$feed_repo" checkout --quiet --detach FETCH_HEAD
    previous="$feed_repo/updates.json"
  elif [[ "$?" -ne 2 ]]; then
    exit 1
  fi

  node "$SCRIPT_DIR/firefox-update-manifest.cjs" "$XPI_PATH" ${previous:+"$previous"} \
    > "$feed_repo/updates.next.json"
  mv "$feed_repo/updates.next.json" "$feed_repo/updates.json"
  git -C "$feed_repo" add updates.json
  if git -C "$feed_repo" diff --cached --quiet; then
    exit 0
  fi

  git -C "$feed_repo" commit --quiet -m "Publish Firefox update for $(basename "$XPI_PATH")"
  # If a different release published first, retry on top of its feed commit.
  if git -C "$feed_repo" push "$REMOTE" "HEAD:$FEED_REF"; then
    exit 0
  fi
done

echo "Could not publish the Firefox update feed after three attempts." >&2
exit 1

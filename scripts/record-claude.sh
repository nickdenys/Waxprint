#!/usr/bin/env bash
# Records Claude's replies for the tests. The tests write each request they
# have no reply for to WaxprintTests/TestData/claude/requests; this sends each
# one to the Messages API and saves the reply next to it. Needs ANTHROPIC_API_KEY.
#
#   ANTHROPIC_API_KEY=… scripts/record-claude.sh
set -euo pipefail

: "${ANTHROPIC_API_KEY:?Set ANTHROPIC_API_KEY}"
DIR="$(cd "$(dirname "$0")/.." && pwd)/WaxprintTests/TestData/claude"
shopt -s nullglob

for request in "$DIR"/requests/*.json; do
  name="$(basename "$request")"
  curl -sSf https://api.anthropic.com/v1/messages \
    -H "x-api-key: $ANTHROPIC_API_KEY" \
    -H "anthropic-version: 2023-06-01" \
    -H "content-type: application/json" \
    --data-binary @"$request" > "$DIR/$name"
  rm "$request"
  echo "recorded $name"
done

#!/usr/bin/env bash
# Downloads the Discogs data the tests run against (see docs/backlog.md).
# For each barcoded test record: the app's barcode search, plus full details
# for every release that search returns. Needs DISCOGS_TOKEN.
#
#   DISCOGS_TOKEN=… scripts/fetch-testdata.sh
set -euo pipefail

: "${DISCOGS_TOKEN:?Set DISCOGS_TOKEN}"
OUT="$(cd "$(dirname "$0")/.." && pwd)/WaxprintTests/TestData"
UA='Waxprint/0.1 +https://github.com/nickdenys/Waxprint'
mkdir -p "$OUT/search" "$OUT/releases"

# Stay well under 60 requests a minute.
api() {
  sleep 1.3
  curl -sf -A "$UA" -H "Authorization: Discogs token=$DISCOGS_TOKEN" "https://api.discogs.com/$1"
}

# release ID and the barcode the app would search with (digits only, as scanned).
records=(
  "22397635 0602567098348"
  "14186441 0602577915123"
  "12770560 0602567696865"
  "25885156 5099902988016"
  "30448664 4099964007558"
  "26830400 0018771214519"
  "3738125 0753088401473"
  "10136969 0889397107000"
  "35764129 4988031841983"
  "17031126 0190295140625"
)

echo '[' > "$OUT/barcoded.json.tmp"
first=1
for entry in "${records[@]}"; do
  read -r id barcode <<<"$entry"
  api "database/search?barcode=$barcode&type=release&format=Vinyl&per_page=100" | jq . > "$OUT/search/$barcode.json"
  [ $first -eq 1 ] || echo ',' >> "$OUT/barcoded.json.tmp"
  first=0
  printf '{"release": %s, "barcode": "%s"}' "$id" "$barcode" >> "$OUT/barcoded.json.tmp"
  for candidate in $(jq -r '.results[].id' "$OUT/search/$barcode.json"); do
    file="$OUT/releases/$candidate.json"
    [ -s "$file" ] || api "releases/$candidate" | jq . > "$file"
  done
  echo "$id $barcode: $(jq '.results | length' "$OUT/search/$barcode.json") candidates"
done
echo ']' >> "$OUT/barcoded.json.tmp"
jq . "$OUT/barcoded.json.tmp" > "$OUT/barcoded.json" && rm "$OUT/barcoded.json.tmp"

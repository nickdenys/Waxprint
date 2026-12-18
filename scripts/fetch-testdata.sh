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

# Records without a barcode: the release, its master's vinyl versions (what
# artist and title lead to), and a search by its catalog number.
mkdir -p "$OUT/versions"
nobarcode=(649306 16062221 9131502 3352599 4730551 387851 5377358 945645 5749729 13580485)
trim='{id, title, country, year, labels: [.labels[]? | {name, catno}], formats, identifiers, companies: [.companies[]? | {name, entity_type_name}]}'
echo '[' > "$OUT/nobarcode.json.tmp"
first=1
for id in "${nobarcode[@]}"; do
  file="$OUT/releases/$id.json"
  [ -s "$file" ] || api "releases/$id" | jq "$trim + {master_id}" > "$file"
  master=$(jq -r '.master_id' "$file")
  catno=$(jq -r '.labels[0].catno' "$file")
  if [ ! -s "$OUT/versions/$master.json" ]; then
    page=1; pages=1; echo '[]' > "$OUT/versions/$master.json.tmp"
    while [ "$page" -le "$pages" ]; do
      api "masters/$master/versions?format=Vinyl&per_page=100&page=$page" > /tmp/versions-page.json
      pages=$(jq '.pagination.pages' /tmp/versions-page.json)
      jq -s '.[0] + [.[1].versions[] | {id, title, label, country, format, catno, released, thumb}]' \
        "$OUT/versions/$master.json.tmp" /tmp/versions-page.json > "$OUT/versions/$master.json.next"
      mv "$OUT/versions/$master.json.next" "$OUT/versions/$master.json.tmp"
      page=$((page + 1))
    done
    jq '{versions: .}' "$OUT/versions/$master.json.tmp" > "$OUT/versions/$master.json" && rm "$OUT/versions/$master.json.tmp"
  fi
  slug=$(printf %s "$catno" | tr -c 'A-Za-z0-9' '_')
  if [ ! -s "$OUT/search/catno-$slug.json" ]; then
    page=1; pages=1; echo '[]' > /tmp/catno.json
    while [ "$page" -le "$pages" ]; do
      api "database/search?catno=$(jq -rn --arg c "$catno" '$c|@uri')&type=release&format=Vinyl&per_page=100&page=$page" > /tmp/catno-page.json
      pages=$(jq '.pagination.pages' /tmp/catno-page.json)
      jq -s '.[0] + [.[1].results[] | {id, title, country, year, label, catno, format, thumb}]' /tmp/catno.json /tmp/catno-page.json > /tmp/catno.next
      mv /tmp/catno.next /tmp/catno.json
      page=$((page + 1))
    done
    jq '{results: .}' /tmp/catno.json > "$OUT/search/catno-$slug.json"
  fi
  [ $first -eq 1 ] || echo ',' >> "$OUT/nobarcode.json.tmp"
  first=0
  printf '{"release": %s, "master": %s, "catno": "%s", "catnoFile": "catno-%s"}' "$id" "$master" "$catno" "$slug" >> "$OUT/nobarcode.json.tmp"
  echo "$id master $master: $(jq '.versions | length' "$OUT/versions/$master.json") versions; catno $catno: $(jq '.results | length' "$OUT/search/catno-$slug.json") results, found=$(jq --argjson id "$id" '[.results[].id] | index($id) != null' "$OUT/search/catno-$slug.json")"
done
echo ']' >> "$OUT/nobarcode.json.tmp"
jq . "$OUT/nobarcode.json.tmp" > "$OUT/nobarcode.json" && rm "$OUT/nobarcode.json.tmp"

# Full details for the versions the tests narrow down to (30 or fewer left),
# listed one ID per line in details-needed.txt; trimmed to what the app reads.
touch "$OUT/details-needed.txt"
while read -r id; do
  [ -n "$id" ] && [ ! -s "$OUT/releases/$id.json" ] && api "releases/$id" | jq "$trim" > "$OUT/releases/$id.json"
done < "$OUT/details-needed.txt"

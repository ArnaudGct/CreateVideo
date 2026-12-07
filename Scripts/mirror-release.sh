#!/usr/bin/env bash
set -euo pipefail
: "${CREATEVIDEO_PUBLISH_KEY:?Clé de publication manquante}"
repository=${REPO:?Dépôt GitHub manquant}
api="repos/$repository/releases"
destination="https://tracker.arnaudgct.fr/api/distribution/createvideo"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
if ! gh api "$api/latest" > "$temp/release.json"; then
    gh api "$api" --paginate --slurp | jq -e 'all(.[][]; .draft or .prerelease)' >/dev/null
    curl -fsS -X DELETE -H "Authorization: Bearer $CREATEVIDEO_PUBLISH_KEY" "$destination"
    exit
fi
version=$(jq -er '.tag_name | capture("^v?(?<v>(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*))$").v' "$temp/release.json")
filename="CreateVideo-v$version.dmg"
digest=$(jq -er --arg n "$filename" 'first(.assets[] | select(.name == $n and .state == "uploaded" and .size > 0)) | .digest | select(test("^sha256:[a-f0-9]{64}$")) | .[7:]' "$temp/release.json")
tag=$(jq -er '.tag_name' "$temp/release.json")
gh release download "$tag" --repo "$repository" --pattern "$filename" --dir "$temp"
echo "$digest  $temp/$filename" | sha256sum --check
curl -fsS --retry 3 -T "$temp/$filename" -H "Authorization: Bearer $CREATEVIDEO_PUBLISH_KEY" \
    -H "X-CreateVideo-Version: $version" -H "X-CreateVideo-SHA256: $digest" "$destination"

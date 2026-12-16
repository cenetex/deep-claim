#!/bin/bash
# Uploads Deep Claim's Web build and Scripted Lobby to Blazium with the key on the clipboard.
# The key is never shown or saved.
set -u
cd "$(dirname "$0")/.."
version="${1:-0.1.0}"
if [ ! -f dist/blazium/web/index.html ]; then
  echo "No Web build found at dist/blazium/web/index.html."
  echo "Export the Web preset from Blazium Engine first, then run this script again."
  exit 1
fi
node blazium/gen-addfiles.mjs --dir dist/blazium/web --version "$version" || exit 1
words=$(pbpaste | tr -s '[:space:]' '\n' | grep -E '^[A-Za-z0-9_-]{24,}$' | grep -vE '^(BLAZIUM_|X-)')
BLAZIUM_ACCESS_TOKEN=$(echo "$words" | sed -n 1p)
BLAZIUM_SECRET_KEY=$(echo "$words" | sed -n 2p)
if [ -z "$BLAZIUM_ACCESS_TOKEN" ] || [ -z "$BLAZIUM_SECRET_KEY" ]; then
  echo "The clipboard does not hold both parts of the key. Copy the whole key box, then run this again."
  exit 1
fi
export BLAZIUM_ACCESS_TOKEN BLAZIUM_SECRET_KEY
c() { npx --yes @blazium-games/cli@0.1.36 "$@"; }
c info > /dev/null || { echo "That key did not work. Nothing was uploaded."; exit 1; }
echo "The key works. Uploading Deep Claim $version."
(
  cd dist/blazium/web
  c addfiles --asset addfiles.yml 2>&1 | tee ../upload.log
  exit "${PIPESTATUS[0]}"
) || { echo "The Web build upload failed."; exit 1; }
echo "Publishing Scripted Lobby pack."
c lobby publish --dir blazium/lobby --type scripted || { echo "The lobby publish failed."; exit 1; }
pbcopy < /dev/null
echo "Done."

#!/bin/sh
# Copies the shared app (HTML, JS, games) from the Android repo into Web/.
# Run it after changing anything in the Android repo's assets, then commit both repos.
# Pass --videos to also copy the 577 MB of lesson videos (kept out of git here).
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
android="${MATIX_ANDROID:-$here/../Matix-the-Math-Club-Android}"
src="$android/app/src/main/assets"
[ -f "$src/app.html" ] || { echo "Android repo not found at $android"; exit 1; }
rsync -a --delete --exclude 'vids/' "$src/" "$here/Web/"
if [ "$1" = "--videos" ]; then
  rsync -a --delete "$android/vids_pack/src/main/assets/vids/" "$here/Web/vids/"
fi
echo "Web/ is up to date."

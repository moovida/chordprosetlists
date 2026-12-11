#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

if [[ $# -gt 0 ]]; then
  tag=$1
elif ! tag=$(git describe --tags --abbrev=0 2>/dev/null); then
  printf 'No Git tag found for this checkout. Fetch the release tags before building.\n' >&2
  exit 1
fi
version=${tag//\//-}

flutter build apk --release --build-name "$version"

apk="chordprosetlists_${version}.apk"
cp -- build/app/outputs/flutter-apk/app-release.apk "$apk"
printf 'APK saved to %s/%s\n' "$PWD" "$apk"

#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

app_name=$(awk '$1 == "name:" { print $2; exit }' pubspec.yaml)
version=$(awk '$1 == "version:" { print $2; exit }' pubspec.yaml)
version_name=${version%%+*}
if [[ -z "$app_name" || -z "$version_name" ]]; then
  printf 'Missing app name or version in pubspec.yaml.\n' >&2
  exit 1
fi

flutter build apk --release

apk="${app_name}_${version_name}.apk"
cp -- build/app/outputs/flutter-apk/app-release.apk "$apk"
printf 'APK saved to %s/%s\n' "$PWD" "$apk"

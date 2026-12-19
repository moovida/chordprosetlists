#!/usr/bin/env bash
# Build the Linux release and install it for the current user, so that
# `chordprosetlists` can be run from the terminal.
#
# Usage: ./build_linux.sh [tag]
#   Installs the bundle to $PREFIX/share/chordprosetlists and links the
#   binary into $PREFIX/bin (PREFIX defaults to ~/.local).
#   Set NO_INSTALL=1 to only build.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

app=chordprosetlists
prefix=${PREFIX:-$HOME/.local}
install_dir="$prefix/share/$app"
bin_dir="$prefix/bin"

if [[ $# -gt 0 ]]; then
  tag=$1
else
  tag=$(git describe --tags --abbrev=0 2>/dev/null || true)
fi
version=${tag#v}
version=${version//\//-}

flutter_args=(linux --release)
if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  flutter_args+=(--build-name "$version")
fi
flutter build "${flutter_args[@]}"

bundle=$(find build/linux -path '*/release/bundle' -type d | head -n 1)
if [[ -z "$bundle" || ! -x "$bundle/$app" ]]; then
  printf 'Could not find the built bundle under build/linux.\n' >&2
  exit 1
fi
printf 'Built bundle: %s/%s\n' "$PWD" "$bundle"

if [[ "${NO_INSTALL:-}" == 1 ]]; then
  exit 0
fi

# Replace the previous install with the new bundle.
rm -rf -- "$install_dir"
mkdir -p -- "$install_dir" "$bin_dir"
cp -a -- "$bundle/." "$install_dir/"
ln -sfn -- "$install_dir/$app" "$bin_dir/$app"

# Desktop launcher entry, so it also shows up in the application menu.
apps_dir="$prefix/share/applications"
icon="$PWD/assets/app_icon.png"
if [[ -f "$icon" ]]; then
  cp -- "$icon" "$install_dir/app_icon.png"
  icon="$install_dir/app_icon.png"
fi
mkdir -p -- "$apps_dir"
cat > "$apps_dir/eu.gantdev.$app.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=ChordPro Setlists
Exec=$install_dir/$app
Icon=$icon
Terminal=false
Categories=AudioVideo;Audio;Music;
StartupWMClass=eu.gantdev.$app
EOF

printf 'Installed to %s\n' "$install_dir"
printf 'Linked %s/%s\n' "$bin_dir" "$app"
case ":$PATH:" in
  *":$bin_dir:"*) printf 'Run it with: %s\n' "$app" ;;
  *) printf 'Note: %s is not in your PATH; add it to run "%s" directly.\n' "$bin_dir" "$app" ;;
esac

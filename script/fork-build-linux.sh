#!/usr/bin/env bash
# Build and package the OpenCode Rune desktop for Linux with the Ubuntu 20.04
# (glibc 2.31) baseline. This mirrors the `Build and package Linux desktop` step in
# .github/workflows/_build-desktop.yml, minus the artifacts that need upstream's
# AWS release environment: the CLI is fetched from npm by package-linux.sh, and
# the browser/office engines are disabled (see BUILD_CHANNEL below).
#
# Usage (from the repository root):
#   OPENCODE_RUNE_VERSION=1.0.124 bash script/fork-build-linux.sh x64 out
#
# Env:
#   OPENCODE_RUNE_VERSION  required, version to stamp into the app
#   OUT_DIR                optional, output directory (or pass as $2)

set -euo pipefail

ARCH=${1:?usage: fork-build-linux.sh <x64|arm64> <out-dir>}
OUT=${2:-${OUT_DIR:-dist/fork-desktop}}
case "$ARCH" in
  x64|arm64) ;;
  *) echo "Unsupported arch: $ARCH" >&2; exit 2 ;;
esac

VERSION=${OPENCODE_RUNE_VERSION:?OPENCODE_RUNE_VERSION is required}
# Upstream's stable/dev channels point the browser/office panes at an engine feed on
# opencode.ai that is only populated during upstream's own release. The fork cannot
# publish there, so use the beta channel: its compiled-in engine source is empty,
# which disables the on-demand browser/office sidecars while leaving the rest of the
# desktop (sessions, terminal, composer, plugins) fully functional. package-linux.sh
# still builds the deb/rpm/AppImage with the glibc 2.31 (Ubuntu 20.04) baseline.
BUILD_CHANNEL=beta

# Upstream builds with a profile that keeps the binary small enough for a release.
PROFILE=release-quick

repo_root=$(cd "$(dirname "$0")/.." && pwd)
desktop="$repo_root/packages/desktop"
out=$(mkdir -p "$OUT" && cd "$OUT" && pwd)

cd "$desktop"

# Beta builds compile with an empty engine source, so the browser/office sidecars
# are disabled and no real engine archives are downloaded. The build script still
# requires format-valid pins; supply inert zero hashes (they are never matched
# because there is no source to install from).
zero=0000000000000000000000000000000000000000000000000000000000000000
b_sha=$zero c_sha=$zero o_sha=$zero
export OPENCODE_BROWSER_ENGINE_TRUST="sha256:$b_sha"
export OPENCODE_BROWSER_CEF_TRUST="sha256:$c_sha"
export OPENCODE_OFFICE_ENGINE_TRUST="sha256:$o_sha"

apps/desktop/scripts/set-crate-version.sh "$PWD" "$VERSION"
# The desktop compiles the version/channel banner from OPENCODE_RUNE_VERSION and
# OPENCODE_RUNE_BUILD_CHANNEL as option_env! constants; without them at compile
# time the binary reports "(local)" and package-linux.sh's version check fails.
OPENCODE_RUNE_VERSION="$VERSION" \
OPENCODE_RUNE_BUILD_CHANNEL="$BUILD_CHANNEL" \
  cargo build --locked -p opencode-desktop --profile "$PROFILE"

raw="$out/raw"
mkdir -p "$raw"
jq -n --arg w "$b_sha" --arg c "$c_sha" --arg o "$o_sha" \
  '{browser_wrapper_sha256: $w, browser_cef_sha256: $c, office_sha256: $o}' > "$out/linux-engine-pins.json"

OPENCODE_RUNE_VERSION="$VERSION" \
OPENCODE_RUNE_BUILD_CHANNEL="$BUILD_CHANNEL" \
OPENCODE_RUNE_MAX_GLIBC=2.31 \
OPENCODE_LINUX_REQUIRE_ZST=1 \
  bash apps/desktop/scripts/package-linux.sh "target/$PROFILE/opencode-desktop" "$raw"

stem="$raw/OpenCode-Rune-$VERSION-linux-$ARCH"
if [ "$ARCH" = x64 ]; then
  mv "$stem.AppImage" "$out/opencode-desktop-linux-x86_64.AppImage"
  mv "$stem.deb" "$out/opencode-desktop-linux-amd64.deb"
  mv "$stem.rpm" "$out/opencode-desktop-linux-x86_64.rpm"
  mv "$stem.tar.zst" "$out/opencode-desktop-linux-x86_64.tar.zst"
else
  mv "$stem.AppImage" "$out/opencode-desktop-linux-arm64.AppImage"
  mv "$stem.deb" "$out/opencode-desktop-linux-arm64.deb"
  mv "$stem.rpm" "$out/opencode-desktop-linux-aarch64.rpm"
  mv "$stem.tar.zst" "$out/opencode-desktop-linux-arm64.tar.zst"
fi

echo "Packaged Linux $ARCH artifacts into $out"

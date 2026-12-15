#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Mirandro"
MIN_MACOS_VERSION="14.0"
DIST_DIR="$ROOT/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_SOURCE="$ROOT/Resources/AppIcon.icns"
FONT_SOURCE="$ROOT/Resources/Fonts"
INSTALL_DIR="/Applications/$APP_NAME.app"
INSTALL=false
NATIVE_ONLY=false

usage() {
	cat <<EOF
Usage: $(basename "$0") [--install] [--arch-native|--fast]

Builds $APP_NAME.app in dist/ as a macOS Universal Binary (arm64 + x86_64,
minimum macOS $MIN_MACOS_VERSION) and ad-hoc signs it.
  --install      Also copy the app to $INSTALL_DIR
  --arch-native  Build only the host architecture for faster local iteration
  --fast         Alias for --arch-native
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--install) INSTALL=true ;;
		--arch-native|--fast) NATIVE_ONLY=true ;;
		-h|--help) usage; exit 0 ;;
		*) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
	esac
	shift
done

if [[ ! -f "$ICON_SOURCE" ]]; then
	echo "Missing icon: $ICON_SOURCE" >&2
	echo "Generate it with scripts/make_icon.swift first." >&2
	exit 1
fi

SOURCE_FILES=("$ROOT"/Sources/*.swift)
if [[ ${#SOURCE_FILES[@]} -eq 0 || ! -f "${SOURCE_FILES[0]}" ]]; then
	echo "No Swift sources found in $ROOT/Sources" >&2
	exit 1
fi

BUILD_TMP=""
cleanup() {
	if [[ -n "$BUILD_TMP" && -d "$BUILD_TMP" ]]; then
		rm -rf "$BUILD_TMP"
	fi
}
trap cleanup EXIT

mkdir -p "$DIST_DIR"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

compile_slice() {
	local arch="$1"
	local output_path="$2"
	echo "==> Compiling $APP_NAME ($arch-apple-macosx$MIN_MACOS_VERSION)"
	swiftc \
		-O \
		-parse-as-library \
		-swift-version 6 \
		-target "${arch}-apple-macosx${MIN_MACOS_VERSION}" \
		-o "$output_path" \
		"${SOURCE_FILES[@]}"
}

if $NATIVE_ONLY; then
	HOST_ARCH="$(uname -m)"
	compile_slice "$HOST_ARCH" "$MACOS_DIR/$APP_NAME"
else
	BUILD_TMP="$DIST_DIR/.build-slices-$$"
	mkdir -p "$BUILD_TMP"
	ARM64_BIN="$BUILD_TMP/${APP_NAME}-arm64"
	X86_64_BIN="$BUILD_TMP/${APP_NAME}-x86_64"

	compile_slice "arm64" "$ARM64_BIN"
	compile_slice "x86_64" "$X86_64_BIN"

	echo "==> Creating Universal Binary (arm64 + x86_64)"
	/usr/bin/lipo -create "$ARM64_BIN" "$X86_64_BIN" -output "$MACOS_DIR/$APP_NAME"
fi

cp "$ROOT/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$ICON_SOURCE" "$RESOURCES_DIR/AppIcon.icns"

if [[ -f "$ROOT/scripts/mirandro" ]]; then
	cp "$ROOT/scripts/mirandro" "$RESOURCES_DIR/mirandro"
	chmod 755 "$RESOURCES_DIR/mirandro"
fi

if [[ -d "$FONT_SOURCE" ]]; then
	shopt -s nullglob
	FONT_FILES=("$FONT_SOURCE"/*.ttf "$FONT_SOURCE"/*.otf "$FONT_SOURCE"/*.txt)
	shopt -u nullglob
	if [[ ${#FONT_FILES[@]} -gt 0 ]]; then
		mkdir -p "$RESOURCES_DIR/Fonts"
		for font_file in "${FONT_FILES[@]}"; do
			cp "$font_file" "$RESOURCES_DIR/Fonts/"
		done
	fi
fi

echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Done: $APP_BUNDLE"

if $INSTALL; then
	echo "==> Installing to $INSTALL_DIR"
	rm -rf "$INSTALL_DIR"
	ditto "$APP_BUNDLE" "$INSTALL_DIR"
	if [[ -f "$INSTALL_DIR/Contents/Resources/mirandro" ]]; then
		chmod 755 "$INSTALL_DIR/Contents/Resources/mirandro"
		mkdir -p "$HOME/.local/bin"
		ln -sfn "$INSTALL_DIR/Contents/Resources/mirandro" "$HOME/.local/bin/mirandro"
		echo "==> CLI installed: $HOME/.local/bin/mirandro"
		if [[ ":${PATH:-}:" != *":$HOME/.local/bin:"* ]]; then
			echo "Tip: add ~/.local/bin to your PATH, for example:"
			echo "  export PATH=\"\$HOME/.local/bin:\$PATH\""
		fi
	fi
	echo "==> Installed: $INSTALL_DIR"
fi

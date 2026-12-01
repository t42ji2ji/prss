#!/bin/zsh
# Regenerates every image on the site.
#   ./make-images.sh <paper.png> <assistant.png>
# The two PNGs are 2x window shots of a demo copy of the app: a throwaway data folder with public feeds
# (Ars Technica, Colossal, MacStories, NASA, The Verge) and a made-up AI conversation. Never shoot the real app.
# Needs ImageMagick 7 (magick) and swiftc.
set -euo pipefail
cd "${0:A:h}"
PAPER=${1:A} ASSIST=${2:A}
ICON=../Mac/Resources/Assets.xcassets/AppIcon.appiconset/Icon-MacOS-512x512@2x.png

magick "$PAPER"  -resize 1800x -quality 82 assets/paper.webp
magick "$ASSIST" -resize 1800x -quality 82 assets/assistant.webp
magick "$PAPER"  -resize 1800x -background "#f4f4f6" -flatten -quality 80 assets/paper.jpg   # README

magick "$ICON" -resize 512x512 assets/icon.png
magick "$ICON" -resize 32x32   favicon-32.png
magick "$ICON" -resize 192x192 favicon-192.png
magick "$ICON" -resize 180x180 apple-touch-icon.png

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
swiftc make-og.swift -o "$T/og" && "$T/og" assets/icon.png "$PAPER" og-image.png

ls -la assets/* favicon-*.png apple-touch-icon.png og-image.png | awk '{print $5, $NF}'

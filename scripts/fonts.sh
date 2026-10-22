#!/bin/zsh

set -euo pipefail

fonts_dir="${BOOTSTRAP_FONTS_DIR:-$HOME/Library/Fonts}"
tmpdir=$(mktemp -d)

cleanup() {
  rm -rf "$tmpdir"
}

trap cleanup EXIT

mkdir -p "$fonts_dir"

install_fonts() {
  local archive_name="$1"
  shift

  local archive_path="$tmpdir/${archive_name}.zip"

  curl -fL \
    "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/${archive_name}.zip" \
    -o "$archive_path"

  unzip -jo "$archive_path" "$@" -d "$fonts_dir"
}

install_fonts CascadiaCode \
  'CaskaydiaCoveNerdFontMono-Bold.ttf' \
  'CaskaydiaCoveNerdFontMono-BoldItalic.ttf' \
  'CaskaydiaCoveNerdFontMono-Italic.ttf' \
  'CaskaydiaCoveNerdFontMono-Regular.ttf'

install_fonts Meslo \
  'MesloLGSNerdFontMono-Bold.ttf' \
  'MesloLGSNerdFontMono-BoldItalic.ttf' \
  'MesloLGSNerdFontMono-Italic.ttf' \
  'MesloLGSNerdFontMono-Regular.ttf'

install_fonts UbuntuMono \
  'UbuntuMonoNerdFontMono-Bold.ttf' \
  'UbuntuMonoNerdFontMono-BoldItalic.ttf' \
  'UbuntuMonoNerdFontMono-Italic.ttf' \
  'UbuntuMonoNerdFontMono-Regular.ttf'

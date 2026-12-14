#!/bin/zsh

set -euo pipefail

fonts_dir="${BOOTSTRAP_FONTS_DIR:-$HOME/Library/Fonts}"
tmpdir=""

cleanup() {
  if [[ -n "$tmpdir" ]]; then
    rm -rf "$tmpdir"
  fi
}

trap cleanup EXIT

install_fonts() {
  local archive_name="$1"
  shift

  local -a missing_fonts=()
  local font_file
  for font_file in "$@"; do
    if [[ ! -f "$fonts_dir/$font_file" ]]; then
      missing_fonts+=("$font_file")
    fi
  done

  if [[ "${#missing_fonts[@]}" -eq 0 ]]; then
    print -r -- "[INFO] Fonts for ${archive_name} already installed in $fonts_dir. Skipping."
    return 0
  fi

  if [[ -z "$tmpdir" ]]; then
    tmpdir="$(mktemp -d)"
    mkdir -p "$fonts_dir"
  fi
  local archive_path="$tmpdir/${archive_name}.zip"

  curl -fL \
    "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/${archive_name}.zip" \
    -o "$archive_path"

  unzip -jo "$archive_path" "${missing_fonts[@]}" -d "$fonts_dir"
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

#!/bin/sh
# Copyright (C) 2026 Samuel Szulik (https://github.com/ffsfdfhbdg01)
# SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE and NOTICE)
# Installs the Score Video Sync plugin for MuseScore Studio 4 on macOS and Linux.
#
#   ./install.sh                 install (asks before installing mpv)
#   ./install.sh --install-mpv   install mpv without asking when missing
#   ./install.sh --plugins-dir DIR
#   ./install.sh --uninstall [--purge]
#
# Copies the ScoreVideoSync folder into MuseScore's plugins folder, finds mpv
# and records its path for the plugin. Existing per-score settings are kept.
set -eu

PLUGIN=ScoreVideoSync
CODE_FILES="ScoreVideoSync.qml ScoreVideoSyncSettings.qml score-video-sync.lua"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

plugins_dir=""
install_mpv=0
uninstall=0
purge=0
while [ $# -gt 0 ]; do
    case "$1" in
        --plugins-dir) plugins_dir=$2; shift 2 ;;
        --install-mpv) install_mpv=1; shift ;;
        --uninstall) uninstall=1; shift ;;
        --purge) purge=1; shift ;;
        -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

os=$(uname -s)

musescore_ini() {
    if [ "$os" = Darwin ]; then
        echo "$HOME/Library/Preferences/MuseScore/MuseScore4.ini"
    else
        echo "${XDG_CONFIG_HOME:-$HOME/.config}/MuseScore/MuseScore4.ini"
    fi
}

default_plugins_dir() {
    ini=$(musescore_ini)
    if [ -f "$ini" ]; then
        # Settings > Preferences > Folders > Plugins, stored as [application] paths\myPlugins
        custom=$(sed -n 's/^application\\//; s/^paths\\myPlugins=//p' "$ini" | head -n 1 | sed 's/^"//; s/"$//')
        if [ -n "$custom" ]; then
            echo "$custom"
            return
        fi
    fi
    docs="$HOME/Documents"
    if [ "$os" != Darwin ] && command -v xdg-user-dir >/dev/null 2>&1; then
        d=$(xdg-user-dir DOCUMENTS 2>/dev/null || true)
        if [ -n "$d" ] && [ "$d" != "$HOME" ]; then docs=$d; fi
    fi
    echo "$docs/MuseScore4/Plugins"
}

find_mpv() {
    # MuseScore started from a desktop launcher may not see your shell PATH,
    # so prefer an absolute path.
    for c in /opt/homebrew/bin/mpv /usr/local/bin/mpv /usr/bin/mpv /snap/bin/mpv \
             /Applications/mpv.app/Contents/MacOS/mpv "$HOME/Applications/mpv.app/Contents/MacOS/mpv"; do
        if [ -x "$c" ]; then echo "$c"; return 0; fi
    done
    if command -v mpv >/dev/null 2>&1; then command -v mpv; return 0; fi
    return 1
}

install_mpv_now() {
    if [ "$os" = Darwin ]; then
        if command -v brew >/dev/null 2>&1; then brew install mpv; return; fi
        echo "Homebrew not found. Install mpv from https://mpv.io/installation/" >&2; return 1
    fi
    if command -v apt-get >/dev/null 2>&1; then sudo apt-get install -y mpv
    elif command -v dnf >/dev/null 2>&1; then sudo dnf install -y mpv
    elif command -v pacman >/dev/null 2>&1; then sudo pacman -S --needed mpv
    elif command -v zypper >/dev/null 2>&1; then sudo zypper install -y mpv
    else echo "No known package manager found. Install mpv from https://mpv.io/installation/" >&2; return 1
    fi
}

[ -n "$plugins_dir" ] || plugins_dir=$(default_plugins_dir)
target="$plugins_dir/$PLUGIN"

if [ "$uninstall" -eq 1 ]; then
    if [ ! -d "$target" ]; then echo "Score Video Sync is not installed in $plugins_dir"; exit 0; fi
    if [ "$purge" -eq 1 ]; then
        rm -rf "$target"
        echo "Removed $target (including settings)."
    else
        for f in $CODE_FILES mpv-path.txt; do rm -f "$target/$f"; done
        echo "Removed the plugin from $target. Settings (svs-config.json) were kept; use --purge to delete them."
    fi
    exit 0
fi

source="$SCRIPT_DIR/plugin/$PLUGIN"
if [ ! -f "$source/ScoreVideoSync.qml" ]; then
    echo "Plugin files not found next to this script ($source). Run install.sh from the unpacked release folder." >&2
    exit 1
fi

echo "Installing Score Video Sync into $target"
mkdir -p "$target"
for f in $CODE_FILES; do cp "$source/$f" "$target/$f"; done

mpv=$(find_mpv || true)
if [ -z "$mpv" ]; then
    answer=n
    if [ "$install_mpv" -eq 1 ]; then
        answer=y
    elif [ -t 0 ]; then
        printf 'mpv was not found. Install it now? [y/N] '
        read -r answer || answer=n
    fi
    case "$answer" in
        y|Y|yes|t|tak) install_mpv_now || true; mpv=$(find_mpv || true) ;;
    esac
fi

if [ -n "$mpv" ]; then
    printf '%s' "$mpv" > "$target/mpv-path.txt"
    echo "mpv: $mpv"
else
    echo "WARNING: mpv was not found. Install it (https://mpv.io/installation/), then run this installer again" >&2
    echo "         or set the path in Score Video Sync: Settings." >&2
fi

cat <<'EOF'

Done. Next steps:
  1. Restart MuseScore Studio.
  2. Home > Plugins: enable "Score Video Sync" and "Score Video Sync: Settings".
  3. Save your score, open Plugins > Score Video Sync: Settings and choose the video.
  4. Run Plugins > Score Video Sync.
EOF

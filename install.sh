#!/bin/sh
# Installs Pangolin Paints for this user, apart from this development folder: builds it here, copies the program to
# ~/.local/opt/pangolin/PangolinPaints, and adds it to the application list with its icon.
# The installed copy keeps its own settings, brushes, workspaces and macros, next to the program, so it never shares them with
# this folder's build. Run this again to update it (it can be running). ./install.sh --uninstall takes away the program,
# its menu entry and its icons, and leaves its settings, brushes, workspaces and macros in that folder.
# ./install.sh --no-build installs without building, for a copy made for another account (see below).
set -e
cd "$(dirname "$0")"
APP=PangolinPaints
NAME="Pangolin Paints"
COMMENT="Paint, animate and edit images"
CATEGORIES="Graphics;2DGraphics;RasterGraphics;"
dest="${PANGOLIN_PREFIX:-$HOME/.local/opt/pangolin}/$APP"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
apps="$data/applications"
icons="$data/icons/hicolor"
SIZES="16 24 32 48 64 128 256"

# the desktop picks up a new or removed entry and icon sooner with these (they're optional)
refresh() {
	update-desktop-database -q "$apps" 2>/dev/null || true
	gtk-update-icon-cache -q -t -f "$icons" 2>/dev/null || true
}

if [ "$1" = "--uninstall" ]; then
	rm -f "$dest/$APP" "$dest/libSDL3.so.0" "$apps/$APP.desktop"
	for s in $SIZES; do rm -f "$icons/${s}x${s}/apps/$APP.png"; done
	refresh
	echo "Uninstalled $NAME. Its settings, brushes, workspaces and macros are still in $dest"
	exit 0
fi

# --no-build installs the program that is already here, built elsewhere: for another account on this computer,
# copy this script, the program and assets/icon into a folder that account can read, and run it from there
if [ "$1" = "--no-build" ]; then
	if [ ! -x "$APP" ]; then
		echo "There is no $APP here to install: build it first (sh build.sh)." >&2
		exit 1
	fi
else
	sh ./build.sh
fi
mkdir -p "$dest"
# copied beside it, then renamed over it: that works even while the installed copy is running
cp "$APP" "$dest/.$APP.new"
mv -f "$dest/.$APP.new" "$dest/$APP"
# a release folder brings its own SDL3, found next to the program: it goes along (a build here uses the system's)
if [ -f libSDL3.so.0 ]; then
	cp libSDL3.so.0 "$dest/.libSDL3.so.0.new"
	mv -f "$dest/.libSDL3.so.0.new" "$dest/libSDL3.so.0"
fi
for s in $SIZES; do
	mkdir -p "$icons/${s}x${s}/apps"
	cp "assets/icon/icon_$s.png" "$icons/${s}x${s}/apps/$APP.png"
done
# the window's app id is the program's name (SDL's default), so the entry is named after it: the dock then shows
# the open window with this icon
mkdir -p "$apps"
cat > "$apps/$APP.desktop" <<ENTRY
[Desktop Entry]
Type=Application
Name=$NAME
Comment=$COMMENT
Exec="$dest/$APP" %F
Icon=$APP
Terminal=false
Categories=$CATEGORIES
StartupWMClass=$APP
ENTRY
refresh
echo "Installed $NAME in $dest. It's in the application list."

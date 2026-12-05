#!/usr/bin/env bash
set -e

DIR="$(dirname "$(realpath "$0")")"
cd "$DIR"

echo "=== Installing Pixel Art Admin for Linux ==="

# 1. Build release web bundle if not present
if [ ! -d "$DIR/build/web" ]; then
    echo "Building Flutter web release bundle..."
    flutter build web --release
fi

# 2. Install application icon to ~/.local/share/icons/hicolor
ICON_SRC="$DIR/assets/icons/app_icon.png"
ICON_DIR_512="$HOME/.local/share/icons/hicolor/512x512/apps"
ICON_DIR_256="$HOME/.local/share/icons/hicolor/256x256/apps"
mkdir -p "$ICON_DIR_512" "$ICON_DIR_256"

if [ -f "$ICON_SRC" ]; then
    cp "$ICON_SRC" "$ICON_DIR_512/pixel-art-admin.png"
    cp "$ICON_SRC" "$ICON_DIR_256/pixel-art-admin.png"
    echo "✓ Installed application icon"
fi

# Update icon cache if tool is available
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
fi

# 3. Install CLI command to ~/.local/bin/pixel-art-admin
BIN_DIR="$HOME/.local/bin"
mkdir -p "$BIN_DIR"
ln -sf "$DIR/launch_app.sh" "$BIN_DIR/pixel-art-admin"
chmod +x "$DIR/launch_app.sh"
echo "✓ Created launcher command: $BIN_DIR/pixel-art-admin"

# 4. Create Desktop Entry in ~/.local/share/applications
APPS_DIR="$HOME/.local/share/applications"
mkdir -p "$APPS_DIR"
DESKTOP_FILE="$APPS_DIR/pixel-art-admin.desktop"

cat <<EOF > "$DESKTOP_FILE"
[Desktop Entry]
Version=1.0
Type=Application
Name=Pixel Art Admin
Comment=Pixel Art Admin Panel
Exec=$DIR/launch_app.sh %u
Icon=$HOME/.local/share/icons/hicolor/512x512/apps/pixel-art-admin.png
Terminal=false
Categories=Development;Utility;Graphics;
StartupWMClass=PixelArtAdmin
Keywords=pixel;art;admin;flutter;
EOF

chmod +x "$DESKTOP_FILE"

# Remove old desktop entry if named pixel_art_admin.desktop
if [ -f "$APPS_DIR/pixel_art_admin.desktop" ]; then
    rm -f "$APPS_DIR/pixel_art_admin.desktop"
fi

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
fi
echo "✓ Registered desktop application in menu ($DESKTOP_FILE)"

# 5. Place launcher on ~/Desktop if Desktop directory exists
if [ -d "$HOME/Desktop" ]; then
    cp "$DESKTOP_FILE" "$HOME/Desktop/Pixel Art Admin.desktop"
    chmod +x "$HOME/Desktop/Pixel Art Admin.desktop"
    if command -v gio >/dev/null 2>&1; then
        gio set "$HOME/Desktop/Pixel Art Admin.desktop" metadata::trusted true 2>/dev/null || true
    fi
    echo "✓ Placed desktop shortcut on ~/Desktop"
fi

echo ""
echo "=== Installation Complete! ==="
echo "You can launch Pixel Art Admin via:"
echo "  1. Applications menu (search 'Pixel Art Admin')"
echo "  2. Desktop shortcut on your Desktop"
echo "  3. Terminal command: pixel-art-admin"


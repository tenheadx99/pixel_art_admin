#!/usr/bin/env bash
set -e

DIR="$(dirname "$(realpath "$0")")"
cd "$DIR"

# Handle --rebuild argument
if [ "$1" = "--rebuild" ] || [ "$1" = "-r" ]; then
    echo "Rebuilding Pixel Art Admin release web bundle..."
    flutter build web --release
    shift
fi

# Ensure build/web exists
if [ ! -d "$DIR/build/web" ]; then
    echo "Building Admin Web App..."
    flutter build web --release
fi

PORT=58432
USER_DATA_DIR="$HOME/.local/share/pixel_art_admin"
mkdir -p "$USER_DATA_DIR"

# Find suitable Chrome/Chromium browser executable
CHROME_BIN=""
for candidate in google-chrome google-chrome-stable chromium chromium-browser; do
    if command -v "$candidate" >/dev/null 2>&1; then
        CHROME_BIN="$candidate"
        break
    fi
done

if [ -z "$CHROME_BIN" ]; then
    echo "Error: Google Chrome or Chromium is required to run the standalone app." >&2
    exit 1
fi

# Start lightweight local web host for the app if not already running
if ! ss -tuln | grep -q ":$PORT "; then
    python3 -m http.server "$PORT" --directory "$DIR/build/web" --bind 127.0.0.1 > /dev/null 2>&1 &
    sleep 0.5
fi

# Launch as a standalone desktop application window (no URL bar, no tabs, isolated profile)
exec "$CHROME_BIN" \
    --app="http://127.0.0.1:$PORT" \
    --user-data-dir="$USER_DATA_DIR" \
    --class="PixelArtAdmin" \
    --name="Pixel Art Admin" \
    --window-size=1280,840 \
    "$@"

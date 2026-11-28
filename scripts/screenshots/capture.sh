#!/usr/bin/env bash
# Render README screenshots of the bar popup and settings window
# from synthetic data (fixture.json). Runs a separate, short-lived
# Quickshell instance on the current Wayland session; the plugin's helper is
# replaced by stub_mxctl.py, so no device, Bluetooth or HID++ access happens.
#
#   scripts/screenshots/capture.sh [OUT_DIR] [shot,shot,...]
#
# OUT_DIR defaults to docs/screenshots. The shots use the active Omarchy
# theme; switch themes first if you want a different look.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
out="$(realpath -m "${1:-$repo/docs/screenshots}")"
only="${2:-}"
shell_src="${OMARCHY_SHELL:-/usr/share/omarchy/shell}"

[[ -d "$shell_src/Commons" && -d "$shell_src/Ui" ]] || { echo "Omarchy shell not found at $shell_src" >&2; exit 1; }
command -v quickshell >/dev/null || { echo "quickshell not found" >&2; exit 1; }
[[ -n "${WAYLAND_DISPLAY:-}" ]] || { echo "needs a running Wayland session" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cfg="$work/config"
mkdir -p "$cfg" "$work/plugin" "$work/run/mx-unison" "$out"

# Omarchy's shared modules, so `import qs.Commons` / `qs.Ui` resolve.
for entry in "$shell_src"/*; do
  name="$(basename "$entry")"
  [[ "$name" == shell.qml ]] && continue
  cp -r "$entry" "$cfg/$name"
done
cp "$here/shell.qml" "$cfg/shell.qml"

# The plugin's UI files, with the helper swapped for the stub. Like a
# deployed plugin, they live outside the config root.
cp "$repo"/*.qml "$repo"/Model.js "$repo"/manifest.json "$work/plugin/"
cp -r "$repo/i18n" "$work/plugin/i18n"
cp "$here/stub_mxctl.py" "$work/plugin/mxctl.py"
cp "$here/fixture.json" "$work/plugin/fixture.json"

# A fresh "serving" snapshot so the UI treats it as live HID++ state.
python3 -I - "$here/fixture.json" "$work/run/mx-unison/status.json" <<'PY'
import json, sys, time
data = json.load(open(sys.argv[1]))
data["ts"] = int(time.time())
json.dump(data, open(sys.argv[2], "w"))
PY
chmod 700 "$work/run" "$work/run/mx-unison"

# Point the plugin at the fixture by giving Quickshell its own runtime dir,
# while keeping the real Wayland and Hyprland sockets reachable.
real_run="${XDG_RUNTIME_DIR:?}"
[[ -d "$real_run/hypr" ]] && ln -s "$real_run/hypr" "$work/run/hypr"
WAYLAND_DISPLAY="$real_run/${WAYLAND_DISPLAY#"$real_run/"}" \
XDG_RUNTIME_DIR="$work/run" MX_PLUGIN_DIR="$work/plugin" MX_SHOT_OUT="$out" MX_SHOT_ONLY="$only" \
  timeout 60 quickshell -n -p "$cfg" >"$work/log" 2>&1 || true
sed -E 's/\x1b\[[0-9;]*m//g' "$work/log" | grep -E "mx-shot|ERROR|WARN" | grep -vE "portal|openwindow" || true

# Grabs are transparent where the window paints its own color: flatten each
# onto that color so the PNGs look like the real surface anywhere.
sed -E 's/\x1b\[[0-9;]*m//g' "$work/log" | sed -nE 's/.*mx-shot: wrote (.*\.png) bg (#[0-9a-fA-F]+).*/\1 \2/p' |
while read -r png bg; do
  magick "$png" -background "$bg" -flatten -strip "$png"
  echo "$png"
done

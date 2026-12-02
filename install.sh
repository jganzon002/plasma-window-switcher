#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

if [[ ${XDG_SESSION_TYPE:-} != wayland ]]; then
    echo 'Run this installer inside a Plasma Wayland session (Plasma 6.8+).' >&2
    exit 1
fi
for tool in kpackagetool6 kwriteconfig6; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Required command not found: $tool" >&2
        exit 1
    fi
done
if ! command -v qdbus6 >/dev/null 2>&1 && ! command -v busctl >/dev/null 2>&1; then
    echo 'Install qdbus6 or busctl to reconfigure KWin.' >&2
    exit 1
fi

# KPackage rejects an install when the package already exists; update in that case.
if ! kpackagetool6 --type=KWin/Script -i .; then
    kpackagetool6 --type=KWin/Script -u .
fi
kwriteconfig6 --file kwinrc --group Plugins --key plasma-window-switcherEnabled true
if command -v qdbus6 >/dev/null 2>&1 && qdbus6 org.kde.KWin /KWin reconfigure; then
    :
elif command -v busctl >/dev/null 2>&1; then
    busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure
else
    echo 'Package installed and enabled, but KWin reconfiguration failed.' >&2
    exit 1
fi

echo 'Plasma Window Switcher installed and enabled. Press Meta+Space to open.'
echo 'After updating a running copy, disable/re-enable it in KWin Scripts or log out and in.'

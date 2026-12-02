#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail

for tool in kpackagetool6 kwriteconfig6; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Required command not found: $tool" >&2
        exit 1
    fi
done

# Disable before removal so KWin can unload the running script on reconfigure.
kwriteconfig6 --file kwinrc --group Plugins --key plasma-window-switcherEnabled false
reconfigured=false
if command -v qdbus6 >/dev/null 2>&1 && qdbus6 org.kde.KWin /KWin reconfigure; then
    reconfigured=true
elif command -v busctl >/dev/null 2>&1 && busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure; then
    reconfigured=true
fi

kpackagetool6 --type=KWin/Script -r plasma-window-switcher
echo 'Plasma Window Switcher package removed and disabled.'

if [[ $reconfigured != true ]]; then
    echo 'Could not reconfigure KWin. Log out and back in to unload any running copy.' >&2
    exit 1
fi

echo 'Custom shortcut entries may remain; remove them in System Settings if needed.'

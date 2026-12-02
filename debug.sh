#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

kwin_script() {
    local method=$1
    shift
    qdbus6 org.kde.KWin /Scripting "org.kde.kwin.Scripting.$method" "$@"
}

unload_checked() {
    local plugin=$1 state attempt
    echo "Requesting unload: $plugin"
    kwin_script unloadScript "$plugin"
    # In KWin 6.8.3 unloadScript schedules deleteLater(), rather than deleting inline.
    for ((attempt = 0; attempt < 20; ++attempt)); do
        state=$(kwin_script isScriptLoaded "$plugin")
        if [[ $state == false ]]; then
            echo "Confirmed unloaded: $plugin"
            return
        fi
        if [[ $state != true ]]; then
            echo "Unexpected registration response for $plugin: $state" >&2
            return 1
        fi
        sleep 0.1
    done
    echo "Still registered after unload: $plugin. Stopping before shortcut reuse." >&2
    return 1
}

load_fresh() {
    # A new URL avoids reusing an old component in KWin's shared QML engine.
    local debug_directory script_id
    debug_directory=$(mktemp -d "${TMPDIR:-/tmp}/plasma-window-switcher-debug.XXXXXX")
    cp -- "$1" "$debug_directory/main.qml"
    echo "Diagnostic source retained at: $debug_directory/main.qml"
    script_id=$(kwin_script loadDeclarativeScript "$debug_directory/main.qml" "$2")
    if [[ ! $script_id =~ ^[0-9]+$ ]]; then
        echo "KWin did not return a valid script id: $script_id" >&2
        exit 1
    fi
    qdbus6 org.kde.KWin "/Scripting/Script$script_id" org.kde.kwin.Script.run
    echo "Registration after run: $(kwin_script isScriptLoaded "$2")"
    echo 'Load/run requested. Check the journal; registration alone does not prove QML construction.'
}

case ${1:-status} in
    status)
        echo 'Installed package:'
        kpackagetool6 --type=KWin/Script --show plasma-window-switcher
        echo 'Production script registered:'
        kwin_script isScriptLoaded plasma-window-switcher
        echo 'Probe script registered:'
        kwin_script isScriptLoaded plasma-window-switcher-probe
        echo 'KWin shortcut names:'
        qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.shortcutNames
        ;;
    probe)
        # Test access before changing the running scripts. Persistent settings stay intact.
        kwin_script isScriptLoaded plasma-window-switcher
        unload_checked plasma-window-switcher
        unload_checked plasma-window-switcher-probe
        load_fresh tools/shortcut-probe.qml plasma-window-switcher-probe
        echo 'Press Win+Space, type in the field, then press Escape. Report what appears.'
        ;;
    invoke)
        qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut plasma-window-switcher-toggle
        ;;
    restore)
        unload_checked plasma-window-switcher-probe
        unload_checked plasma-window-switcher
        load_fresh contents/ui/main.qml plasma-window-switcher
        ;;
    logs)
        journalctl --user -b --since '10 minutes ago' --no-pager \
            --grep='pws-debug|plasma-window-switcher|Component failed to load|empty dialog'
        ;;
    *)
        echo "Usage: $0 {status|probe|invoke|logs|restore}" >&2
        exit 2
        ;;
esac

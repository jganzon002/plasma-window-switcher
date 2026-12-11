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

script_numbers() {
    # Introspect only /Scripting: listing KWin's whole object tree floods its journal.
    dbus-send --session --print-reply --dest=org.kde.KWin /Scripting \
        org.freedesktop.DBus.Introspectable.Introspect \
        | grep -o '<node name="Script[0-9]*"' | grep -o '[0-9][0-9]*' || true
}

unload_placeholders() {
    local placeholder
    for placeholder in "$@"; do
        unload_checked "$placeholder"
    done
}

load_fresh() {
    # A new URL avoids reusing an old component in KWin's shared QML engine.
    local debug_directory script_id taken attempt placeholders=()
    debug_directory=$(mktemp -d "${TMPDIR:-/tmp}/plasma-window-switcher-debug.XXXXXX")
    cp -- "$1" "$debug_directory/main.qml"
    printf 'import QtQuick\nItem {}\n' > "$debug_directory/placeholder.qml"
    echo "Diagnostic source retained at: $debug_directory/main.qml"

    # KWin 6.8.3 numbers a new script by how many scripts are loaded, so after an
    # unload the number can belong to a script still holding /Scripting/ScriptN.
    # The new script then cannot register that path, and run reaches the other one:
    # nothing starts and nothing is logged. Fill such numbers with idle placeholders.
    taken=" $(script_numbers | tr '\n' ' ') "
    for ((attempt = 0; attempt < 10; ++attempt)); do
        script_id=$(kwin_script loadDeclarativeScript "$debug_directory/main.qml" "$2")
        if [[ ! $script_id =~ ^[0-9]+$ ]]; then
            echo "KWin did not return a valid script id: $script_id" >&2
            unload_placeholders "${placeholders[@]}"
            exit 1
        fi
        [[ $taken != *" $script_id "* ]] && break
        echo "Script number $script_id is held by another script; reserving it with a placeholder."
        unload_checked "$2"
        placeholders+=("pws-id-placeholder-$attempt")
        kwin_script loadDeclarativeScript "$debug_directory/placeholder.qml" "${placeholders[-1]}" >/dev/null
    done
    if [[ $taken == *" $script_id "* ]]; then
        echo "Could not obtain a free script number after $attempt attempts." >&2
        unload_checked "$2"
        unload_placeholders "${placeholders[@]}"
        exit 1
    fi

    qdbus6 org.kde.KWin "/Scripting/Script$script_id" org.kde.kwin.Script.run
    echo "Started as /Scripting/Script$script_id; registration: $(kwin_script isScriptLoaded "$2")"
    unload_placeholders "${placeholders[@]}"
    echo 'Check `./debug.sh logs` for the "constructed" line and its build tag.'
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

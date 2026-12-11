// SPDX-License-Identifier: MIT

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin

Item {
    id: root

    readonly property var workspace: KWin.Workspace
    property var windows: []
    property var matches: []
    readonly property var selectedWindow: windowList.currentIndex >= 0
        && windowList.currentIndex < matches.length ? matches[windowList.currentIndex] : null
    property bool hadFocus: false
    property rect outputGeometry: Qt.rect(0, 0, 1280, 800)
    readonly property size outputSize: Qt.size(outputGeometry.width, outputGeometry.height)

    // Bump with behavior changes: the journal line shows which copy KWin is running.
    readonly property string buildTag: "fuzzy-search-v1"

    Component.onCompleted: console.info("[plasma-window-switcher] " + buildTag + " constructed")

    function eligible(window) {
        return window && !window.specialWindow && !window.skipTaskbar
            && !window.skipSwitcher;
    }

    function windowSnapshot() {
        // Declarative KWin exposes a QML list property, not windowList().
        // Copy by index: QQmlListProperty need not provide Array methods.
        const snapshot = [];
        const managed = workspace.windows;
        for (let i = 0; i < managed.length; ++i)
            snapshot.push(managed[i]);
        return snapshot;
    }

    function refreshWindows(excludedWindow) {
        const next = [];
        const all = windowSnapshot();
        for (let i = 0; i < all.length; ++i) {
            if (all[i] !== excludedWindow)
                next.push(all[i]);
        }
        windows = next;
        filterWindows(false);
    }

    function foldText(text) {
        // Lower-case per UTF-16 unit so indices stay aligned with the original text
        // (some characters, such as U+0130, lower-case to two units and are kept).
        let folded = "";
        for (let i = 0; i < text.length; ++i) {
            const lower = text[i].toLocaleLowerCase();
            folded += lower.length === 1 ? lower : text[i];
        }
        return folded;
    }

    function fuzzyScore(query, text) {
        // Case-insensitive subsequence score, or null when query is not a subsequence.
        // `query` must already be folded with foldText(). Higher is better.
        const MATCH = 16, START = 16, BOUNDARY = 10, CAMEL = 8, CONSECUTIVE = 12;
        const FIRST_CHAR_MULTIPLIER = 2, PREFIX = 24;
        const GAP_OPEN = 3, GAP_EXTEND = 1, LEADING_GAP_MAX = 15;
        const n = text.length, m = query.length;
        if (!m)
            return 0;
        if (m > n)
            return null;
        const lower = foldText(text);
        let found = 0;
        for (let i = 0; i < n && found < m; ++i) {
            if (lower[i] === query[found])
                ++found;
        }
        if (found < m)
            return null;

        const separators = " \t-_.,:;/\\|()[]{}<>\"'@#~+*=·—–";
        const bonus = [];
        for (let i = 0; i < n; ++i) {
            const current = text[i], previous = i > 0 ? text[i - 1] : "";
            if (i === 0)
                bonus.push(START);
            else if (separators.includes(previous))
                bonus.push(BOUNDARY);
            else if (previous !== previous.toLocaleUpperCase() && current !== current.toLocaleLowerCase())
                bonus.push(CAMEL); // lower → upper transition, e.g. "LibreOffice"
            else
                bonus.push(0);
        }

        // best[i]: highest score with the current query character matched at text[i].
        let best = [];
        for (let i = 0; i < n; ++i) {
            best.push(lower[i] === query[0]
                ? MATCH + bonus[i] * FIRST_CHAR_MULTIPLIER - Math.min(i, LEADING_GAP_MAX)
                : -Infinity);
        }
        for (let j = 1; j < m; ++j) {
            const next = [];
            let gapBest = -Infinity; // best predecessor leaving a gap before i
            for (let i = 0; i < n; ++i) {
                if (i >= 2)
                    gapBest = Math.max(gapBest - GAP_EXTEND, best[i - 2] - GAP_OPEN);
                if (i < j || lower[i] !== query[j]) {
                    next.push(-Infinity);
                    continue;
                }
                const predecessor = Math.max(best[i - 1] + CONSECUTIVE, gapBest);
                next.push(predecessor === -Infinity ? -Infinity : predecessor + MATCH + bonus[i]);
            }
            best = next;
        }
        let score = Math.max.apply(null, best);
        if (score === -Infinity)
            return null;
        if (lower.startsWith(query))
            score += PREFIX;
        return score;
    }

    function windowScore(window, query) {
        // Score title, app, and "app title" separately so queries may span both.
        const title = String(window.caption || "");
        const app = String(window.resourceClass || "");
        let score = null;
        for (const text of [title, app, app + " " + title]) {
            const candidate = fuzzyScore(query, text);
            if (candidate !== null && (score === null || candidate > score))
                score = candidate;
        }
        return score;
    }

    function filterWindows(resetSelection) {
        const previous = resetSelection ? null : selectedWindow;
        const query = foldText(searchField.text.trim());
        const scored = [];
        for (let i = 0; i < windows.length; ++i) {
            const window = windows[i];
            if (!eligible(window))
                continue;
            const score = query ? windowScore(window, query) : 0;
            if (score !== null)
                scored.push({ window: window, score: score, order: i });
        }
        // Best score first; ties (and an empty query) keep KWin's window order.
        if (query)
            scored.sort(function(a, b) { return b.score - a.score || a.order - b.order; });
        const next = scored.map(function(entry) { return entry.window; });
        matches = next;
        const previousIndex = previous ? next.indexOf(previous) : -1;
        windowList.currentIndex = next.length ? Math.max(0, previousIndex) : -1;
        if (windowList.currentIndex >= 0)
            windowList.positionViewAtIndex(windowList.currentIndex, ListView.Contain);
    }

    function moveSelection(step) {
        if (!matches.length)
            return;
        windowList.currentIndex = (windowList.currentIndex + step + matches.length) % matches.length;
        windowList.positionViewAtIndex(windowList.currentIndex, ListView.Contain);
    }

    function close() {
        dialog.visible = false;
        hadFocus = false;
        matches = [];
        windows = [];
    }

    function centerDialog() {
        if (!dialog.visible || dialog.width <= 0 || dialog.height <= 0)
            return;
        // This is an in-process KWin popup: its QPA surface supports global geometry.
        // Output and dialog dimensions are already in logical pixels.
        dialog.x = Math.round(outputGeometry.x + Math.max(0, (outputGeometry.width - dialog.width) / 2));
        dialog.y = Math.round(outputGeometry.y + Math.max(0, (outputGeometry.height - dialog.height) / 2));
    }

    function toggle() {
        if (dialog.visible) {
            close();
            return;
        }
        // Capture the active output before the popup takes the keyboard grab.
        const output = workspace.activeScreen;
        if (output) {
            const geometry = output.geometry;
            outputGeometry = Qt.rect(geometry.x, geometry.y, geometry.width, geometry.height);
        }
        hadFocus = false;
        searchField.text = "";
        refreshWindows(null);
        dialog.visible = true;
        centerDialog();
        dialog.requestActivate();
        searchField.forceActiveFocus(Qt.ShortcutFocusReason);
        // The surface may not be mapped until the next event-loop iteration.
        Qt.callLater(function() {
            if (dialog.visible) {
                root.centerDialog();
                dialog.requestActivate();
                searchField.forceActiveFocus(Qt.ShortcutFocusReason);
            }
        });
    }

    function activateSelected() {
        const selectedWindow = root.selectedWindow;
        // Recheck membership: a window may have closed since the last key press.
        const live = windowSnapshot();
        if (!selectedWindow || live.indexOf(selectedWindow) < 0 || !eligible(selectedWindow)) {
            refreshWindows(null);
            return;
        }
        close();
        if (selectedWindow.activities.length && !selectedWindow.activities.includes(workspace.currentActivity))
            workspace.currentActivity = selectedWindow.activities[0];
        if (!selectedWindow.onAllDesktops && selectedWindow.desktops.length
            && selectedWindow.desktops.indexOf(workspace.currentDesktop) < 0)
            workspace.currentDesktop = selectedWindow.desktops[0];
        if (selectedWindow.minimized)
            selectedWindow.minimized = false;
        workspace.activeWindow = selectedWindow;
    }

    function desktopLabel(window) {
        if (window.onAllDesktops)
            return qsTr("All desktops");
        const names = [];
        for (let i = 0; i < window.desktops.length; ++i)
            names.push(window.desktops[i].name);
        return names.join(", ");
    }

    KWin.ShortcutHandler {
        name: "plasma-window-switcher-toggle"
        text: qsTr("Toggle Plasma Window Switcher")
        sequence: "Meta+Space" // Meta is the Windows/Super key; Alt+Space is separate.
        onActivated: root.toggle()
    }

    Connections {
        target: root.workspace
        function onWindowAdded(window) {
            if (dialog.visible)
                root.refreshWindows(null);
        }
        function onWindowRemoved(window) {
            if (dialog.visible)
                root.refreshWindows(window);
        }
    }

    // Watch every window, including excluded ones, so eligibility can change both ways.
    Instantiator {
        model: root.windows
        delegate: Connections {
            required property var modelData
            target: modelData
            function onCaptionChanged() { root.filterWindows(false); }
            function onWindowClassChanged() { root.filterWindows(false); }
            function onSkipTaskbarChanged() { root.filterWindows(false); }
            function onSkipSwitcherChanged() { root.filterWindows(false); }
        }
    }

    PlasmaCore.Dialog {
        id: dialog
        title: "Plasma Window Switcher — Search overlay"
        location: PlasmaCore.Types.Floating
        // An internal popup grab routes real keyboard events, beyond Qt focus alone.
        type: PlasmaCore.Dialog.PopupMenu
        flags: Qt.Popup | Qt.FramelessWindowHint
        hideOnWindowDeactivate: true
        visible: false

        // Plasma can adjust its margins/size on mapping or a theme change.
        onWidthChanged: root.centerDialog()
        onHeightChanged: root.centerDialog()

        onActiveChanged: {
            if (active) {
                root.hadFocus = true;
            } else if (visible && root.hadFocus) {
                root.close();
            }
        }
        onVisibleChanged: {
            if (!visible) {
                root.hadFocus = false;
                root.matches = [];
                root.windows = [];
            }
        }

        mainItem: FocusScope {
            implicitWidth: Math.min(Kirigami.Units.gridUnit * 60, root.outputSize.width * 0.9)
            implicitHeight: Math.min(Kirigami.Units.gridUnit * 31, root.outputSize.height * 0.8)
            focus: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.largeSpacing

                PlasmaComponents3.TextField {
                    id: searchField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Search windows by title or application…")
                    Accessible.name: qsTr("Search windows")
                    focus: true
                    onTextChanged: root.filterWindows(true)
                    Keys.priority: Keys.BeforeItem
                    Keys.onPressed: function(event) {
                        const control = (event.modifiers & Qt.ControlModifier) !== 0;
                        // KWin's popup grab may consume the chord before global shortcuts.
                        if (event.key === Qt.Key_Space && event.modifiers === Qt.MetaModifier) {
                            root.close();
                        } else if (event.key === Qt.Key_Escape) {
                            root.close();
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            root.activateSelected();
                        } else if (event.key === Qt.Key_Up || (control && event.key === Qt.Key_P)
                                   || event.key === Qt.Key_Backtab
                                   || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                            root.moveSelection(-1);
                        } else if (event.key === Qt.Key_Down || (control && event.key === Qt.Key_N)
                                   || event.key === Qt.Key_Tab) {
                            root.moveSelection(1);
                        } else {
                            return;
                        }
                        event.accepted = true;
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Kirigami.Units.largeSpacing

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3

                        ListView {
                            id: windowList
                            anchors.fill: parent
                            clip: true
                            model: root.matches
                            currentIndex: -1
                            spacing: Kirigami.Units.smallSpacing
                            boundsBehavior: Flickable.StopAtBounds
                            PlasmaComponents3.ScrollBar.vertical: PlasmaComponents3.ScrollBar {}

                            delegate: PlasmaComponents3.ItemDelegate {
                                id: row
                                required property var modelData
                                required property int index
                                width: windowList.width
                                highlighted: ListView.isCurrentItem
                                focusPolicy: Qt.NoFocus
                                text: modelData.caption || qsTr("Untitled window")
                                Accessible.description: root.desktopLabel(modelData)
                                onClicked: {
                                    windowList.currentIndex = index;
                                    root.activateSelected();
                                }
                                contentItem: RowLayout {
                                    spacing: Kirigami.Units.largeSpacing
                                    Kirigami.Icon {
                                        source: row.modelData.icon
                                        Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                                        Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Kirigami.Units.smallSpacing
                                        PlasmaComponents3.Label {
                                            Layout.fillWidth: true
                                            text: row.text
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                        }
                                        PlasmaComponents3.Label {
                                            Layout.fillWidth: true
                                            text: String(row.modelData.resourceClass) + " · " + root.desktopLabel(row.modelData)
                                            elide: Text.ElideRight
                                            opacity: 0.7
                                            font: Kirigami.Theme.smallFont
                                        }
                                    }
                                }
                            }
                        }

                        PlasmaComponents3.Label {
                            anchors.centerIn: parent
                            visible: root.matches.length === 0
                            text: qsTr("No matching windows")
                        }
                    }

                    Kirigami.Separator { Layout.fillHeight: true }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            // Instantiate only for a valid selection; never bind wId to null.
                            Repeater {
                                model: dialog.visible && root.selectedWindow ? [root.selectedWindow] : []
                                delegate: KWin.WindowThumbnail {
                                    required property var modelData
                                    anchors.fill: parent
                                    wId: modelData.internalId
                                }
                            }
                        }
                        PlasmaComponents3.Label {
                            Layout.fillWidth: true
                            text: root.selectedWindow ? root.selectedWindow.caption : qsTr("Window preview")
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    text: qsTr("%1 windows · ↑/↓ or Tab to select · Enter to switch · Esc to close").arg(root.matches.length)
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    elide: Text.ElideRight
                }
            }
        }
    }
}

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
    property size outputSize: Qt.size(1280, 800)

    Component.onCompleted: console.info("[plasma-window-switcher] popup-input-v1 constructed")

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

    function filterWindows(resetSelection) {
        const previous = resetSelection ? null : selectedWindow;
        const query = searchField.text.trim().toLocaleLowerCase();
        const next = [];
        for (let i = 0; i < windows.length; ++i) {
            const window = windows[i];
            if (!eligible(window))
                continue;
            const title = String(window.caption || "").toLocaleLowerCase();
            const app = String(window.resourceClass || "").toLocaleLowerCase();
            if (!query || title.includes(query) || app.includes(query))
                next.push(window);
        }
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

    function toggle() {
        if (dialog.visible) {
            close();
            return;
        }
        // Size for the active output; Plasma/KWin owns surface placement.
        const output = workspace.activeScreen;
        if (output)
            outputSize = Qt.size(output.geometry.width, output.geometry.height);
        hadFocus = false;
        searchField.text = "";
        refreshWindows(null);
        dialog.visible = true;
        dialog.requestActivate();
        searchField.forceActiveFocus(Qt.ShortcutFocusReason);
        // The surface may not be mapped until the next event-loop iteration.
        Qt.callLater(function() {
            if (dialog.visible) {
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

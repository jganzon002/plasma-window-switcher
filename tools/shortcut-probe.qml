// SPDX-License-Identifier: MIT
import QtQuick
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kwin as KWinComponents

Item {
    id: root
    property string enumerationStatus: "Enumeration not attempted"

    // Warning-level diagnostic markers remain visible when info logging is disabled.
    Component.onCompleted: console.warn("[pws-debug] popup probe v2 constructed")

    KWinComponents.ShortcutHandler {
        name: "plasma-window-switcher-toggle"
        text: "Toggle Plasma Window Switcher"
        sequence: "Meta+Space"
        onActivated: {
            console.warn("[pws-debug] shortcut invoked");
            dialog.visible = !dialog.visible;
            if (!dialog.visible)
                return;
            dialog.requestActivate();
            input.forceActiveFocus();
            try {
                root.enumerationStatus = "Managed windows: " + KWinComponents.Workspace.windows.length;
                console.warn("[pws-debug] " + root.enumerationStatus);
            } catch (error) {
                root.enumerationStatus = "Enumeration failed; see journal";
                console.error("[pws-debug] enumeration failed: " + error);
            }
            Qt.callLater(function() {
                if (dialog.visible) {
                    dialog.requestActivate();
                    input.forceActiveFocus();
                    console.warn("[pws-debug] focus requested; dialog size=" + dialog.width + "x" + dialog.height);
                }
            });
        }
    }

    PlasmaCore.Dialog {
        id: dialog
        title: "Plasma Window Switcher diagnostic"
        location: PlasmaCore.Types.Floating
        // Test KWin's internal popup keyboard grab, separately from Qt focus.
        type: PlasmaCore.Dialog.PopupMenu
        flags: Qt.Popup | Qt.FramelessWindowHint
        visible: false
        // Popup grabs may dismiss on outside clicks; do not add focus-loss logic here.
        onActiveChanged: console.warn("[pws-debug] dialog active=" + active)
        onVisibleChanged: console.warn("[pws-debug] dialog visible=" + visible)
        mainItem: Item {
            width: 520
            height: 160
            Column {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12
                PlasmaComponents3.Label { text: "Minimal shortcut / dialog / focus test" }
                PlasmaComponents3.Label { text: root.enumerationStatus }
                PlasmaComponents3.TextField {
                    id: input
                    width: parent.width
                    placeholderText: "Type here. Escape or Win+Space closes."
                    Keys.priority: Keys.BeforeItem
                    Keys.onPressed: function(event) {
                        // Do not log key codes, text, or query contents.
                        console.warn("[pws-debug] field received a key press");
                        if (event.key === Qt.Key_Escape) {
                            dialog.visible = false;
                            event.accepted = true;
                        } else {
                            event.accepted = false;
                        }
                    }
                    onTextEdited: console.warn("[pws-debug] text edit received")
                    onActiveFocusChanged: console.warn("[pws-debug] field focus=" + activeFocus)
                }
            }
        }
    }
}

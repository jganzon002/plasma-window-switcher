// SPDX-License-Identifier: MIT
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const qml = fs.readFileSync(path.join(__dirname, '../contents/ui/main.qml'), 'utf8');
// Exercise the actual QML JavaScript functions, without claiming a compositor test.
const functions = [...qml.matchAll(/^    function \w+\([^\n]*\) \{[\s\S]*?^    \}/gm)]
    .map(match => match[0]).join('\n');

function harness(windows) {
    // QML lists provide indexed access and length; no Array methods or windowList().
    const list = { length: windows.length };
    windows.forEach((window, index) => { list[index] = window; });
    const context = {
        workspace: { windows: list },
        windows: [], matches: [],
        searchField: { text: '' },
        windowList: { currentIndex: -1, positionViewAtIndex() {} },
        ListView: { Contain: 0 },
        dialog: { visible: true },
    };
    Object.defineProperty(context, 'selectedWindow', {
        get: () => context.matches[context.windowList.currentIndex] || null,
    });
    context.root = context;
    vm.createContext(context);
    vm.runInContext(functions, context);
    return context;
}

const window = extra => ({
    caption: 'Editor', resourceClass: 'kate', activities: [], desktops: [],
    onAllDesktops: true, minimized: false, ...extra,
});

test('opening enumerates a declarative list and applies switcher exclusions', () => {
    const editor = window();
    const context = harness([editor, window({ specialWindow: true }),
        window({ skipTaskbar: true }), window({ skipSwitcher: true })]);
    context.refreshWindows(null);
    assert.equal(context.matches.length, 1);
    assert.equal(context.selectedWindow, editor);
    context.searchField.text = 'KATE';
    context.filterWindows(true);
    assert.equal(context.selectedWindow, editor);
});

test('activation checks live list membership and unminimizes selection', () => {
    const editor = window({ minimized: true });
    const context = harness([editor]);
    context.refreshWindows(null);
    context.activateSelected();
    assert.equal(context.workspace.activeWindow, editor);
    assert.equal(editor.minimized, false);
    assert.equal(context.dialog.visible, false);
});

test('activation tolerates a selected window disappearing from the native list', () => {
    const editor = window();
    const context = harness([editor]);
    context.refreshWindows(null);
    context.workspace.windows = { length: 0 };
    context.activateSelected();
    assert.equal(context.workspace.activeWindow, undefined);
    assert.equal(context.matches.length, 0);
});

test('Win+Space closes the grabbed popup without swallowing ordinary spaces', () => {
    const handler = qml.match(/Keys.onPressed: function\(event\) \{([\s\S]*?)^                    \}/m);
    assert.ok(handler, 'search field keyboard handler exists');
    let closed = 0;
    const context = {
        root: { close() { closed++; } },
        Qt: {
            Key_Space: 32, Key_Escape: 27, Key_Return: 13, Key_Enter: 16777221,
            Key_Up: 16777235, Key_Down: 16777237, Key_Tab: 9, Key_Backtab: 16777218,
            Key_P: 80, Key_N: 78,
            MetaModifier: 0x10000000, ControlModifier: 0x04000000, ShiftModifier: 0x02000000,
        },
    };
    vm.createContext(context);
    vm.runInContext('function handleKey(event) {' + handler[1] + '\n}', context);
    const toggle = { key: 32, modifiers: context.Qt.MetaModifier, accepted: false };
    context.handleKey(toggle);
    assert.equal(closed, 1);
    assert.equal(toggle.accepted, true);
    const space = { key: 32, modifiers: 0, accepted: false };
    context.handleKey(space);
    assert.equal(closed, 1);
    assert.equal(space.accepted, false);
    const escape = { key: 27, modifiers: 0, accepted: false };
    context.handleKey(escape);
    assert.equal(closed, 2);
    assert.equal(escape.accepted, true);
});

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

function search(windows, query) {
    const context = harness(windows);
    context.refreshWindows(null);
    context.searchField.text = query;
    context.filterWindows(true);
    return context;
}

// Copy into this realm: arrays built inside the vm context have a different prototype.
const captions = context => Array.from(context.matches, match => match.caption);

test('fuzzy search excludes non-matches and ranks acronym/word-start matches first', () => {
    const office = window({ caption: 'Untitled 1 — LibreOffice Writer', resourceClass: 'libreoffice-writer' });
    const firefox = window({ caption: 'GitHub — Mozilla Firefox', resourceClass: 'firefox' });
    const kate = window({ caption: 'main.qml — Kate', resourceClass: 'kate' });
    let context = search([office, kate, firefox], 'ff');
    assert.deepEqual(captions(context), [firefox.caption, office.caption]);
    assert.equal(context.selectedWindow, firefox);

    const shows = window({ caption: 'Movies and Shows Catalog', resourceClass: 'org.kde.dolphin' });
    const code = window({ caption: 'main.qml - project - Visual Studio Code', resourceClass: 'code' });
    context = search([shows, kate, code], 'VSC');
    assert.deepEqual(captions(context), [code.caption, shows.caption]);
});

test('fuzzy search favors prefixes and consecutive runs, and spans app and title', () => {
    const video = window({ caption: 'Skateboarding.mkv — mpv', resourceClass: 'mpv' });
    const kate = window({ caption: 'notes.txt — Kate', resourceClass: 'kate' });
    assert.deepEqual(captions(search([video, kate], 'kat')), [kate.caption, video.caption]);

    const scattered = window({ caption: 'Pocket checklist', resourceClass: 'notes' });
    const runs = window({ caption: 'Bookkeeping', resourceClass: 'org.kde.kmymoney' });
    assert.equal(search([scattered, runs], 'okk').matches[0], runs);

    const terminal = window({ caption: 'main.qml', resourceClass: 'konsole' });
    assert.deepEqual(captions(search([video, kate, terminal], 'kate notes')), [kate.caption]);
    assert.equal(search([video, kate], 'zzz').matches.length, 0);
    assert.equal(search([video, kate], 'zzz').selectedWindow, null);
});

test('empty query keeps KWin order and equal scores keep it as a tie-break', () => {
    const windows = ['Charlie', 'alpha', 'Bravo'].map(caption => window({ caption, resourceClass: 'app' }));
    assert.deepEqual(captions(search(windows, '  ')), ['Charlie', 'alpha', 'Bravo']);
    const twins = ['Report draft', 'Report final'].map(caption => window({ caption, resourceClass: 'app' }));
    assert.deepEqual(captions(search(twins, 'report')), ['Report draft', 'Report final']);
});

test('query changes reset selection to the top match; live updates keep it', () => {
    const windows = ['Terminal one', 'Terminal two', 'Editor'].map(caption =>
        window({ caption, resourceClass: 'app' }));
    const context = search(windows, 'term');
    context.windowList.currentIndex = 1;
    context.filterWindows(false); // e.g. a caption change while searching
    assert.equal(context.selectedWindow, windows[1]);
    context.searchField.text = 'termi';
    context.filterWindows(true); // the search field's onTextChanged path
    assert.equal(context.windowList.currentIndex, 0);
    assert.equal(context.selectedWindow, windows[0]);
});

test('fuzzy scorer keeps indices aligned for characters that fold to two units', () => {
    const context = harness([]);
    assert.equal(context.foldText('İstanbul').length, 'İstanbul'.length);
    assert.notEqual(context.fuzzyScore(context.foldText('İST'), 'İstanbul'), null);
    assert.equal(context.fuzzyScore('abc', 'ab'), null);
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

test('popup centering uses output origins and actual dimensions, including after resize', () => {
    const context = harness([]);
    context.dialog = { visible: true, width: 800, height: 400 };
    for (const geometry of [
        { x: 0, y: 0, width: 1920, height: 1080 },
        { x: 1920, y: 0, width: 2560, height: 1440 },
        { x: -1920, y: -1080, width: 1920, height: 1080 },
        { x: 0, y: 1080, width: 1280, height: 720 },
    ]) {
        context.outputGeometry = geometry;
        context.centerDialog();
        assert.equal(context.dialog.x + context.dialog.width / 2, geometry.x + geometry.width / 2);
        assert.equal(context.dialog.y + context.dialog.height / 2, geometry.y + geometry.height / 2);
    }
    context.dialog.width = 1000;
    context.dialog.height = 500;
    context.centerDialog();
    assert.equal(context.dialog.x, 140);
    assert.equal(context.dialog.y, 1190);
    context.dialog.visible = false;
    context.dialog.width = 600;
    context.centerDialog();
    assert.equal(context.dialog.x, 140, 'hidden popup is not repositioned');
});

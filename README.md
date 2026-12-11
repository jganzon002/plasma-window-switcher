# plasma-window-switcher

A Rofi-inspired window search overlay built with native KDE QML components.
The target is **KDE Plasma 6.8+ on Wayland**. The full overlay has passed a
user-reported interactive test on Plasma/KWin 6.8.3 with Qt 6.12.1. This remains an
experimental personal project; broader runtime compatibility is not established.

The implementation provides case-insensitive fuzzy search over window titles
and application classes, keyboard selection, and a live preview of the highlighted
window. It is intended to search across monitors, desktops, and activities,
including minimized windows. It excludes special windows and windows marked to
skip the taskbar or switcher. Results are ranked by a small built-in fuzzy scorer.
This is an independent project; Rofi and KDE are not bundled.

## AI disclosure and project origins

This started as a **personal desktop customization project** to bring a
Rofi-inspired window search workflow to KDE Plasma Wayland. The implementation,
installer, and project documentation were **generated or heavily assisted by
OpenAI Codex**. Codex also assisted with review and the licensing assessment below.

This repository has not undergone comprehensive human review, an independent
security audit, or comprehensive runtime testing. Automated and mock-based checks
do not establish correctness or compatibility in a running Plasma session.
See [Validation status](#validation-status) for the checks performed and the
remaining runtime gaps. Treat this as experimental code and review it before use.

## Dependencies

- KDE Plasma and KWin 6.8+ in a Wayland session; no X11 support.
- Qt Quick and Qt Quick Layouts, Plasma Core, Plasma Components 3, Kirigami,
  and KWin's embedded `org.kde.kwin` QML module.
- Bash, `kpackagetool6`, `kwriteconfig6`, and either `qdbus6` or `busctl`.
- Git for cloning; Python 3 and Qt's `qmllint` only for development checks.

Use your distribution's Plasma 6 packages. No compilation, Rofi installation,
third-party QML libraries, or elevated privileges are required.

## Installation and updates

Clone this repository and run the installer from a Plasma Wayland session:

```sh
git clone https://github.com/jganzon002/plasma-window-switcher.git
cd plasma-window-switcher
./install.sh
```

The installer installs or updates the package for the current user, writes
`[Plugins] plasma-window-switcherEnabled=true` in `kwinrc`, and asks KWin to
reconfigure. It checks the Wayland session variable, but does not enforce a KWin
version or verify that the QML loaded successfully. Errors from installation or
reconfiguration result in a nonzero exit status.

Press **Win+Space** (called **Meta+Space** in KDE) to request the overlay. If the key is already assigned,
resolve the conflict in System Settings as described below.

For updates, run `git pull` and `./install.sh` again. To reload an already running
copy, disable and re-enable **Plasma Window Switcher** in **System Settings →
Window Management → KWin Scripts**, applying each change, or log out and back in.
Reconfigure alone does not reload a running script's QML, and re-enabling it can
still run a cached older copy from the same path. To check which copy is running,
look for the `[plasma-window-switcher] <build tag> constructed` journal line
(`./debug.sh logs`); the tag is `buildTag` in `contents/ui/main.qml`. If the old
behavior persists, `./debug.sh restore` loads the checkout from a fresh path
without logging out. The debug helper runs a temporary copy; rerun `./install.sh`
after source changes so the installed package also contains the fixes for future
sessions.

## Controls and configuration

Implemented controls:

| Key | Action |
| --- | --- |
| Win+Space (Meta+Space) | Toggle overlay; opening clears the query |
| Text | Fuzzy-search window title and application class, ignoring case; the best match is selected |
| Down / Ctrl+N / Tab | Next result, wrapping |
| Up / Ctrl+P / Shift+Tab | Previous result, wrapping |
| Enter / Return | Activate selection and close |
| Escape / focus loss | Dismiss without activating selection |

Clicking a result also requests activation. Activation code switches activity and
virtual desktop when needed, unminimizes the window, and sets
`workspace.activeWindow`.

Change **Toggle Plasma Window Switcher** under **System Settings → Keyboard →
Shortcuts → KWin**. Meta is the Windows/Super key, not Alt; KRunner on Alt+Space is separate.
The default shortcut may conflict with an existing action;
the installer does not resolve shortcut conflicts.

There is no additional settings UI. Size and layout are defined in
`contents/ui/main.qml`; changes require updating and reloading the script.
Search is a case-insensitive subsequence match against the window title, the
application class (`resourceClass`), and `"class title"` combined, keeping the highest
score, so a query such as `kate notes` can span both. Windows that do not match are
hidden, and the rest are sorted best first. The scorer favors exact prefixes,
consecutive characters, and characters that start a word or camel-case hump, so `ff`
ranks **F**ire**f**ox above Libre**Off**ice and `vsc` finds **V**isual **S**tudio **C**ode.
Every change to the query re-selects the top result, so Enter switches to the best
match. Equal scores, and an empty query, keep KWin's window list order (stacking
order, not MRU). Scoring weights are constants in `fuzzyScore()` in `contents/ui/main.qml`.

## Known limitations and API details

- **Limited runtime coverage:** a user reported the full overlay working after
  testing search, keyboard navigation, activation, previews, and dismissal on the
  configuration below. Other versions and edge cases, including minimized windows
  and cross-desktop/activity switching, have not been individually verified.
- **Positioning:** the floating `PlasmaCore.Dialog` uses `PopupMenu` with `Qt.Popup`.
  On opening, it sizes and centers within `workspace.activeScreen.geometry`, using
  logical coordinates and the actual dialog size including Plasma margins. This
  in-process KWin surface supports explicit positioning. Centering is re-applied
  after mapping and size changes. Coordinate regression checks cover offset and
  negative-origin outputs; the new placement still needs live-session confirmation.
- Activation and search focus are requested immediately and again on the next
  event-loop iteration. This does not prove the surface has mapped or gained focus.
- Minimized or non-visible clients may show their last available preview frame.
- Opening on small screens, multiple monitors, fractional scaling, and different
  themes has not been tested.
- The installer tries update after any failed package install; the initial error
  remains visible if the failure was caused by something other than an existing copy.

KWin exposes the C++ `WindowThumbnailItem` class to QML as
**`KWin.WindowThumbnail`**. The preview uses that exported type with
`wId: modelData.internalId`. See the
[KDE declaration](https://invent.kde.org/plasma/kwin/-/blob/Plasma/6.8/src/scripting/windowthumbnailitem.h).
The script uses `KWin.Workspace.windows` through a local `workspace` property
and `KWin.ShortcutHandler`. The declarative workspace exposes `windows` as a QML
list property; `windowList()` belongs to the JavaScript workspace wrapper and
cannot be called from this QML script. It contains no X11 compatibility path.

## Diagnosing an overlay that does not open

KWin hosts this script; restarting `plasmashell` does not reload it. An installed
file can differ from the component still running in KWin's shared QML engine.
A package listed as enabled or registered is not proof that its QML constructed
successfully or that its shortcut can display the overlay.

From a terminal in your Plasma session, run:

```sh
./debug.sh status
./debug.sh probe
```

The probe temporarily unloads the full script and loads a small Plasma popup
dialog from a fresh temporary path. It keeps the existing shortcut action name
and persistent settings. Press Win+Space, type in the field, then press Escape.
The probe logs construction, shortcut delivery, enumeration, visibility, and focus,
without collecting window titles or typed text. If the key does nothing, invoke the action
directly to distinguish shortcut delivery from QML execution:

```sh
./debug.sh invoke
./debug.sh logs
```

Report the output and whether the field appeared and accepted typing. The minimal
popup probe has been verified by a user to open and accept typing immediately
on the installation described below. This does not validate the full switcher.
After establishing that baseline, reload the full source checkout for comparison:

```sh
./debug.sh restore
```

KWin 6.8.3 numbers a newly loaded script by how many scripts are loaded, so after
an unload the number can belong to a script that still holds its
`/Scripting/ScriptN` D-Bus path. The new script then cannot register that path,
and `run` reaches the other script: nothing starts and nothing is logged, leaving
Win+Space unbound. `restore` and `probe` detect a taken number, reserve it with an
idle placeholder script, load again, and unload the placeholders once started.
The helper inspects only `/Scripting`, because introspecting KWin's whole D-Bus
tree floods its journal with `borderActivated` warnings.

These commands need `qdbus6`, `dbus-send`, and access to the running session bus. Temporary QML
copies are retained under the printed temporary directory for inspecting journal
line numbers. They may be deleted after unloading the corresponding debug script.
The helper does not modify installed package files or enable/shortcut settings;
logging out ends the temporary script instances.

The investigated installation reports Plasma 6.8.3, KWin 6.8.3, Qt 6.12.1,
Kirigami 6.32.0, and libplasma 6.8.3. KPackage recognizes the installed package,
and saved settings show it enabled with Meta+Space assigned. Journals show the
shortcut reached an older component that still called `windowList()`, even though
the installed file already used `windows`. A stale loaded component is therefore
suspected; fresh-path loading bypassed that stale component. Direct D-Bus inspection and
interactive testing are blocked in the development sandbox. A user subsequently
verified probe construction, Win+Space delivery, window enumeration, and dialog
visibility. The normal-dialog probe reported Qt focus but did not accept typing.
A follow-up user test confirmed that `Qt.Popup` with
`PlasmaCore.Dialog.PopupMenu` accepts typing without clicking first, with key and
text-edit events in the journal. The full switcher now uses that verified popup
configuration. After loading the full source with `./debug.sh restore`, the user
reported the full overlay working, following the requested search, navigation,
activation, preview, and dismissal checks. Win+Space is also handled locally while the popup owns
the keyboard grab.

API review uses the matching
[KWin v6.8.3 workspace declaration](https://github.com/KDE/kwin/blob/v6.8.3/src/scripting/workspace_wrapper.h),
[thumbnail declaration](https://github.com/KDE/kwin/blob/v6.8.3/src/scripting/windowthumbnailitem.h),
[script D-Bus interface](https://github.com/KDE/kwin/blob/v6.8.3/src/scripting/org.kde.kwin.Script.xml),
installed Window headers, and installed Qt/Plasma QML type descriptions.
Broader runtime verification is still required beyond that single tested setup. Standalone linting resolves the installed
Plasma/Qt modules but cannot resolve KWin's embedded QML module.

## Validation status

Verified during development:

- JSON parsing and Bash syntax checks.
- Real package installation and update in temporary XDG directories.
- Extracted JavaScript logic checks for search, exclusions, navigation, selection,
  activation assignments, and stale-window handling, using mock workspace objects.
- Installer update and D-Bus fallbacks using mocked commands.
- Uninstaller command order, D-Bus fallback, offline removal, and error exits using
  mocked commands; no live-session uninstallation test was performed.

The earlier logic and installer checks were ad hoc development checks. A small
regression suite for declarative window enumeration, activation, stale selections,
local Win+Space handling, and popup centering is now included under `tests/`. Mock-based checks do
not validate KWin's runtime behavior.

A user subsequently confirmed that the full overlay works on the Plasma/KWin
6.8.3 and Qt 6.12.1 setup described above. This was a manual smoke test, not
comprehensive human review, automated compositor testing, or verification of every
navigation variant and desktop/activity configuration.

```sh
python3 -m json.tool metadata.json >/dev/null
bash -n install.sh uninstall.sh debug.sh
qmllint contents/ui/main.qml
```

Find `qmllint` in your distribution's Qt 6 tool directory if it is outside PATH.
Standalone linting was run and reported unresolved KWin imports and related type
warnings: KWin registers its module inside the compositor. Linting is incomplete,
and its exit status alone must not be treated as a compatibility test.
An isolated headless runtime check could not start because the development sandbox
denied D-Bus socket creation. Runtime results above were reported by the user
from their live session; the agent could not interact with that session directly.

A subsequent user test on KWin 6.8.3 confirmed that the shortcut reached the
script, but opening failed on the invalid `windowList()` call. Both enumeration
and activation lookups now use indexed snapshots of the declarative `windows`
property. This fix has regression coverage with a QML-list-shaped mock. The
popup keyboard-grab fix then enabled the successful user smoke test.

Run the optional regression checks with Node.js (built-in modules only):

```sh
node --test tests/window-list.test.cjs
```

Before relying on the script, test in a Plasma 6.8+ Wayland session:

1. Open windows on two desktops/outputs, including a minimized window. Toggle the
   overlay on each output and check placement, immediate focus, and preview.
2. Search by title and application class with mixed case and with no results.
3. Cycle past both ends with every navigation key; confirm scrolling.
4. Activate minimized and other-desktop/activity windows; check focus/destination.
5. Reopen after a query, verify it cleared, then test Escape and external focus loss.
6. Rename, open, close, or change switcher eligibility while searching, including
   closing the selected window. Verify excluded windows can become eligible again.
7. Reassign the shortcut, check conflicts, and test scaling and theme changes.

## Uninstallation

From your checkout, run:

```sh
./uninstall.sh
```

The uninstaller disables the script, asks KWin to unload it using `qdbus6` (with
`busctl` as a fallback), and removes the installed user package. Run it as your
normal user, without `sudo`. It works independently of your current directory.
If KWin cannot be reached, package removal still proceeds; the script exits with
an error and asks you to log out and back in to unload any running copy.

Alternatively, disable the script in **KWin Scripts** and apply, then run:

```sh
kwriteconfig6 --file kwinrc --group Plugins --key plasma-window-switcherEnabled false
qdbus6 org.kde.KWin /KWin reconfigure
kpackagetool6 --type=KWin/Script -r plasma-window-switcher
```

If `qdbus6` is unavailable, replace its command with:

```sh
busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure
```

The disabled configuration entry may remain in `kwinrc`. A custom shortcut entry
may also remain in KDE's shortcut configuration; remove it through System Settings
if needed. No system packages are removed.

## Maintenance and contributions

Maintenance is on a **best-effort basis**, with no guarantees of continued
development, support, response times, bug fixes, or compatibility with future
Plasma releases. This is a personal customization project rather than a supported
product.

Contributions, bug reports, forks, and prospective maintainers are welcome. If you
would like to help maintain the project, open an issue to discuss it. For runtime
reports, include Plasma/KWin and Qt versions, confirmation of a Wayland session,
reproduction steps, and expected versus actual behavior. Remove window titles,
personal paths, and credentials from logs before sharing them. Please identify
any third-party code or assets in contributions, including their sources, licenses,
and required notices; do not assume they can be relicensed under MIT.

## License and provenance review

The repository is offered under [MIT](LICENSE) for the rights its contributors can
grant. The MIT notice must accompany copies or substantial portions. The review
below found **no identified conflict with retaining MIT for the current project
files**. It is an AI-assisted source review, not independent legal clearance or a
guarantee that all generated material is original or copyrightable.

### Scope and findings

The initial review covered all six original tracked files, the initial commit,
and the available generation history. The subsequently added `uninstall.sh` and
regression checks were also generated for this project and reviewed for third-party
incorporation. Diagnostic scripts and probe QML were subsequently authored for this
project using the same exposed APIs; no upstream implementation was copied.
There are no bundled third-party libraries, binaries, icons, fonts, or images.

| Files | Finding |
| --- | --- |
| `contents/ui/main.qml` | Generated for this project using KDE/Qt QML APIs. No substantial copied third-party implementation identified. |
| `install.sh`, `uninstall.sh` | Generated package/configuration commands and shell control flow. No third-party script incorporation identified. |
| `metadata.json` | Project values in KPackage's required schema; schema/API use is distinct from copying an implementation. |
| `README.md`, `.gitignore` | Project documentation and conventional ignore patterns; no substantial third-party text identified. |
| `LICENSE` | Standard MIT license text and a project contributor copyright notice; does not claim ownership of upstream work. |

KDE API documentation, declarations, and examples were consulted during generation.
In particular, the consulted
[KWin quick-script example](https://github.com/KDE/kwin/blob/master/examples/quick-script/package/contents/ui/main.qml)
is marked MIT and credits Vlad Zahorodnii. Comparing it with this project's QML
found common imports, shortcut properties, thumbnail API names, and conventional
QML structure, rather than substantial reuse of its list model, toggle algorithm,
rendering transform, or positioning implementation. No example implementation
was identified as incorporated; its author notice is recorded here as a reference,
not an assertion that the example was copied.

The consulted
[KWin thumbnail declaration](https://github.com/KDE/kwin/blob/master/src/scripting/windowthumbnailitem.h)
and [Plasma dialog declaration](https://github.com/KDE/libplasma/blob/master/src/plasmaquick/dialog.h)
carry GPL-2.0-or-later notices. This project refers to their exposed QML types and
properties; it does not include those headers or their implementation code. API
use and functional inspiration do not by themselves establish that implementation
code was copied. No Rofi source incorporation was identified.

### Attribution requirements and limits

No additional third-party source notice requirement was identified for the files
currently included, beyond preserving this project's MIT notice. If an upstream
MIT example is later copied or substantially adapted, preserve its copyright and
permission notices. GPL implementation code must retain its notices and comply
with its GPL terms; it cannot simply be labeled MIT. KDE's libraries, themes,
and icons retain their own licenses, and this repository does not relicense them.

MIT/Expat is listed as GPL-compatible by the
[Free Software Foundation](https://www.gnu.org/licenses/license-list.html#Expat).
Compatibility permits use in GPL-covered combinations; it does not erase the GPL
or make upstream code MIT. Whether a particular in-process script and host form a
combined work can require separate analysis; the
[FSF's plug-in guidance](https://www.gnu.org/licenses/gpl-faq.html#GPLPlugins)
discusses that distinction. A distribution bundling this script with KDE/Qt must
review its combined-work and dependency obligations separately. This review does
not settle that distribution question.

No exhaustive comparison against all third-party projects or AI training sources
was possible, and the available history is not a full independent provenance trail. No specific unresolved copying claim was found. If
substantial upstream reuse is identified, resolve its attribution and licensing
before distribution; the current MIT declaration is not permission to disregard
that source's terms.

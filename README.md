# plasma-window-switcher

A Rofi-inspired window search overlay built with native KDE QML components.
The target is **KDE Plasma 6.8+ on Wayland**. This is experimental: it has not
been validated interactively in a running Plasma session, and runtime compatibility
is not established.

The implementation provides case-insensitive substring search over window titles
and application classes, keyboard selection, and a live preview of the highlighted
window. It is intended to search across monitors, desktops, and activities,
including minimized windows. It excludes special windows and windows marked to
skip the taskbar or switcher. Search uses substring matching, not fuzzy ranking.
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

Press **Meta+Space** to request the overlay. If the key is already assigned,
resolve the conflict in System Settings as described below.

For updates, run `git pull` and `./install.sh` again. To reload an already running
copy, disable and re-enable **Plasma Window Switcher** in **System Settings →
Window Management → KWin Scripts**, applying each change, or log out and back in.
Reconfigure alone does not reload a running script's QML.

## Controls and configuration

These are the implemented controls; interactive behavior still needs verification:

| Key | Action |
| --- | --- |
| Meta+Space | Toggle overlay; opening clears the query |
| Text | Search window title or application class, ignoring case |
| Down / Ctrl+N / Tab | Next result, wrapping |
| Up / Ctrl+P / Shift+Tab | Previous result, wrapping |
| Enter / Return | Activate selection and close |
| Escape / focus loss | Dismiss without activating selection |

Clicking a result also requests activation. Activation code switches activity and
virtual desktop when needed, unminimizes the window, and sets
`workspace.activeWindow`.

Change **Toggle Plasma Window Switcher** under **System Settings → Keyboard →
Shortcuts → KWin**. The default shortcut may conflict with an existing action;
the installer does not resolve shortcut conflicts.

There is no additional settings UI. Size and layout are defined in
`contents/ui/main.qml`; changes require updating and reloading the script.
Search result order follows KWin's window list, with no MRU sorting or fuzzy scores.

## Known limitations and API details

- **Runtime unverified:** keyboard focus, dismissal, global shortcut delivery,
  desktop/activity switching, and live thumbnail rendering need testing in Plasma.
- **Positioning:** the floating `PlasmaCore.Dialog` uses `OnScreenDisplay`, sizes
  against `workspace.activeScreen`, and delegates placement to Plasma/KWin. It does
  not set screen coordinates. Centering on the active monitor is a design goal,
  not verified behavior; the dialog type alone does not establish that guarantee.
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
The script uses `KWin.Workspace.windowList()` through a local `workspace` property
and `KWin.ShortcutHandler`. It contains no X11 compatibility path.

## Validation status

Verified during development:

- JSON parsing and Bash syntax checks.
- Real package installation and update in temporary XDG directories.
- Extracted JavaScript logic checks for search, exclusions, navigation, selection,
  activation assignments, and stale-window handling, using mock workspace objects.
- Installer update and D-Bus fallbacks using mocked commands.

The logic and installer checks above were ad hoc development checks, not a bundled
test suite, and do not validate KWin's runtime API behavior.

```sh
python3 -m json.tool metadata.json >/dev/null
bash -n install.sh
qmllint contents/ui/main.qml
```

Find `qmllint` in your distribution's Qt 6 tool directory if it is outside PATH.
Standalone linting was run and reported unresolved KWin imports and related type
warnings: KWin registers its module inside the compositor. Linting is incomplete,
and its exit status alone must not be treated as a compatibility test.
An isolated headless runtime check could not start because the development sandbox
denied D-Bus socket creation. No successful compositor runtime test is claimed.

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

Disable the script in **KWin Scripts** and apply before removing the package:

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

All six tracked files, the single reachable initial commit, and the available
generation history were reviewed. There are no bundled third-party libraries,
binaries, icons, fonts, or images.

| Files | Finding |
| --- | --- |
| `contents/ui/main.qml` | Generated for this project using KDE/Qt QML APIs. No substantial copied third-party implementation identified. |
| `install.sh` | Generated package/configuration commands and shell control flow. No third-party script incorporation identified. |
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
was possible, and the repository has only one initial commit rather than a full
independent provenance trail. No specific unresolved copying claim was found. If
substantial upstream reuse is identified, resolve its attribution and licensing
before distribution; the current MIT declaration is not permission to disregard
that source's terms.

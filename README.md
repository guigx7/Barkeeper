<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Barkeeper icon">
</p>

<h1 align="center">Barkeeper</h1>

<p align="center"><b>Keeps your Mac's menu bar tidy.</b></p>
<p align="center">Hide, group and rearrange menu bar items, and reach hidden ones in a click.</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-black">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-orange">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue">
</p>

---

Menu bars fill up fast, and on a MacBook with a notch, icons silently disappear behind it. Barkeeper
splits your menu bar into sections, keeps what you don't need out of sight, and brings it back
exactly when you want it. It's free and open source, with no account and no telemetry. It only goes
online to check for updates, if you let it, and to test your speed, when you ask.

<p align="center">
  <img src="docs/images/settings-general.png" width="860" alt="Barkeeper settings: General">
</p>

## Features

### Hide what you don't need
- **Three sections:** *Shown* (always visible), *Hidden* (revealed on demand) and *Always Hidden*
  (with ⌥-click on the Barkeeper icon).
- **Click the Barkeeper icon** to reveal hidden items.
- **Your own clicks:** choose what ⌥-click, ⇧-click and ⌥⇧-click on the icon do. For example, ⇧-click
  shows everything in the menu bar and ⌥-click shows hidden items below it.
- **Automatic rehide** when you click elsewhere or once an item's menu closes.
- The Barkeeper icon itself can never end up hidden.

### Find anything
- **Search:** press ⌃⌥⌘B, type a name and press Return to open any menu bar item, hidden or not.
  ⌥Return right-clicks it.
- **Shortcuts** for search, showing hidden items and opening each group. All of them can be changed.

<p align="center">
  <img src="docs/images/settings-shortcuts.png" width="860" alt="Barkeeper settings: Shortcuts">
</p>

### Arrange it visually
- **Menu Bar Layout:** drag items between sections and reorder them, and Barkeeper rearranges the
  real menu bar to match.
- **Organize Now** puts everything back where you saved it, including items of apps that were
  closed when you arranged them.
- **Keep organized automatically:** optionally, Barkeeper restores your arrangement by itself when apps
  or displays change, once you stop typing and moving the pointer.
- **Profiles:** keep several arrangements and switch between them by hand, when a display is connected,
  with a Focus (System Settings → Focus → Add Filter) or from the Shortcuts app.
- **Show when it changes:** right-click a hidden item in the layout to have it appear for a moment
  whenever its icon changes.
- **Spacers** to separate clusters of icons.
- **New apps stay visible:** when an app you've never used adds a menu bar item, it goes to *Shown*
  instead of disappearing.

<p align="center">
  <img src="docs/images/settings-layout.png" width="860" alt="Barkeeper settings: Menu Bar Layout">
</p>

### Groups
- Bundle several items behind a single icon of your choice (SF Symbol or emoji, with an optional
  title). Click it, or just hover, to open the group in a small panel.

### The Barkeeper Bar
- Shows hidden items in a bar **below** the menu bar instead of expanding them in place, which is
  ideal on notched screens. You can turn it on only for screens with a notch.
- Clicking an item opens its real menu in place, without moving your pointer. Only that item
  appears in the menu bar. Right-click works too.
- Opened with a shortcut, it follows the arrow keys and Return. It wraps onto more rows when the items
  don't fit, and uses Liquid Glass on macOS 26.

### Menu bar actions
Give every gesture on the menu bar a job:

| Gesture | Where |
|---|---|
| Left, right and middle click | Empty menu bar space |
| Scroll / swipe up, down, left, right | Anywhere on the menu bar |
| Hover | Empty menu bar space (reveals hidden items, hides them when you leave) |

Available actions: show/hide hidden items, switch to the desktop on the left/right,
**Mission Control**, **App Exposé** and **Show Desktop**.

### Keep Awake
- **Right-click the Barkeeper icon** and pick how long your Mac should stay awake: from 15 minutes to 8
  hours, until a time you choose, or until you turn it off. The screen can stay on or not.
- **The icon changes color** while it's on. Choose the color, or none, in Settings → Keep Awake.
- **With the lid closed:** optional, and off until you turn it on. It ends when the battery drops below 20%.

### System, network and energy
Right-click the Barkeeper icon for a look at your Mac:
- **System:** processor and graphics use and temperature, memory, swap and connected USB devices.
- **Network:** speeds, the apps using the network, your local address, and a speed test (macOS's own, with
  Apple's servers, only when you click it).
- **Energy:** battery charge, health, temperature and time left, and how many watts your Mac is using.
- Arrows show the apps using the most. macOS only tells about your account's apps there, so system processes
  are missing from the processor, memory and energy lists.
- It only measures while the panel is open, to save battery. Readings a Mac doesn't offer are left out.

### And also
- Right-click the icon for search, layout profiles, updates and settings; middle-click it to open Settings.
- Works across multiple displays and on notched MacBooks.
- Dozens of icons for the Barkeeper item, including a custom bee 🐝.
- Starts at login, if you want it to.
- Exports and imports your settings, profiles and groups.
- Available in English and Brazilian Portuguese.
- One-click export of debug logs for bug reports.

## Requirements

- macOS 14 Sonoma or later (including macOS 26 Tahoe)

## Permissions

Barkeeper asks for two permissions in **System Settings → Privacy & Security**:

| Permission | Why | Required |
|---|---|---|
| **Accessibility** | To read, click and move menu bar items, and to react to clicks and scrolls on the menu bar. | Yes |
| **Screen Recording** | To show images of hidden items in Menu Bar Layout and in the Barkeeper Bar. Nothing is recorded or saved. | Optional |

Keeping your Mac awake **with the lid closed** needs an administrator password, once. Barkeeper installs a
`sudo` rule (`/etc/sudoers.d/barkeeper-lid`) that lets your account run `pmset disablesleep 1` and `0`, and
nothing else, without a password. Other apps in your account could use that rule too. Remove it at any time in
Settings → Keep Awake, or with `sudo rm /etc/sudoers.d/barkeeper-lid`. Remove it before uninstalling Barkeeper.

If Barkeeper crashes while keeping a closed Mac awake, normal sleep comes back the next time it opens. To restore
it yourself, run `sudo pmset disablesleep 0`.

Everything stays on your Mac. Barkeeper only uses the network for the update check on GitHub, which
is off until you allow it, and for the speed test, which runs macOS's own tool with Apple's servers when you
click it.

## Install

### Terminal (recommended)

```sh
curl -fsSL https://raw.githubusercontent.com/guigx7/Barkeeper/main/install.sh | sh
```

[The script](install.sh) downloads the latest release, checks its checksum and signature, and puts
`Barkeeper.app` in `/Applications`. Barkeeper can then update itself, or run the script again.

### Homebrew

```sh
brew install --cask guigx7/tap/barkeeper
```

The cask removes the macOS quarantine flag from Barkeeper after installing it, because the app isn't
notarized (see the note below). Update with `brew upgrade --cask barkeeper`.

### Manual download

1. Download `Barkeeper.zip` from the [latest release](https://github.com/guigx7/Barkeeper/releases/latest),
   unzip it and move `Barkeeper.app` to `/Applications`.
2. Open it. macOS blocks the first launch: go to **System Settings → Privacy & Security**, scroll down
   and click **Open Anyway** next to the Barkeeper message, then confirm.

Whichever way you install it, grant the [permissions](#permissions) Barkeeper asks for on first launch.

> [!NOTE]
> Barkeeper isn't notarized by Apple, which requires a paid developer account. That means Apple hasn't
> scanned it, and macOS blocks copies downloaded with a browser until you allow them. Releases are
> signed with Barkeeper's own certificate, so macOS can recognize updates as the same app.

### Build from source

Requires Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/guigx7/Barkeeper.git
cd Barkeeper
xcodegen generate
xcodebuild -project Barkeeper.xcodeproj -scheme Barkeeper -configuration Release -derivedDataPath build \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
open build/Build/Products/Release/Barkeeper.app
```

## Development

- The Xcode project is generated by [XcodeGen](https://github.com/yonaskolb/XcodeGen) from
  [`project.yml`](project.yml) and is not checked in. Edit `project.yml`, not the `.xcodeproj`.
- `scripts/build.sh` builds a Debug copy into `build/`.
- `scripts/test.sh` runs the tests, without launching the app or touching your menu bar.
  `TEST_RUNNER_SNAPSHOT_DIR=<folder> scripts/test.sh` also draws the screens to PNG files, including the
  README images.
- `scripts/release.sh` builds and signs a release; `--publish` also creates the GitHub release. Bump
  `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml` first, and update the cask in
  [homebrew-tap](https://github.com/guigx7/homebrew-tap) afterwards.
- Code layout:

  ```
  Barkeeper/
    App/        App lifecycle and wiring
    Platform/   WindowServer, Accessibility, event synthesis, displays, screen capture
    MenuBar/    Item scanning, control items, hiding, moving, layout, menu bar triggers
    Panel/      The Barkeeper Bar and opening hidden items
    Groups/     Menu bar item groups
    Profiles/   Layout profiles, Focus filter and Shortcuts actions
    Search/     Searching items by name
    KeepAwake/  Keeping the Mac awake, also with the lid closed
    Monitor/    System, network and energy readings
    Shortcuts/  Global keyboard shortcuts
    Welcome/    First-run tour
    Settings/   Settings window (SwiftUI)
    Support/    Preferences, logging, log export
  ```

- Logs: `log stream --info --predicate 'subsystem == "br.tec.guigx.Barkeeper"'`.

## Contributing

Bug reports and pull requests are welcome. For bugs, please attach the debug log
(**Settings → About → Export Debug Logs…**) and tell us your macOS version and display setup.

## License

[MIT](LICENSE) © 2026 Guilherme Abdelnor "guigx7"

<a id="readme-top"></a>

<div align="center">

<img src="Assets/Assets.xcassets/AppIcon.appiconset/AppIcon-iOS-Default-512x512@1x.png" alt="DockDoor Logo" width="128"/>

</div>

<h1 align="center">DockDoor</h1>

<div align="center">

<p>
  <a href="https://github.com/ejbills/DockDoor/releases/latest/download/DockDoor.dmg">
    <img src="https://img.shields.io/github/downloads/ejbills/DockDoor/latest/total?style=flat&label=Downloads%20%40latest&labelColor=444&logo=hack-the-box&logoColor=white&cacheSeconds=600" alt="Latest downloads">
  </a>
  <a href="https://github.com/ejbills/DockDoor/releases">
    <img src="https://img.shields.io/github/downloads/ejbills/DockDoor/total?label=Total%20Downloads" alt="Total downloads">
  </a>
</p>

![Swift](https://img.shields.io/badge/Swift-FA7343?style=for-the-badge&logo=swift&logoColor=white)
![XCode](https://img.shields.io/badge/Xcode-007ACC?style=for-the-badge&logo=Xcode&logoColor=white)
![Git](https://img.shields.io/badge/GIT-E44C30?style=for-the-badge&logo=git&logoColor=white)
![MacOS](https://img.shields.io/badge/mac%20os-000000?style=for-the-badge&logo=apple&logoColor=white)

**Every window, one hover away.**

Live window previews, Alt+Tab switching and keyboard controls for the Dock you already have.

</div>

> [!NOTE]
> **This is [DoubleGremlin181](https://github.com/DoubleGremlin181)'s fork of [DockDoor](https://github.com/ejbills/DockDoor).** It adds a [Space Switcher](#space-switcher) and [per-display desktop memory](#remember-desktop-layouts-per-display) on top of upstream, which it tracks. The sections from [About The Project](#about-the-project) down are upstream's README.

## This Fork

### Install

With Homebrew:

```sh
brew install --cask doublegremlin181/tap/dockdoor-fork
```

Or with the install script, which downloads the latest release, checks that it's signed by this fork, and installs and opens it:

```sh
curl -fsSL https://raw.githubusercontent.com/DoubleGremlin181/DockDoor/HEAD/install.sh | bash
```

Grant Accessibility and Screen Recording when DockDoor asks. After that it updates itself from this fork's releases.

The fork is signed with a free developer certificate but not notarized, since notarization needs Apple's paid Developer Program. Homebrew and the script clear macOS's quarantine flag on DockDoor, so it opens without a warning. If you'd rather install by hand, download [DockDoor.dmg](https://github.com/DoubleGremlin181/DockDoor/releases/latest/download/DockDoor.dmg) from the [latest release](https://github.com/DoubleGremlin181/DockDoor/releases/latest) and drag DockDoor into Applications. Its first launch then shows *Apple could not verify "DockDoor" is free of malware* with only **Move to Trash** and **Done**:

1. Click **Done**.
2. Open **System Settings › Privacy & Security** and scroll to **Security**, where *"DockDoor" was blocked* has an **Open Anyway** button. Click it and authenticate.
3. Open DockDoor again and click **Open Anyway** in the dialog.

The fork has its own bundle ID (`io.github.doublegremlin181.DockDoor`), so its settings and permissions are separate from upstream DockDoor and it never updates to an upstream build. Quit upstream DockDoor before using it, since both hook the Dock and the same shortcuts.

Versions look like `1.40.1-fork.3`: the upstream release the build is based on, then a count of fork releases on that base. Each release's notes link the exact upstream commit.

### Space Switcher

Press **Option+Tab** to see every Space on every display, each with a preview of its windows. Keep holding Option and tap Tab to move through them, then release to switch. The switch lands directly on the chosen Space, even several desktops away, without animating through the ones in between.

- **Preview styles:** Mini desktop (window thumbnails at their real positions), Exploded (spread out like Mission Control) or Window list (compact rows).
- **Move windows between Spaces:** press **M** to send the active window to the selected Space, or drag windows onto another Space while the switcher is open.
- **Multiple displays:** one row per display with Mission Control's desktop numbering and optional display names. Rows can be ordered main display first, left to right, top to bottom, or by the display with the mouse or active window. The switcher opens on the screen with the mouse, the one with the active window, or a pinned screen.
- **Stay open:** turn off **Release initializer key to switch Space** to keep the switcher open after releasing the shortcut. Navigate with the arrow keys and confirm with the selection key or a click.
- **Also:** start on the next Space, move the cursor to the selected display after switching, adjust card width and Space labels, and change the shortcut. Shortcuts that clash with the Window Switcher are detected.

It's off by default: turn it on in **Settings › Space Switcher**. Shortcuts live under **Settings › Keybinds**.

### Remember desktop layouts per display

When a display is unplugged, macOS piles its windows onto the remaining display. With this on, DockDoor keeps the unplugged display's desktops apart and moves each window back to its original display and desktop when the display returns. Only windows the Space Switcher has seen are remembered, and desktops are never created or removed. It needs **Displays have separate Spaces** (System Settings › Desktop & Dock) and lives under **Settings › Space Switcher › Display memory**.

Nothing is moved or resized while the Mac is asleep, its displays are off or the screen is locked: a monitor that was on before sleep usually re-attaches a few seconds after the wake, and macOS then puts its windows back by itself.

### Reporting a problem

Turn on **Settings › Support › Debug Logging**, reproduce the problem, then click **Export Diagnostics Report**. It saves one text file to Downloads with the displays, Spaces, window positions (as the app and as the window server see them), DockDoor's settings and the recent log, ready to attach to an issue. The file includes app names and window titles. The log itself lives in `~/Library/Logs/DockDoor` and is capped at a few megabytes.

![DockDoor showing four Chrome windows as live previews above the Dock](resources/web/previews-poster.webp)

## Table of Contents

  <ol>
    <li><a href="#about-the-project">About The Project</a></li>
    <li><a href="#install">Install</a></li>
    <li><a href="#features">Features</a></li>
    <li><a href="#privacy">Privacy</a></li>
    <li><a href="#dockdoor-pro">DockDoor Pro</a></li>
    <li><a href="#works-with-dockdoor">Works with DockDoor</a></li>
    <li><a href="#contributing">Contributing</a></li>
    <li><a href="#license">License</a></li>
  </ol>

## About The Project

**DockDoor** brings window previews to the macOS Dock, the way Windows and Linux have had them for years. Hover an app in the Dock to see all of its open windows as live thumbnails, then click one to switch to it, or close, minimize and quit it right from the preview.

It doesn't replace the Dock. DockDoor is a small native app that runs from the menu bar and adds to the Dock that ships with macOS, in Liquid Glass on macOS 26 and later.

See it in motion at **[dockdoor.net](https://dockdoor.net)**.

<p align="right"><a href="#readme-top">Back to top ⬆️</a></p>

## Install

- **[Download DockDoor.dmg](https://github.com/ejbills/DockDoor/releases/latest/download/DockDoor.dmg)**
- Or with Homebrew: `brew install --cask dockdoor`

Free for macOS 13 Ventura and later, on Apple silicon and Intel. Notarized by Apple, and it keeps itself up to date.

Only download DockDoor from [dockdoor.net](https://dockdoor.net) or this repository's [releases](https://github.com/ejbills/DockDoor/releases).

<p align="right"><a href="#readme-top">Back to top ⬆️</a></p>

## Features

### Dock previews

Hover any app in the Dock to see its windows, including ones on other desktops, other displays, and minimized or hidden ones. Each preview has close, minimize, full screen and quit buttons, and a middle-click closes a window without switching to it.

![A Dock preview with window controls above each thumbnail](resources/web/layout-default.webp)

### Alt+Tab for every window

Hold <kbd>⌥</kbd> and press <kbd>Tab</kbd> to see every open window, not just every app. Press <kbd>Tab</kbd> to move through them and release to switch. Type to search, or change the shortcut in Settings.

![The window switcher showing four windows](resources/web/switcher.webp)

### Command-Tab, with windows

While you hold <kbd>⌘</kbd> and <kbd>Tab</kbd>, DockDoor shows the highlighted app's windows above the built-in app switcher, so you can pick a specific window.

![Command-Tab with window previews above it](resources/web/cmd-tab.webp)

### Folders, widgets and more

<table>
  <tr>
    <td width="50%"><img src="resources/web/folder-pop.webp" alt="A Dock folder opened as a sortable list of files"><br><b>Folder Pop</b><br>Hover a folder in the Dock to see, sort and open what's inside.</td>
    <td width="50%"><img src="resources/web/music-widget-poster.webp" alt="A music player shown when hovering an app that's playing audio"><br><b>Music controls</b><br>Hover an app that's playing audio for a player instead of thumbnails, with synced lyrics for Spotify and Apple Music.</td>
  </tr>
  <tr>
    <td width="50%"><img src="resources/web/compact-list.webp" alt="Four windows shown as a compact list of titles"><br><b>Compact list</b><br>Show an app's windows as a list of titles, all the time or once it has a lot of them.</td>
    <td width="50%"><img src="resources/web/large-previews.webp" alt="Four large window previews in a two by two grid"><br><b>Large previews</b><br>Make thumbnails bigger to tell similar windows apart.</td>
  </tr>
</table>

Plus:

- **Gestures:** swipe two fingers on a preview to minimize or maximize a window, scroll on a Dock icon to show or hide an app, or shake a preview to minimize everything else.
- **Quick quit:** hold <kbd>⌘</kbd> and right-click a Dock icon to quit the app, or add <kbd>⌥</kbd> to force quit.
- **Calendar:** hover Calendar to see the rest of today's events.
- **AppleScript and CLI:** control previews, the switcher and windows from scripts. See the [docs](https://dockdoor.net/docs).

### Make it look like yours

Choose Liquid Glass (macOS 26 and later), frosted or clear, and set the preview size, spacing, corners and where the window controls sit.

<table>
  <tr>
    <td width="50%"><img src="resources/web/layout-embedded.webp" alt="Dock preview with controls floating on each window"></td>
    <td width="50%"><img src="resources/web/settings-appearance.webp" alt="DockDoor's Appearance settings"></td>
  </tr>
</table>

<p align="right"><a href="#readme-top">Back to top ⬆️</a></p>

## Privacy

Nothing leaves your Mac. DockDoor has no servers to send anything to: no analytics, no usage tracking and no crash reporters. Debug logs are written locally and go nowhere unless you export them yourself.

<p align="right"><a href="#readme-top">Back to top ⬆️</a></p>

## DockDoor Pro

<a href="https://pro.dockdoor.net"><img src="resources/pro/scene-previews.webp" alt="DockDoor Pro"/></a>

**DockDoor Free has no paywall and never will.** Every feature in this repo is free, forever.

**[DockDoor Pro](https://pro.dockdoor.net)** is a separate paid app from the same developer. It replaces the macOS Dock with its own, and buying it is the best way to support DockDoor Free:

- Spring magnification at your display's full refresh rate
- Folders that fan out, a drag-and-drop file tray with AirDrop, and right-click quick actions
- Liquid Glass, frosted or clear materials, profiles, and a different Dock on every display
- Its own window previews and a full Alt+Tab replacement
- A widget marketplace with clock, weather, battery, now playing and community widgets

$20 one-time for 3 Macs. No subscription, 14-day money-back guarantee. If you use Pro, you don't need DockDoor Free.

<p align="right"><a href="#readme-top">Back to top ⬆️</a></p>

## Works with DockDoor

<a href="https://parall.app"><img src="resources/web/parall-icon.webp" alt="Parall" width="64" align="left"/></a>

**[Parall](https://parall.app)** runs multiple independent instances of the same Mac app, each with its own name and Dock icon. DockDoor and DockDoor Pro recognize apps opened through Parall, so each instance gets its own previews. DockDoor is listed as developer-supported on [Parall's compatibility list](https://parall.app/compatibility/).

<br clear="left"/>

More at [dockdoor.net/works-with](https://dockdoor.net/works-with).

<p align="right"><a href="#readme-top">Back to top ⬆️</a></p>

## Contributing

DockDoor is written almost entirely by one developer, with fixes, features and translations from the open-source community.

- 📖 Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request
- ⭐ [Star it on GitHub](https://github.com/ejbills/DockDoor) to help other people find it
- 🐛 [Report a bug or ask for a feature](https://github.com/ejbills/DockDoor/issues)
- 🌍 [Translate it on Crowdin](https://crowdin.com/project/dockdoor)
- 💬 [Join the Discord](https://discord.gg/TZeRs73hFb)
- ❤️ [Support development](https://dockdoor.net/donate)

<p align="right"><a href="#readme-top">Back to top ⬆️</a></p>

## License

This project is licensed under the GNU General Public License v3.0 - see the [LICENSE](LICENSE) file for details.

<p align="right"><a href="#readme-top">Back to top ⬆️</a></p>

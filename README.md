# Sweep

A native macOS cleaner for developer machines. Sweep finds caches, build output, stale
simulators, old SDKs, merged git worktrees and other leftovers, and cleans only what you
approve.

- **Smart Scan** checks 14 categories in parallel, usually in under a minute. Scanning is
  read-only.
- **Results** sorts everything by category and risk. Nothing is deleted until you select it
  and confirm.
- **Quick Clean** empties presets you pick, such as tool caches and DerivedData, in one
  click, from the window, the menu bar or the global shortcut ⌘⌥K.
- **History** keeps track of what was cleaned and how much space came back.

## Install

1. Download the latest `Sweep-x.y.z.dmg` from [Releases](https://github.com/markodevcic/sweep/releases/latest).
2. Open it and drag **Sweep** to **Applications**.
3. Open Sweep and follow the first step: it asks for **Full Disk Access**, so it can see
   caches in protected folders such as Mail, Safari and other apps' containers. Sweep opens
   System Settings and shows its icon next to the list, so you only have to drag it in and
   switch it on. Then restart Sweep when macOS asks.

Requires macOS 14 Sonoma or later, on Apple silicon or Intel.

## What it looks at

| Category | Examples |
| --- | --- |
| Xcode | DerivedData, archives, device support |
| Simulators & devices | Unavailable and unused simulators |
| Project build folders | `build`, `node_modules`, `.dart_tool`, `target` next to a project manifest |
| Git worktrees | Merged or abandoned worktrees |
| App caches | Data apps recreate on their own |
| Dev tool caches | npm, pip, Gradle, CocoaPods, Cargo |
| SDKs & toolchains | Old Flutter, Node, Python and NDK versions no project uses |
| Containers | Docker images, build cache, disk image |
| IDEs & editors | Caches, logs, outdated extensions |
| AI tools & models | Local models and chat history |
| CI runners | Self-hosted runner leftovers |
| Installers | `.dmg`, `.iso` and `.pkg` files |
| Trash & logs | Trash contents and app logs |
| Large & unknown | Big folders no rule recognises |

## Safety

- Every item has a risk level. **Safe** items are rebuilt automatically and are selected by
  default. **Review** items are safe for your Mac but may hold something you set up.
  **Caution** items cannot be restored. Neither is ever selected for you.
- Cleaning moves files to the Trash by default. Deleting permanently is a setting.
- `~/Documents`, `~/.ssh`, `~/.gnupg` and `~/.password-store` are never touched. You can
  add your own folders in Settings.
- Where a tool has its own cleanup command, such as `docker builder prune`,
  `xcrun simctl delete` or `go clean -cache`, Sweep runs that instead of deleting files.

## Build from source

Needs Xcode 16 or later.

    ./scripts/build-app.sh          # builds build/Sweep.app
    ./scripts/build-app.sh --run    # builds and launches

The build is ad-hoc signed by default, so macOS forgets Full Disk Access after each
rebuild. Sign with your own identity to keep it:

    SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build-app.sh

or put the identity on the first line of `scripts/.sign-identity` (ignored by git).

## Making a release

    ./scripts/make-dmg.sh

This builds a universal app and packs it into `dist/Sweep-<version>.dmg`, with the
version taken from `Resources/Info.plist`. The disk image window (background, icon layout)
is made with [dmgbuild](https://github.com/dmgbuild/dmgbuild); install it once with

    python3 -m venv .venv && .venv/bin/pip install dmgbuild

Without it the script makes a plain disk image.

- With a **Developer ID Application** identity in `RELEASE_IDENTITY` or
  `scripts/.release-identity`, the app and the DMG are signed with it.
- With a notarytool keychain profile in `NOTARY_PROFILE` or `scripts/.notary-profile`,
  both are also notarized and stapled, so they open without a Gatekeeper warning.
  Create the profile once:

      xcrun notarytool store-credentials sweep-notary --apple-id <apple id> --team-id <team id>

- Without an identity the DMG is ad-hoc signed. People who open it have to allow Sweep
  once in System Settings › Privacy & Security › Open Anyway.

Attach the DMG to a GitHub release tagged `v<version>`.

## Custom rules

Add entries to `~/Library/Application Support/Sweep/rules.json` (Settings › Custom rules ›
Open). Each entry uses the same fields as the built-in catalog in
[`Sources/Sweep/Rules/Catalog.swift`](Sources/Sweep/Rules/Catalog.swift):

```json
[
  {
    "id": "my-tool-cache",
    "category": "devTools",
    "title": "My tool cache",
    "paths": ["~/.my-tool/cache"],
    "note": "Downloaded again when needed",
    "risk": "safe"
  }
]
```

## Command line

    build/Sweep.app/Contents/MacOS/Sweep --scan-report    # prints what a scan finds, read-only
    open -n build/Sweep.app --args --fda-probe out.txt     # which protected folders Sweep can read

## Demo mode

    build/Sweep.app/Contents/MacOS/Sweep --demo              # sample History
    build/Sweep.app/Contents/MacOS/Sweep --demo cleaning     # plays a fake cleanup
    build/Sweep.app/Contents/MacOS/Sweep --demo menubar      # menu bar popover in a window

Demo mode keeps everything in memory. It never saves History and never deletes: any Clean
or Quick Clean in this mode only plays the animation. The design boards it is compared
against are in `design/`.

## License

Copyright © 2026 FourSource d.o.o.

Sweep is free software under the [GNU General Public License v3.0](LICENSE).
The bundled fonts, Inter and Space Grotesk, are under the SIL Open Font License
(`Resources/Fonts`).

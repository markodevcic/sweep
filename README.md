# Sweep

A native macOS cleaner for developer machines. Sweep finds caches, build output, stale
simulators, old SDKs, merged git worktrees and other leftovers, and cleans only what you
approve.

- **Smart Scan** checks 14 categories in parallel, usually in under a minute. Scanning is
  read-only.
- **Results** sorts everything by category and risk. Nothing is deleted until you select it
  and confirm.
- **Quick Clean** has its own page in the sidebar, next to Smart Scan. Tick presets such
  as tool caches and DerivedData, and it takes only their Safe items in one click, from
  that page, the menu bar or the global shortcut ⌘⌥K. It can also run on its own once a
  week, on the day and time you set on the same page.
- **Menu bar** keeps Sweep running after you close the window or press ⌘Q. It shows free
  space, when the next weekly Quick Clean runs and new versions. Quick Clean, its presets
  and Smart Scan run right in its panel, and so does ⌘⌥K; only the buttons marked ↗ open
  the window. Quit Sweep completely with the power button in its panel.
- **History** keeps track of what was cleaned, how free space changed and what still waits in
  the Trash. Space comes back only once cleaned items leave the Trash.

## Install

1. Download the latest `Sweep-x.y.z.dmg` from [Releases](https://github.com/markodevcic/sweep/releases/latest).
2. Open it and drag **Sweep** to **Applications**.
3. Open Sweep from Applications. The first time, macOS stops it and says it could not
   verify that Sweep is free of malware, because Sweep isn't notarized by Apple (see
   below). Click **Done**, open **System Settings › Privacy & Security**, scroll down to the
   message about Sweep and click **Open Anyway**, then confirm with your password or
   Touch ID. macOS asks only this once.
4. Follow Sweep's first step: it asks for **Full Disk Access**, so it can see caches in
   protected folders such as Mail, Safari and other apps' containers. Sweep opens System
   Settings and shows next to it what to do:
   - **macOS 27.3 or later:** click **Full Disk Access** in the list (not Files & Folders),
     click **+** and choose Sweep in Applications. Then click **Bypass System Protections**,
     confirm each point and click **Turn On Full Disk Access**.
   - **Earlier versions:** drag the Sweep icon from the card into the list and switch it on.

   If macOS asks to quit Sweep, let it. Sweep opens again by itself.

Requires macOS 14 Sonoma or later, on Apple silicon or Intel.

### Why macOS asks

Apple notarizes only apps signed with a paid Apple Developer certificate. Sweep is signed
with a certificate of its own instead, so macOS can't vouch for it and has you allow it
once. If you'd rather use the terminal than step 3:

    xattr -dr com.apple.quarantine /Applications/Sweep.app

A genuine copy names the release certificate in its signature:

    codesign -d -r- /Applications/Sweep.app
    # designated => identifier "io.github.markodevcic.Sweep" and certificate leaf = H"d2f6b76f23800d4b1b476117daec685766db6391"

### Updates

Sweep checks this repository's latest GitHub release at launch and then once a day. When
there is a newer version it shows what's new and installs it with one click: it downloads
the DMG, checks that the app inside is signed with the release certificate and is newer
than the running one, replaces itself and restarts. Anything that fails the check is not
installed. Updates installed this way don't need Open Anyway, and Full Disk Access stays
on. Turn automatic checks off, or check by hand, in Settings or with
**Sweep › Check for Updates…**. The only thing sent is an anonymous request to the GitHub
API.

Sweep 1.0.0 was signed with a different certificate, so it can't install later versions
itself. Download the latest one by hand once.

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

Without a certificate the build is signed ad hoc. That is enough to run it on your own
Mac, but macOS ties Full Disk Access to the signature, so it asks again after every
rebuild. Sign with a certificate of your own to keep the permission:

    SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build-app.sh

or put the identity on the first line of `scripts/.sign-identity` (ignored by git).
`security find-identity -v -p codesigning` lists the ones you have.

## Making a release

    ./scripts/bump-version.sh 1.1.0   # sets the version, raises the build number
    ./scripts/make-dmg.sh

This builds a universal app, signs it with the release certificate and packs it into
`dist/Sweep-<version>.dmg`, with the version taken from `Resources/Info.plist`. The disk
image window (background, icon layout, the Open Anyway note) is made with
[dmgbuild](https://github.com/dmgbuild/dmgbuild); install it once with

    python3 -m venv .venv && .venv/bin/pip install dmgbuild

Without it the script makes a plain disk image.

### The release certificate

Releases are signed with a self-signed certificate, made once with

    ./scripts/make-release-key.sh

It goes into a keychain of its own, `~/Library/Keychains/sweep-release.keychain-db`, with
no password, so builds sign without a prompt. The script also pins the certificate's SHA-1
in `Resources/Info.plist` (`SweepUpdateCertificate`). Installed copies only take updates
signed with this certificate, and macOS ties Full Disk Access to it, so:

- **Back up the keychain file** somewhere safe, such as a password manager. Without it,
  people who have Sweep can't get updates from inside the app.
- **Keep it private.** Anyone who has it can sign builds that Sweep accepts as updates.

`make-dmg.sh` stops if the certificate in the keychain isn't the pinned one. Without the
keychain it signs ad hoc, which is only good for testing on your own Mac.

### Publishing

Publish a GitHub release tagged `v<version>` with the DMG attached:

    gh release create v1.1.0 dist/Sweep-1.1.0.dmg --title "Sweep 1.1.0" --notes-file notes.md

The release text is what the app shows under "What's new", so write it as a markdown list.
Add the Open Anyway step for people who install Sweep for the first time. Installed copies
pick the release up within a day. Drafts and pre-releases are ignored.

To try an update before publishing it, serve a JSON in the format of GitHub's
`releases/latest` answer and start an older build with
`Sweep.app/Contents/MacOS/Sweep -updateFeedURL http://127.0.0.1:<port>/latest.json`.

A fork that ships its own builds runs `make-release-key.sh` and points
`SweepUpdateRepository` in `Resources/Info.plist` at its own repository.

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
    build/Sweep.app/Contents/MacOS/Sweep --demo menubar      # menu bar panel, kept open
    build/Sweep.app/Contents/MacOS/Sweep --demo autoclean    # plays the weekly Quick Clean

Demo mode keeps everything in memory. It never saves History and never deletes: any Clean
or Quick Clean in this mode only plays the animation. The design boards it is compared
against are in `design/`.

## License

Copyright © 2026 FourSource d.o.o.

Sweep is free software under the [GNU General Public License v3.0](LICENSE).
The bundled fonts, Inter and Space Grotesk, are under the SIL Open Font License
(`Resources/Fonts`).

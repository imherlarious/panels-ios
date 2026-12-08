# Panels for iOS 9 — the native app

This is the real app: a `.app` bundle in `/Applications`, with its own icon, no
web clip, no local server, no port, no Python, no computer. It reads the books on
the iPad itself — `/var/mobile/Documents/Panels` and the `iCloud Drive` folder
inside it — the same library the Cydia package created.

Inside, the reader is the *same client* as `web/public`, unchanged. The app opens
a web view on `panels://local/index.html` and answers that scheme in process:
the shelf, the comic JSON, the page bytes and the progress file all come from
Objective-C reading the iPad's disk. Nothing listens on a socket, so "offline"
here means what it says.

## What it does

- Both shelves, folders with a breadcrumb, the continue-reading rail and the
  search box — the browser version's own UI.
- `.cbz` / `.zip` (ZIP reader with zlib, no third-party library), folders of
  images, and `.pdf` handed to QuickLook.
- Page turning, tap zones, fit modes, right-to-left, the page slider and
  "Next issue": all of it is the existing reader.
- Reading progress in `/var/mobile/Documents/Panels/.panels/progress.txt`, the
  same file the Cydia package's server uses, so the two share a place in a book.
- Shelf covers are downscaled with ImageIO, so the grid does not decode fifty
  full-size scans to draw itself on an iPad 2.

Not in this build: `.cbr` (RAR needs `unrar`, which an app cannot run here — the
shelf lists it with no pages), and guided panel view (that needs pixel decoding,
which the device server also cannot do).

## Build

The app is armv7 for iOS 9, built with clang and the iPhoneOS SDK directly — no
`.xcodeproj`, and no Xcode "no 32-bit" rule to fight. [theos](https://theos.dev)
drives it, and on Linux theos' own cross toolchain supplies clang, ld and ldid:

```bash
git clone --recursive https://github.com/theos/theos.git ~/theos
git clone https://github.com/theos/sdks.git ~/sdks
cp -R ~/sdks/iPhoneOS9.3.sdk ~/theos/sdks/
export THEOS=~/theos

# the 2017 cross toolchain, for clang/ld/ldid on a Linux box
curl -L -o /tmp/tc.tar.lzma \
  https://github.com/sbingner/llvm-project/releases/latest/download/linux-ios-arm64e-clang-toolchain.tar.lzma
mkdir -p "$THEOS/toolchain/linux"
tar -xf /tmp/tc.tar.lzma -C /tmp
mv /tmp/ios-arm64e-clang-toolchain "$THEOS/toolchain/linux/iphone"

python3 ios/tools/fill-sdk-stubs.py "$THEOS/sdks/iPhoneOS9.3.sdk" "$THEOS/toolchain/linux/iphone/bin"
cd ios && make package FINALPACKAGE=1
```

That writes `packages/com.panels.readerapp_2.0.0_iphoneos-arm.deb` and, from the
same build, `Panels.ipa`.

Two things about that toolchain are worth knowing, because they are why the build
has extra steps the usual theos project does not:

- it wants `libtinfo.so.5`, which current Ubuntu does not ship (on Ubuntu 22.04,
  `apt install libtinfo5`); and
- theos' stub SDK has no armv7 slice of `liblaunch`, one of the libraries
  `libSystem` re-exports, so `ld` stops with *file not found:
  /usr/lib/system/liblaunch.dylib*. `ios/tools/fill-sdk-stubs.py` builds an empty
  armv7 dylib for every re-export the SDK leaves out. Nothing of it goes into the
  app; the device has the real library.

CI does exactly this — `.github/workflows/ios.yml` — on `ubuntu-22.04` and
publishes both files as the `Panels-ios` artifact on the run's page:
<https://github.com/imherlarious/panels-ios/actions>. That is the way to build it
without a Mac; no macOS runner is involved.

## Install on the iPad

Either file works; both end with a **Panels** icon.

**The `.deb`** (what this project already uses):

```bash
scp packages/com.panels.readerapp_2.0.0_iphoneos-arm.deb root@192.168.1.40:/var/mobile/Documents/
ssh root@192.168.1.40 'dpkg -i /var/mobile/Documents/com.panels.readerapp_2.0.0_iphoneos-arm.deb'
```

or move it to the iPad and install it from Filza, exactly like the web-clip
package.

**The `.ipa`**, on a jailbroken device with AppSync Unified: Filza → tap
`Panels.ipa` → **Install**. (`ipainstaller Panels.ipa` over SSH does the same.)

The package is signed with `ldid` using `ios/entitlements.plist`
(`platform-application`, no sandbox), which is what lets it read
`/var/mobile/Documents/Panels` and the iCloud container instead of only its own
sandboxed Documents folder.

## Books

Same place as before:

```
/var/mobile/Documents/Panels/
    Comics/            .cbz .zip, folders of images
    Books/             .pdf
    iCloud Drive  ->  /var/mobile/Library/Mobile Documents/com~apple~CloudDocs
    .panels/           progress (leave it alone)
```

If the folders are missing the app creates them on first launch.

## Layout

| path | what |
| --- | --- |
| `Panels/main.m` | entry point |
| `Panels/AppDelegate.m` | window, library root, protocol registration |
| `Panels/PanelsLibrary.m` | shelf walk, ids, JSON, progress, thumbnails |
| `Panels/PanelsComic.m` | ZIP central directory + zlib inflate, folder pages |
| `Panels/PanelsURLProtocol.m` | `panels://` routes, the same API the server speaks |
| `Panels/BrowserViewController.m` | the web view, and QuickLook for PDFs |
| `tools/embed_web.py` | turns `../web/public` into `Panels/WebAssets.m` at build time |
| `tools/fill-sdk-stubs.py` | empty dylibs for the libraries the stub SDK leaves out |
| `entitlements.plist` | what `ldid` signs in |
| `control`, `layout/DEBIAN/postinst` | the Cydia package around the app |

## Status

It compiles and packages from a clean clone on Linux, and that is checked end to
end: the binary is a Mach-O armv7 executable, the bundle carries `Info.plist`,
both icons and the embedded web client, `ldid` signs it with the two entitlements
in `entitlements.plist`, and the `.deb` installs `Applications/Panels.app` with an
executable `postinst`. The `.ipa` holds the same bundle under `Payload/`.

What is **not** verified: nothing here has been run on an iPad. Whether SpringBoard
accepts the ldid signature without AppSync, whether the web view paints at all,
whether the ZIP reader finds a real `.cbz`, whether QuickLook opens a PDF and how
fast any of it is on an A5 are all unverified until it is installed on the device.
If it installs and then bounces or shows a blank page, the first things to look at
are the signature (Filza, or `ldid -e`), the app's crash log in
`/var/mobile/Library/Logs/CrashReporter`, and whether
`/var/mobile/Documents/Panels` exists.

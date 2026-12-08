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
drives it:

```bash
git clone --recursive https://github.com/theos/theos.git ~/theos
git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks.git ~/sdks
git -C ~/sdks sparse-checkout set iPhoneOS9.3.sdk
mkdir -p ~/theos/sdks && cp -R ~/sdks/iPhoneOS9.3.sdk ~/theos/sdks/
export THEOS=~/theos

cd ios
python3 tools/embed_web.py ../web/public Panels/WebAssets.m
make package FINALPACKAGE=1
```

That writes `packages/com.panels.readerapp_2.0.0_iphoneos-arm.deb` and, from the
same build, `Panels.ipa`.

CI does exactly this on a macOS runner — `.github/workflows/ios.yml` — and
publishes both files as the `Panels-ios` artifact. That is the intended way to
build it without a Mac.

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
| `entitlements.plist` | what `ldid` signs in |
| `control`, `layout/DEBIAN/postinst` | the Cydia package around the app |

## Status

Written against the iOS 9 SDK and built by the workflow; what it does on a real
iPad 2 is still to be seen on the device.

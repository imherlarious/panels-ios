# Panels for iOS

The native iOS 9 app for Panels — the comic and PDF reader, as an actual `.app`
with its own icon on the home screen. It reads the books on the iPad itself
(`/var/mobile/Documents/Panels` and the iCloud Drive folder inside it): no server,
no port, no Python, no computer.

The reader inside is the same client the browser version ships, unchanged. The
app puts it in a web view and answers `panels://local/...` inside the process, so
the shelf, the comic JSON and the page bytes come from Objective-C reading the
iPad's disk. `.cbz`/`.zip` are read with zlib, folders of images page by page,
and `.pdf` goes to QuickLook.

## Build

A 32-bit iOS 9 binary cannot be built on Linux: it needs clang targeting
`armv7-apple-ios`, the iPhoneOS 9.3 SDK, and `ldid` for the
two entitlements that let the app read the user's books. That is a macOS job, so
GitHub Actions does it:

- **Actions → Panels iOS → the latest run → Artifacts → `Panels-ios`**

That zip holds both install files:

| file | install |
| --- | --- |
| `com.panels.readerapp_2.0.0_iphoneos-arm.deb` | Filza → tap → **Install** (or `dpkg -i`) |
| `Panels.ipa` | Filza → tap → Install, with AppSync Unified installed |

Either one ends with a **Panels** icon. The `.deb` is the same route the
web-clip package already used; the `.ipa` is there for the sideload path.

Books go where they already are:

```
/var/mobile/Documents/Panels/
    Comics/            .cbz .zip, folders of images
    Books/             .pdf
    iCloud Drive  ->  /var/mobile/Library/Mobile Documents/com~apple~CloudDocs
    .panels/           reading progress (leave it alone)
```

## Layout

| path | what |
| --- | --- |
| `ios/` | the app: Makefile, sources, icons, Cydia package |
| `web/public/` | the reader client, embedded into the app at build time |
| `.github/workflows/ios.yml` | the macOS build that produces the `.deb` and `.ipa` |

`ios/README.md` has the details of the app itself: what it does, how the URL
protocol serves the shelf, and how to build it on a Mac by hand.

## Status

The app is written against the iOS 9.3 SDK and built by CI; the first successful
run is its first compile, and what it does on a real iPad 2 is still to be seen
on the device.

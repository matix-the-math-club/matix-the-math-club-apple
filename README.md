# Matix the Math Club for Apple

One Xcode project for **iPhone, iPad and Mac**, written in Swift. It is the Apple version of
the Android app: the same Matix app content, inside a native Swift shell.

## What is where

| Folder | What it is |
| --- | --- |
| `Matix/` | The app. `MatixApp.swift` (start-up, Liquid Glass screens), `WebShell.swift` (the web view and the bridge to the page), `AppScheme.swift` (serves the bundled app offline), `MatixNotify.swift` (Math Chat notifications), `InAppIsland.swift` (Matix's own island at the top of the screen). |
| 
| `Web/` | The app content, copied from the Android repo. Do not edit here. |
| `Config/` | Info.plist files and the Mac sandbox entitlements. |

## Keeping it in step with Android

The app content lives in the Android repo (`app/src/main/assets`). After changing it there:

```sh
tools/sync-web.sh            # app content
tools/sync-web.sh --videos   # also the lesson videos (large, not stored in git)
```

## Building

Needs Xcode 26 or later. Open `Matix.xcodeproj`, pick your team under Signing, then choose
an iPhone, an iPad or "My Mac" and press Run. Runs on iOS 17+ and macOS 14+; Liquid Glass
appears on iOS 26 / macOS 26 and later.

## The App Store version

**From GitHub:** Actions → *App Store build (iPhone, iPad, Mac)* → **Run workflow**. It adds the lesson
videos from the Android repo, builds, signs with Apple's cloud signing and, if you turn on *Send it to
App Store Connect*, sends the build. Asking Apple for a review stays in App Store Connect. The four
secrets it needs are listed at the top of `.github/workflows/app-store.yml`.

**From a Mac:** run `sh tools/sync-web.sh --videos` first (the Android repo has to be in the folder next
to this one). The lesson videos are not in this repo, so without it the app has no videos. Then archive
in Xcode.

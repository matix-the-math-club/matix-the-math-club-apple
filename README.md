# Matix the Math Club for Apple

One Xcode project for **iPhone, iPad and Mac**, written in Swift. It is the Apple version of
the Android app: the same Matix app content, inside a native Swift shell.

## What is where

| Folder | What it is |
| --- | --- |
| `Matix/` | The app. `MatixApp.swift` (start-up, Liquid Glass screens), `WebShell.swift` (the web view and the bridge to the page), `AppScheme.swift` (serves the bundled app offline), `MatixNotify.swift` (Math Chat notifications), `LivePractice.swift` (starts the Dynamic Island activity). |
| `MatixWidgets/` | The Dynamic Island / Lock Screen view for a Math Learn round (iPhone only). |
| `Shared/` | Code used by both the app and the widget. |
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

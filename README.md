# RoundyDock

A floating rounded glass dock for **iOS 6.1**, built for the iPhone 3GS
(armv7, 320x480). It replaces the flat full-width dock bar with a translucent
capsule that hugs the dock icons, while keeping the original icons, touch
handling and icon rearrangement untouched.

built with meow by sqmrak, https://github.com/sqmrak/meow

## What it does

- Swizzles `SBIconController -dockContainerView` and
  `SBDockIconListView -layoutSubviews`; the native dock container and icon
  list are never replaced.
- Inserts one `RDDockView` glass capsule below the icons. The capsule is sized
  from the union of the actual icon frames, with the dock's label zone
  trimmed.
- Clears the iOS 6 native dock layers (`CALayer.contents`) and hides the
  native bar, icon reflections and label views behind the capsule.
- Looks like LegacyUI's iOS 6 dock: translucent white tint, top highlight,
  hairline border, rounded corners (height/2 capped at 12 pt) and a soft
  shadow. No `UIVisualEffectView`, no `UIBlurEffect`, no bitmaps.
- Has a single **Enabled** switch in Settings. Turning it off removes the
  capsule and restores every hidden view and original layer, so no respring is
  needed after toggling.
- Uses only UIKit / CoreGraphics / QuartzCore APIs available on iOS 6.

## Layout

| Path | Purpose |
| --- | --- |
| `meow.toml` | Meow project, armv7 slice, package metadata and release checks |
| `src/Tweak.m` | Entry point and settings-change observer |
| `src/RDDockController.h/.m` | iOS 6 dock swizzles, glass placement and restore |
| `src/RDDockView.h/.m` | The glass capsule view |
| `src/RDSettings.h` | Preferences domain and Darwin notification |
| `layout/Library/PreferenceLoader/Preferences/RoundyDock.plist` | Plist-only settings pane |
| `packaging/postinst`, `packaging/postrm` | Clean old files and refresh SpringBoard |

## Settings

The pane is **Settings → RoundyDock** (PreferenceLoader), domain
`alt.blxck.roundy`, key `enabled` (default on). The switch posts
`alt.blxck.roundy/settingschanged`; the tweak reloads and applies the change
immediately.

## Build

The checked-in `[slice.armv7]` is a Termux/Android cross-build slice. It uses:

- Termux clang (LLVM 21) for armv7 Mach-O objects,
- the theos `ld64` through `glibc-runner`,
- a native Android `ldid`,
- the iPhoneOS 6.1 SDK.

Point the variables at your toolchain and SDK, then build:

```sh
export MEOW_TC="$PWD/toolchain"
export MEOW_SDK_ARMV7="$PWD/sdk-repo/iPhoneOS6.1.sdk"
meow build
```

The package is written to
`build/alt.blxck.roundy_1.0.0_iphoneos-arm.deb`, with
`build/armv7/RoundyDock.dylib` as the tweak binary.

A regular theos toolchain on Linux/macOS can also be used: delete the
`[slice.armv7]` section and let Meow generate the default slice.

## Install

```sh
dpkg -i alt.blxck.roundy_1.0.0_iphoneos-arm.deb
```

`postinst` resprings SpringBoard. To uninstall:

```sh
dpkg -r alt.blxck.roundy
```

The package keeps the old `alt.blxck.roundy` identifier so it upgrades the
iOS 7-10 builds in place; `postinst` also removes the old
`RoundyDockPrefs.bundle/dylib` files.

## Verification

The release checks in `meow.toml` verify one armv7 slice, deployment target
6.0, a valid signature, no iOS 7+ symbols from a small deny list, both
`RDDockController` and `RDDockView` present, and no unexpected dylib
dependencies:

```sh
meow build release
```

The iOS 6 dock logic is taken from
[LegacyUI](https://github.com/thepoplive/LegacyUI)'s verified
`Dock/CUIDockController.m` path. RoundyDock itself still needs its own visual
check on the 3GS; the build/install checks alone do not prove the on-screen
result.

## Credits

- [LegacyUI](https://github.com/thepoplive/LegacyUI) by thepoplive: the iOS 6
  dock implementation, glass capsule and icon-union geometry.
- Original RoundyDock by blxckfvde: the iOS 7-10 rounded-dock idea.
- iOS 6 port and packaging: thepoplive.
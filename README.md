# PixelWindow for macOS

PixelWindow is a translucent desktop ruler originally created by Christian Cantrell as an Adobe AIR app. The native macOS port uses Swift and AppKit. The [Windows port](windows/README.md) uses C# and WPF. The original Adobe AIR source is in `originalActionScript/`, and the macOS project is in `macOS/`.

<picture>
  <img src="docs/screenshots/rulers.png" alt="Two translucent PixelWindow rulers in Orange and Classic purple, with point and Retina backing-pixel readouts." width="920">
</picture>

## Download PixelWindow 2.1.2

Download [PixelWindow for macOS](releases/PixelWindow-macos-universal.zip) and its [SHA-256 checksum](releases/PixelWindow-macos-universal.zip.sha256). The app supports Apple silicon and Intel Macs running macOS 14 or later. Unzip the archive and move **PixelWindow.app** to Applications.

The download is ad hoc signed with Hardened Runtime enabled. macOS may require you to approve the app in **System Settings → Privacy & Security** on first launch. Automatic tick contrast uses a separate macOS Screen Recording permission.

To verify the download from a local clone, run `cd releases && shasum -a 256 -c PixelWindow-macos-universal.zip.sha256`.

## What’s new since the Adobe AIR version

- **Pick your colors.** Choose from six ruler colors including the original Classic purple. Pick a rounded Dock icon or let it follow the active ruler.
- **Read ticks on light and dark backgrounds.** Choose Two-Tone, Light, Dark, Automatic for the whole ruler, or Automatic (Local) for mixed backgrounds. Use **Tick Style** to switch between standard and Classic tick lengths.
- **Adjust opacity by percentage.** The menu shows the current value and offers presets and a reset to 40%. Scrolling over the ruler still adjusts opacity in smaller steps.
- **Pick up where you left off.** Relaunch with your open rulers, positions, sizes, colors, opacity, Keep On Top settings, and selected contrast mode.
- **Make precise adjustments.** Command-arrow expands one edge while the opposite edge stays fixed. On Retina displays, read and copy measurements in points or backing pixels. Small rulers use a compact readout.
- **Size a ruler for video.** Use the 480p, 720p, 1080p, 1440p, and 4K UHD presets alongside the original three sizes.
- **Find commands in two places.** Use the macOS Ruler menu or right-click a ruler. The Help window explains the shortcuts and contrast options.

![An orange ruler over a split dark and light background, with white ticks and text on the dark side and black on the light side.](docs/screenshots/local-contrast.png)

*Automatic (Local) shown on a staged light-and-dark backdrop.*

### In 2.1.2

Light mode now uses white text alongside white ticks and borders, including in the compact readout. The contrast guide explains how Automatic (Local) can color each character independently and how Two-Tone looks on standard-density displays.

### In 2.1.1

Automatic contrast resumes after unhiding PixelWindow or changing displays. Local contrast samples each display a ruler crosses and skips repainting when the resolved colors stay the same. Release builds enable Hardened Runtime and omit the development debugger entitlement.

## Build and run

The app targets macOS 14 or later. Open `macOS/PixelWindow.xcodeproj` in Xcode, select the **PixelWindow** scheme, and press Command-R. Swift 6 requires Xcode 16 or later.

To build a local universal app for Apple silicon and Intel Macs, run these commands from the project root:

```sh
xcodebuild -project macOS/PixelWindow.xcodeproj -scheme PixelWindow \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build build
open build/Build/Products/Release/PixelWindow.app
```

The release build uses local ad hoc signing. When testing Screen Recording, use one installed copy of PixelWindow. If you already have PixelWindow in Applications, replace it with the build you want to test before approving access. macOS can otherwise reopen the older copy with a different signature. Distribution requires Developer ID signing and notarization.

## Controls

| Action | Control |
| --- | --- |
| Move the ruler | Drag inside it or use the arrow keys |
| Resize the ruler | Drag an edge or corner, or use Option with the arrow keys |
| Expand one edge by one point | Hold Command and press an arrow key to expand in that direction and keep the opposite edge fixed |
| Move, resize, or expand by five points | Add Shift to the arrow-key shortcut |
| Change opacity | Scroll over the ruler or open **Opacity** in the **Ruler** or right-click menu to see the current value, choose a preset, or reset to 40% |
| Change a ruler's color | Choose **Color** in the **Ruler** menu or the right-click menu |
| Change the Dock icon | Choose **Follow Ruler Color** or a fixed color under **PixelWindow → Dock Icon** |
| Change tick contrast | Choose **Tick Contrast** in the **Ruler** menu or the right-click menu |
| Open ruler commands | Right-click, Control-click, or use the **Ruler** menu |
| Duplicate the active ruler | Command-N or Control-N |
| Fill the current display | Control-Command-F or **Full Screen** in the Ruler menu |
| Restore the size and position | Escape or **Exit Full Screen** |
| Close a ruler | Double-click it or press Command-W |

The **Ruler** menu also lets you keep individual rulers on top, apply size presets, and copy width or height as plain text. When the ruler is too small for its dimensions to fit, the readout moves to the top of the display.

Orange is the new default color. **Classic** uses the original AIR ruler's purple fill. Blue, Green, Red, and Gray are also available. Color changes apply to the selected ruler, and duplicates inherit its color.

After you quit, PixelWindow reopens the rulers you left open with their positions, dimensions, colors, opacity, and **Keep On Top** settings. If a saved ruler is out of reach on the connected displays, PixelWindow moves it into reach at the same size. If you closed every ruler, the next launch opens a new one in your last selected color.

**Follow Ruler Color** is the default. It matches the active ruler and uses purple for **Classic**. You can also choose any of the six icons as a fixed color. The Dock icon choice carries over between launches and also applies to the About panel. Finder uses the bundled orange icon.

**Tick Contrast** defaults to **Two-Tone**, which alternates white and black pixels along each one-backing-pixel stroke and uses black text. The alternating pattern can look noticeably speckled on standard-density (non-Retina) displays. Try **Light**, **Dark**, or an Automatic mode if you prefer solid strokes.

**Light** uses white ticks, borders, and text. **Dark** uses black ticks, borders, and text. **Automatic** switches those elements together between white and black for each ruler.

Both Automatic modes use macOS Screen Recording access to sample cropped regions around visible rulers and keep the samples in memory. macOS handles the permission prompt. PixelWindow remembers both Automatic modes across launches and resumes the saved mode when rulers become visible again or the display configuration changes. If access is unavailable or capture is stopped from the system menu, PixelWindow uses the last manual choice. Screen Recording permission is managed in **System Settings → Privacy & Security → Screen & System Audio Recording**. An ad hoc signed rebuild may require approval again because its code signature has changed.

Choose **Automatic (Local)** when a ruler spans light and dark backgrounds. Tick marks, border segments, and individual characters use white or black according to the brightness behind them. A single label can contain both colors. The compact readout chooses one color from its own background.

**Presets (pt)** includes the original 800 × 600, 1024 × 768, and 1280 × 800 sizes and these widescreen sizes.

| Preset | Width × height |
| --- | --- |
| 480p | 854 × 480 |
| 720p | 1280 × 720 |
| 1080p | 1920 × 1080 |
| 2K (1440p) | 2560 × 1440 |
| 4K (UHD) | 3840 × 2160 |

The original Control-arrow shortcuts also resize when macOS delivers those keys to the app.

Ticks, keyboard steps, and presets use macOS points. On Retina displays, the center also shows backing pixels when space permits. **Copy** offers both units at every size. Backing pixels describe the rendered window surface. macOS can scale that surface when presenting it on the physical display.

## Manual verification

The Automatic contrast checks use synthetic display data and run without Screen Recording permission.

```sh
mkdir -p build
xcrun swiftc -swift-version 6 macOS/PixelWindow/RulerContrast.swift \
  macOS/Tests/RulerContrastChecks.swift -o build/ruler-contrast-checks
build/ruler-contrast-checks
```

- Launch the app without a saved session and check for a translucent 300 × 300 pt ruler with marks on all four sides.
- Drag the center, then each edge and corner. Resize below the size of the center label, open a second small ruler, and check that the two readouts stack and disappear as the rulers grow or close.
- Apply the 800 × 600 preset, copy width and height, and verify 800 and 600. Check that Command-N duplicates dimensions and opacity.
- Fill the current display, then press Escape. Verify that the previous frame is restored and that **Keep On Top** applies only to the selected ruler.
- On Retina and mixed-scale displays, move the ruler between screens and check that the point dimensions stay the same and the backing-pixel dimensions update.
- Set up two rulers with different sizes, positions, colors, opacity, and **Keep On Top** settings. Quit with Command-Q and relaunch. Verify both rulers and the selected contrast mode are restored.

# PixelWindow for Windows

The Windows port is a native C# and WPF app. Its translucent rulers support resizing, movement, window colors, opacity presets, Keep On Top, saved sessions, display-sized mode, compact readouts, and both Automatic contrast modes. The notification-area icon opens the ruler menu and can follow the active ruler’s color.

## Build and run

On Windows 11 with the .NET 10 SDK, run these commands from the repository root.

```powershell
dotnet run --project windows/PixelWindow
dotnet run --project windows/PixelWindow.Checks --configuration Release
```

Publish a self-contained build from a Windows environment. Use `win-arm64` for Windows on Arm.

```powershell
dotnet publish windows/PixelWindow -c Release -r win-x64 --self-contained true -o build/windows/win-x64
```

`dotnet build windows/PixelWindow -c Release` also cross-compiles on macOS or Linux. The Windows build workflow packages x64 and Arm64 test downloads. Windows is required for interactive verification.

## Controls

| Action | Control |
| --- | --- |
| Move the ruler | Drag inside or use the arrow keys |
| Resize from the top-left corner | Alt + arrow |
| Expand the edge in the chosen direction | Ctrl + arrow |
| Use five-unit steps | Add Shift to an arrow shortcut |
| Change opacity | Scroll or open **Opacity** in the ruler menu |
| Open ruler commands | Right-click, press Shift+F10, or click the notification-area icon |
| Duplicate or close | Ctrl+N or Ctrl+W |
| Fill the display or restore the previous frame | Ctrl+Alt+F or Escape |
| Save open rulers and quit | Ctrl+Q |

At 100% display scaling, the ruler readout shows physical pixels (px). At other scales, it shows both device-independent pixels (DIP) and physical pixels, including in the compact readout. Ticks and presets use DIP. The **Copy** menu offers both units. Ticks and borders are one physical pixel wide.

**Two-Tone** alternates black and white pixels along ticks and borders and uses black text. This pattern can look speckled on standard-density displays. **Light** gives you white ticks, borders, and text, and **Dark** gives you black. **Automatic** switches those elements together for each ruler. **Automatic (Local)** chooses a color for each mark and character, so a single label can contain both black and white. The compact readout chooses one color from its own background in Local mode.

Both Automatic modes read the displayed background color around ticks and labels. The samples stay in memory, and brief capture gaps keep the last good colors. If capture stays unavailable, the ruler uses the last manual contrast setting.

Window and notification-area icons follow the active ruler by default. Choose any fixed color in **Window Icon**. The executable icon is orange.

## Verify on Windows

- Move a ruler across 100% and 150% displays. Verify that the readout shows px at 100% and both DIP and px at 150%. Repeat with a small ruler to check the compact readout. Check all four Ctrl-arrow anchors and the Shift increment.
- Leave a ruler still over a uniform dark or light background for several seconds and check that both Automatic modes settle on steady colors. Then move it across a split light and dark background and check that Local changes each side separately. Repeat across two displays.
- Set up two rulers with different opacity, dimensions, colors, and Keep On Top settings. Quit with Ctrl+Q and reopen. Disconnect a display and check that its saved ruler remains reachable.
- Check the compact readout at small sizes, the notification-area menu, and all six window icons. Test each architecture before publishing a Windows release.

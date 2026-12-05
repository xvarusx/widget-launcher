# Quickshell Widget Launcher

A widget library and process manager for Quickshell on Omarchy / Hyprland.

## Features

- Discovers named Quickshell configurations in ~/.config/quickshell/ (folders containing shell.qml).
- PNG, WebP and SVG previews, with a generated screenshot fallback for running widgets.
- Search by name, category and description.
- Grid and list layouts.
- Running / stopped status, launch, stop and restart actions.
- Per-widget auto-start at login through persistent systemd user services, plus inferred or metadata-defined categories.
- Reads the active Omarchy palette from ~/.local/state/omarchy/current/theme/colors.toml.
- Hyprland global shortcut and Quickshell IPC commands.
- Settings stored under $XDG_STATE_HOME/quickshell/widget-launcher/.

## Requirements

- Quickshell 0.3.2 or newer.
- Omarchy with Hyprland (theme integration and global shortcuts).
- Python 3.11+ (standard library only).
- hyprctl and grim for automatic screenshots of already-running widgets.

The launcher remains usable without grim; missing screenshots use a placeholder.

## Install

Clone this repository as a named Quickshell configuration:

```bash
git clone https://github.com/xvarusx/widget-launcher.git ~/.config/quickshell/widget-launcher
```

If it is already installed:

```bash
git -C ~/.config/quickshell/widget-launcher pull --ff-only
```

Start it:

```bash
qs -c widget-launcher
```

## Widget folder convention

Each widget is a direct child of ~/.config/quickshell/ and contains shell.qml:

```text
~/.config/quickshell/
├── widget-launcher/
│   ├── shell.qml
│   ├── services/
│   ├── ui/
│   └── scripts/
├── music-player/
│   ├── shell.qml
│   ├── preview.webp
│   └── metadata.json
└── system-monitor/
    └── shell.qml
```

Optional metadata.json:

```json
{
  "name": "Music Player",
  "description": "Desktop music controller",
  "category": "Media",
  "preview": "preview.webp"
}
```

Supported inferred categories: System, Media, Productivity, Appearance, Development, and Other. Metadata can override the category.

Preview discovery checks metadata preview first, then preview.png, preview.webp, preview.svg, and the equivalent screenshot.* names.

## Global shortcut

The shortcut uses Quickshell's Hyprland global-shortcuts integration. Add this to your Hyprland keybinds (commonly ~/.config/hypr/bindings.conf):

```ini
bind = SUPER, W, global, qs -c widget-launcher
```

Reload Hyprland:

```bash
hyprctl reload
```

Change SUPER + W to any free Hyprland shortcut by editing the bind. The Settings toggle enables or disables the launcher's response to the registered shortcut.

## Omarchy theme integration

The launcher reads the active generated palette at:

~/.local/state/omarchy/current/theme/colors.toml

It polls the palette while open, so switching Omarchy themes updates the launcher's surfaces, text, borders and accents without hardcoded theme palettes.

## Screenshot behavior

When a widget has no image preview and is already running, the backend finds its Quickshell window through hyprctl clients -j and captures that window's geometry using grim. Generated previews are stored in:

~/.cache/widget-launcher/previews/

The launcher does not start stopped widgets just to take screenshots. This avoids unexpectedly opening every widget or creating duplicate instances. Launch a widget and refresh the library to capture its preview.

## Per-widget auto-start

Each widget card has an Auto-start switch. Enabling it creates a dedicated
systemd user unit under ~/.config/systemd/user/ and enables/starts it with
systemctl --user. Disabling the switch stops and disables that unit. These
units start with the user's default systemd target at login.

Manage the units manually with:

```bash
systemctl --user status widget-launcher-<widget-name>.service
systemctl --user disable --now widget-launcher-<widget-name>.service
```

## Settings and state

Settings and favorites are persisted outside the repository:

~/.local/state/quickshell/widget-launcher/settings.json

Generated screenshots are stored in the cache directory, not beside widget source files.


## Desktop layout manager

Open the launcher and select the **layout** button in the toolbar. Layout profiles
are stored in:

`~/.local/state/quickshell/widget-launcher/layouts/<profile>.json`

The editor supports:

- **Grid** and **Stack** automatic placement.
- **Freeform** placement with draggable widget tiles.
- Snap spacing (8, 16, 24 or 32 logical pixels).
- Named profiles and monitor assignment.
- Hyprland monitor discovery, including reserved edge areas.
- Collision correction when saving overlapping positions.

### Widget integration contract

The layout manager deliberately does not try to move arbitrary layer-shell
surfaces with `hyprctl movewindow`: Hyprland treats layer-shell surfaces
differently from ordinary toplevel clients. A widget must opt in and apply its
own assigned margins. This keeps every widget independent and preserves its
layer, focus and exclusive-zone behavior.

The shared helper can be queried from any widget process:

```bash
python3 ~/.config/quickshell/widget-launcher/scripts/layoutctl.py widget <widget-folder-name> <profile>
```

It prints a JSON object containing `widget.monitor`, normalized `widget.x`
and `widget.y` coordinates (0..1), plus the requested width and height.
Coordinates are relative to the monitor's usable area. For a `PanelWindow`
widget, bind the returned coordinates to its top/left anchor margins and set
`screen` to the matching Quickshell screen. Keep `exclusiveZone: 0` for
desktop overlays that should not reserve space.

A minimal polling pattern for a widget's `shell.qml` is:

```qml
import Quickshell
import Quickshell.Io
import QtQuick

Scope {
    id: root
    property var layout: ({})
    Process {
        id: layoutReader
        command: ["python3",
            Quickshell.env("HOME") + "/.config/quickshell/widget-launcher/scripts/layoutctl.py",
            "widget", "my-widget", "default"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(this.text)
                    root.layout = result.widget || ({})
                } catch (error) {
                    console.warn("Widget layout:", error)
                }
            }
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: true
        onTriggered: if (!layoutReader.running) layoutReader.running = true
    }
    Component.onCompleted: layoutReader.running = true
}
```

Use the returned normalized coordinates to calculate margins for your widget's
own `PanelWindow`. Replace `my-widget` with the widget folder name. Widgets
that do not implement this contract continue to run exactly as before; the
launcher cannot reposition those surfaces automatically.

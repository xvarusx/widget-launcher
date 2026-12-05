#!/usr/bin/env python3
"""Shared desktop layout profiles for Quickshell Widget Launcher.

Coordinates are stored relative to each monitor's usable area. Widgets opt in by
reading the JSON returned by the "widget" command and applying x/y as layer
margins. This works across independently running Quickshell configurations.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

STATE_ROOT = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "quickshell/widget-launcher"
LAYOUT_ROOT = STATE_ROOT / "layouts"
PROFILE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$")


def emit(value):
    print(json.dumps(value, ensure_ascii=False))


def monitors():
    try:
        result = subprocess.run(["hyprctl", "-j", "monitors"], capture_output=True,
                                text=True, timeout=3, check=True)
        raw = json.loads(result.stdout)
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError) as error:
        return [], f"Could not read Hyprland monitors: {error}"
    found = []
    for item in raw:
        width, height = item.get("width", 0), item.get("height", 0)
        scale = float(item.get("scale", 1) or 1)
        reserved = item.get("reserved", [0, 0, 0, 0])
        if not isinstance(reserved, list) or len(reserved) != 4:
            reserved = [0, 0, 0, 0]
        # Hyprland reports physical dimensions; convert to logical coordinates.
        found.append({
            "name": str(item.get("name", "")),
            "focused": bool(item.get("focused", False)),
            "x": int(item.get("x", 0)),
            "y": int(item.get("y", 0)),
            "width": max(1, int(width / scale)),
            "height": max(1, int(height / scale)),
            "reserved": [int(value / scale) for value in reserved],
        })
    return found, ""


def profile_path(name):
    if not PROFILE_RE.fullmatch(name):
        raise ValueError("Invalid layout name. Use 1-40 letters, numbers, '_' or '-'.")
    return LAYOUT_ROOT / (name + ".json")


def read_profile(name):
    path = profile_path(name)
    if not path.exists():
        return {"name": name, "mode": "grid", "snap": 16, "widgets": {}}
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("widgets", {}), dict):
        raise ValueError("Layout profile has an invalid structure.")
    data.setdefault("name", name)
    data.setdefault("mode", "grid")
    data.setdefault("snap", 16)
    data.setdefault("widgets", {})
    return data


def list_profiles():
    LAYOUT_ROOT.mkdir(parents=True, exist_ok=True)
    result = []
    for path in sorted(LAYOUT_ROOT.glob("*.json")):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            result.append({"name": path.stem, "mode": data.get("mode", "grid")})
        except (OSError, json.JSONDecodeError):
            continue
    if not any(item["name"] == "default" for item in result):
        result.insert(0, {"name": "default", "mode": "grid"})
    return result


def save_profile(name, data):
    if not isinstance(data, dict):
        raise ValueError("Layout payload must be an object.")
    mode = data.get("mode", "grid")
    if mode not in ("stack", "grid", "freeform"):
        raise ValueError("Mode must be stack, grid or freeform.")
    snap = max(1, min(128, int(data.get("snap", 16))))
    widgets = data.get("widgets", {})
    if not isinstance(widgets, dict):
        raise ValueError("Widgets must be an object.")
    clean = {}
    for widget, item in widgets.items():
        if not re.fullmatch(r"[A-Za-z0-9_.+-]{1,100}", str(widget)) or not isinstance(item, dict):
            continue
        clean[str(widget)] = {
            "monitor": str(item.get("monitor", "")),
            "x": max(0, min(1, float(item.get("x", 0)))),
            "y": max(0, min(1, float(item.get("y", 0)))),
            "width": max(120, min(1600, int(item.get("width", 360)))),
            "height": max(80, min(1600, int(item.get("height", 240)))),
            "order": max(0, int(item.get("order", 0))),
        }
    path = profile_path(name)
    LAYOUT_ROOT.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps({"name": name, "mode": mode, "snap": snap,
                                     "widgets": clean}, indent=2), encoding="utf-8")
    temporary.replace(path)
    return {"ok": True, "profile": name, "widgets": len(clean)}


def arrange(name, mode, widgets, monitor_list, snap=16):
    if mode not in ("stack", "grid", "freeform"):
        raise ValueError("Mode must be stack, grid or freeform.")
    if not monitor_list:
        raise ValueError("No active Hyprland monitor was detected.")
    result = {}
    by_name = {m["name"]: m for m in monitor_list}
    primary = next((m for m in monitor_list if m["focused"]), monitor_list[0])
    usable = lambda m: (max(1, m["width"] - m["reserved"][1] - m["reserved"][3]),
                        max(1, m["height"] - m["reserved"][0] - m["reserved"][2]))
    ordered = sorted(widgets, key=lambda w: str(w.get("name", "")).casefold())
    cols = max(1, int(len(ordered) ** 0.5 + 0.999))
    for index, widget in enumerate(ordered):
        key = str(widget.get("name", ""))
        if not key:
            continue
        old = widget.get("layout", {}) if isinstance(widget.get("layout"), dict) else {}
        monitor = by_name.get(old.get("monitor")) or primary
        area_w, area_h = usable(monitor)
        width = max(180, min(900, int(widget.get("layout_width", old.get("width", 360)))))
        height = max(120, min(1000, int(widget.get("layout_height", old.get("height", 260)))))
        if mode == "stack":
            col, row = 0, index
            x, y = 0.04, min(0.88, 0.04 + row * (height + snap) / area_h)
        elif mode == "grid":
            col, row = index % cols, index // cols
            x = min(0.95, 0.04 + col * (width + snap) / area_w)
            y = min(0.95, 0.04 + row * (height + snap) / area_h)
        else:
            x, y = float(old.get("x", 0.04)), float(old.get("y", 0.04))
        x, y = max(0, min(1, x)), max(0, min(1, y))
        result[key] = {"monitor": monitor["name"], "x": x, "y": y,
                       "width": width, "height": height, "order": index}
    return result


def main(argv):
    if len(argv) < 2:
        emit({"error": "Expected monitors, profiles, get, save, arrange or widget."})
        return 2
    command = argv[1]
    try:
        if command == "monitors":
            values, error = monitors()
            emit({"monitors": values, "error": error})
        elif command == "profiles":
            emit({"profiles": list_profiles()})
        elif command == "get":
            emit({"profile": read_profile(argv[2] if len(argv) > 2 else "default")})
        elif command == "save":
            name = argv[2] if len(argv) > 2 else "default"
            emit(save_profile(name, json.loads(argv[3])))
        elif command == "arrange":
            name = argv[2] if len(argv) > 2 else "default"
            mode = argv[3] if len(argv) > 3 else "grid"
            widgets = json.loads(argv[4])
            monitor_list, error = monitors()
            if error:
                raise ValueError(error)
            profile = read_profile(name)
            for widget in widgets:
                widget["layout"] = profile.get("widgets", {}).get(str(widget.get("name", "")), {})
            profile["mode"] = mode
            profile["widgets"] = arrange(name, mode, widgets, monitor_list, profile.get("snap", 16))
            emit({"profile": profile})
        elif command == "widget":
            name = argv[2]
            profile = read_profile(argv[3] if len(argv) > 3 else "default")
            emit({"widget": profile.get("widgets", {}).get(name, None)})
        else:
            raise ValueError("Unknown command: " + command)
        return 0
    except (IndexError, ValueError, TypeError, json.JSONDecodeError, OSError) as error:
        emit({"error": str(error)})
        return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))

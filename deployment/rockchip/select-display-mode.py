#!/usr/bin/env python3
"""Choose a progressive mode from each connected Rockchip DRM output."""
import ctypes as C
import os
from pathlib import Path
import re
import sys


class Resources(C.Structure):
    _fields_ = [
        ("count_fbs", C.c_int), ("fbs", C.POINTER(C.c_uint32)),
        ("count_crtcs", C.c_int), ("crtcs", C.POINTER(C.c_uint32)),
        ("count_connectors", C.c_int), ("connectors", C.POINTER(C.c_uint32)),
    ]


class Mode(C.Structure):
    _fields_ = [("clock", C.c_uint32)] + [
        (field, C.c_uint16)
        for field in (
            "hdisplay", "hsync_start", "hsync_end", "htotal", "hskew",
            "vdisplay", "vsync_start", "vsync_end", "vtotal", "vscan",
        )
    ] + [
        ("vrefresh", C.c_uint32), ("flags", C.c_uint32),
        ("type", C.c_uint32), ("name", C.c_char * 32),
    ]


class Connector(C.Structure):
    _fields_ = [
        ("connector_id", C.c_uint32), ("encoder_id", C.c_uint32),
        ("connector_type", C.c_uint32), ("type_id", C.c_uint32),
        ("connection", C.c_int), ("mm_width", C.c_uint32),
        ("mm_height", C.c_uint32), ("subpixel", C.c_int),
        ("count_modes", C.c_int), ("modes", C.POINTER(Mode)),
    ]


CONNECTOR_NAMES = {10: "DP", 11: "HDMI-A", 12: "HDMI-B", 14: "eDP"}
CONNECTED = 1
INTERLACE = 1 << 4
DOUBLESCAN = 1 << 5
PREFERRED = 1 << 3


def choose_mode(modes):
    progressive = (
        mode for mode in modes
        if mode.vrefresh and not mode.flags & (INTERLACE | DOUBLESCAN)
    )
    return max(
        progressive,
        key=lambda mode: (
            mode.vrefresh, bool(mode.type & PREFERRED), mode.hdisplay * mode.vdisplay,
        ),
        default=None,
    )


def connected_modes(device):
    drm = C.CDLL("libdrm.so.2")
    drm.drmModeGetResources.argtypes = [C.c_int]
    drm.drmModeGetResources.restype = C.POINTER(Resources)
    drm.drmModeFreeResources.argtypes = [C.POINTER(Resources)]
    drm.drmModeGetConnector.argtypes = [C.c_int, C.c_uint32]
    drm.drmModeGetConnector.restype = C.POINTER(Connector)
    drm.drmModeFreeConnector.argtypes = [C.POINTER(Connector)]
    fd = os.open(device, os.O_RDONLY)
    try:
        resources = drm.drmModeGetResources(fd)
        if not resources:
            return {}
        try:
            modes = {}
            for index in range(resources.contents.count_connectors):
                pointer = drm.drmModeGetConnector(fd, resources.contents.connectors[index])
                if not pointer:
                    continue
                try:
                    connector = pointer.contents
                    prefix = CONNECTOR_NAMES.get(connector.connector_type)
                    if connector.connection != CONNECTED or prefix is None:
                        continue
                    name = f"{prefix}-{connector.type_id}"
                    mode = choose_mode(connector.modes[:connector.count_modes])
                    if mode:
                        modes[name] = f"{mode.hdisplay}x{mode.vdisplay}@{mode.vrefresh}"
                finally:
                    drm.drmModeFreeConnector(pointer)
            return modes
        finally:
            drm.drmModeFreeResources(resources)
    finally:
        os.close(fd)


def select_outputs(config, modes):
    remaining = modes.copy()
    sections = re.split(r"(?m)(?=^\[)", config)
    for index, section in enumerate(sections):
        if not section.startswith("[output]\n"):
            continue
        name = re.search(r"(?m)^name=(.+)$", section)
        if name is None or name[1] not in remaining:
            continue
        mode = remaining.pop(name[1])
        if re.search(r"(?m)^mode=", section):
            sections[index] = re.sub(r"(?m)^mode=preferred$", f"mode={mode}", section)
        else:
            sections[index] = f"{section.rstrip()}\nmode={mode}\n\n"
    return "".join(sections) + "".join(
        f"\n[output]\nname={name}\nmode={mode}\n" for name, mode in remaining.items()
    )


if __name__ == "__main__":
    device, config = sys.argv[1:]
    try:
        modes = connected_modes(device)
    except OSError as error:
        print(f"QOpenHD: unable to probe display modes: {error}", file=sys.stderr)
        modes = {}
    print(select_outputs(Path(config).read_text(), modes), end="")

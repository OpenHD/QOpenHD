#!/usr/bin/env bash
# Build an ABI-matched black Weston 9 kiosk shell with optional HUD cursor ownership.
# Weston 10+ supports [shell] background-color and needs no private module.
set -euo pipefail
work=${1:?Usage: prepare-rockchip-kiosk.sh WORK OUTPUT}
output=${2:?}
version=9.0.0
sha=5cf5d6ce192e0eb15c1fc861a436bf21b5bb3b91dbdabbdebe83e1f83aa098fe
mkdir -p "$work"
archive="$work/weston-$version.tar.xz"
if [[ ! -s "$archive" ]]; then
    curl --fail --location --retry 4 "https://wayland.freedesktop.org/releases/weston-$version.tar.xz" -o "$archive"
fi
echo "$sha  $archive" | sha256sum -c -
source="$work/weston-$version"
[[ -d "$source" ]] || tar -xf "$archive" -C "$work"
python3 - "$source/kiosk-shell/kiosk-shell.c" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1]); text = p.read_text()
if text.count('0.5, 0.5, 0.5,') == 1:
    text = text.replace('0.5, 0.5, 0.5,', '0.0, 0.0, 0.0,')
elif text.count('0.0, 0.0, 0.0,') != 1:
    raise SystemExit('Unexpected Weston 9 kiosk background source')
cursor_setting = 'getenv("QOPENHD_HUD_CURSOR")'
if cursor_setting not in text:
    anchor = '\tkiosk_shell_add_bindings(shell);\n'
    if text.count(anchor) != 1:
        raise SystemExit('Unexpected Weston 9 kiosk shell initialization')
    text = text.replace('#include <stdint.h>\n', '#include <stdint.h>\n#include <stdlib.h>\n')
    text = text.replace(anchor, anchor + '''
	/* With no DRM cursor plane, a separate cursor surface forces the
	 * fullscreen video and HUD through the compositing renderer. */
	const char *hud_cursor = getenv("QOPENHD_HUD_CURSOR");
	if (hud_cursor && strcmp(hud_cursor, "1") == 0)
		weston_layer_unset_position(&ec->cursor_layer);
''')
p.write_text(text)
PY
mkdir -p "$(dirname "$output")"
${CC:-cc} ${CFLAGS:-} -shared -fPIC -O2 -D_GNU_SOURCE -I"$source" \
    "$source/kiosk-shell/kiosk-shell.c" "$source/kiosk-shell/kiosk-shell-grab.c" "$source/kiosk-shell/util.c" \
    $(pkg-config --cflags --libs libweston-9 libweston-desktop-9) ${LDFLAGS:-} -lm -o "$output"
cp "$source/COPYING" "$output.COPYING"
printf '%s\n' "Weston $version kiosk shell" \
    "Source: https://wayland.freedesktop.org/releases/weston-$version.tar.xz" \
    "SHA256: $sha" 'Changes: black background and optional cursor drawn by QOpenHD' > "$output.SOURCE"

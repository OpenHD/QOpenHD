#!/usr/bin/env python3
"""Bundle the Qt runtime and package a locally signed Universal macOS app."""

import argparse
from pathlib import Path
import plistlib
import re
import subprocess
from tempfile import TemporaryDirectory

MACH_MAGIC = {
    bytes.fromhex(value)
    for value in ("cffaedfe", "feedfacf", "cefaedfe", "feedface",
                  "cafebabe", "bebafeca", "cafebabf", "bfbafeca")
}


def run(*args, capture=False):
    return subprocess.run(args, check=True, text=True, capture_output=capture).stdout


def verify_architectures(binary):
    run("xcrun", "lipo", binary, "-verify_arch", "x86_64", "arm64")


def prepare_bundle(app, qt):
    qml = Path(__file__).resolve().parents[1] / "qml"
    run(qt / "bin/macdeployqt", app, f"-qmldir={qml}", f"-qmlimport={qt / 'qml'}",
        "-no-codesign")
    contents = app / "Contents"
    plugins = contents / "PlugIns"
    for required in ("platforms/libqcocoa.dylib", "geoservices/libqtgeoservices_osm.dylib",
                     "position/libqtposition_positionpoll.dylib", "sqldrivers/libqsqlite.dylib"):
        if not (plugins / required).is_file():
            raise RuntimeError(f"Required Qt plugin missing: {required}")

    # Offline maps need only SQLite. Other Qt SQL drivers can require external clients.
    for driver in (plugins / "sqldrivers").glob("*.dylib"):
        if driver.name != "libqsqlite.dylib":
            driver.unlink()

    frameworks = []
    binaries = []
    for path in contents.rglob("*"):
        if path.is_symlink():
            continue
        if path.is_dir() and path.suffix == ".framework":
            frameworks.append(path)
        if path.is_file():
            with path.open("rb") as stream:
                if stream.read(4) in MACH_MAGIC:
                    binaries.append(path)

    for binary in binaries:
        verify_architectures(binary)
        load_commands = run("otool", "-arch", "all", "-l", binary, capture=True)
        for rpath in set(re.findall(r"^\s*path (.+) \(offset \d+\)$", load_commands, re.M)):
            if rpath == str(qt / "lib"):
                run("xcrun", "install_name_tool", "-delete_rpath", rpath, binary)
        if not any(parent.suffix == ".framework" and binary.name == parent.stem
                   for parent in binary.parents):
            run("codesign", "--force", "--sign", "-", binary)

    for framework in sorted(frameworks, key=lambda path: len(path.parts), reverse=True):
        run("codesign", "--force", "--sign", "-", framework)
    run("codesign", "--force", "--sign", "-", app)
    run("codesign", "--verify", "--strict", "--deep", "--all-architectures", app)
    print(f"Verified both architecture slices in {len(binaries)} Mach-O files.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--qt", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    source = args.app.resolve()
    qt = args.qt.resolve()
    with (source / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    executable = info["CFBundleExecutable"]
    verify_architectures(source / "Contents/MacOS" / executable)
    output = args.output_dir.resolve()
    output.mkdir(parents=True, exist_ok=True)
    dmg = output / f"QOpenHD-Albatros-{info['CFBundleShortVersionString']}-macOS-Universal.dmg"
    with TemporaryDirectory(prefix="qopenhd-macos-") as directory:
        stage = Path(directory)
        app = stage / "QOpenHD Albatros.app"
        run("ditto", source, app)
        prepare_bundle(app, qt)
        (stage / "Applications").symlink_to("/Applications", target_is_directory=True)
        run("hdiutil", "create", "-srcfolder", stage, "-volname", "QOpenHD Albatros",
            "-format", "UDZO", "-imagekey", "zlib-level=9", dmg)
    run("hdiutil", "verify", dmg)
    print(dmg)


if __name__ == "__main__":
    main()

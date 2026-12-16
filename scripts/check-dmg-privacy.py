"""Check staged files and uncompressed disk images for local build paths."""

import mmap
import os
from pathlib import Path
import stat
import sys


def path_markers():
    paths = {
        "user directory": ["/Users/", "/home/", str(Path.home())],
        "temporary directory": ["/var/folders/", "/tmp/"],
        "build directory": [
            str(Path(__file__).resolve().parent.parent),
            ".build/", "DerivedData/", "Intermediates.noindex/",
        ],
    }
    # Mach-O strings are usually UTF-8. Plists and filesystem metadata can be UTF-16.
    return [
        (path.encode(encoding), label)
        for label, entries in paths.items()
        for path in entries if path != "/"
        for encoding in ("utf-8", "utf-16-le", "utf-16-be")
    ]


def check_bytes(data, markers):
    for marker, label in markers:
        if data.find(marker) >= 0:
            # Never echo the path, the matching bytes or the user's name into logs.
            raise ValueError(label)


def check_entry(path, markers):
    info = path.lstat()
    if path.name.endswith(".dSYM") or path.name == ".DS_Store" or path.name.startswith("._"):
        raise ValueError("debug symbols or Finder metadata")
    if path.name in (".build", "DerivedData", "Intermediates.noindex"):
        raise ValueError("build directory")
    if stat.S_ISLNK(info.st_mode):
        # Check the link text, never traverse the user's /Applications folder.
        check_bytes(os.fsencode(os.readlink(path)), markers)
    elif stat.S_ISDIR(info.st_mode):
        for child in path.iterdir():
            check_entry(child, markers)
    elif stat.S_ISREG(info.st_mode):
        if info.st_size:
            with path.open("rb") as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as data:
                check_bytes(data, markers)
    else:
        raise ValueError("unexpected file type")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("Usage: check-dmg-privacy.py <file-or-directory> [...]")
    markers = path_markers()
    try:
        for arg in sys.argv[1:]:
            check_entry(Path(arg), markers)
    except ValueError as error:
        sys.exit(f"DMG privacy check failed: {error}.")
    except OSError:
        sys.exit("DMG privacy check failed: unable to read all files.")
    print("DMG privacy check passed.")

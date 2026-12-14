"""Local SARC observations on an isolated Linux test copy. Never edit a save."""
import argparse
import ctypes
import hashlib
import os
from pathlib import Path
import re
import struct
import time

SLOT = re.compile(r"SARC(00[0-9]{2})(?:~.*)?$")
VERSION = re.compile(r"v[1-9][0-9]*$")
ACCESS, MOVED_TO, CREATE, OVERFLOW, IGNORED = 1, 128, 256, 16384, 32768


def slot(path):
    match = SLOT.fullmatch(path.name)
    if match and not path.is_symlink() and path.is_dir():
        return int(match[1])


def containers(root):
    if root.is_symlink() or not root.is_dir():
        raise ValueError("need a disposable directory")
    found = {}
    for path in root.rglob("SARC*"):
        number = slot(path)
        if number is not None:
            if number in found:
                raise ValueError("multiple profiles")
            found[number] = path
    return found


def snapshot(root):
    """Call only between runs so diagnostic reads cannot look like game reads."""
    result = {}
    for number, path in containers(root).items():
        versions = [v for v in path.iterdir() if VERSION.fullmatch(v.name)]
        if len(versions) != 1:
            result[number] = None
            continue
        version, = versions
        blob = version / "0"
        if version.is_symlink() or blob.is_symlink() or not blob.is_file() or blob.stat().st_size > 16 << 20:
            result[number] = None
            continue
        data = blob.read_bytes()
        if len(data) < 0x170 or data[:4] != b"ASAV":
            result[number] = None
            continue
        result[number] = (hashlib.sha256(data).digest(), data[0x15c], data[0x152],
                          data[0x154:0x158], int(version.name[1:]))
    return result


def compare(roots):
    labels, history, progress = {}, {}, {}
    for step, root in enumerate(roots):
        rows = snapshot(root)
        for number in sorted(history.keys() | rows.keys()):
            row = rows.get(number)
            if row is None:
                yield step, number, "unknown"
                continue
            digest, embedded, auto, field, version = row
            group = progress.setdefault(field, f"P{len(progress)+1}")
            label = labels.setdefault(digest, f"C{len(labels)+1}")
            seen = history.setdefault(number, [])
            state = ("first" if not seen else "same" if label == seen[-1]
                     else "return" if label in seen else "changed")
            seen.append(label)
            yield step, number, label, embedded, auto, state, group, version


def watch(root):
    """Directory watches only. No blob or manifest opens during observation."""
    libc = ctypes.CDLL(None, use_errno=True)
    fd = libc.inotify_init1(os.O_CLOEXEC)
    if fd < 0:
        raise OSError("inotify unavailable")
    paths = {}

    def add(path, number, level):
        if path.is_symlink() or not path.is_dir():
            raise ValueError("unknown directory")
        wd = libc.inotify_add_watch(fd, os.fsencode(path), ACCESS | CREATE | MOVED_TO)
        if wd < 0:
            raise OSError("watch failed")
        paths[wd] = path, number, level
        if level == 1:
            for child in path.iterdir():
                if VERSION.fullmatch(child.name):
                    add(child, number, 2)

    try:
        initial = containers(root)
        if not initial or len(set(p.parent for p in initial.values())) != 1:
            raise ValueError("need a single disposable SARC directory tree")
        add(next(iter(initial.values())).parent, None, 0)
        for number, path in initial.items():
            add(path, number, 1)
        yield "ready", "-"
        while True:
            buf = os.read(fd, 65536)
            offset = 0
            while offset < len(buf):
                wd, mask, _, size = struct.unpack_from("iIII", buf, offset)
                offset += 16
                name = os.fsdecode(buf[offset:offset+size].split(b"\0")[0])
                offset += size
                if mask & OVERFLOW:
                    raise RuntimeError("unknown after queue loss")
                if mask & IGNORED:
                    paths.pop(wd, None)
                    continue
                path, number, level = paths[wd]
                if mask & (CREATE | MOVED_TO):
                    if level == 0 and slot(path / name) is not None:
                        number = slot(path / name)
                        add(path / name, number, 1)
                        yield "new-container", number
                    elif level == 1 and VERSION.fullmatch(name):
                        add(path / name, number, 2)
                        yield "destination", number
                if level == 2 and mask & ACCESS and name in ("0", "1"):
                    yield ("payload" if name == "0" else "header"), number
    finally:
        os.close(fd)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["watch", "compare"])
    parser.add_argument("copies", type=Path, nargs="+")
    args = parser.parse_args()
    if args.mode == "watch":
        root, = args.copies
        for event, number in watch(root):
            print(round(time.monotonic(), 2), event, number, flush=True)
    else:
        for record in compare(args.copies):
            print(*record)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
    except (OSError, ValueError, RuntimeError, KeyError):
        raise SystemExit("unknown: check the disposable path, layout and watch coverage")

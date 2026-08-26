#!/usr/bin/env python3
"""Complete extract and pack of Electron asar archives."""

from __future__ import annotations

import json
import stat
import struct
import sys
from pathlib import Path


def _align4(n: int) -> int:
    return n + ((4 - (n % 4)) % 4)


class PickleWriter:
    def __init__(self) -> None:
        self._payload = bytearray()

    def write_int32(self, value: int) -> None:
        self._write(struct.pack("<i", value), 4)

    def write_uint32(self, value: int) -> None:
        self._write(struct.pack("<I", value), 4)

    def write_string(self, value: str) -> None:
        encoded = value.encode("utf-8")
        self.write_int32(len(encoded))
        self._write(encoded, len(encoded))

    def _write(self, data: bytes, length: int) -> None:
        aligned = _align4(length)
        self._payload.extend(data)
        self._payload.extend(b"\x00" * (aligned - length))

    def to_bytes(self) -> bytes:
        payload = bytes(self._payload)
        return struct.pack("<I", len(payload)) + payload


class PickleReader:
    def __init__(self, buf: bytes) -> None:
        self._buf = buf
        self._payload_size = struct.unpack_from("<I", buf, 0)[0]
        self._header_size = 4
        self._index = 0

    def read_int32(self) -> int:
        value = struct.unpack_from("<i", self._buf, self._header_size + self._index)[0]
        self._advance(4)
        return value

    def read_uint32(self) -> int:
        value = struct.unpack_from("<I", self._buf, self._header_size + self._index)[0]
        self._advance(4)
        return value

    def read_string(self) -> str:
        length = self.read_int32()
        start = self._header_size + self._index
        text = self._buf[start : start + length].decode("utf-8")
        self._advance(length)
        return text

    def _advance(self, size: int) -> None:
        self._index += _align4(size)


def read_header(archive: Path) -> tuple[dict, int]:
    data = archive.read_bytes()
    size_pickle = PickleReader(data[:8])
    header_size = size_pickle.read_uint32()
    header_pickle = PickleReader(data[8 : 8 + header_size])
    header = json.loads(header_pickle.read_string())
    return header, 8 + header_size


def _walk_files(files: dict, prefix: str = ""):
    for name, entry in files.items():
        path = f"{prefix}{name}"
        if "files" in entry:
            yield from _walk_files(entry["files"], path + "/")
        else:
            yield path, entry


def extract(archive: Path, dest: Path) -> None:
    header, data_offset = read_header(archive)
    blob = archive.read_bytes()
    dest.mkdir(parents=True, exist_ok=True)
    files = header.get("files") or {}
    for rel, entry in _walk_files(files):
        out = dest / rel
        out.parent.mkdir(parents=True, exist_ok=True)
        if "unpacked" in entry and "offset" not in entry:
            continue
        offset = int(entry["offset"])
        size = int(entry["size"])
        payload = blob[data_offset + offset : data_offset + offset + size]
        out.write_bytes(payload)
        if entry.get("executable"):
            mode = out.stat().st_mode
            out.chmod(mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def read_file(archive: Path, inner: str) -> bytes:
    header, data_offset = read_header(archive)
    files = header.get("files") or {}
    parts = [p for p in inner.split("/") if p and p != "."]
    entry = {"files": files}
    for part in parts:
        children = entry.get("files")
        if not isinstance(children, dict) or part not in children:
            raise FileNotFoundError(inner)
        entry = children[part]
    if "files" in entry:
        raise IsADirectoryError(inner)
    offset = int(entry["offset"])
    size = int(entry["size"])
    blob = archive.read_bytes()
    return blob[data_offset + offset : data_offset + offset + size]


def _build_tree(src: Path) -> tuple[dict, bytearray]:
    files: dict = {}
    body = bytearray()

    def add_dir(directory: Path, node: dict) -> None:
        children: dict = {}
        node["files"] = children
        for child in sorted(directory.iterdir(), key=lambda p: p.name):
            if child.is_symlink():
                continue
            if child.is_dir():
                nested: dict = {}
                children[child.name] = nested
                add_dir(child, nested)
                continue
            data = child.read_bytes()
            entry = {"size": len(data), "offset": str(len(body))}
            body.extend(data)
            children[child.name] = entry

    add_dir(src, files)
    return files, body


def pack(src: Path, archive: Path) -> None:
    tree, body = _build_tree(src)
    _write_archive(archive, tree, body)


def _write_archive(archive: Path, header: dict, body: bytes | bytearray) -> None:
    header_json = json.dumps(header, separators=(",", ":"), ensure_ascii=False)
    header_pickle = PickleWriter()
    header_pickle.write_string(header_json)
    header_buf = header_pickle.to_bytes()
    size_pickle = PickleWriter()
    size_pickle.write_uint32(len(header_buf))
    archive.parent.mkdir(parents=True, exist_ok=True)
    archive.write_bytes(size_pickle.to_bytes() + header_buf + bytes(body))


def _put_file(files: dict, parts: list[str], entry: dict) -> None:
    node = files
    for part in parts[:-1]:
        child = node.setdefault(part, {})
        children = child.setdefault("files", {})
        node = children
    node[parts[-1]] = entry


def replace_files(archive: Path, dest: Path, replacements: dict[str, bytes]) -> None:
    header, data_offset = read_header(archive)
    files = header.get("files")
    if not isinstance(files, dict):
        raise ValueError("asar header has no files table")
    blob = bytearray(archive.read_bytes()[data_offset:])
    for inner, data in replacements.items():
        parts = [p for p in inner.split("/") if p and p != "."]
        if not parts:
            raise ValueError("empty asar path")
        entry = {"size": len(data), "offset": str(len(blob))}
        blob.extend(data)
        _put_file(files, parts, entry)
    _write_archive(dest, header, blob)


def file_entries(header: dict) -> dict[str, dict]:
    out: dict[str, dict] = {}
    files = header.get("files") or {}

    def walk(node: dict, prefix: str) -> None:
        for name, entry in node.items():
            path = f"{prefix}{name}"
            if "files" in entry:
                walk(entry["files"], path + "/")
                continue
            out[path] = entry

    walk(files, "")
    return out


def main(argv: list[str]) -> int:
    usage = (
        "usage: asar.py extract ARCHIVE DEST | pack DIR ARCHIVE | "
        "read ARCHIVE INNER | replace ARCHIVE DEST INNER=HOSTPATH..."
    )
    if len(argv) < 1:
        print(usage, file=sys.stderr)
        return 2
    cmd = argv[0]
    if cmd == "extract" and len(argv) == 3:
        extract(Path(argv[1]), Path(argv[2]))
        return 0
    if cmd == "pack" and len(argv) == 3:
        pack(Path(argv[1]), Path(argv[2]))
        return 0
    if cmd == "read" and len(argv) == 3:
        sys.stdout.buffer.write(read_file(Path(argv[1]), argv[2]))
        return 0
    if cmd == "replace" and len(argv) >= 4:
        replacements: dict[str, bytes] = {}
        for spec in argv[3:]:
            if "=" not in spec:
                print(usage, file=sys.stderr)
                return 2
            inner, host = spec.split("=", 1)
            replacements[inner] = Path(host).read_bytes()
        replace_files(Path(argv[1]), Path(argv[2]), replacements)
        return 0
    print(usage, file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

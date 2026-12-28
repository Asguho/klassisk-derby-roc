"""Pack the original Roc BI ensemble for native evaluation without retraining."""

import hashlib
import math
import re
import struct
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = ROOT / "benchmarks/backward/pass4/bundle.txt"


def _valid_cache(path, source_hash):
    # A truncated mmap is unsafe to follow from Zig. Check the packed bytes
    # once, before exposing a pointer to the reference player.
    if not path.is_file() or path.stat().st_size < 44 * 16 + 8 + 32:
        return False
    data = path.read_bytes()
    check = hashlib.sha256(source_hash)
    check.update(memoryview(data)[:-32])
    return check.digest() == data[-32:]


def _finite(number):
    value = float(number)
    if not math.isfinite(value):
        raise ValueError("Nonfinite BI parameter")
    return value


def _read(source):
    def field(name):
        key, value = next(source).strip().split(maxsplit=1)
        if key != name:
            raise ValueError(f"Expected BI field {name}")
        return value

    # One u64 per node. Internal nodes store an integer cut, feature, and
    # right offset. Preorder makes the left child implicit. Leaves use an
    # index into a separate f64 table, retaining every last bit.
    header = bytearray(44 * 16)
    nodes, leaves = bytearray(), bytearray()
    cells = set()
    for line in source:
        if not line.strip():
            continue
        if line.strip() != "bimodel 1":
            raise ValueError("Expected bimodel 1")
        name = re.fullmatch(r"r(\d+)_m(\d+)", field("cell"))
        if not name:
            raise ValueError("Expected a BI cell name")
        race, rem = map(int, name.groups())
        cell = 4 * race + rem
        if cell in cells or not (2 <= race <= 10 and 0 <= rem < 4):
            raise ValueError("Duplicate or unknown BI cell")
        cells.add(cell)
        if field("features") != "196" or not field("names").startswith("me_active,"):
            raise ValueError("Expected pass-4 features")
        base = _finite(field("base"))
        count = int(field("trees"))
        if count < 0:
            raise ValueError("Invalid tree count")
        start = len(nodes) // 8
        for _ in range(count):
            size = int(field("tree"))
            if not 1 <= size <= 65535:
                raise ValueError("Invalid tree size")
            nodes.extend(struct.pack("<Q", size + 1))
            for i in range(size):
                feature, threshold, left, right, value = next(source).split()
                if feature == "-1":
                    nodes.extend(struct.pack("<Q", len(leaves) // 8 << 8 | 255))
                    leaves.extend(struct.pack("<d", _finite(value)))
                else:
                    cut = math.floor(_finite(threshold))
                    if (
                        int(left) != i + 1
                        or not i + 1 < int(right) < size
                        or not 0 <= int(feature) < 196
                        or not -(2**31) <= cut < 2**31
                    ):
                        raise ValueError("Invalid split")
                    nodes.extend(
                        struct.pack("<BHBi", int(feature), int(right) - i, 0, cut)
                    )
        struct.pack_into("<dII", header, cell * 16, base, start, len(nodes) // 8)
        if next(source).strip() != "end":
            raise ValueError("Truncated model")
    if len(cells) != 36:
        raise ValueError("Missing models")
    return header, struct.pack("<Q", len(nodes) // 8), nodes, leaves


def convert(path=BUNDLE, *, cache=None):
    path = Path(path)
    with path.open("rb") as f:
        digest = hashlib.sha256()
        for block in iter(lambda: f.read(1024 * 1024), b""):
            digest.update(block)
    directory = ROOT / ".build" if cache is None else Path(cache)
    dest = directory / f"bi2-{digest.hexdigest()}.bin"
    if _valid_cache(dest, digest.digest()):
        return dest
    directory.mkdir(exist_ok=True, parents=True)
    with path.open() as f:
        try:
            sections = _read(f)
        except StopIteration as exc:
            raise ValueError("Truncated BI bundle") from exc
    check = hashlib.sha256(digest.digest())
    with tempfile.NamedTemporaryFile(dir=directory, delete=False) as f:
        tmp = Path(f.name)
        try:
            for section in sections:
                check.update(section)
                f.write(section)
            f.write(check.digest())
            f.close()
            tmp.replace(dest)
        finally:
            tmp.unlink(missing_ok=True)
    return dest


if __name__ == "__main__":
    print(convert())

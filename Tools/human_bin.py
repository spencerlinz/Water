"""How a character's mesh is kept in Assets/human/<id>.bin: packed small, or as the game's own structs one after another.

The packed form (it starts with b"PEO1") is each column of the vertices by itself, rounded to what can be seen, as the
difference from the vertex before, its bytes split into planes, and all of it deflated: a sixth of the plain size.
`Slipstream/Engine/PackedMesh.swift` reads it. The plain form, which build_custom.py writes, is
Vertex[n], SkinVertex[n], UInt32[m], laid out as in Slipstream/Engine/ShaderTypes.h.
"""
import struct
import zlib

import numpy as np

MAGIC = b"PEO1"
REACH = 3.0         # metres either side of the origin a position can be


def _planes(column, size):
    """Differences down a column of whole numbers, wrapped to `size` bytes, its low bytes first and then its high."""
    kind = {1: np.uint8, 2: np.uint16, 4: np.uint32}[size]
    c = np.asarray(column, np.int64)
    d = np.diff(c, prepend=0).astype(kind if size == 4 else np.int64) if size < 4 else np.diff(c, prepend=0)
    d = (d & ((1 << (8 * size)) - 1)).astype(kind)
    b = d.view(np.uint8).reshape(-1, size)
    return b"".join(b[:, k].tobytes() for k in range(size))


def pack(verts, skins, indices):
    """`verts` (n, 12) and `skins` (n, 8) as float32, `indices` as uint32."""
    v, s = np.asarray(verts, np.float64), np.asarray(skins, np.float64)
    out = []
    for k in range(3):
        out.append(_planes(np.round((v[:, k] / REACH) * 32767), 2))
    for k in range(3, 6):
        out.append(_planes(np.round(v[:, k] * 1023), 2))
    lo = v[:, 6:8].min(axis=0)
    span = np.maximum(v[:, 6:8].max(axis=0) - lo, 1e-6)
    for k in (6, 7):
        out.append(_planes(np.round((v[:, k] - lo[k - 6]) / span[k - 6] * 65535), 2))
    for k in (8, 9, 11):
        out.append(_planes(np.round(np.clip(v[:, k], 0, 1) * 255), 1))
    for k in range(4):
        out.append(_planes(s[:, k], 1))
    for k in range(4, 8):
        out.append(_planes(np.round(s[:, k] * 255), 1))
    out.append(_planes(np.asarray(indices, np.int64), 4))
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    body = c.compress(b"".join(out)) + c.flush()
    return MAGIC + struct.pack("<IIffff", len(v), len(indices), *lo, *span) + body


def unpack(data):
    """The three arrays back: (n, 12), (n, 8) and the indices."""
    n, m, u0, v0, du, dv = struct.unpack("<IIffff", data[4:28])
    raw = np.frombuffer(zlib.decompress(data[28:], -15), np.uint8)
    at = 0

    def column(count, size, signed=False):
        nonlocal at
        b = raw[at:at + count * size].reshape(size, count)
        at += count * size
        d = sum(b[k].astype(np.uint64) << np.uint64(8 * k) for k in range(size))
        c = np.cumsum(d, dtype=np.uint64) & np.uint64((1 << (8 * size)) - 1)
        c = c.astype(np.int64)
        return np.where(c >= 1 << (8 * size - 1), c - (1 << (8 * size)), c) if signed else c
    v, s = np.zeros((n, 12), np.float32), np.zeros((n, 8), np.float32)
    for k in range(3):
        v[:, k] = column(n, 2, True) * (REACH / 32767)
    for k in range(3, 6):
        v[:, k] = column(n, 2, True) / 1023
    for k in (6, 7):
        v[:, k] = (u0, v0)[k - 6] + column(n, 2) / 65535 * (du, dv)[k - 6]
    for k in (8, 9, 11):
        v[:, k] = column(n, 1) / 255
    for k in range(4):
        s[:, k] = column(n, 1)
    for k in range(4, 8):
        s[:, k] = column(n, 1) / 255
    s[:, 4:] /= np.maximum(s[:, 4:].sum(axis=1, keepdims=True), 1e-6)
    return v, s, column(m, 4).astype(np.uint32)


def read(path, vertices, indices):
    """A mesh in either form."""
    data = open(path, "rb").read()
    if data[:4] == MAGIC:
        return unpack(data)
    v = np.frombuffer(data, np.float32, vertices * 12).reshape(-1, 12)
    s = np.frombuffer(data, np.float32, vertices * 8, vertices * 48).reshape(-1, 8)
    return v, s, np.frombuffer(data, np.uint32, indices, vertices * 80)

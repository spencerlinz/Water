"""Block compression for the game's prop textures, in numpy: BC1 (colour), BC3 (colour with alpha) and BC5 (two
channels, for normal maps), written as KTX 1 files with every mip level, which MetalKit loads straight onto the GPU.

A 1024 x 1024 colour picture is 5.6 MB on the GPU as RGBA8 with its mips, 0.7 MB as BC1. The encoders are simple and
fast rather than best: endpoints along each block's principal axis, then the nearest palette entry per pixel.

    from bc_encode import write_ktx
    write_ktx(path, rgba_uint8_array, "bc1_srgb" | "bc1" | "bc3_srgb" | "bc5")

Original work, dedicated to the public domain (CC0).
"""
import struct

import numpy as np

GL = {
    "bc1": (0x83F1, 0x1908),        # COMPRESSED_RGBA_S3TC_DXT1_EXT, RGBA
    "bc1_srgb": (0x8C4D, 0x1908),   # COMPRESSED_SRGB_ALPHA_S3TC_DXT1_EXT
    "bc3": (0x83F3, 0x1908),        # COMPRESSED_RGBA_S3TC_DXT5_EXT
    "bc3_srgb": (0x8C4F, 0x1908),   # COMPRESSED_SRGB_ALPHA_S3TC_DXT5_EXT
    "bc5": (0x8DBD, 0x8227),        # COMPRESSED_RG_RGTC2, RG
}


def _blocks(img):
    """(H, W, C) with H and W multiples of 4 -> (N, 16, C), blocks in row order."""
    h, w, c = img.shape
    return img.reshape(h // 4, 4, w // 4, 4, c).transpose(0, 2, 1, 3, 4).reshape(-1, 16, c)


def _pad4(img):
    h, w = img.shape[:2]
    ph, pw = (-h) % 4, (-w) % 4
    if ph or pw:
        img = np.pad(img, ((0, ph), (0, pw), (0, 0)), mode="edge")
    return img


def _to565(c):
    c = np.clip(np.rint(c), 0, 255).astype(np.int32)
    return ((c[:, 0] * 31 + 127) // 255) << 11 | ((c[:, 1] * 63 + 127) // 255) << 5 | ((c[:, 2] * 31 + 127) // 255)


def _from565(v):
    r = (v >> 11) & 31
    g = (v >> 5) & 63
    b = v & 31
    return np.stack([(r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)], -1).astype(np.float32)


def _bc1_colour(px):
    """px (N, 16, 3) float 0..255 -> (N, 8) uint8 blocks, always four-colour mode."""
    n = px.shape[0]
    mean = px.mean(1, keepdims=True)
    d = px - mean
    cov = np.einsum("nki,nkj->nij", d, d)
    axis = np.ones((n, 3), np.float32) / np.sqrt(3)
    for _ in range(6):
        axis = np.einsum("nij,nj->ni", cov, axis)
        norm = np.linalg.norm(axis, axis=1, keepdims=True)
        axis = np.where(norm > 1e-6, axis / np.maximum(norm, 1e-6), 1 / np.sqrt(3))
    t = np.einsum("nki,ni->nk", d, axis)
    lo = mean[:, 0] + axis * t.min(1, keepdims=True)
    hi = mean[:, 0] + axis * t.max(1, keepdims=True)
    c0 = _to565(hi)
    c1 = _to565(lo)
    swap = c0 < c1
    c0, c1 = np.where(swap, c1, c0), np.where(swap, c0, c1)
    p0, p1 = _from565(c0), _from565(c1)
    pal = np.stack([p0, p1, (2 * p0 + p1) / 3, (p0 + 2 * p1) / 3], 1)          # (N, 4, 3)
    dist = ((px[:, :, None, :] - pal[:, None, :, :]) ** 2).sum(-1)             # (N, 16, 4)
    idx = dist.argmin(-1).astype(np.uint32)
    idx = np.where((c0 == c1)[:, None], 0, idx)
    bits = (idx << (2 * np.arange(16, dtype=np.uint32))).sum(1).astype(np.uint32)
    out = np.zeros((n, 8), np.uint8)
    out[:, 0] = c0 & 255
    out[:, 1] = c0 >> 8
    out[:, 2] = c1 & 255
    out[:, 3] = c1 >> 8
    for k in range(4):
        out[:, 4 + k] = (bits >> (8 * k)) & 255
    return out


def _bc4(ch):
    """ch (N, 16) float 0..255 -> (N, 8) uint8 blocks, eight-value mode."""
    n = ch.shape[0]
    a0 = np.clip(np.rint(ch.max(1)), 0, 255).astype(np.int32)
    a1 = np.clip(np.rint(ch.min(1)), 0, 255).astype(np.int32)
    same = a0 == a1
    a0 = np.where(same, np.minimum(a0 + 1, 255), a0)
    a1 = np.where(same & (a0 == 255), 254, a1)
    f0, f1 = a0.astype(np.float32), a1.astype(np.float32)
    pal = np.stack([f0, f1] + [((7 - i) * f0 + i * f1) / 7 for i in range(1, 7)], 1)   # (N, 8)
    idx = np.abs(ch[:, :, None] - pal[:, None, :]).argmin(-1).astype(np.uint64)
    bits = (idx << (3 * np.arange(16, dtype=np.uint64))).sum(1).astype(np.uint64)
    out = np.zeros((n, 8), np.uint8)
    out[:, 0] = a0
    out[:, 1] = a1
    for k in range(6):
        out[:, 2 + k] = ((bits >> np.uint64(8 * k)) & np.uint64(255)).astype(np.uint8)
    return out


def encode(img, fmt):
    """img (H, W, 4) uint8 -> bytes of one mip level."""
    b = _blocks(_pad4(img)).astype(np.float32)
    if fmt.startswith("bc1"):
        return _bc1_colour(b[:, :, :3]).tobytes()
    if fmt.startswith("bc3"):
        return np.concatenate([_bc4(b[:, :, 3]), _bc1_colour(b[:, :, :3])], 1).tobytes()
    if fmt == "bc5":
        return np.concatenate([_bc4(b[:, :, 0]), _bc4(b[:, :, 1])], 1).tobytes()
    raise ValueError(fmt)


def mips(img, srgb, alpha_cut=False):
    """Every level down to 1 x 1, box filtered (in linear light for colour)."""
    levels = [img]
    keep_coverage = float((img[..., 3] >= 128).mean()) if alpha_cut else None
    cur = img.astype(np.float32) / 255.0
    if srgb:
        cur[..., :3] = np.where(cur[..., :3] <= 0.04045, cur[..., :3] / 12.92, ((cur[..., :3] + 0.055) / 1.055) ** 2.4)
    while cur.shape[0] > 1 or cur.shape[1] > 1:
        h, w = cur.shape[:2]
        if h > 1:
            cur = 0.5 * (cur[0::2] + cur[1::2]) if h % 2 == 0 else cur[: h - 1 : 2]
        if w > 1:
            cur = 0.5 * (cur[:, 0::2] + cur[:, 1::2]) if w % 2 == 0 else cur[:, : w - 1 : 2]
        out = cur.copy()
        if srgb:
            out[..., :3] = np.where(out[..., :3] <= 0.0031308, out[..., :3] * 12.92, 1.055 * np.power(np.maximum(out[..., :3], 0), 1 / 2.4) - 0.055)
        if keep_coverage is not None and out.shape[0] * out.shape[1] >= 16:
            # Alpha-tested pictures (wire mesh) keep the share of their pixels that pass the cut at every level,
            # rather than thinning away into nothing in the distance.
            a = out[..., 3]
            t = float(np.quantile(a, 1 - keep_coverage)) if keep_coverage > 0 else 1.0
            if t > 1e-3:
                out[..., 3] = np.clip(a * (0.5 / t), 0, 1)
        levels.append(np.clip(np.rint(out * 255), 0, 255).astype(np.uint8))
    return levels


def write_ktx(path, img, fmt):
    """Writes `img` (H, W, 4) uint8, sides powers of two, with all its mips."""
    internal, base = GL[fmt]
    levels = mips(img, fmt.endswith("srgb"), alpha_cut=fmt.startswith("bc3"))
    h, w = img.shape[:2]
    # Rows are stored top first, as glTF's texture coordinates expect: say so, so that nothing flips them.
    kv = b"KTXorientation\0S=r,T=d\0"
    kv = struct.pack("<I", len(kv)) + kv + b"\0" * ((-len(kv)) % 4)
    head = b"\xabKTX 11\xbb\r\n\x1a\n" + struct.pack("<13I", 0x04030201, 0, 1, 0, internal, base, w, h, 0, 0, 1, len(levels), len(kv))
    with open(path, "wb") as f:
        f.write(head)
        f.write(kv)
        for lv in levels:
            data = encode(lv, fmt)
            f.write(struct.pack("<I", len(data)))
            f.write(data)
            f.write(b"\0" * ((-len(data)) % 4))


# ---------------------------------------------------------------------------------------------------- checking

def decode_bc1(data, w, h):
    """For tests: BC1 bytes -> (H, W, 3) float."""
    blk = np.frombuffer(data, np.uint8).reshape(-1, 8).astype(np.uint32)
    c0 = blk[:, 0] | blk[:, 1] << 8
    c1 = blk[:, 2] | blk[:, 3] << 8
    p0, p1 = _from565(c0), _from565(c1)
    pal = np.stack([p0, p1, (2 * p0 + p1) / 3, (p0 + 2 * p1) / 3], 1)
    bits = blk[:, 4] | blk[:, 5] << 8 | blk[:, 6] << 16 | blk[:, 7] << 24
    idx = (bits[:, None] >> (2 * np.arange(16, dtype=np.uint32))) & 3
    px = np.take_along_axis(pal, idx[:, :, None].astype(np.int64), 1)
    bw, bh = (w + 3) // 4, (h + 3) // 4
    return px.reshape(bh, bw, 4, 4, 3).transpose(0, 2, 1, 3, 4).reshape(bh * 4, bw * 4, 3)[:h, :w]

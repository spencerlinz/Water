# How much of what stood there can still be seen through a blast (`--blast-shots`): what differs between the picture with them
# and the one without, as a share of what differed before the blast; and how long until half of them shows, and goes on showing.
#   python3 Tools/gfx/blast_seen.py <dir> [<dir>...]        (needs numpy and Pillow)
import sys, glob, os
import numpy as np
from PIL import Image

CELL = 6
times = ['0.1', '0.2', '0.3', '0.4', '0.5', '0.7', '1.0', '1.5', '2.5', '4.0']

def picture(p):
    return np.asarray(Image.open(p).convert('RGB'), dtype=np.float32)

def target(base):
    """The pixels of what stands there: the patch that differs most in the middle of the picture (leaves and wires differ a little too)."""
    m = base > 12
    h, w = (m.shape[0] // CELL) * CELL, (m.shape[1] // CELL) * CELL
    cells = m[:h, :w].reshape(h // CELL, CELL, w // CELL, CELL).mean(axis=(1, 3))
    # (Counted over each cell and those round it, so that one bright leaf is not taken for a head.)
    p = np.pad(cells, 1)
    near = sum(p[1 + i:p.shape[0] - 1 + i, 1 + j:p.shape[1] - 1 + j] for i in (-1, 0, 1) for j in (-1, 0, 1)) / 9
    middle = np.zeros_like(near)
    x0, x1 = int(near.shape[1] * 0.42), int(near.shape[1] * 0.58)
    middle[:, x0:x1] = (near * cells)[:, x0:x1]
    todo = [tuple(np.unravel_index(middle.argmax(), near.shape))]
    kept = np.zeros(cells.shape, bool)
    while todo:
        r, c = todo.pop()
        if r < 0 or c < 0 or r >= cells.shape[0] or c >= cells.shape[1] or kept[r, c] or cells[r, c] < 0.25: continue
        kept[r, c] = True
        todo += [(r + 1, c), (r - 1, c), (r, c + 1), (r, c - 1)]
    whole = np.zeros_like(m)
    whole[:h, :w] = kept.repeat(CELL, 0).repeat(CELL, 1)
    return m & whole

def half(seen):
    """When half of it shows and goes on showing, between the moments either side."""
    t = [float(x) for x in times]
    if min(seen) >= 0.5: return 'never hidden'
    last = max(i for i, v in enumerate(seen) if v < 0.5)
    if last == len(seen) - 1: return 'over 4 s'
    return '%.2f s' % (t[last] + (t[last + 1] - t[last]) * (0.5 - seen[last]) / (seen[last + 1] - seen[last]))

dirs = sys.argv[1:]
scenes = sorted({os.path.basename(f).split('_clear_')[0] for d in dirs for f in glob.glob(d + '/*_clear_none.png')})
print('%-26s' % 'share still seen', ' '.join('%5s' % t for t in times), '  half seen after')
for s in scenes:
    for d in dirs:
        if not os.path.exists(f'{d}/{s}_4.0_none.png'): continue
        base = np.abs(picture(f'{d}/{s}_clear_with.png') - picture(f'{d}/{s}_clear_none.png')).max(axis=2)
        m = target(base)
        seen = [float(np.minimum(np.abs(picture(f'{d}/{s}_{t}_with.png') - picture(f'{d}/{s}_{t}_none.png')).max(axis=2), base)[m].sum() / base[m].sum()) for t in times]
        print('%-16s %-9s' % (s, os.path.basename(d.rstrip('/'))), ' '.join('%5.2f' % v for v in seen), '  %-13s (%d px)' % (half(seen), m.sum()))

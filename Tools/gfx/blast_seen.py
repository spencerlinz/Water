# How much of what stood there can still be seen: what differs between the picture with them and the one without, as a share of what differed before the blast.
import sys, glob, re, os
import numpy as np
from PIL import Image
def lum(p): return np.asarray(Image.open(p).convert('RGB'),dtype=np.float32)
dirs=sys.argv[1:]
times=['0.1','0.2','0.3','0.4','0.5','0.7','1.0','1.5','2.5','4.0']
scenes=sorted({os.path.basename(f).split('_clear_')[0] for d in dirs for f in glob.glob(d+'/*_clear_none.png')})
print('%-26s'%'share still seen',' '.join('%5s'%t for t in times))
for s in scenes:
    for d in dirs:
        try: a,b=lum(f'{d}/{s}_clear_with.png'),lum(f'{d}/{s}_clear_none.png')
        except FileNotFoundError: continue
        base=np.abs(a-b).max(axis=2); m=base>12; out=[]
        for t in times:
            try: x,y=lum(f'{d}/{s}_{t}_with.png'),lum(f'{d}/{s}_{t}_none.png')
            except FileNotFoundError: out.append('    -'); continue
            out.append('%5.2f'%(np.minimum(np.abs(x-y).max(axis=2),base)[m].sum()/base[m].sum()))
        print('%-16s %-9s'%(s,os.path.basename(d)),' '.join(out),' (%d px)'%m.sum())

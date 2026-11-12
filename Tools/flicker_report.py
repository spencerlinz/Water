#!/usr/bin/env python3
"""Compares the frame pairs written by `Strike --flicker DIR`. Usage: flicker_report.py DIR"""
import os
import sys
from PIL import Image, ImageChops

d = sys.argv[1]
for name in sorted(f[:-6] for f in os.listdir(d) if f.endswith("_0.png")):
    a = Image.open(f"{d}/{name}_0.png").convert("L")
    b = Image.open(f"{d}/{name}_1.png").convert("L")
    h = ImageChops.difference(a, b).histogram()
    total = sum(h)
    print(f"{name}: pixels changing >24 levels {sum(h[24:]) / total * 100:.3f}%   >48 levels {sum(h[48:]) / total * 100:.3f}%")

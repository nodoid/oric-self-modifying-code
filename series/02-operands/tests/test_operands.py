#!/usr/bin/env python3
"""Headless checks for operands.s."""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
from smc6502 import Machine, load_labels  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
m = Machine(ROOT / "build" / "operands.bin",
            load_labels(ROOT / "build" / "operands.lbl"))

SCREEN = 0xA000
PIXEL = 0x7F

# 1. draw_vline(column 5, row 2, length 4)
m.poke(m.labels["vx"], 5)
m.poke(m.labels["vy"], 2)
m.poke(m.labels["vlen"], 4)
m.call("draw_vline")
base = SCREEN + 2 * 40 + 5
for n in range(4):
    assert m.peek(base + n * 40) == PIXEL, f"pixel at row {2 + n}"
assert m.peek(base + 4 * 40) == 0x00, "line stopped after four rows"
# The patched operand ends up at the last row drawn plus one stride.
assert m.peek(m.labels["vline_store"] + 1) == (base + 160) & 0xFF
assert m.peek(m.labels["vline_store"] + 2) == (base + 160) >> 8

# 2. copy_block copies through two patched operands.
src, dst = 0x9000, 0x9100
for i in range(16):
    m.poke(src + i, (i * 7) & 0xFF)
    m.poke(dst + i, 0xEE)
m.poke(dst + 16, 0xEE)          # guard byte must survive
m.poke(m.labels["src"], src & 0xFF)
m.poke(m.labels["src"] + 1, src >> 8)
m.poke(m.labels["dst"], dst & 0xFF)
m.poke(m.labels["dst"] + 1, dst >> 8)
m.poke(m.labels["len"], 16)
m.call("copy_block")
assert [m.peek(dst + i) for i in range(16)] == [(i * 7) & 0xFF for i in range(16)]
assert m.peek(dst + 16) == 0xEE, "copied exactly 16 bytes"

# 3. delay_patch: the immediate is the knob.  One pass is 256*5 cycles.
slow = m.call("delay_patch")
m.poke(m.labels["delay_count"] + 1, 1)
fast = m.call("delay_patch")
assert slow > 5000, slow
assert fast < slow // 3, (slow, fast)

print(f"test_operands: ok (delay 8 passes = {slow} cycles, 1 pass = {fast})")

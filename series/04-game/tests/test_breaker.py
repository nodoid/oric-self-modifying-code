#!/usr/bin/env python3
"""Headless checks for breaker.s.  No Oric hardware, just the 6502 and RAM."""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
from smc6502 import Machine, load_labels  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
m = Machine(ROOT / "build" / "breaker.bin",
            load_labels(ROOT / "build" / "breaker.lbl"))

SCREEN = 0xA000
PIXEL = 0x7F


def ball_addr():
    return m.peek(m.labels["ball_cell"] + 1) | (m.peek(m.labels["ball_cell"] + 2) << 8)


def bar_addr(label):
    base = m.labels[label]
    return m.peek(base + 1) | (m.peek(base + 2) << 8)


# 1. clear_screen wipes all 200 rows.
m.poke(SCREEN, 0xFF)
m.poke(SCREEN + 7999, 0xFF)
m.call("clear_screen")
assert m.peek(SCREEN) == 0 and m.peek(SCREEN + 7999) == 0

# 2. Brick geometry: index 10 is column 1, row 1.
m.call("init_bricks")
assert [m.peek(m.labels["bricks"] + i) for i in range(36)] == [1] * 36
m.mpu.a = 10
m.call("brick_xy")
assert m.peek(m.labels["bar_x"]) == 6, m.peek(m.labels["bar_x"])
assert m.peek(m.labels["bar_y"]) == 32

# 3. draw_rect3 writes three bytes per row, and the patched store walks
#    exactly two rows (80 bytes) down the screen.
m.call("clear_screen")
m.poke(m.labels["bar_x"], 5)
m.poke(m.labels["bar_y"], 10)
m.poke(m.labels["bar_h"], 2)
m.poke(m.labels["bar_val"], PIXEL)
m.call("draw_rect3")
base = SCREEN + 10 * 40 + 5
for row in range(2):
    assert [m.peek(base + row * 40 + c) for c in range(3)] == [PIXEL] * 3
assert m.peek(base + 3) == 0, "only three bytes wide"
assert bar_addr("bar0") == base + 80, hex(bar_addr("bar0"))
# bar1/bar2 are re-derived from bar0 at the top of each row, so they point
# at the row that was drawn last: base + 40 + 1 and + 2.
assert bar_addr("bar1") == base + 41, hex(bar_addr("bar1"))
assert bar_addr("bar2") == base + 42

# 4. reset_ball puts the address inside the instruction.
m.call("reset_ball")
assert m.peek(m.labels["ball_x"]) == 20
assert m.peek(m.labels["ball_y"]) == 96
assert ball_addr() == SCREEN + 96 * 40 + 20

# 5. move_ball: erase, move one byte right and one row down, draw, and keep
#    the patched address in step with x/y.
m.call("move_ball")
assert m.peek(m.labels["ball_x"]) == 21
assert m.peek(m.labels["ball_y"]) == 97
assert ball_addr() == SCREEN + 97 * 40 + 21, hex(ball_addr())
assert m.peek(ball_addr() - 1) == 0, "old cell erased"

# 6. Brick hit: brick 0 is at (2,24).  Bounce and blank its score cell.
m.call("draw_score_strip")
m.poke(m.labels["ball_x"], 2)
m.poke(m.labels["ball_y"], 24)
m.poke(m.labels["ball_dy"], 0)
m.call("set_ball_cell")
m.call("ball_collide")
assert m.peek(m.labels["bricks"]) == 0, "brick removed"
assert m.peek(m.labels["ball_dy"]) == 1, "ball bounced up"
assert m.peek(m.labels["score"]) == 1
strip = SCREEN + 8 * 40 + 2
assert m.peek(strip) == 0, "score cell cleared"
assert m.peek(strip + 1) == PIXEL, "neighbour untouched"

# 7. Paddle bounce.
m.poke(m.labels["pad_x"], 9)
m.poke(m.labels["ball_x"], 10)
m.poke(m.labels["ball_y"], 177)
m.poke(m.labels["ball_dy"], 0)
m.call("ball_collide")
assert m.peek(m.labels["ball_dy"]) == 1

# 8. Right wall bounce.
m.poke(m.labels["ball_x"], 37)
m.poke(m.labels["ball_y"], 60)
m.poke(m.labels["ball_dx"], 0)
m.poke(m.labels["ball_dy"], 0)
m.call("set_ball_cell")
m.call("move_ball")
assert m.peek(m.labels["ball_x"]) == 38
assert m.peek(m.labels["ball_dx"]) == 1, "bounced off the right wall"

# 9. new_game must return: draw_bricks used to keep its index in X, which
#    mul40 clobbers.  This is the regression test for that.
m.call("new_game", cycles_limit=2_000_000)
assert [m.peek(m.labels["bricks"] + i) for i in range(36)] == [1] * 36
assert m.peek(m.labels["ball_x"]) == 20 and m.peek(m.labels["ball_y"]) == 96
assert m.peek(m.labels["brick_i"]) == 36

# 10. A whole frame runs (keyboard reads return 0 in the emulator).
m.call("frame", cycles_limit=1_000_000)

print("test_breaker: ok")

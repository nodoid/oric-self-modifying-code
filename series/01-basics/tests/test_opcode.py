#!/usr/bin/env python3
"""Headless checks for opcode_patch.s: same instruction, two behaviours."""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
from smc6502 import Machine, load_labels  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
m = Machine(ROOT / "build" / "opcode_patch.bin",
            load_labels(ROOT / "build" / "opcode_patch.lbl"))

# mode 0: ADC #5, $20 + 5 = $25
m.mpu.x = 0
m.call("set_mode")
assert m.peek(m.labels["op"]) == 0x69, "opcode is ADC"
assert m.peek(m.labels["op"] + 1) == 0x05, "operand is 5"
m.mpu.a = 0x20
m.call("apply")
assert m.mpu.a == 0x25, f"expected $25, got ${m.mpu.a:02X}"

# mode 1: EOR #$0F, $20 ^ $0F = $2F
m.mpu.x = 1
m.call("set_mode")
assert m.peek(m.labels["op"]) == 0x49, "opcode is EOR"
assert m.peek(m.labels["op"] + 1) == 0x0F, "operand is $0F"
m.mpu.a = 0x20
m.call("apply")
assert m.mpu.a == 0x2F, f"expected $2F, got ${m.mpu.a:02X}"

# Both instructions are two bytes, so nothing after them moved.
assert m.peek(m.labels["op"] + 2) == 0x60, "RTS still follows the patch"

print("test_opcode: ok")

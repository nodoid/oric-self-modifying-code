"""Minimal py65 harness used by every article in this series.

Loads a raw binary linked at $0500, reads the label file produced by
ld65 -Ln, and calls subroutines as if from BASIC (return address on the
stack).  No Oric hardware is emulated: the screen is plain RAM, which is
all the tests need.
"""

import pathlib
import re

from py65.devices.mpu6502 import MPU

LOAD_ADDR = 0x0500
SENTINEL = 0xF000

# ld65 -Ln writes VICE-style lines:  al 000500 .start
_VICE = re.compile(r"^al\s+([0-9A-Fa-f]{6})\s+\.(\S+)")
# ...but accept "name = $0500" too, for hand-written label files.
_ASSIGN = re.compile(r"(\S+)\s*=\s*\$([0-9A-Fa-f]+)")


def load_labels(path):
    labels = {}
    for line in pathlib.Path(path).read_text().splitlines():
        m = _VICE.match(line)
        if m:
            labels[m.group(2)] = int(m.group(1), 16)
            continue
        m = _ASSIGN.search(line)
        if m:
            labels[m.group(1)] = int(m.group(2), 16)
    return labels


class Machine:
    def __init__(self, binary, labels):
        self.mpu = MPU()
        data = pathlib.Path(binary).read_bytes()
        self.mpu.memory[LOAD_ADDR:LOAD_ADDR + len(data)] = list(data)
        self.labels = labels

    def peek(self, addr):
        return self.mpu.memory[addr]

    def poke(self, addr, value):
        self.mpu.memory[addr] = value & 0xFF

    def call(self, name, cycles_limit=20_000_000):
        """JSR to a label and run until it returns."""
        mpu = self.mpu
        ret = SENTINEL - 1
        mpu.sp = 0xFD
        mpu.memory[0x01FE] = ret & 0xFF
        mpu.memory[0x01FF] = ret >> 8
        mpu.pc = self.labels[name]
        start = mpu.processorCycles
        while mpu.pc != SENTINEL:
            mpu.step()
            if mpu.processorCycles - start > cycles_limit:
                raise TimeoutError(f"{name} did not return")
        return mpu.processorCycles - start

# Self-Modifying Code on the Oric

## Part 1 — The 1 MHz Advantage

*Part 1 of 5. Next: [Patching Operands](../02-operands)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/intro.s` | A TEXT-mode demonstration: clears the screen, prints a banner, counts from 9 to 0 by patching the operand of `LDA #`, then bounces a solid block along row 12 by patching the operand of `STA`. The store is reused to erase the block behind itself. |
| `src/opcode_patch.s` | The third move. `ADC #imm` and `EOR #imm` are both two bytes, so writing one opcode byte turns an adder into an exclusive-or without moving anything. |
| `tests/test_intro.py` | Loads the linked binary into py65, checks the countdown really ends on `0`, that the block moves one cell per step and is erased behind itself. |
| `tests/test_opcode.py` | Checks the patched opcode is `$69` in one mode and `$49` in the other. |

```sh
make            # build/intro.bin and build/opcode_patch.bin
make test       # run both test files
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. Both
binaries link at `$0500`.

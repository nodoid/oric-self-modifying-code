# Self-Modifying Code on the Oric

## Part 2 — Patching Operands

*Part 2 of 5. Previous: [The 1 MHz Advantage](../01-basics) · Next: [Writing Instructions](../03-codegen)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/operands.s` | Three routines built on one idea. `draw_vline` draws a HIRES vertical line whose store address is patched row by row; `copy_block` moves 16 bytes through two patched operands with no zero-page pointer; `delay_patch` uses a patched immediate as its loop counter. |
| `tests/test_operands.py` | Draws a four-row line at (5, 2), checks the four bytes and the untouched byte after them, copies 16 bytes into a buffer with a guard byte, and measures the delay at 8 passes and at 1. |

```sh
make            # build/operands.bin
make test       # run the tests
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. The
binary links at `$0500`.

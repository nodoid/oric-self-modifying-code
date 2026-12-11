# Self-Modifying Code on the Oric

## Part 5 — Porting from the Spectrum

*Part 5 of 5. Previous: [A Game](../04-game)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/port.s` | The 6502 port: `ladder` and its eight exits, `draw_row`, `spr_draw` (patch an exit to `RTS`, `JSR` into the ladder, restore the `NOP`), the conventional loop `spr_loop_plot` it is measured against, `mul40`, and a three-sprite HIRES demo in `frame` / `init_sprites`. |
| `z80/spr.asm` | The Z80 reference listing the port was made from. |
| `tests/test_port.py` | Draws the same sprite both ways, checks the pixels, the clipping row and the off-screen case, checks that all eight exits are restored to `NOP`, and compares the cycle counts. |

```sh
make            # build/port.bin
make test       # run the tests and the cycle comparison
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. The
binary links at `$0500`.

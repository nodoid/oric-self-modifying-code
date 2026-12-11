# Self-Modifying Code on the Oric

## Part 3 — Writing Instructions

*Part 3 of 5. Previous: [Patching Operands](../02-operands) · Next: [A Game](../04-game)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/codegen.s` | `emit_abs` and `emit_rts` write instructions into `codebuf`; `gen_copy` emits an unrolled `LDA`/`STA` pair per byte; `gen_fill` emits `LDA #value`/`STA abs` pairs; `execute` calls the buffer; `select` patches a `JMP` operand to dispatch without indirection or `JMP (abs)`; `loop_copy` is the indexed-loop baseline the generated code is measured against. |
| `tests/test_codegen.py` | Checks the emitted opcode bytes and the `RTS` position, runs 16 bytes of generated copy with a guard byte, and asserts the 32-byte benchmark — 274 cycles generated against 615 for the loop. |

```sh
make            # build/codegen.bin
make test       # run the tests and the benchmark
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. The
binary links at `$0500`.

# Self-Modifying Code on the Oric

A five-part series on writing self-modifying 6502 code for the Oric-1 and Oric
Atmos, with a source repository and runnable examples for every article.

| # | Article | Repository | What it covers |
|---|---|---|---|
| 1 | [The 1 MHz Advantage](series/01-basics) | `01-basics` | History, the Oric memory map, the four basic moves, first programs |
| 2 | [Patching Operands](series/02-operands) | `02-operands` | 16-bit operand patching, HIRES line drawing, the cost model |
| 3 | [Writing Instructions](series/03-codegen) | `03-codegen` | Runtime code generation, benchmarks, patched-jump dispatch |
| 4 | [A Game](series/04-game) | `04-game` | Oric Breaker: ball, paddle, bricks, keyboard, frame budget |
| 5 | [Porting from the Spectrum](series/05-spectrum-port) | `05-spectrum-port` | Z80 patched-RET sprite ladder translated to 6502 |

Each article is the `README.md` of its own directory, with its own source,
linker config, Makefile and tests.

## The short version

The Oric runs a 6502A at 1 MHz with no sprites, no hardware scrolling and no
separate video memory. A PAL frame is 20,000 cycles. Self-modifying code was one
of the standard ways to make that budget work: patch an immediate to avoid a
variable, patch an address to avoid a pointer, patch an opcode to select
behaviour, or generate whole routines at run time.

The series builds from a moving block of text to a complete game and ends with a
port of a documented ZX Spectrum self-modifying sprite routine, measured against
a conventional implementation on the Oric.

## Layout

```
.
├── index.html               the Oric Articles landing page
├── HTML/                    the five articles, rendered as web pages
├── atj.css, oric.css        site stylesheet, and the page styles on top of it
├── images/banner.jpg        the banner photograph
├── tools/md2html.py         Markdown -> HTML
└── series/
    ├── 01-basics/           history and first steps
    ├── 02-operands/         patching addresses, the cost model
    ├── 03-codegen/          generating instructions
    ├── 04-game/             Oric Breaker
    └── 05-spectrum-port/    the Z80 port, plus the Z80 reference listing
```

Every repository has the same shape:

```
src/*.s        ca65 sources
oric.cfg       ld65 config, code linked at $0500
Makefile       make / make test / make clean
tools/         py65 harness shared by the tests
tests/         headless checks
z80/           (part 5 only) the reference Z80 listing
```

## The website

The Markdown here is the source of truth. `index.html` is the Oric Articles
landing page and `HTML/` holds the five articles as web pages; both are rendered
from the Markdown by `tools/md2html.py`:

```sh
python3 tools/md2html.py
```

Regenerate the pages after editing an article.

## Prerequisites

* [cc65](https://cc65.github.io/) — `ca65` and `ld65` for assembling and linking.
* Python 3 and [py65](https://github.com/mnaberez/py65) — `pip install py65` —
  for the headless tests.

## Build and test

Inside any article directory:

```sh
make            # raw binary linked at $0500
make test       # py65 tests
```

All five at once:

```sh
for d in series/*/; do (cd "$d" && make test) || exit 1; done
```

## Running on an Oric

The Makefiles produce raw binaries linked at `$0500`, the customary load address
for Oric tape software. Pack the binary into a TAP or disk image with your usual
toolchain (the OSDK tools will do it), load it, and `CALL #500` from BASIC.

No tape image is shipped here on purpose: the point of the series is the source,
and a TAP built on a machine without an Oric emulator would be an untested
artefact. The binaries are verified at the CPU level only.

## Licence

DILLIGAF — *Do I Look Like I Give A Fuck*. Do what you want with it. See
[`LICENSE`](LICENSE).

Copyright 2011–2026 Paul F. Johnson.

## What is verified, and what is not

Every example is assembled by `ca65`, linked by `ld65`, and exercised by tests
running on a py65 6502 with the linked binary loaded at `$0500`. The tests check
screen bytes, patched operands, clipping, collisions, generated code, and cycle
counts.

They do not check the ULA, the VIA, the PSG, the keyboard matrix or the way the
picture looks. Those need an Oric or Oricutron, and none of these examples has
been run on either. Cycle counts come from py65's NMOS 6502 model and are exact
for that CPU; they exclude video contention because the Oric has none in the way
the Spectrum does.

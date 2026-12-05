# blastforth

A Forth system that runs on the Sega Mega Drive / Genesis, written in Motorola 68000 assembly.
`blastforth.asm` builds the Forth kernel ROM, built up step by step per `docs/implementation-plan.md` (steps 1-5 done: a REPL over serial on port 2 that compiles colon definitions; next is step 6, growing the system in Forth). It only includes the source files: `md/` holds the Mega Drive hardware code (vectors, ROM header, VDP, boot, serial, interrupts), `forth/` the kernel (memory map, macros, inner interpreter, words grouped by topic, compiler, outer interpreter). `hello.asm` is the original Hello World reference: vector table, ROM header, VDP init, palette, font tiles, main loop.

## Working with the user (read first)

This is a learning exercise for the user. Both rules are standing orders, repeated several times; never break them:

- **Never commit or push**, not even when a step is finished. The user commits.
- **The user writes the implementation.** Do not edit source (`*.asm`, `forth/`, `md/`) to implement a step or word, even when asked "what's next" or after a design decision. Explain, discuss the design, review the user's code, point at bugs, suggest approaches or snippets in chat, build and test when asked. Write code into files only when the user explicitly asks for that specific change.

## Toolchain

- Assembler: `asl` (Macro Assembler AS), `/usr/local/bin/asl`. Source uses `cpu 68000`, `SUPMODE ON`, `PADDING OFF`.
- ROM packer: `p2bin`, `/usr/local/bin/p2bin`.
- Emulator: BlastEm, `/home/aigui/bin/blastem64/blastem`. The agent cannot see the screen, so report what to look for rather than claiming it works. To inspect registers, memory and execution without the GUI, use the `blastem-debug` skill (gdb-multiarch over BlastEm's `-D` stub). Never `pkill blastem`: the user may have their own instance open.
- Forth terminal: e4thcom runs in the user's tmux session `forth` (real serial port, or BlastEm via `blastem-serial`; the agent's side is the same). Attach by using that session: `./forth-cmd 'line'` types lines and prints the screen, `./forth-upload file.fs` does `#include`, `tmux capture-pane -p -t forth` just reads it. If the session is missing, ask the user to start it. See skill `blastem-serial`.

## Build

Two steps, by hand (no Makefile yet):

```sh
asl blastforth.asm                 # -> blastforth.p (assembler intermediate)
p2bin blastforth.p blastforth.bin  # -> blastforth.bin (ROM image)
./blastem-serial blastforth.bin    # BlastEm with port 2 as a serial port (see README)
```

Generated, never edit: `*.p`, `*.bin`, `*.lst`, `*.map`. All four are gitignored.

## Source conventions

- Match the style of `hello.asm`, but with spaces, never tabs (`hello.asm` itself keeps its tabs): instructions indented 8 spaces, aligned trailing `;` comments, `;====` section banners with explanatory header comments, `equ` constants grouped by purpose, `macro`/`endm` helpers. `.editorconfig` sets this up.
- Use relative (anonymous) labels (`+` / `-`) for local branches. See the `beq +` in the TMSS check. This was a deliberate change (commit "Swap named to relative labels").
- Exception: an exit reached from several branches (e.g. a word's failure path) may use an ordinary named label, prefixed with the word's label so it stays unique: `NumberFail` in `NUMBER`. Not asl's `.name` / `$$name` local labels: each relative `+` / `-` defines a hidden ordinary symbol (`__BACKn`, `__FORWn`), which becomes the new parent, so a `.fail` after a `-` is `__BACK9.fail` and branches before the `-` can't reach it.
- Strict 68000 only: no 68010/68020+ instructions, addressing modes, or opcodes. The Mega Drive CPU is a 68000 at ~7.6 MHz.
- Comment every hardware register value, VDP command and magic number with what it means (bit fields, addresses, units). Follow the VDP register table in `hello.asm` as the model.
- Prefer named `equ` constants over literals for hardware addresses (VDP ports, TMSS, VRAM layout).
- Source layout: a new word goes into the `forth/` file for its topic, or a new file added to the include list in `blastforth.asm`. Include order matters: `md/vectors.asm` and `md/header.asm` must be the first files that emit bytes ($0000, $100); `forth/macros.asm` must precede the first word file; the word files' order is the dictionary link order, and `rom_latest` follows the last one. Every header, code field and thread branch target must stay below $8000; `md/` code is reached only through 32-bit addresses and may move after the words if space runs short. Named labels and equates are global across all files.

## Hardware notes

- ROM starts with the 64-entry CPU vector table, then the 256-byte header (`SEGA MEGA DRIVE ` at $100).
- 68000 requires word-aligned code and word/long accesses on even addresses. Use `align 2` after odd-length `dc.b` data (asl has no `even`).
- Work RAM is $FF0000-$FFFFFF (64 KiB). Initial SP (return stack top) is $FFFF00 (`RS_START` in `forth/memmap.asm`); see the memory map in `docs/forth-design.md`.
- VDP: control port $C00004, data port $C00000. TMSS signature must be written on hardware version != 0.
- VDP layout in `hello.asm`: tiles at VRAM $0000, Plane A $C000, Plane B $E000; 64x32 plane, H40 (320x224).

## Forth design

Decided and recorded in `docs/forth-design.md`: 16-bit direct threading (16-bit cells reaching ROM $0000-$7FFF and RAM $FF8000-$FFFFFF), registers (`a5` IP, `a6` data stack, `d7` TOS, `a7` return stack), dictionary header layout, serial input. Follow that document and keep it up to date.

Decided and recorded there: RAM memory map, header flag bits, lowercase names with exact-match `FIND`, the primitive set, shipped words as ROM colon definitions, symmetric division, the `base` range check in `.`, CPU exception recovery. Open questions go at the end of that document ("Still open"). Ask the user before deciding open items; do not pick them silently.

## Replies

- No markdown tables in chat replies (the UI turns them into charts). Use prose or bullet lists instead.

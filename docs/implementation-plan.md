# Implementation plan

The order to build blastforth in. jonesforth is the guide for what comes first, not a template to copy: the word lists and details are ours to decide. Design decisions live in `docs/forth-design.md`.

## Open decisions

Decided and recorded in `docs/forth-design.md`: the RAM memory map (Forth side), the header flag bits, lowercase names with exact-match `FIND`, the primitive set (common words in machine code, see "Primitives"), shipped words as ROM colon definitions, symmetric division, absolute `branch` / `0branch` targets, and the dictionary pointer `dp` with `here` returning its value.

Open questions are listed in `docs/forth-design.md`, "Still open"; new ones go there too.

Record each decision in `docs/forth-design.md` when made.

## Steps

1. **Serial echo in plain assembly.** Before any Forth, get a character in and back out over controller port 2. Every later step depends on seeing output. *Done:* `blastforth.asm` echoes over port 2 at 4800 baud with interrupt-driven receive, tested in BlastEm and on hardware.
2. **Inner interpreter.** `NEXT`, `DOCOL`, `EXIT`, plus a header macro. Hand-write a thread in ROM that prints text with just `LIT` and `EMIT`, and have one colon word call another. This is the core of the system. *Done:* `NEXT` macro, `DOCOL`, `EXIT`, `LIT`, `EMIT` and the `HEADER` macro in `blastforth.asm`; a boot thread runs colon word `hihi`, which calls `hi` twice, printing `HiHi` (tested in BlastEm). The `hi`/`hihi`/`halt` test words and boot thread are temporary.
3. **Enough primitives to compute.** Stack, arithmetic, comparison, memory. Add an address-error handler early: odd-address `@` will happen, and without a handler the CPU just halts. *Done:* every primitive in the table in `docs/forth-design.md` ("Primitives") is in `blastforth.asm`. `CPU_AddressError` prints the fault address and PC over serial, then halts. The memory words, `key`, `execute`, `branch` and `0branch` were tested in BlastEm through the boot thread. The `two` and `halt` words and the boot thread are temporary.
4. **Outer interpreter, built up in order.** `KEY` / line input → `WORD` → `NUMBER` → `FIND` → `INTERPRET` / `QUIT`. Result: a calculator REPL over e4thcom. Design in `docs/forth-design.md`, "Outer interpreter". Sub-steps, each tested through the boot thread:
   1. `DOCON`, the system variables and `tib`, set at boot. Test: `base @ .hex` prints `000A`.
   2. `count`, `type`, `accept`. Test: read a line and `type` it back.
   3. `word`. Test: split a typed line, printing each word between brackets.
   4. `find`. Test: `dup` gives the `DUP` address and `-1`; an unknown name gives `0`.
   5. `number` and `.`. Test: `123`, `-5`, `$ff`, `%101`, a bad digit. *Done:* both in `blastforth.asm`, tested in BlastEm through the boot thread. `number`: decimal, `$`/`#`/`%` prefixes, `-`, upper and lower case, 16-bit wrap (`65536` gives 0); `12x`, `%2`, `-` and `$` fail with `c-addr 0`. `.`: bases 2, 8, 10, 16 and 36, `0`, `-32768`, `65535` prints `-1`. Later, `.` gained a `base` range check (2-36, else ` base?`, `base` back to 10, `abort`), tested at the REPL with bases 0, 1, 37, -1 and 266.
   6. `depth`, `abort`, `rp0!`, `(.")`, `interpret`, `quit`. Boot into `quit`; remove the boot thread and temporary words; the address-error handler jumps to `abort` instead of `halt`. Test: `2 3 + .` prints `5  ok`. *Done:* boot runs `abort`, which enters `quit`; `BT`, `two` and `halt` are gone; `CPU_AddressError` prints its message and jumps to `abort`. `accept` now echoes, so replies follow the input on the same line (`2 3 + . 5  ok`). Unknown words print `name ?`, underflow prints ` stack?`, both `abort`. Tested in BlastEm and on hardware. `.hex` stays as a non-standard debugging word.
5. **Compiler.** `CREATE`, `,`, `[`, `]`, `:`, `;`, `IMMEDIATE`, `0BRANCH`. Once `: STAR 42 EMIT ;` works, most remaining work is in Forth. *Done:* `create`, `:`, `;`, `[`, `]`, `immediate` in `forth/compiler.asm` and `forth/dictionary.asm`, with `create` and `:` sharing `MakeHeader`; `interpret` compiles in compile mode (`lit n` for numbers, immediate words run); also `c,`, `align`, `aligned`, `allot`, and `abort` rolls back a failed definition. Tested in BlastEm: `: star 42 emit ; star` prints `*`, nested colon words, hidden while defining, `immediate`, rollback after an unknown word and after a CPU exception. Also tested on hardware.
6. **Grow the system.** Control structures, number printing, strings, `WORDS`. Words the system ships with go into ROM as `DEFWORD` threads, so the RAM dictionary stays free for user code (see "Primitives" in `docs/forth-design.md`). Move a word to machine code only when speed or hardware access needs it. Sub-steps, each tested at the REPL:
   1. Words that compile words: `'`, `literal`, `[']`, `compile,`, `postpone`. *Done:* in `forth/compiler.asm`; `interpret` compiles numbers with `literal`, and `'`, `postpone` and `interpret` share the unknown-word exit `InterpretUnknown`. Tested in BlastEm: `' dup execute`, `' nosuch` (`nosuch ?`, stack emptied), `'` inside a definition, `[ 3 4 * ] literal`, `['] dup` and its compiled `lit xt`, `[ ' dup compile, ]` and `compile,` inside an immediate word, `postpone` of a normal word (`dup`) and of an immediate one (`literal`), `postpone nosuch` rolling back the definition.
   2. `if`, `else`, `then` (design in `docs/forth-design.md`, "Control structures"; checks in "Checks"). *Done:* in `forth/compiler.asm`, with `?comp` and the depth check at `;`. Tested in BlastEm: `: abs dup 0< if negate then ;` with `5`, `-5` and `0`; `: pm 0< if 45 else 43 then emit ;` prints `-` for `-3` and `+` for `3` and `0`; `if else then` nested in both branches (`sgn`, and a four-way test); the compiled thread read back with `@ .hex`, both branch targets correct; `: x if ;` and `: x if else ;` give ` unbalanced?`; `if`, `else`, `then`, `literal`, `[']`, `postpone` and `;` typed outside a definition give ` compile only`; a failed definition leaves `here` unchanged.
   3. `begin`, `until`, `again`, `while`, `repeat`. *Done:* in `forth/compiler.asm`; `while` is the thread `if swap` and `repeat` is `again then`, relying on their `?comp`. Tested in BlastEm: `: cd begin dup . 1- dup 0= until drop ; 5 cd` prints `5 4 3 2 1`, `1 cd` prints `1` (body runs at least once); `: cd2 begin dup while dup . 1- repeat drop ; 5 cd2` the same, `0 cd2` prints nothing; `begin … again` left with `exit` inside an `if`; `if else then` inside a `while` loop; nested `until` and nested `while` loops; compiled threads of `cd`, `ag` and `cd2` read back with `@ .hex`, all targets correct; each word typed outside a definition gives ` compile only`; `: x begin ;`, `: x again ;` and `: x begin while ;` give ` unbalanced?`.
   4. Counted loops: `do`, `?do`, `loop`, `+loop`, `i`, `j`, `leave`, `unloop` (design first, see "Still open").
   5. Number printing (`<# # #s #> hold sign`, `u.`, `.r`, `hex`, `decimal`), strings (`."`, `s"`, `(`, `\`, `char`, `[char]`), `words`. To be split up when reached.
7. **Mega Drive words.** Long-address access for VDP and I/O, a screen console, joypad, VBlank.

Each step ends with something testable. Until the REPL exists (step 4), check state with the `blastem-debug` gdb workflow: `a5` (IP), `a6`/`d7` (data stack), PC.

## What to borrow from jonesforth

- The order of steps 2–5: each stage gives a testable result before the next.
- The split: a small machine-code core, everything else as colon definitions. Unlike jonesforth, those live in ROM, not compiled from source at startup.
- The idea of `IMMEDIATE` words, such as `IF` built from `HERE` and back-patching. Read it for the technique.

## Where jonesforth does not apply

- **Cells and address windows.** 16-bit cells, and `@`/`!` only reach ROM `$0000-$7FFF` and RAM `$FF8000-$FFFFFF`. Anything Forth touches by address must live in `$FF8000+`, so the memory map has to fit that. Hardware ports and the lower 32 KiB of RAM need long-address words.
- **Cached TOS.** TOS lives in `d7`; every primitive must keep that invariant.
- **Serial input and flow control.** No stdin. The serial receive buffer holds one byte. During `#include`, the `anyforth` plugin sends the next line once the target has been silent for ~100 ms, so a line that compiles silently for longer than that can lose input. A blastforth plugin can instead wait for a prompt such as ` ok`, as the noForth plugin does.
- **ROM vs RAM dictionary.** Kernel headers in ROM cannot change. `LATEST` and `DP` are RAM variables set at boot.

# Forth design

Decisions for the blastforth core. Cycle counts are from the 68000 timing tables, not measured.

## Threading: 16-bit direct threading (DTC)

Chosen for learning: the inner interpreter is a few visible instructions, threads are plain data (readable in a memory dump, easy `SEE`), the compiler is just `,`, and it matches the standard texts (*Moving Forth*, jonesforth). Subroutine threading with inlining is about 2x faster but needs a native code generator. It stays an option for later; primitives are machine code in both models and carry over unchanged.

A thread cell is a 16-bit code address. `movea.w` sign-extends it to 32 bits, so a cell can reach two windows:

| Cell value | Address | Use |
|---|---|---|
| $0000-$7FFF | $000000-$007FFF | first 32 KiB of ROM: kernel |
| $8000-$FFFF | $FF8000-$FFFFFF | upper 32 KiB of work RAM: user dictionary |

Every code field, and so every word a thread refers to, must lie in one of these windows. Other ROM (tiles, sound, source) is plain data reached with 32-bit fetches.

Inner interpreter (illustrative):

```asm
NEXT:	movea.w	(a5)+,a0	; 8  fetch cell at IP, sign-extend to address
	jmp	(a0)		; 8  jump to the code field

; Colon definition code field: jsr DOCOL (abs.w, 4 bytes).
; jsr pushes the address after itself = start of the thread.
DOCOL:	move.l	(sp),d0		; thread address
	move.l	a5,(sp)		; save caller's IP on the return stack
	movea.l	d0,a5		; IP = thread
	NEXT

EXIT:	movea.l	(sp)+,a5	; restore caller's IP
	NEXT
```

IP is a full 32-bit register and is saved and restored with `.l`, because it can point anywhere in ROM. Only the cells are 16-bit.

Approximate costs: NEXT 16 cycles; a colon call plus return about 106.

## Cells

16-bit cells. The 68000 has a 16-bit ALU and bus, so `.w` operations are cheaper than `.l`. 64 KiB of RAM does not need wider cells. Addresses outside the 16-bit windows need double-cell words (`2@` and similar).

## Registers

| Register | Role |
|---|---|
| `a5` | IP (instruction pointer) |
| `a6` | data stack pointer, grows down |
| `d7` | top of data stack (cached) |
| `a7` | return stack, shared with `jsr` and interrupts |
| `a0` | word address after NEXT; scratch |
| `a1`, `d0`-`d2` | scratch, free for primitives |
| `a2`, `d3` | `MakeHeader` parameters: code field target, flags; otherwise unused |

Other registers are not yet assigned.

`a7` as return stack is safe with interrupts: VBlank and HBlank push their frames below the return stack and pop them before returning. `a7` must stay even; word pushes keep it even.

## Dictionary header

```
link        dc.w   previous header (16-bit address, same windows as cells)
flags+len   dc.b   flag bits + name length
name        dc.b   name characters
            align 2
code field  machine code (primitive) or jsr DOCOL (colon definition)
body        thread cells / data
```

Flags+len byte:

| Bit | Meaning |
|---|---|
| 7 | immediate |
| 6 | hidden (being defined, not findable yet) |
| 5 | reserved |
| 4-0 | name length, 1-31 characters |

Names: Forth word names are lowercase (`emit`, `dup`). `FIND` compares names exactly, byte for byte: `EMIT` does not find `emit`. In the assembly source each word also has an uppercase asl label for its code field (`EMIT`, `DUP`), used when writing threads by hand. The label is never stored in ROM; it differs from the name where the name is not a valid asl symbol (`!` → `STORE`, `1+` → `ONEPLUS`). asl symbols are case-insensitive, so the uppercase is a readability convention only.

Alignment: the 68000 takes an address error on a word access at an odd address, so headers, code fields and cells must be even. `create` and `:` round `HERE` up to even before writing a header, so a new definition is always safe. `,` does not align: it stays a single store, as in standard Forth. After byte data (`c,`, an odd `allot`), the user writes `align` (round `HERE` up to even) before the next `,`; forgetting it gives an address error, which recovers through `abort`. Planned with `,`: `c,`, `align`, `aligned` and `allot`.

## Input

Serial on controller port 2 at 4800 baud, driven from the e4thcom terminal (see the README). The setup follows [rhargreaves/mega-drive-serial-port](https://github.com/rhargreaves/mega-drive-serial-port) v0.3.0, known to work on hardware: S-Ctrl `$38`, then port 2 control `$7F`, then VDP register `$0B` = `$08` (external interrupt), then SR mask 1. Receive is interrupt-driven: S-Ctrl RINT raises IRQ 2, whose handler reads RxData and stores the byte in a ring buffer. `SerialGetc` sleeps in `stop #$2100` while the buffer is empty; it masks interrupts around the empty check so a byte arriving just before the `stop` still wakes it.

Transmit has no interrupt. `SerialPutc` waits on S-Ctrl TFUL (at most 2.08 ms per byte) and is the only code that writes TxData. A transmit queue drained from the H interrupt can replace it later (step 7, if real-time code needs non-blocking output) without changing its callers.

e4thcom line handling: e4thcom ends each line it sends with CR only, no LF (manual, "Buffered Command Line"). It displays the typed line itself, and after Enter its cursor goes back to the start of that line without a line feed, so output that is not preceded by an echo overwrites the typed line (seen in step 4.6: `7  okepth .` for `1 2 depth .`). `accept` therefore echoes each character it stores, which redraws the line in place, and echoes Enter as a space, so output follows on the same line as the input: `2 3 + . 5  ok`. Echo costs no throughput: sending a byte takes as long as receiving one (2.08 ms at 4800 baud), and receive continues by interrupt meanwhile. Mecrisp-Stellaris shows the same layout; e4thcom's `mecrisp-st.efc` plugin uses its replies (` ok.` then LF) for upload flow control and error detection.

## Memory map

Work RAM `$FF0000-$FF7FFF` is outside the cell windows, so Forth cannot address it with `@`/`!`. It holds kernel-private data:

| Address | Size | Use |
|---|---|---|
| `$FF0000` | 256 bytes | serial receive ring buffer |
| `$FF0100` | 1 byte | receive head index (written by the IRQ 2 handler) |
| `$FF0101` | 1 byte | receive tail index (written by `SerialGetc`) |

The Forth side (`$FF8000-$FFFFFF`) is reachable by 16-bit cells and by absolute short addressing (2 bytes and 4 cycles cheaper than absolute long). The dictionary grows up from the bottom; both stacks grow down from the top, so the free space is one gap between `HERE` and the data stack. Sizes are a first cut and can change.

| Range | Size | Use |
|---|---|---|
| `$FFFF00-$FFFFFF` | 256 B | system variables (`DP`, `LATEST`, `STATE`, `BASE`, `>IN`, `#TIB`, ...) |
| `$FFFC00-$FFFEFF` | 768 B | return stack: `a7` starts at `$FFFF00` (vector 0). Also holds `jsr` return addresses and interrupt frames (6 bytes each). |
| `$FFFA00-$FFFBFF` | 512 B | data stack, 256 cells: `a6` starts at `$FFFC00` (second item; TOS is in `d7`) |
| `$FFF900-$FFF97F` | 128 B | TIB (e4thcom sends at most 128 characters per line) |
| `$FFF980-$FFF9FF` | 128 B | `WORD` buffer / number hold area |
| `$FF8000-$FFF8FF` | 30,976 B | user dictionary, grows up from `$FF8000` |

There is no overflow protection: a stack that overflows writes into its neighbour. A depth check in the interpreter loop (step 4) or guard gaps can be added later.

## Primitives

Common words are machine code, not only a minimal eForth-style core: most of them are a few 68000 instructions, and as colon definitions they would cost several `NEXT`s plus a `DOCOL`/`EXIT` each. Everything else the system ships with is a colon definition hand-threaded in ROM (`DEFWORD`), so the RAM dictionary (`$FF8000-$FFF8FF`) is left entirely for user definitions. Names are as typed (lowercase).

| Group | Primitives |
|---|---|
| Inner interpreter | `exit` `lit` `branch` `0branch` `execute` |
| Stack | `dup` `drop` `swap` `over` `rot` `nip` `?dup` `2dup` `2drop` `>r` `r>` `r@` |
| Arithmetic | `+` `-` `1+` `1-` `2*` `2/` `negate` `*` `/mod` |
| Logic | `and` `or` `xor` `invert` `lshift` `rshift` |
| Comparison | `=` `<` `>` `u<` `0=` `0<` |
| Memory | `@` `!` `c@` `c!` `+!` `cmove` `fill` |
| I/O | `emit` `key` `type` `.` `.hex` `(.")` |
| Outer interpreter | `accept` `word` `find` `number` `count` `depth` `abort` `rp0!` |
| Compiler | `create` `here` `,` `c,` `align` `aligned` `allot` `[` `]` `:` `;` `immediate` `compile,` `?comp` |
| Counted loops | `(do)` `(?do)` `(loop)` `(+loop)` `i` `j` `leave` `unloop` |

Division is symmetric (truncates toward zero), as the 68000's `divs` does: `-7 2 /mod` gives remainder `-1`, quotient `-3`. Forth 2012 allows symmetric or floored; standard `fm/mod` (floored) and `sm/rem` (symmetric) can be added later for code that needs a specific one.

`branch` and `0branch` take their target from the next cell as an absolute address, sign-extended like any other cell: `movea.w (a5),a5` (12 cycles) when the branch is taken. A not-taken `0branch` steps over the cell with `addq.l #2,a5`. In ROM, asl fills the cell from a label (`dc.w BRANCH, loop`); the compiler stores `HERE` values. A thread that branches must lie in `$0000-$7FFF` or `$FF8000-$FFFFFF`, as code fields already must. A relative offset (`adda.w (a5),a5`) would cost the same and make threads movable, but blastforth never moves compiled code.

## Outer interpreter

The scanners (`accept`, `word`, `find`, `number`) are machine code: they are byte loops, and `find` runs for every word of every line during `#include`, inside e4thcom's ~100 ms silence window. `interpret` and `quit` are control logic and are ROM colon definitions (`DEFWORD`), hand-threaded with `BRANCH`/`ZBRANCH` labels.

Interfaces (classic, as in jonesforth and most texts):

| Word | Stack | Behaviour |
|---|---|---|
| `accept` | `( c-addr +n -- +n )` | Read bytes with `SerialGetc` into the buffer until CR; store at most `+n`, drop the rest of the line. LF is ignored. Echoes each stored byte, and a space for the CR (see "Input"). No backspace handling: e4thcom edits the line before sending it. |
| `word` | `( char -- c-addr )` | Skip leading `char`, copy up to the next `char` or the end of the TIB into the `WORD` buffer as a counted string (length byte, then characters), advance `>in`. With `char` = space (`bl`), every byte `<= $20` counts as a delimiter, so tabs separate words. Returns length 0 at the end of the line. |
| `find` | `( c-addr -- c-addr 0 \| xt 1 \| xt -1 )` | Walk the chain from `latest`, skip hidden headers, compare length and name bytes exactly. `xt` is the code field address. `1` = immediate, `-1` = normal. |
| `number` | `( c-addr -- n -1 \| c-addr 0 )` | Convert a counted string. Optional prefix `$` (hex), `#` (decimal) or `%` (binary) overrides `base` for this number only; then optional `-`; then at least one digit. Digits `0-9`, `a-z`/`A-Z` = 10-35, each must be below the base (a 16-bit compare, so a base of 256 or more accepts every digit). 16-bit result, overflow wraps. No range check on `base`: a bad base only makes numbers fail or misread, and a prefix (`#10 base !`) always gets back. |
| `.` | `( n -- )` | Print signed in `base`, then a space. `base` outside 2-36 (unsigned compare, so negative counts as large) prints ` base?`, sets `base` to 10 and `abort`s: base 0 would divide by zero, base 1 would push digits forever, above 36 has no digit characters. The check is in `.`, not where `base` is set, because a plain `!` can set it. |
| `.hex` | `( x -- )` | Print unsigned as 4 hex digits (`SerialPutHex`), then a space; ignores `base`. For addresses and bit patterns. Not standard; the only unsigned/hex output until step 6 adds `u.`, `hex`, `decimal`. |
| `count` | `( c-addr -- c-addr+1 u )` | Counted string to address and length. |
| `type` | `( c-addr u -- )` | Send `u` bytes with `SerialPutc`. |
| `depth` | `( -- n )` | Number of cells on the data stack before `depth` ran. |
| `abort` | `( i*x -- )` | Empty the data stack, set `state` to 0, roll back an unfinished definition (see "Failed definitions"), then enter `quit` (`jmp QUIT`, its code field; `quit` never exits, so the IP `DOCOL` saves is unused). |
| `rp0!` | `( -- ) ( R: i*x -- )` | Empty the return stack: `sp` = `RS_START`. Lets `quit`, a colon definition, reset the return stack itself. |
| `(.")` | `( -- )` | Print the counted string stored inline in the thread after it, then continue at the next even address after the string. `quit` uses it for ` ok` and ` stack?`; step 6's `."` compiles it. In ROM threads, written with a macro: `dc.w PDOTQUOTE`, `dc.b` length and text, `align 2`. |

`quit` empties the return stack with `rp0!`, sends CR LF (ending the line after an `abort`'s message), then loops: `accept` a line into the TIB, set `#tib` and `>in`, `interpret`, check the stack, print ` ok` and CR LF. Keeping the reset in `quit` (not only in `abort`) matches the standard split: `quit` clears the return stack and keeps the data stack, `abort` clears the data stack and calls `quit`. An unknown word prints the word and ` ?`, then `abort`s. After each line, a negative `depth` prints ` stack?` and `abort`s. Every reply ends in CR LF, so the next typed line starts at column 0. ` ok` is also what a future e4thcom plugin can wait for as flow control (see "Input").

### Compiler

`interpret` checks `state` for each word. A found word is compiled (its xt appended with `,`) when it is not immediate and `state` is true (`0< state @ and` on `find`'s flag), otherwise executed. A number is left on the stack while interpreting, and compiled with `literal` (`lit` then the number) while compiling. An unknown word ends at `InterpretUnknown`, the tail of `interpret`'s thread: print the name and ` ?`, then `abort`. `'` and `postpone` branch to the same tail when `find` fails.

`create` and `:` share `MakeHeader` (`forth/dictionary.asm`): parse a name with `ParseWord`, round `here` up to even, write link, flags+len, name, pad and a 4-byte code field `jsr abs.w <target>` (`$4EB8`, target). Callers pass the code field target in `a2` and the flags in `d3`; `d7` is preserved. The flags are ORed into `WORD_BUF`'s length byte before the copy, so that byte is changed in passing. A name of 0 characters (end of line) or more than 31 (does not fit bits 4-0) prints ` name?` and `abort`s.

- `create` `( -- )`: target `DOVAR`, no flags.
- `:` `( -- )`: target `DOCOL`, `f_hidden`, saves the data stack pointer in `csp` (see "Checks"), then `state` = -1.
- `;` `( -- )`, immediate: run the checks below, then compile `exit`, clear `f_hidden` in `latest`'s flags+len byte, `state` = 0.
- `immediate` `( -- )`: set `f_immediate` in `latest`'s flags+len byte.
- `[` (immediate) and `]` set `state` to 0 and -1. -1 keeps `state @` a proper true flag.
- `here` `( -- addr )` pushes the next free dictionary byte, the value of `dp` (see "Constants and variables").
- `,` `( x -- )` and `c,` `( char -- )` store at `here` and advance it; `allot` `( n -- )` adds n; `align` rounds `here` up to even and `aligned` `( addr -- a-addr )` rounds an address (see "Alignment").

Words that compile other words (`forth/compiler.asm`). An xt is one cell, so compiling a word means storing its xt.

- `'` `( "name" -- xt )`: parse a name with `word`, look it up with `find`, leave its xt. Unknown: name ` ?` and `abort`.
- `literal` `( x -- )`, immediate: compile `lit x`; at run time the definition pushes x `( -- x )`. `interpret` compiles numbers with it.
- `[']` `( "name" -- )`, immediate: `'` then `literal`; at run time the definition pushes the xt `( -- xt )`.
- `compile,` `( xt -- )`: append an xt to the current definition. A primitive whose code field is `jmp COMMA`: `,` does the work and its `NEXT` continues the caller's thread. Not immediate: it is compiled into compiling words and runs when they run. `interpret` uses `,` directly, saving the `jmp` per compiled word.
- `postpone` `( "name" -- )`, immediate: delay the next word's compile-time behaviour to when the current definition runs. For a normal word (`find` flag -1), compile `lit xt compile,`; for an immediate word (flag 1), compile its xt. Unknown: name ` ?` and `abort`.

`literal`, `[']`, `postpone`, `;` and the control structures below are compile-only (see "Checks").

### Checks

Two cheap checks, both ending in `abort`, which also removes the unfinished definition (see "Failed definitions"):

- **Compile only.** `?comp` `( -- )` prints ` compile only` and `abort`s when `state` is 0. Each compile-only ROM colon word starts with it (one cell), or with a word that does (`while` with `if`, `repeat` with `again`), so the check runs before anything is compiled or parsed; `;` does the same test inline. Without it, a compile-only word typed while interpreting would write at `here` into no definition (Forth 2012 leaves this undefined). `'` and `compile,` stay usable while interpreting (`[ ' dup compile, ]`).
- **Control structure balance.** `:` saves the low word of `a6` in `csp` (`$FFFF0C`, no Forth word), and `;` compares: a different data stack depth prints ` unbalanced?` and `abort`s. Catches a missing or extra `then`/`until`/`repeat` and anything else left on or taken off the stack while compiling (`: x [ 1 ] ;`). Not caught: a swapped kind of the same size (`begin ... then`); fig-Forth's pair tags would, but break definitions that reorder the control-flow stack with `swap`. The check runs at `;` only, so a stray `then` has already stored `here` at a bad address by then.

### Control structures

`if`, `else`, `then` (step 6.2), `begin`, `until`, `again`, `while` and `repeat` (step 6.3) are immediate ROM colon definitions (`DEFWORD`, `f_immediate`) in `forth/compiler.asm`, each starting with `?comp` or a word that runs it. They compile `branch` and `0branch` with absolute targets (see "Primitives"), so a target is just a `here` value. The data stack doubles as the control-flow stack while compiling, as Forth 2012 allows: a forward branch leaves an *orig*, the address of its still-empty target cell; a backward branch target leaves a *dest*, the `here` value at the loop start. The standard stack notation for these is `( C: ... )`.

| Word | Control-flow stack | Compiles / does |
|---|---|---|
| `if` | `( C: -- orig )` | `0branch` and an empty target cell; orig = that cell's address |
| `else` | `( C: orig1 -- orig2 )` | `branch` and an empty target cell (orig2), then resolve orig1 to `here`, just after it |
| `then` | `( C: orig -- )` | resolve: store `here` in orig's cell |
| `begin` | `( C: -- dest )` | nothing; dest = `here` |
| `until` | `( C: dest -- )` | `0branch dest` |
| `again` | `( C: dest -- )` | `branch dest` |
| `while` | `( C: dest -- orig dest )` | thread `if swap`: as `if`, then dest back on top |
| `repeat` | `( C: orig dest -- )` | thread `again then`: branch back to dest, then resolve orig |

Example: `: abs dup 0< if negate then ;` compiles `dup 0< 0branch L negate` and then, at `L`, `exit`. `0branch` falls through to `negate` when the number is negative, and jumps over it to `L` otherwise.

With `else`: `: pm 0< if 45 else 43 then emit ;` compiles `0< 0branch A lit 45 branch B lit 43 emit exit`, with A the address of `lit 43` (the false part) and B the address of `emit`. `else` must append its `branch` and empty cell before resolving `if`'s orig; resolved first, a false flag would land on `else`'s `branch` and skip the false part too. `then` does not know whether its orig came from `if` or `else`.

Loops: `: cd2 begin dup while dup . 1- repeat drop ;` compiles `dup 0branch O dup . 1- branch D drop exit`, with D the address of the first `dup` (the test) and O the address of `drop`. `repeat` must append its `branch D` before resolving the orig, so a false flag lands after the jump back; resolved first, it would land on `branch` and loop forever. `until` and `then` both consume one address but differ: `until` compiles a jump *to* it (a dest), `then` stores `here` *into* it (an orig). `while` and `repeat` are built from `if`, `swap`, `again` and `then`: called from a ROM thread, an immediate word simply runs.

In ROM threads the compiled xt is pushed with `LIT` and appended with `,` (`dc.w LIT, ZBRANCH, COMMA`), not with `postpone`, which parses its name from the input.

### Counted loops

Done in step 6.4. The run-time primitives below are in `forth/loops.asm`, the compiling words in `forth/compiler.asm`. The exit address is a third return-stack item pushed by `(do)` (so `leave` and `?do` need no compile-time bookkeeping), and the index is stored biased so that `(loop)` and `(+loop)` detect the end with the 68000's overflow flag. Both stay internal to the loop words; changing them later does not affect code that uses loops.

Return stack while a loop runs, 16-bit cells, top first:

| Offset | Item |
|---|---|
| `0(sp)` | biased index: index − limit + `$8000` |
| `2(sp)` | limit |
| `4(sp)` | exit address: the thread cell just after the loop |
| `6(sp)`, `8(sp)`, `10(sp)` | the same three for the next loop out |

The bias: the stored value is `$8000` exactly when the index equals the limit, so a step that moves the index across the boundary between limit−1 and limit moves the stored value across `$7FFF`/`$8000`, a signed overflow (V flag). `(loop)` and `(+loop)` use the same test, add 1 or n and branch back unless V is set, and the crossing works in both directions: `0 10 do … -1 +loop` runs 10 down to 0. The real index is stored + limit − `$8000` (mod 2^16, − `$8000` is the same as + `$8000`), computed by `i` and `j`. Cost accepted: one extra instruction per `i`/`j`, six bytes of return stack per active loop.

Run-time primitives (machine code, compiled by the words below; none immediate):

- `(do)` `( limit start -- ) ( R: -- exit limit biased )`: the cell after it holds the exit address; push it (`(a5)+`, stepping the IP over the cell), the limit and start − limit + `$8000`, then refill TOS.
- `(?do)` `( limit start -- ) ( R: -- loop-sys | )`: if start ≠ limit, branch to `(do)`'s code field with every register unchanged. Otherwise drop both and jump to the exit address in the next cell (like `branch`); nothing goes on the return stack. Without it, `0 0 do` runs 65536 times, as Forth 2012 specifies for `do`.
- `(loop)` `( -- ) ( R: loop-sys -- | loop-sys )`: `addq.w #1` to `(sp)`. No overflow: jump back to the target in the next cell. Overflow: drop the three items, step over the cell, fall through to the exit.
- `(+loop)` `( n -- ) ( R: loop-sys -- | loop-sys )`: as `(loop)`, adding n. n goes to `d0` and TOS is refilled *before* the add, because `move` clears V; the add is then directly followed by the `bvs`. Its branch-back and exit tail is a copy of `(loop)`'s rather than shared code (simpler to read, no `bra`); the two tails must be kept in step.
- `i` `( -- n )`: `2(sp)` + `(sp)` − `$8000`. `j` `( -- n )`: the same from `8(sp)` and `6(sp)`. Both must be primitives: a colon word's `DOCOL` would push its own return address on top of the loop items.
- `leave` `( -- ) ( R: loop-sys -- )`: load the IP from `4(sp)`, then drop the three items. The read must come first: memory below `sp` is free, and an interrupt can push its 6-byte frame there at any time.
- `unloop` `( -- ) ( R: loop-sys -- )`: drop all three (`addq.l #6, sp`). Needed before `exit` inside a loop, once per enclosing loop.

`leave`, `unloop`, `i` and `j` work only in the definition that contains the loop, not in a word it calls (that word's return address is on top); Forth 2012 has the same rule.

Compiling words, immediate ROM colon words starting with `?comp`, the same shape as `while`/`repeat`:

| Word | Control-flow stack | Compiles / does |
|---|---|---|
| `do` | `( C: -- orig dest )` | `(do)` and an empty cell for the exit address (orig), then dest = `here`, the loop body's start |
| `?do` | `( C: -- orig dest )` | as `do`, with `(?do)` |
| `loop` | `( C: orig dest -- )` | `(loop) dest`, then resolve orig to `here` like `then`: the exit address is just after the loop |
| `+loop` | `( C: orig dest -- )` | as `loop`, with `(+loop)` |

Example: `: ten 10 0 do i . loop ;` compiles `lit 10 lit 0 (do) X i . (loop) D exit`, with D the address of `i` and X the address of `exit` (checked in BlastEm by reading the thread back: X = `801E`, the `exit` cell; D = `8016`, the `i` cell).

### Failed definitions

A definition that fails before `;` (unknown word, stack underflow, ` base?`, a CPU exception) is removed, so its header and partial body do not waste dictionary space. Every such error ends in `abort`, so `abort` does the cleanup: if `latest`'s header still has `f_hidden` set (only `:` sets it, and `;` clears it), it sets `here` back to that header's address and `latest` back to the header's link. The definition and everything compiled into it disappear. The header address is the old `here` rounded up to even, so after an odd `here` one pad byte stays allotted; the next `create` or `:` would add that pad anyway. An `abort` outside a definition finds `f_hidden` clear and changes nothing.

Constraint: `f_hidden` on `latest` means "definition open". A word that hides finished words (`hide`, `smudge`) would make the next `abort` delete the newest one; such a word needs a separate open-definition marker (a variable holding the open header, set by `:` and cleared by `;`, or reserved bit 5).

### Constants and variables

A constant's code field is `jsr DOCON`, followed by one `dc.w` cell holding its value, the same shape as a colon word. `DOCON` pops the address `jsr` pushed and pushes the cell stored there. The system variables in ROM are constants whose value is their RAM address, so they need no RAM header. Step 5's `constant` reuses `DOCON`.

Words made by `create` (and `variable`, which is `create` plus one cell) use a separate code field routine, `DOVAR`: `jsr DOVAR`, then the body. `DOVAR` pops the address `jsr` pushed and pushes that address itself, the body's address. The other option, `jsr DOCON` plus a cell holding the body address, was rejected:

- Space: `DOVAR` is 10 bytes of ROM once; the extra cell would cost 2 bytes of the RAM dictionary per created word (break-even at 5 words).
- Speed: 40 cycles including `NEXT`, against 44 (`move.w a0,d7` instead of `move.w (a0),d7`).
- `>body` is xt+4 for every created word, the same offset as a constant's value, and `does>` only has to repoint the 4-byte `jsr` code field.

Costs accepted: two variable mechanisms (ROM system variables on `DOCON`, user variables on `DOVAR`), and a created word's data must follow its header (no indirection to data elsewhere).

System variables (cells, top of RAM, see "Memory map"):

| Address | Variable | Boot value |
|---|---|---|
| `$FFFF00` | `dp` | `$8000` (dictionary start, `$FF8000`) |
| `$FFFF02` | `latest` | header of the last ROM word |
| `$FFFF04` | `state` | 0 (interpreting) |
| `$FFFF06` | `base` | 10 |
| `$FFFF08` | `>in` | 0 |
| `$FFFF0A` | `#tib` | 0 |
| `$FFFF0C` | `csp` (no Forth word) | not set; `:` writes it |

`tib` is a constant: `$F900` (`$FFF900`).

`dp` (dictionary pointer) holds the next free dictionary byte; like the other system variables, the word `dp` pushes the variable's address. `here` is the standard `( -- addr )`, the pointer itself, so `here` and `dp @` give the same value. It is a primitive (push TOS, `move.w var_dp,d7`) rather than the thread `dp @`: the compiler words (`if`, `then`, `begin`, ...) call it constantly, and as a thread it would cost a `DOCOL`, `DOCON`, `@` and `EXIT` per call. The name `dp` follows fig-Forth and F83; Forth 2012 standardises only `here`.

## CPU exceptions

Every CPU fault Forth code can cause prints a message and the low word of the PC, then returns to the prompt like `abort`. The handlers are in `md/interrupts.asm`.

- Bus error, address error → `CPU_AddressError`: `addr error XXXX pc XXXX` (access address, PC). This is a 14-byte frame, with the address low word at `4(sp)` and the PC low word at `12(sp)`.
- Division by zero → `CPU_DivZero`: `divide by 0 pc XXXX`.
- Illegal instruction, CHK, TRAPV, privilege violation, Line-A, Line-F → `CPU_Exception`: `exception pc XXXX`.
- These are 6-byte frames: SR at `(sp)`, PC long at `2(sp)`, low word at `4(sp)`. For divide by zero, CHK and TRAPV the PC is the next instruction; for illegal, privilege and Line-A/F it is the faulting one.
- Only the PC's low word is printed. That is exact for ROM below `$10000`; code in RAM shows as `8xxx`, its 16-bit cell form.
- All three share the tail `CPU_Recover`. It empties the return stack (`sp` = `RS_START`, dropping the frame) and the data stack, sets `sr` to `sr_irq_on`, then `jmp ABORT`. A non-interrupt exception keeps the mask it interrupted, which can be 7 (inside `SerialGetc`'s check, or an interrupt handler). Without the reset, `quit` would wait for a key that never arrives.
- TRACE, TRAP, spurious and the reserved vectors stay on `INT_Null` (`rte`). Nothing sets the trace bit, and a TRAP returns past itself.

Example: `1 0 /mod` prints `divide by 0 pc 0600`, and `$4afc $8000 ! $8000 execute` (the ILLEGAL opcode) prints `exception pc 8000`. Both were tested in BlastEm, as were Line-A, Line-F and an address error. CHK, TRAPV and privilege violation share the path but were not triggered.

## Still open

- **`word`'s buffer is shared with the interpreter.** `word` always returns `WORD_BUF`, and `interpret` parses every following word into that same buffer, so a string from `word` is valid only until the interpreter parses the next word. Typed at the REPL, `32 word [ find .` searches for `find`, not `[`. Inside one word (`create`, `:`, `'`, `postpone`) the name is used before anything else parses, so it works. Forth 2012 allows this (3.3.3.6: later uses of `WORD` may overwrite its region), but it surprises interactive testing. Options:
  - keep it, and document it;
  - give `interpret` and the internal callers (`ParseWord`) a private buffer, leaving `WORD_BUF` to user calls of `word`;
  - add `parse-name` ( -- c-addr u ), which returns the name in place in the TIB, valid until the next line, and have `find` (or a `find-name`) take c-addr u, so names are not copied at all.
- **No dictionary-full check.** Nothing stops `here` growing past `$FFF8FF` into the TIB (`$FFF900`) and the `WORD` buffer. Options: check in `MakeHeader` only (cheap, but `,`, `c,` and `allot` can still overrun), check in every word that advances `here`, or accept the risk.
- **Pictured numeric output** (step 6.7). Forth 2012 defines `<# # #s #>` on an unsigned *double* cell (`ud`, 32 bits here); `u.` is `0 <# #s #> type`. Needs decisions:
  - double or single cells: follow the standard (`#` divides a 32-bit `ud` by `base`, which the 68000's `divu` does only in two steps, 32/16 giving a 16-bit quotient), or a non-standard single-cell version (one `divu`, simpler, but `#s` and `.r` would not match other Forths and doubles (`d.`) would need a second set later);
  - which machine-code primitive does the division (`um/mod` `( ud u -- rem quot )` is the standard one; `#` can be a colon word on top of it);
  - where the hold area lives: the memory map shares `$FFF980` between the `WORD` buffer and the hold area. Digits are built backwards from the end, so they only collide if `word` runs between `<#` and `type`; or give the hold area its own space;
  - whether `.` (a machine-code primitive now, with its `base` check) is rewritten on top of `<# … #>` or stays.
- **Strings** (step 6.8). `."` and `s"` must parse up to `"`: with `word` (which skips leading delimiters and copies into `WORD_BUF`) or a new `parse` `( char "text" -- c-addr u )` returning the text in place in the TIB, the same tool as `parse-name` in the `word` buffer question above. Also: whether `s"` works while interpreting (Forth 2012 allows it with a transient buffer) or is compile-only, and the run-time word `(s")` `( -- c-addr u )` that skips the inline string, as `(.")` does.

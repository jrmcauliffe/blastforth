;==============================================================
; COUNTED LOOPS
;==============================================================
; Run-time primitives of do, ?do, loop and +loop (compiling
; words in forth/compiler.asm). See "Counted loops" in
; docs/forth-design.md. While a loop runs, the return stack
; holds three cells, top first: biased index (index - limit
; + $8000), limit, exit address. (loop) and (+loop) end the
; loop on a signed overflow of the biased index.
;==============================================================

        DEFCODE "(do)", PDO, 0                  ; ( limit start -- ) ( R: -- exit limit biased )
        move.w (a5)+, -(sp)                     ; Push exit address onto return stack
        move.w (a6), -(sp)                      ; Push the limit onto the return stack
        sub.w (a6)+, d7                         ; start - limit
        add.w #$8000, d7                        ; Add $8000 to difference
        move.w d7, -(sp)                        ; Push the biased index onto the return stack
        move.w (a6)+, d7                        ; Clean up stack
        NEXT

        DEFCODE "(?do)", PQDO, 0                ; ( limit start -- ) ( R: -- loop-sys | )
        cmp.w (a6), d7                          ; Compare limit and start
        bne.s PDO                               ; If not equal, proceed to (do)
        addq.l #2, a6                           ; Drop limit
        move.w (a6)+, d7                        ; Drop start
        movea.w (a5), a5                        ; Jump to the exit address after the loop
        NEXT

        DEFCODE "(loop)", PLOOP, 0              ; ( -- ) ( R: loop-sys -- | loop-sys )
        addq.w #1, (sp)                         ; Increment the loop counter
        bvs.s +                                 ; Branch if overflow set
        movea.w (a5), a5                        ; Back to start of loop
        NEXT
+       addq.l #6, sp                           ; Discard top 3 items from return stack
        addq.l #2, a5                           ; Skip the dest cell: continue after the loop
        NEXT

        DEFCODE "(+loop)", PPLUSLOOP, 0         ; ( n -- ) ( R: loop-sys -- | loop-sys )
        move.w d7, d0                           ; Save a copy of loop increment
        move.w (a6)+, d7                        ; Refill TOS
        add.w d0, (sp)                          ; Add n to the biased index
        bvs.s +                                 ; Branch if overflow set
        movea.w (a5), a5                        ; Back to start of loop
        NEXT
+       addq.l #6, sp                           ; Discard top 3 items from return stack
        addq.l #2, a5                           ; Skip the dest cell: continue after the loop
        NEXT

        DEFCODE "i", I, 0                       ; ( -- n ) ( R: loop-sys -- loop-sys )
        move.w d7, -(a6)                        ; Make space at TOS for value
        move.w 2(sp), d7                        ; Move limit to TOS
        add.w (sp), d7                          ; Add the biased index
        sub.w #$8000, d7                        ; Remove the bias, TOS = index
        NEXT

        DEFCODE "j", J, 0                       ; ( -- n ) ( R: loop-sys2 -- loop-sys2 )
        move.w d7, -(a6)                        ; Make space at TOS for value
        move.w 8(sp), d7                        ; Move outer limit to TOS
        add.w 6(sp), d7                         ; Add the outer biased index
        sub.w #$8000, d7                        ; Remove the bias, TOS = index
        NEXT

        DEFCODE "unloop", UNLOOP, 0             ; ( -- ) ( R: loop-sys -- )
        addq.l #6, sp                           ; Discard top 3 items from return stack
        NEXT

        DEFCODE "leave", LEAVE, 0               ; ( -- ) ( R: loop-sys -- )
        movea.w 4(sp), a5                       ; IP = exit address
        addq.l #6, sp                           ; Discard top 3 items from return stack
        NEXT

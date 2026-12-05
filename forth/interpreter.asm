;==============================================================
; OUTER INTERPRETER
;==============================================================
; abort, interpret and quit. See "Outer interpreter" in
; docs/forth-design.md.
;==============================================================

; abort: Empty data stack and return to interpreting (rollback if compiling), then call quit
        DEFCODE "abort", ABORT, 0               ; ( i*x -- )
        movea.l #DS_START, a6                   ; Empty data stack
        clr.w var_state                         ; Back to interpret mode
        movea.w var_latest, a0                  ; a0 = newest header
        move.b 2(a0), d0                        ; d0 = flags+len byte
        andi.b #f_hidden, d0                    ; Check if we were compiling via hidden
        beq.s +                                 ; No: nothing to roll back
        move.w a0, var_dp                       ; here, back to original header
        move.w (a0), var_latest                 ; latest is link back to previous word
+       jmp QUIT                                ; Enter quit. no NEXT required

        DEFWORD "interpret", INTERPRET, 0       ; ( i*x -- j*x ) run each word in the TIB
-       dc.w LIT, $20, WORD                     ; ( c-addr ) next word
        dc.w DUP, CFETCH, ZBRANCH, +++          ; Length 0: end of line
        dc.w FIND, QDUP, ZBRANCH, ++            ; ( xt f | c-addr ) not found: try a number
        dc.w ZEROLESS, STATE, FETCH, AND        ; ( xt compile? ) normal word and compiling
        dc.w ZBRANCH, +                         ; No: execute it
        dc.w COMMA, BRANCH, -                   ; Yes: compile its xt, next word
+       dc.w EXECUTE, BRANCH, -                 ; Execute it (immediate, or interpreting)
+       dc.w NUMBER, ZBRANCH, InterpretUnknown  ; ( n | c-addr ) not a number: unknown
        dc.w STATE, FETCH, ZBRANCH, -           ; Interpreting: leave n, next word
        dc.w LITERAL                            ; Compiling: append lit n
        dc.w BRANCH, -                          ; Next word
+       dc.w DROP, EXIT                         ; Drop the empty c-addr; line done
; Unknown word: ( c-addr -- ), never returns. Also the not-found exit of ' and postpone.
InterpretUnknown:
        dc.w COUNT, TYPE                        ; Print the unknown word
        dc.w LIT, ' ', EMIT, LIT, '?', EMIT     ; then " ?"
        dc.w ABORT                              ; Empty the stacks, back to quit

        DEFWORD "quit", QUIT, 0                 ; ( -- ) ( R: i*x -- ) outer loop, never returns
        dc.w RPZEROSTORE                        ; Empty the return stack
        dc.w LIT, 13, EMIT, LIT, 10, EMIT       ; CR LF: end the previous line (after an abort)
-       dc.w TIB, LIT, 128, ACCEPT, NTIB, STORE ; Read a line; #tib = its length
        dc.w LIT, 0, TOIN, STORE                ; Parse from the start
        dc.w INTERPRET                          ; Run it
        dc.w DEPTH, ZEROLESS, ZBRANCH, +        ; Stack underflow?
        DOTSTR " stack?"                        ; Yes: complain...
        dc.w ABORT                              ; ...and start again
+       DOTSTR " ok"                            ; No: prompt
        dc.w LIT, 13, EMIT, LIT, 10, EMIT       ; CR LF
        dc.w BRANCH, -                          ; Next line

;==============================================================
; COMPILER
;==============================================================
; Compile state: [, ], :, ; and immediate. state (var_state)
; is 0 while interpreting and -1 (true) while compiling.
; Then the words that compile other words: ', literal, ['],
; compile, and postpone. An xt is one cell (16-bit direct
; threading), so compiling a word is storing its xt with ,.
; ' and postpone share interpret's unknown-word exit,
; InterpretUnknown (forth/interpreter.asm).
;==============================================================

        DEFCODE "[", LBRACKET, f_immediate      ; ( -- )
        clr.w var_state                         ; state = 0: interpreting
        NEXT

        DEFCODE "]", RBRACKET, 0                ; ( -- )
        move.w #-1, var_state                   ; state = -1 (true): compiling
        NEXT

        DEFCODE ":", COLON, 0                   ; ( -- )
        lea DOCOL, a2                           ; Code field: jsr DOCOL
        moveq #f_hidden, d3                     ; Set hidden flag initially
        bsr MakeHeader                          ; Create the header
        move.w #-1, var_state                   ; Set state to compiling (True)
        NEXT

        DEFCODE ";", SEMICOLON, f_immediate     ; ( -- )
        movea.w var_dp, a1                      ; a1 = here
        move.w #EXIT, (a1)+                     ; Compile exit to the thread's last cell
        move.w a1, var_dp                       ; Set here to next cell
        movea.w var_latest, a0                  ; Load header of word currently being defined
        andi.b #~f_hidden, 2(a0)                ; Clear only f_hidden ($BF mask): word becomes findable
        clr.w var_state                         ; Set state back to interpreting (False)
        NEXT

        DEFCODE "immediate", IMMEDIATE, 0       ; ( -- )
        movea.w var_latest, a0                  ; Load header of word just defined
        ori.b #f_immediate, 2(a0)               ; Set immediate flag
        NEXT

        DEFWORD "'", TICK, 0                    ; ( "name" -- xt ) unknown: name ? and abort
        dc.w LIT, $20, WORD                     ; ( c-addr ) parse the next word
        dc.w FIND, ZBRANCH, InterpretUnknown    ; ( xt | c-addr ) not found: name ? and abort
        dc.w EXIT                               ; Found: leave xt

        DEFWORD "literal", LITERAL, f_immediate ; ( x -- ) compile lit x; at run time ( -- x )
        dc.w LIT, LIT, COMMA, COMMA             ; Append lit's xt, then x
        dc.w EXIT

        DEFWORD "[']", BRACKETTICK, f_immediate ; ( "name" -- ) compile lit xt; at run time ( -- xt )
        dc.w TICK, LITERAL                      ; Look up the next word, compile its xt as a literal
        dc.w EXIT

        DEFCODE "compile,", COMPILECOMMA, 0     ; ( xt -- ) append xt to the current definition
        jmp COMMA                               ; An xt is one cell: same as ,

        DEFWORD "postpone", POSTPONE, f_immediate ; ( "name" -- ) unknown: name ? and abort
        dc.w LIT, $20, WORD, FIND               ; ( xt 1 | xt -1 | c-addr 0 ) parse and look up
        dc.w QDUP, ZBRANCH, InterpretUnknown    ; ( xt f | c-addr ) not found: name ? and abort
        dc.w ZEROLESS, ZBRANCH, +               ; ( xt ) immediate (f = 1): compile it as is
        dc.w LITERAL                            ; Normal: compile lit xt,
        dc.w LIT, COMPILECOMMA, COMPILECOMMA    ; then compile, (appends xt when this runs)
        dc.w EXIT
+       dc.w COMPILECOMMA, EXIT                 ; Immediate: compile its xt, so it runs later

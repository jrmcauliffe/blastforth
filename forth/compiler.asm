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
; Checks: compile-only words start with ?comp; : saves the
; data stack pointer in var_csp and ; compares it, catching an
; unresolved or extra control structure item.
; Control structures: if else then, begin until again while
; repeat, and the counted loop words do ?do loop +loop, which
; compile the run-time primitives in forth/loops.asm.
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
        move.w a6, var_csp                      ; Save data stack pointer (low word) for ;'s depth check
        move.w #-1, var_state                   ; Set state to compiling (True)
        NEXT

        DEFCODE "?comp", QCOMP, 0               ; ( -- ) not compiling: " compile only" and abort
        tst.w var_state                         ; state = 0: interpreting?
        beq.s QCompFail                         ; Yes: complain and abort
        NEXT

QCompFail:
        lea QCompFailMsg, a1                    ; " compile only"
        jsr SerialPutString                     ; In: a1 = zero-terminated string. Uses d0
        jmp ABORT

QCompFailMsg:
        dc.b " compile only", 0                 ; Zero-terminated for SerialPutString
        align 2                                 ; Keep the next header even

        DEFCODE ";", SEMICOLON, f_immediate     ; ( -- ) checks state and depth, then ends the definition
        tst.w var_state                         ; state = 0: interpreting?
        beq.s QCompFail                         ; Yes: " compile only" and abort
        move.w a6, d0                           ; d0 = data stack pointer (low word)
        cmp.w var_csp, d0                       ; Same depth as at :?
        bne.s SemicolonUnbalanced               ; No: an orig/dest left over or one too many consumed
        movea.w var_dp, a1                      ; a1 = here
        move.w #EXIT, (a1)+                     ; Compile exit to the thread's last cell
        move.w a1, var_dp                       ; Set here to next cell
        movea.w var_latest, a0                  ; Load header of word currently being defined
        andi.b #~f_hidden, 2(a0)                ; Clear only f_hidden ($BF mask): word becomes findable
        clr.w var_state                         ; Set state back to interpreting (False)
        NEXT

SemicolonUnbalanced:
        lea SemicolonUnbalancedMsg, a1          ; " unbalanced?"
        jsr SerialPutString                     ; In: a1 = zero-terminated string. Uses d0
        jmp ABORT                               ; f_hidden still set: abort removes the definition

SemicolonUnbalancedMsg:
        dc.b " unbalanced?", 0                  ; Zero-terminated for SerialPutString
        align 2                                 ; Keep the next header even

        DEFCODE "immediate", IMMEDIATE, 0       ; ( -- )
        movea.w var_latest, a0                  ; Load header of word just defined
        ori.b #f_immediate, 2(a0)               ; Set immediate flag
        NEXT

        DEFWORD "'", TICK, 0                    ; ( "name" -- xt ) unknown: name ? and abort
        dc.w LIT, $20, WORD                     ; ( c-addr ) parse the next word
        dc.w FIND, ZBRANCH, InterpretUnknown    ; ( xt | c-addr ) not found: name ? and abort
        dc.w EXIT                               ; Found: leave xt

        DEFWORD "literal", LITERAL, f_immediate ; ( x -- ) compile lit x; at run time ( -- x )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, LIT, COMMA, COMMA             ; Append lit's xt, then x
        dc.w EXIT

        DEFWORD "[']", BRACKETTICK, f_immediate ; ( "name" -- ) compile lit xt; at run time ( -- xt )
        dc.w QCOMP                              ; Compile only, checked before ' consumes the name
        dc.w TICK, LITERAL                      ; Look up the next word, compile its xt as a literal
        dc.w EXIT

        DEFCODE "compile,", COMPILECOMMA, 0     ; ( xt -- ) append xt to the current definition
        jmp COMMA                               ; An xt is one cell: same as ,

        DEFWORD "postpone", POSTPONE, f_immediate ; ( "name" -- ) unknown: name ? and abort
        dc.w QCOMP                              ; Compile only
        dc.w LIT, $20, WORD, FIND               ; ( xt 1 | xt -1 | c-addr 0 ) parse and look up
        dc.w QDUP, ZBRANCH, InterpretUnknown    ; ( xt f | c-addr ) not found: name ? and abort
        dc.w ZEROLESS, ZBRANCH, +               ; ( xt ) immediate (f = 1): compile it as is
        dc.w LITERAL                            ; Normal: compile lit xt,
        dc.w LIT, COMPILECOMMA, COMPILECOMMA    ; then compile, (appends xt when this runs)
        dc.w EXIT
+       dc.w COMPILECOMMA, EXIT                 ; Immediate: compile its xt, so it runs later

        DEFWORD "if", IF, f_immediate           ; ( C: -- orig ) ( x -- )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, ZBRANCH, COMMA                ; Append 0branch xt
        dc.w HERE                               ; Push HERE onto the stack for then to grab
        dc.w LIT, $0, COMMA                     ; Create an empty space for then to fill
        dc.w EXIT

        DEFWORD "then", THEN, f_immediate       ; ( C: orig -- ) ( -- )
        dc.w QCOMP                              ; Compile only
        dc.w HERE, SWAP, STORE                  ; Store here into the orig cell
        dc.w EXIT

        DEFWORD "else", ELSE, f_immediate       ; ( C: orig1 -- orig2 ) ( -- )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, BRANCH, COMMA                 ; Append branch xt
        dc.w HERE                               ; Push HERE onto the stack for then to grab
        dc.w LIT, $0, COMMA                     ; Create an empty space for then to fill
        dc.w SWAP                               ; Bring if's orig to the top
        dc.w HERE, SWAP, STORE                  ; Store here into the orig cell
        dc.w EXIT

        DEFWORD "begin", BEGIN, f_immediate     ; ( C: -- dest ) ( -- )
        dc.w QCOMP                              ; Compile only
        dc.w HERE                               ; Push HERE onto stack for until to grab
        dc.w EXIT

        DEFWORD "until", UNTIL, f_immediate     ; ( C: dest -- ) ( x -- )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, ZBRANCH, COMMA                ; 0branch appended
        dc.w COMMA                              ; Get target from stack and append
        dc.w EXIT

        DEFWORD "again", AGAIN, f_immediate     ; ( C: dest -- ) ( -- )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, BRANCH, COMMA                 ; branch appended
        dc.w COMMA                              ; Get target from stack and append
        dc.w EXIT

        DEFWORD "while", WHILE, f_immediate     ; ( C: dest -- orig dest ) ( x -- )
        dc.w IF, SWAP                           ; QCOMP called by IF
        dc.w EXIT

        DEFWORD "repeat", REPEAT, f_immediate   ; ( C: orig dest -- ) ( -- )
        dc.w AGAIN, THEN                        ; QCOMP called by AGAIN
        dc.w EXIT

        DEFWORD "do", DO, f_immediate           ; ( C: -- orig dest ) ( limit start -- )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, PDO, COMMA                    ; Append (do) xt
        dc.w HERE                               ; Orig: exit cell for loop to fill
        dc.w LIT, $0, COMMA                     ; Create an empty space for loop to fill
        dc.w HERE                               ; Dest: start of the loop body
        dc.w EXIT

        DEFWORD "?do", QDO, f_immediate         ; ( C: -- orig dest ) ( limit start -- )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, PQDO, COMMA                   ; Append (?do) xt
        dc.w HERE                               ; Orig: exit cell for loop to fill
        dc.w LIT, $0, COMMA                     ; Create an empty space for loop to fill
        dc.w HERE                               ; Dest: start of the loop body
        dc.w EXIT

        DEFWORD "loop", LOOP, f_immediate       ; ( C: orig dest -- ) ( -- )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, PLOOP, COMMA                  ; Append (loop) xt
        dc.w COMMA                              ; Append dest as (loop)'s target
        dc.w THEN                               ; Exit cell filled with here
        dc.w EXIT

        DEFWORD "+loop", PLUSLOOP, f_immediate  ; ( C: orig dest -- ) ( n -- )
        dc.w QCOMP                              ; Compile only
        dc.w LIT, PPLUSLOOP, COMMA              ; Append (loop) xt
        dc.w COMMA                              ; Append dest as (loop)'s target
        dc.w THEN                               ; Exit cell filled with here
        dc.w EXIT

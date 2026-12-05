;==============================================================
; COMPILER
;==============================================================
; Compile state: [, ], :, ; and immediate. state (var_state)
; is 0 while interpreting and -1 (true) while compiling.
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

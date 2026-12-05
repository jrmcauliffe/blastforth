;==============================================================
; DICTIONARY
;==============================================================
; Dictionary search, headers and data space.
;==============================================================

; Find: Find a word in the dictionary from its counted string
; a0 = c-addr
; a1 = Current word pointer
; d0 = Count of string to find
; d1 = Index tmp var
; d2 = scratch
        DEFCODE "find", FIND, 0         ; ( c-addr -- c-addr 0 | xt 1 | xt -1 )
        movea.w d7, a0                  ; move c-addr into address register
        moveq #0, d0                    ; clear count register
        move.b (a0), d0                 ; store string count byte in d0
        movea.w var_latest, a1          ; Move latest to current word register
-       move.b 2(a1), d2                ; Get flag/length byte from current word
        andi.b #f_hidden|$1F, d2        ; Take only hidden bit and length
        cmp.b d0, d2                    ; If hidden or not same len, this will not be equal
        bne.s ++                        ; Go to get next word
        move.w d0, d1                   ; Setup index counter
        subq.w #1, d1                   ; dbra stops at -1
-       move.b 3(a1, d1.w), d2          ; nth char of name (working backwards with index)
        cmp.b 1(a0, d1.w), d2           ; compare with same char of counted string
        bne.s ++                        ; Not equal, skip to next word
        dbra d1, -                      ; keep comparing bytes
        move.w a1, d1                   ; Found, Header address (low word)
        add.w d0, d1                    ; + name length
        addq.w #4, d1                   ; + 3 for link and flags/len, + 1 to round up
        andi.w #$FFFE, d1               ; Clear bit 0: even code field address = xt
        move.w d1, -(a6)                ; Push xt under TOS
        moveq #-1, d7                   ; Assume normal: -1
        tst.b 2(a1)                     ; Immediate? (bit 7 = sign of the flags+len byte)
        bpl.s +                         ; No: keep -1
        moveq #1, d7                    ; Yes: 1
+       NEXT
+       move.w (a1), d2                 ; Load pointer to next word
        bne.s +                         ; Skip ahead if not zero
        move.w d7, -(a6)                ; push counted string under TOS
        moveq #0, d7                    ; Set TOS (d7) to 0
        NEXT                            ; Leave
+       movea.w d2, a1                  ; Refill current word pointer
        bra.s --                        ; Jump to next

; create: build a header for a new word in the RAM dictionary.
; Run time of the new word: jsr DOVAR pushes its body address.
; Layout written at here (same as the HEADER macro):
;   link       dc.w  old latest
;   flags+len  dc.b  0 | length          (create leaves it visible)
;   name       length bytes, as typed (find is exact-match)
;   pad        0-1 byte, so the code field is even
;   code field $4EB8, DOVAR              (jsr abs.w DOVAR, 4 bytes)
;   body       starts at xt+4 = new here
; Registers:
;   a0 = read pointer into the counted string
;   a1 = write pointer, starts at here
;   d0 = name length, then scratch
;   d1 = address of the new header (becomes latest)
MakeHeader:
        ; 1. Get the name
        move.w d7, -(a6)                ; Save the caller's TOS (restored in step 8)
        moveq #$20, d7                  ; Make space delimiter
        bsr ParseWord                   ; d7 = WORD_BUF, a counted string
        movea.w d7, a0                  ; Sign extended word buffer from TOS
        moveq #0, d0                    ; Zero out d0
        move.b (a0), d0                 ; Length byte of counted string
        beq.s CreateFail                ; 0 length string?
        cmpi.w #31, d0                  ; > 31?
        bhi.s CreateFail                ; Too large
        ; 2. Align here
        move.w var_dp, d1               ; Move here to d1
        addq.w #1, d1                   ; + 1 to round up
        andi.w #$FFFE, d1               ; Clear bit 0: even header to align
        movea.w d1, a1                  ; a1 = writepointer
        ; 3. Link cell
        move.w var_latest, (a1)+        ; Link to previous newest header
        ; 4. Flags+len byte and name
        or.b d3, (a0)                   ; Add flags to length byte (in WORD_BUF)
-       move.b (a0)+, (a1)+             ; copy length and string into header
        dbra d0, -                      ; continue for entire length
        ; 5. Align the code field
        move.w a1, d0                   ; Copy current pointer
        addq.w #1, d0                   ; + 1 to round up
        andi.w #$FFFE, d0               ; Clear bit 0: even code field to align
        movea.w d0, a1                  ; Copy and sign extend back to a1
        ; 6. Code field
        move.w #op_jsr_absw,  (a1)+     ; jsr abs.w opcode
        move.w a2, (a1)+                ; jsr target: (a2, DOVAR or DOCOL)
        ; 7. Update the system variables
        move.w a1, var_dp               ; dp = a1 (first body byte = xt+4)
        move.w d1, var_latest           ; var_latest = d1
        ; 8. Restore caller's TOS
        move.w (a6)+, d7                ; Refill TOS
        rts


        DEFCODE "create", CREATE, 0     ; ( -- )
        lea DOVAR, a2                   ; Save DOVAR address for MakeHeader subroutine
        moveq #0, d3                    ; No flags: visible at once
        bsr MakeHeader
        NEXT

CreateFail:
        lea CreateFailMsg, a1           ; " name?"
        jsr SerialPutString             ; In: a1 = zero-terminated string. Uses d0
        jmp ABORT

CreateFailMsg:
        dc.b " name?", 0                ; Zero-terminated for SerialPutString
        align 2                         ; Keep whatever follows even

        DEFCODE "here", HERE, 0         ; ( -- addr ) next free dictionary byte
        move.w d7, -(a6)                ; Push down TOS
        move.w var_dp, d7               ; Put dictionary pointer on TOS
        NEXT

        DEFCODE ",", COMMA, 0           ; ( x -- )
        movea.w var_dp, a1              ; Move here to a1
        move.w d7, (a1)+                ; TOS to here
        move.w a1, var_dp               ; update here
        move.w (a6)+, d7                ; Refill TOS
        NEXT

        DEFCODE "c,", CCOMMA, 0         ; ( char -- )
        movea.w var_dp, a1              ; Move here to a1
        move.b d7, (a1)+                ; TOS to here
        move.w a1, var_dp               ; update here
        move.w (a6)+, d7                ; Refill TOS
        NEXT

        DEFCODE "align", ALIGN, 0       ; ( -- )
        addq.w #1, var_dp               ; +1 to round up
        andi.w #$FFFE, var_dp           ; Clear bit 0: align here
        NEXT

        DEFCODE "aligned", ALIGNED, 0   ; ( addr -- a-addr )
        addq.w #1, d7                   ; + 1 to round up
        andi.w #$FFFE, d7               ; Clear bit 0: even
        NEXT

        DEFCODE "allot", ALLOT, 0       ; ( n -- )
        add.w d7, var_dp                ; Advance here by n
        move.w (a6)+, d7                ; Refill TOS
        NEXT

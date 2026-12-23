; ============================================================================
; max_search.asm - 配列の最大値探索 (8要素)
; 入力: mem[0x100 .. 0x107]
; 出力: mem[0x200] = 0x0000005A (90)
;   c0 = ptr (0x100..)
;   c1 = end_ptr (0x108)
;   c2 = max
;   c3 = val
;   c4 = diff (val - max)
;   c5 = 31 (符号ビットシフト量)
;   c6 = sign (0 or 1)
;   c7 = 0 (ゼロ比較用)
; ============================================================================

    LDI c0, 0x100
    LDI c1, 0x108
    LDI c2, 0
    LDI c5, 31
    LDI c7, 0

loop:
    LD_IND c3, [c0]     ; c3 = mem[ptr]
    SUB    c4, c3, c2   ; c4 = val - max
    RSHIFT c6, c4, c5   ; c6 = (val < max) ? 1 : 0
    IFEQ   c6, c7, upd  ; sign == 0 なら val >= max なので更新
    JMP    next_p

upd:
    MOV    c2, c3       ; max = val

next_p:
    INC    c0           ; ptr++
    IFEQ   c0, c1, done ; ptr == 0x108 なら終了
    JMP    loop

done:
    ST_ABS c2, [0x200]
    HLT

.org 0x100
    .word 12
    .word 45
    .word 7
    .word 90            ; 0x0000005A (最大値)
    .word 23
    .word 88
    .word 3
    .word 51

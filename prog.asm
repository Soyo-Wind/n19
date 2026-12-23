; ============================================================================
; fizzbuzz.asm - n19_processor 用 FizzBuzz (1〜15)
; 出力先: mem[0x200 .. 0x20E]
;   Fizz     (3の倍数)  = 0x0000F122
;   Buzz     (5の倍数)  = 0x0000B022
;   FizzBuzz (15の倍数) = 0xF122B022
;   その他              = i (1..15)
; ============================================================================

loop:
    ; --- 1. 15の倍数チェック: if (V_I % 15 == 0) goto label_fb ---
    LITERAL 15
    PUSH
    LITERAL V_I
    SWAP
    READMA              ; ra = V_I
    SWAP                ; rb = V_I
    POP                 ; ra = 15
    SWAP                ; ra = V_I, rb = 15
    MOD                 ; ra = V_I % 15
    PUSH
    LITERAL label_fb
    SWAP                ; rb = label_fb
    POP                 ; ra = rem
    IF0

    ; --- 2. 3の倍数チェック: if (V_I % 3 == 0) goto label_f ---
    LITERAL 3
    PUSH
    LITERAL V_I
    SWAP
    READMA
    SWAP
    POP
    SWAP
    MOD
    PUSH
    LITERAL label_f
    SWAP
    POP
    IF0

    ; --- 3. 5の倍数チェック: if (V_I % 5 == 0) goto label_b ---
    LITERAL 5
    PUSH
    LITERAL V_I
    SWAP
    READMA
    SWAP
    POP
    SWAP
    MOD
    PUSH
    LITERAL label_b
    SWAP
    POP
    IF0

    ; --- 4. その他: mem[V_OUT] = V_I ---
    LITERAL V_I
    SWAP
    READMA              ; ra = V_I
    PUSH
    LITERAL V_OUT
    SWAP
    READMA              ; ra = V_OUT
    SWAP                ; rb = V_OUT
    POP                 ; ra = V_I
    SETMEM

    LITERAL next_i
    JMP

label_fb:
    LITERAL 0xF122B022
    PUSH
    LITERAL V_OUT
    SWAP
    READMA
    SWAP
    POP
    SETMEM
    LITERAL next_i
    JMP

label_f:
    LITERAL 0x0000F122
    PUSH
    LITERAL V_OUT
    SWAP
    READMA
    SWAP
    POP
    SETMEM
    LITERAL next_i
    JMP

label_b:
    LITERAL 0x0000B022
    PUSH
    LITERAL V_OUT
    SWAP
    READMA
    SWAP
    POP
    SETMEM

next_i:
    ; --- V_I = V_I + 1 ---
    LITERAL V_I
    SWAP
    READMA              ; ra = V_I
    PUSH
    ONE                 ; ra = 1
    SWAP                ; rb = 1
    POP                 ; ra = V_I
    ADD                 ; ra = V_I + 1
    PUSH
    LITERAL V_I
    SWAP                ; rb = &V_I
    POP                 ; ra = V_I + 1
    SETMEM

    ; --- V_OUT = V_OUT + 1 ---
    LITERAL V_OUT
    SWAP
    READMA              ; ra = V_OUT
    PUSH
    ONE
    SWAP
    POP
    ADD
    PUSH
    LITERAL V_OUT
    SWAP
    POP
    SETMEM

    ; --- if (V_I == 16) goto done ---
    LITERAL V_I
    SWAP
    READMA
    PUSH
    LITERAL 16
    SWAP
    POP
    SUB                 ; ra = V_I - 16
    PUSH
    LITERAL done
    SWAP
    POP
    IF0

    LITERAL loop
    JMP

done:
    HLT

; ============================================================================
; 変数領域 (0x110番地〜)
; ============================================================================
.org 0x110
V_I:    .word 1
V_OUT:  .word 0x200

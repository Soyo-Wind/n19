; ============================================================================
; fizzbuzz.asm - n19_processor (HLT=29, SWAP=30, INC=31, LITERAL対応)
; 出力先: mem[0x200 .. 0x20E]
;   Fizz     (3の倍数)  = 0x0000F122
;   Buzz     (5の倍数)  = 0x0000B022
;   FizzBuzz (15の倍数) = 0xF122B022
;   その他              = i (1..15)
; ============================================================================

loop:
    ; --- 1. mod 15 check: if (V_I % 15 == 0) goto label_fb ---
    LITERAL 0x110       ; V_I のアドレス
    SWAP
    READMA              ; ra = V_I
    PUSH                ; stack: [V_I]
    LITERAL 15
    SWAP                ; rb = 15
    POP                 ; ra = V_I
    MOD                 ; ra = V_I % 15
    PUSH                ; stack: [rem]
    LITERAL label_fb
    SWAP                ; rb = label_fb
    POP                 ; ra = rem
    IF0

    ; --- 2. mod 3 check: if (V_I % 3 == 0) goto label_f ---
    LITERAL 0x110
    SWAP
    READMA              ; ra = V_I
    PUSH
    LITERAL 3
    SWAP                ; rb = 3
    POP                 ; ra = V_I
    MOD                 ; ra = V_I % 3
    PUSH
    LITERAL label_f
    SWAP                ; rb = label_f
    POP                 ; ra = rem
    IF0

    ; --- 3. mod 5 check: if (V_I % 5 == 0) goto label_b ---
    LITERAL 0x110
    SWAP
    READMA              ; ra = V_I
    PUSH
    LITERAL 5
    SWAP                ; rb = 5
    POP                 ; ra = V_I
    MOD                 ; ra = V_I % 5
    PUSH
    LITERAL label_b
    SWAP                ; rb = label_b
    POP                 ; ra = rem
    IF0

    ; --- 4. else: mem[V_OUT] = V_I ---
    LITERAL 0x110
    SWAP
    READMA              ; ra = V_I
    PUSH
    LITERAL 0x111       ; V_OUT のアドレス
    SWAP
    READMA              ; ra = V_OUT
    SWAP                ; rb = V_OUT
    POP                 ; ra = V_I
    SETMEM

    LITERAL next_i
    JMP

; ============================================================================
; FizzBuzz / Fizz / Buzz 出力ラベル
; ============================================================================
label_fb:
    LITERAL 0xF122B022
    PUSH                ; 書き込む値を退避
    LITERAL 0x111
    SWAP
    READMA              ; ra = V_OUT
    SWAP                ; rb = V_OUT
    POP                 ; ra = 0xF122B022
    SETMEM
    LITERAL next_i
    JMP

label_f:
    LITERAL 0x0000F122
    PUSH
    LITERAL 0x111
    SWAP
    READMA              ; ra = V_OUT
    SWAP                ; rb = V_OUT
    POP                 ; ra = 0x0000F122
    SETMEM
    LITERAL next_i
    JMP

label_b:
    LITERAL 0x0000B022
    PUSH
    LITERAL 0x111
    SWAP
    READMA              ; ra = V_OUT
    SWAP                ; rb = V_OUT
    POP                 ; ra = 0x0000B022
    SETMEM
    ; そのまま next_i へフォールスルー
; ============================================================================
; ループ更新 
; ============================================================================
next_i:
    ; --- V_I = V_I + 1 ---
    LITERAL 0x110
    SWAP
    READMA              ; ra = V_I
    INC                 ; ra = V_I + 1
    PUSH
    LITERAL 0x110
    SWAP                ; rb = 0x110
    POP                 ; ra = V_I + 1
    SETMEM

    ; --- V_OUT = V_OUT + 1 ---
    LITERAL 0x111
    SWAP
    READMA              ; ra = V_OUT
    INC                 ; ra = V_OUT + 1
    PUSH
    LITERAL 0x111
    SWAP                ; rb = 0x111
    POP                 ; ra = V_OUT + 1
    SETMEM

    ; --- if (V_I == 16) goto done ---
    LITERAL 0x110
    SWAP
    READMA              ; ra = V_I
    PUSH
    LITERAL 16
    SWAP                ; rb = 16
    POP                 ; ra = V_I
    SUB                 ; ra = V_I - 16
    PUSH
    LITERAL done
    SWAP                ; rb = done
    POP                 ; ra = V_I - 16
    IF0

    LITERAL loop
    JMP

done:
    HLT

; ============================================================================
; 変数領域 (0x110番地〜)
; ============================================================================
.org 0x110
V_I:        .word 1
V_OUT:      .word 0x200

; ============================================================================
; fizzbuzz.asm - n19_processor (HLT=29, SWAP=30, ONE=31) 用 FizzBuzz (1〜15)
; 出力先: mem[0x200 .. 0x20E]
;   Fizz     (3の倍数)  = 0x0000F122
;   Buzz     (5の倍数)  = 0x0000B022
;   FizzBuzz (15の倍数) = 0xF122B022
;   その他              = i (1..15)
; ============================================================================

loop:
    ; --- 1. 15の倍数チェック: if (V_I % 15 == 0) goto label_fb ---
    ; C_15 (0x102) -> stack
    NOT
    READMB              ; rb = 0x100
    ONE                 ; ra = 1
    SWAP                ; ra = 0x100, rb = 1
    ADD                 ; 0x101
    ADD                 ; 0x102 (C_15)
    SWAP
    READMA              ; ra = 15
    PUSH

    ; V_I (0x110) -> ra
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP
    READMA              ; ra = V_I
    SWAP                ; rb = V_I
    POP                 ; ra = 15
    SWAP                ; ra = V_I, rb = 15
    MOD                 ; ra = V_I % 15
    PUSH

    ; P_FB (0x10B) -> rb
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109
    ADD                 ; 0x10A
    ADD                 ; 0x10B (P_FB)
    SWAP
    READMA              ; ra = label_fb
    SWAP                ; rb = label_fb
    POP                 ; ra = rem
    IF0

    ; --- 2. 3の倍数チェック: if (V_I % 3 == 0) goto label_f ---
    NOT
    READMB              ; rb = 0x100 (C_3)
    READMA              ; ra = 3 (ADD不要！)
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107 (P_VI)
    SWAP
    READMA
    SWAP
    READMA              ; ra = V_I
    SWAP
    POP                 ; ra = 3
    SWAP
    MOD
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109
    ADD                 ; 0x10A
    ADD                 ; 0x10B
    ADD                 ; 0x10C (P_F)
    SWAP
    READMA
    SWAP
    POP
    IF0

    ; --- 3. 5の倍数チェック: if (V_I % 5 == 0) goto label_b ---
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101 (C_5)
    SWAP
    READMA              ; ra = 5
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107 (P_VI)
    SWAP
    READMA
    SWAP
    READMA              ; ra = V_I
    SWAP
    POP                 ; ra = 5
    SWAP
    MOD
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109
    ADD                 ; 0x10A
    ADD                 ; 0x10B
    ADD                 ; 0x10C
    ADD                 ; 0x10D (P_B)
    SWAP
    READMA
    SWAP
    POP
    IF0

    ; --- 4. その他: mem[V_OUT] = V_I ---
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107 (P_VI)
    SWAP
    READMA
    SWAP
    READMA              ; ra = V_I
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VOUT)
    SWAP
    READMA
    SWAP
    READMA              ; ra = V_OUT
    SWAP                ; rb = V_OUT
    POP                 ; ra = V_I
    SETMEM

    ; jmp next_i
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109
    ADD                 ; 0x10A (P_NEXT)
    SWAP
    READMA
    JMP

; ============================================================================
; FizzBuzz / Fizz / Buzz 出力ラベル
; ============================================================================
label_fb:
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106 (C_FB)
    SWAP
    READMA              ; ra = 0xF122B022
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VOUT)
    SWAP
    READMA
    SWAP
    READMA
    SWAP
    POP
    SETMEM

    ; jmp next_i
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109
    ADD                 ; 0x10A (P_NEXT)
    SWAP
    READMA
    JMP

label_f:
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104 (C_FIZZ)
    SWAP
    READMA              ; ra = 0x0000F122
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VOUT)
    SWAP
    READMA
    SWAP
    READMA
    SWAP
    POP
    SETMEM

    ; jmp next_i
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109
    ADD                 ; 0x10A (P_NEXT)
    SWAP
    READMA
    JMP

label_b:
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105 (C_BUZZ)
    SWAP
    READMA              ; ra = 0x0000B022
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VOUT)
    SWAP
    READMA
    SWAP
    READMA
    SWAP
    POP
    SETMEM

; ============================================================================
; ループ更新 (label_b からはフォールスルー)
; ============================================================================
next_i:
    ; --- V_I = V_I + 1 ---
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP
    READMA              ; ra = V_I
    PUSH

    ONE                 ; ra = 1 (メモリアクセスゼロ！)
    SWAP                ; rb = 1
    POP                 ; ra = V_I
    ADD                 ; ra = V_I + 1
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP
    POP                 ; ra = V_I + 1
    SETMEM

    ; --- V_OUT = V_OUT + 1 ---
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VOUT)
    SWAP
    READMA              ; ra = 0x111
    SWAP
    READMA              ; ra = V_OUT
    PUSH

    ONE                 ; ra = 1
    SWAP                ; rb = 1
    POP                 ; ra = V_OUT
    ADD                 ; ra = V_OUT + 1
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VOUT)
    SWAP
    READMA              ; ra = 0x111
    SWAP
    POP                 ; ra = V_OUT + 1
    SETMEM

    ; --- if (V_I == 16) goto done ---
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107 (P_VI)
    SWAP
    READMA
    SWAP
    READMA              ; ra = V_I
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103 (C_16)
    SWAP
    READMA              ; ra = 16
    SWAP
    POP                 ; ra = V_I
    SUB                 ; ra = V_I - 16
    PUSH

    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109
    ADD                 ; 0x10A
    ADD                 ; 0x10B
    ADD                 ; 0x10C
    ADD                 ; 0x10D
    ADD                 ; 0x10E (P_DONE)
    SWAP
    READMA              ; ra = done
    SWAP
    POP                 ; ra = V_I - 16
    IF0

    ; --- jmp loop ---
    NOT
    READMB
    ONE
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109 (P_LOOP)
    SWAP
    READMA
    JMP

done:
    HLT

; ============================================================================
; 定数 & アドレス（ポインタ）テーブル (0x100番地〜)
; ※ C_1 が不要になったため 1つずつ前に詰まっています
; ============================================================================
.org 0x100
C_3:        .word 3             ; 0x100
C_5:        .word 5             ; 0x101
C_15:       .word 15            ; 0x102
C_16:       .word 16            ; 0x103
C_FIZZ:     .word 0x0000F122    ; 0x104
C_BUZZ:     .word 0x0000B022    ; 0x105
C_FB:       .word 0xF122B022    ; 0x106

P_VI:       .word 0x110         ; 0x107
P_VOUT:     .word 0x111         ; 0x108
P_LOOP:     .word loop          ; 0x109
P_NEXT:     .word next_i        ; 0x10A
P_FB:       .word label_fb      ; 0x10B
P_F:        .word label_f       ; 0x10C
P_B:        .word label_b       ; 0x10D
P_DONE:     .word done          ; 0x10E

; ============================================================================
; 変数領域 (0x110番地〜)
; ============================================================================
.org 0x110
V_I:        .word 1
V_OUT:      .word 0x200

; ============================================================================
; ブートストラップ用ポインタ (0xFFF番地)
; ============================================================================
.org 0xFFF
BOOT_PTR:   .word 0x100

; ============================================================================
; fizzbuzz.asm - n19_processor (SWAP=30, HLT=29) 用 FizzBuzz (1〜15)
; 出力先: mem[0x200 .. 0x20E]
;   Fizz     (3の倍数)  = 0x0000F122
;   Buzz     (5の倍数)  = 0x0000B022
;   FizzBuzz (15の倍数) = 0xF122B022
;   その他              = i (1..15)
; ============================================================================

; ============================================================================
; メインループ
; ============================================================================
loop:
    ; --- 1. 15の倍数チェック: if (V_I % 15 == 0) goto label_fb ---
    ; C_15 (0x103) -> ra -> stack
    NOT
    READMB              ; rb = 0x100
    READMA              ; ra = 1
    SWAP                ; ra = 0x100, rb = 1
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103 (C_15)
    SWAP
    READMA              ; ra = 15
    PUSH                ; stack: [15]

    ; V_I (0x110) -> ra
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP
    READMA              ; ra = V_I
    SWAP                ; rb = V_I
    POP                 ; ra = 15
    SWAP                ; ra = V_I, rb = 15
    MOD                 ; ra = V_I % 15
    PUSH                ; stack: [rem]

    ; P_FB (0x10C) -> rb
    NOT
    READMB
    READMA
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
    ADD                 ; 0x10C (P_FB)
    SWAP
    READMA              ; ra = label_fb
    SWAP                ; rb = label_fb
    POP                 ; ra = rem
    IF0                 ; rem == 0 なら label_fb へ

    ; --- 2. 3の倍数チェック: if (V_I % 3 == 0) goto label_f ---
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101 (C_3)
    SWAP
    READMA              ; ra = 3
    PUSH                ; stack: [3]

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP
    READMA              ; ra = V_I
    SWAP                ; rb = V_I
    POP                 ; ra = 3
    SWAP                ; ra = V_I, rb = 3
    MOD                 ; ra = V_I % 3
    PUSH                ; stack: [rem]

    NOT
    READMB
    READMA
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
    ADD                 ; 0x10D (P_F)
    SWAP
    READMA              ; ra = label_f
    SWAP                ; rb = label_f
    POP                 ; ra = rem
    IF0                 ; rem == 0 なら label_f へ

    ; --- 3. 5の倍数チェック: if (V_I % 5 == 0) goto label_b ---
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102 (C_5)
    SWAP
    READMA              ; ra = 5
    PUSH                ; stack: [5]

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP
    READMA              ; ra = V_I
    SWAP                ; rb = V_I
    POP                 ; ra = 5
    SWAP                ; ra = V_I, rb = 5
    MOD                 ; ra = V_I % 5
    PUSH                ; stack: [rem]

    NOT
    READMB
    READMA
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
    ADD                 ; 0x10E (P_B)
    SWAP
    READMA              ; ra = label_b
    SWAP                ; rb = label_b
    POP                 ; ra = rem
    IF0                 ; rem == 0 なら label_b へ

    ; --- 4. その他: mem[V_OUT] = V_I ---
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP
    READMA              ; ra = V_I
    PUSH                ; stack: [V_I]

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109 (P_VOUT)
    SWAP
    READMA              ; ra = 0x111
    SWAP
    READMA              ; ra = V_OUT
    SWAP                ; rb = V_OUT
    POP                 ; ra = V_I
    SETMEM              ; mem[V_OUT] = V_I

    ; jmp next_i
    NOT
    READMB
    READMA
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
    ADD                 ; 0x10B (P_NEXT)
    SWAP
    READMA              ; ra = next_i
    JMP

; ============================================================================
; FizzBuzz / Fizz / Buzz 出力ラベル
; ============================================================================
label_fb:
    ; mem[V_OUT] = 0xF122B022 (C_FB = 0x107)
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107 (C_FB)
    SWAP
    READMA              ; ra = 0xF122B022
    PUSH

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109 (P_VOUT)
    SWAP
    READMA
    SWAP
    READMA              ; ra = V_OUT
    SWAP                ; rb = V_OUT
    POP                 ; ra = 0xF122B022
    SETMEM

    ; jmp next_i
    NOT
    READMB
    READMA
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
    ADD                 ; 0x10B (P_NEXT)
    SWAP
    READMA
    JMP

label_f:
    ; mem[V_OUT] = 0x0000F122 (C_FIZZ = 0x105)
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105 (C_FIZZ)
    SWAP
    READMA              ; ra = 0x0000F122
    PUSH

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109 (P_VOUT)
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
    READMA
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
    ADD                 ; 0x10B (P_NEXT)
    SWAP
    READMA
    JMP

label_b:
    ; mem[V_OUT] = 0x0000B022 (C_BUZZ = 0x106)
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106 (C_BUZZ)
    SWAP
    READMA              ; ra = 0x0000B022
    PUSH

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109 (P_VOUT)
    SWAP
    READMA
    SWAP
    READMA
    SWAP
    POP
    SETMEM

; ============================================================================
; ループ更新 (label_b からはそのままフォールスルー)
; ============================================================================
next_i:
    ; --- V_I = V_I + 1 ---
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP
    READMA              ; ra = V_I
    PUSH                ; stack: [V_I]

    NOT
    READMB
    READMA              ; ra = 1
    SWAP                ; rb = 1
    POP                 ; ra = V_I
    ADD                 ; ra = V_I + 1
    PUSH                ; stack: [V_I+1]

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VI)
    SWAP
    READMA              ; ra = 0x110
    SWAP                ; rb = 0x110
    POP                 ; ra = V_I + 1
    SETMEM              ; V_I = V_I + 1

    ; --- V_OUT = V_OUT + 1 ---
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109 (P_VOUT)
    SWAP
    READMA              ; ra = 0x111
    SWAP
    READMA              ; ra = V_OUT
    PUSH                ; stack: [V_OUT]

    NOT
    READMB
    READMA              ; ra = 1
    SWAP                ; rb = 1
    POP                 ; ra = V_OUT
    ADD                 ; ra = V_OUT + 1
    PUSH                ; stack: [V_OUT+1]

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108
    ADD                 ; 0x109 (P_VOUT)
    SWAP
    READMA              ; ra = 0x111
    SWAP                ; rb = 0x111
    POP                 ; ra = V_OUT + 1
    SETMEM              ; V_OUT = V_OUT + 1

    ; --- if (V_I == 16) goto done ---
    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104
    ADD                 ; 0x105
    ADD                 ; 0x106
    ADD                 ; 0x107
    ADD                 ; 0x108 (P_VI)
    SWAP
    READMA
    SWAP
    READMA              ; ra = V_I
    PUSH

    NOT
    READMB
    READMA
    SWAP
    ADD                 ; 0x101
    ADD                 ; 0x102
    ADD                 ; 0x103
    ADD                 ; 0x104 (C_16)
    SWAP
    READMA              ; ra = 16
    SWAP                ; rb = 16
    POP                 ; ra = V_I
    SUB                 ; ra = V_I - 16
    PUSH

    NOT
    READMB
    READMA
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
    ADD                 ; 0x10E
    ADD                 ; 0x10F (P_DONE)
    SWAP
    READMA              ; ra = done
    SWAP                ; rb = done
    POP                 ; ra = V_I - 16
    IF0

    ; --- jmp loop ---
    NOT
    READMB
    READMA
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
    ADD                 ; 0x10A (P_LOOP)
    SWAP
    READMA              ; ra = loop
    JMP

done:
    HLT

; ============================================================================
; 定数 & アドレス（ポインタ）テーブル (0x100番地〜)
; ============================================================================
.org 0x100
C_1:        .word 1
C_3:        .word 3
C_5:        .word 5
C_15:       .word 15
C_16:       .word 16
C_FIZZ:     .word 0x0000F122
C_BUZZ:     .word 0x0000B022
C_FB:       .word 0xF122B022

P_VI:       .word 0x110
P_VOUT:     .word 0x111
P_LOOP:     .word loop
P_NEXT:     .word next_i
P_FB:       .word label_fb
P_F:        .word label_f
P_B:        .word label_b
P_DONE:     .word done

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

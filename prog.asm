; ============================================================================
; prog.asm - n19_processor (32bit限定CISC版 / IFEQ対応)
; 出力先: mem[0x200 .. 0x20E]
;   Fizz     (3の倍数)  = 0x0000F122
;   Buzz     (5の倍数)  = 0x0000B022
;   FizzBuzz (15の倍数) = 0xF122B022
;   その他              = i (1..15)
;
; キャッシュ割り当て:
;   c0  = i (1..16)
;   c1  = out (0x200..0x20E)
;   c2  = 3
;   c3  = 5
;   c4  = 15
;   c5  = 16 (終了判定用)
;   c6  = 0x0000F122 (Fizz)
;   c7  = 0x0000B022 (Buzz)
;   c8  = 0xF122B022 (FizzBuzz)
;   c9  = rem (作業用)
;   c10 = 0 (ゼロ比較用)
; ============================================================================

    LDI c0, 1
    LDI c1, 0x200
    LDI c2, 3
    LDI c3, 5
    LDI c4, 15
    LDI c5, 16
    LDI c10, 0
    LD  c6, [0x100]     ; 0x0000F122
    LD  c7, [0x101]     ; 0x0000B022
    LD  c8, [0x102]     ; 0xF122B022

loop:
    MOD  c9, c0, c4
    IFEQ c9, c10, label_fb
    MOD  c9, c0, c2
    IFEQ c9, c10, label_f
    MOD  c9, c0, c3
    IFEQ c9, c10, label_b
    ST   [c1], c0
    JMP  next_i

label_fb:
    ST   [c1], c8
    JMP  next_i

label_f:
    ST   [c1], c6
    JMP  next_i

label_b:
    ST   [c1], c7

next_i:
    INC  c0
    INC  c1
    IFEQ c0, c5, done   ; i == 16 なら終了 (SUB不要！)
    JMP  loop

done:
    HLT

.org 0x100
C_FIZZ: .word 0x0000F122
C_BUZZ: .word 0x0000B022
C_FB:   .word 0xF122B022

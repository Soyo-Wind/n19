; キャッシュ割り当て:
; c0=i(1), c1=out(0x200), c2=3, c3=5, c4=15, c5=16
; c6=FIZZ, c7=BUZZ, c8=FB, c9=作業用

    LDI c0, 1
    LDI c1, 0x200
    LDI c2, 3
    LDI c3, 5
    LDI c4, 15
    LDI c5, 16
    LD  c6, [0x100]     ; 0x0000F122
    LD  c7, [0x101]     ; 0x0000B022
    LD  c8, [0x102]     ; 0xF122B022

loop:
    MOD c9, c0, c4
    IF0 c9, label_fb
    MOD c9, c0, c2
    IF0 c9, label_f
    MOD c9, c0, c3
    IF0 c9, label_b
    ST  [c1], c0
    JMP next_i

label_fb:
    ST  [c1], c8
    JMP next_i
label_f:
    ST  [c1], c6
    JMP next_i
label_b:
    ST  [c1], c7

next_i:
    INC c0
    INC c1
    SUB c9, c0, c5
    IF0 c9, done
    JMP loop

done:
    HLT

.org 0x100
C_FIZZ: .word 0x0000F122
C_BUZZ: .word 0x0000B022
C_FB:   .word 0xF122B022

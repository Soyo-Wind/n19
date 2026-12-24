; ============================================================================
; n19_processor MIPS ベンチマーク (mips_bench.asm)
;   - 1ループ: 純粋ALU命令 100本 + ループ制御 2本 = 102命令
;   - ループ回数: 100回 (合計 10,200命令)
;   - 意図的に RAW ハザード(データフォワーディング必須)を連続させています
;
; 想定レジスタ:
;   c0 : 最終結果モニタ (期待値: 100 を確認)
;   c1 : ループカウンタ (i = 0..100)
;   c2 : 終了値 (100)
;   c3..c5 : ALU演算用
; ============================================================================

MAIN:
    LDI  c0,  0
    LDI  c1,  0          ; i = 0
    LDI  c2,  100        ; limit = 100
    LDI  c3,  1          ; 定数 1
    LDI  c4,  0          ; sum = 0
    LDI  c5,  0          ; tmp = 0

LOOP:
    IFEQ c1,  c2, DONE   ; i == 100 なら終了 (非成立時は 1clk 素通り)

    ; --- 純粋ALU 10連 × 10ブロック = 100命令 (フォワーディング全開) ---
    ; Block 1 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 2 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 3 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 4 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 5 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 6 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 7 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 8 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 9 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4
    ; Block 10 (10 inst)
    ADD  c4,  c4, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    XOR  c5,  c4, c3
    XOR  c4,  c5, c3
    ADD  c5,  c4, c3
    SUB  c4,  c5, c3
    INC  c4
    INC  c4
    INC  c4

    INC  c1              ; i++
    JMP  LOOP

DONE:
    MOV  c0,  c1         ; c0 = 100 (完走確認用)
    HLT

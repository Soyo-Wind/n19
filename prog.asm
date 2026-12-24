; ============================================================================
; n19_processor 動作確認 & ベンチマーク用 prog.asm
; テスト内容:
;   1. 基本ALU演算・LDI (初期化込み)
;   2. OP_SWAP (2clk化) の動作確認
;   3. OP_MUL (マルチサイクル化) の動作確認
;   4. OP_DIV / OP_MOD (32clkマルチサイクル化) の動作確認 + 0除算チェック
;   5. OP_CALL / OP_RET / OP_PUSH / OP_POP / OP_PEAK (BRAM call_stack) の動作確認
;   6. ループ処理 (簡易カウントダウン & 累積加算)
;
; 想定レジスタ割り当て:
;   c0 : 最終結果モニタ出力 (dbg_ra) / エラーコード (0 なら全テストPASS)
;   c1 : 補助モニタ出力 (dbg_rb) / テスト通過カウンタ
;   c2..c15 : 作業用
; ============================================================================

MAIN:
    ; --- 初期化 (cache_arr リセット削除対応) ---
    LDI  c0,  0          ; error_flag = 0 (全PASSで 0 のまま HLT)
    LDI  c1,  0          ; pass_count = 0

    ; ------------------------------------------------------------------------
    ; Test 1: 基本演算 (ADD / SUB / INC / SHIFT / 論理演算)
    ; ------------------------------------------------------------------------
    LDI  c2,  10
    LDI  c3,  20
    ADD  c4,  c2, c3     ; c4 = 30
    SUB  c5,  c4, c2     ; c5 = 20
    INC  c5              ; c5 = 21
    LDI  c6,  21
    IFEQ c5,  c6, T1_OK
    LDI  c0,  1          ; FAIL: Test 1
    JMP  END_TEST
T1_OK:
    INC  c1

    ; ------------------------------------------------------------------------
    ; Test 2: OP_SWAP (2clk化) 確認
    ; ------------------------------------------------------------------------
    LDI  c2,  111
    LDI  c3,  222
    SWAP c2,  c3         ; c2 = 222, c3 = 111
    LDI  c4,  222
    LDI  c5,  111
    IFEQ c2,  c4, T2_CHK2
    LDI  c0,  2          ; FAIL: Test 2 (dst)
    JMP  END_TEST
T2_CHK2:
    IFEQ c3,  c5, T2_OK
    LDI  c0,  2          ; FAIL: Test 2 (srcA)
    JMP  END_TEST
T2_OK:
    INC  c1

    ; ------------------------------------------------------------------------
    ; Test 3: OP_MUL (マルチサイクル化) 確認
    ; ------------------------------------------------------------------------
    LDI  c2,  1234
    LDI  c3,  56
    MUL  c4,  c2, c3     ; c4 = 69104
    LDI  c5,  69104
    IFEQ c4,  c5, T3_OK
    LDI  c0,  3          ; FAIL: Test 3
    JMP  END_TEST
T3_OK:
    INC  c1

    ; ------------------------------------------------------------------------
    ; Test 4: OP_DIV / OP_MOD (32clk マルチサイクル化) & 0除算確認
    ; ------------------------------------------------------------------------
    LDI  c2,  1000
    LDI  c3,  7
    DIV  c4,  c2, c3     ; c4 = 142
    MOD  c5,  c2, c3     ; c5 = 6
    LDI  c6,  142
    LDI  c7,  6
    IFEQ c4,  c6, T4_MOD
    LDI  c0,  4          ; FAIL: Test 4 (DIV)
    JMP  END_TEST
T4_MOD:
    IFEQ c5,  c7, T4_ZERO
    LDI  c0,  4          ; FAIL: Test 4 (MOD)
    JMP  END_TEST
T4_ZERO:
    LDI  c8,  0
    DIV  c9,  c2, c8     ; 0除算 -> 0
    IFEQ c9,  c8, T4_OK
    LDI  c0,  4          ; FAIL: Test 4 (DIV by 0)
    JMP  END_TEST
T4_OK:
    INC  c1

    ; ------------------------------------------------------------------------
    ; Test 5: コールスタック (BRAM 化: CALL / RET / PUSH / POP / PEAK)
    ; ------------------------------------------------------------------------
    LDI  c2,  55
    PUSH c2              ; stack: [55]
    LDI  c3,  77
    PUSH c3              ; stack: [55, 77]
    PEAK c4              ; c4 = 77 (sp変化なし)
    LDI  c5,  77
    IFEQ c4,  c5, T5_CALL
    LDI  c0,  51         ; FAIL: Test 5 (PEAK) -> 0x33
    JMP  END_TEST
T5_CALL:
    CALL SUB_CALC        ; サブルーチン呼び出し (c6 = 55 + 77 + 1 = 133 を想定)
    LDI  c7,  133
    IFEQ c6,  c7, T5_POP
    LDI  c0,  52         ; FAIL: Test 5 (CALL/RET) -> 0x34
    JMP  END_TEST
T5_POP:
    POP  c8              ; c8 = 77
    POP  c9              ; c9 = 55
    IFEQ c8,  c3, T5_CHK2
    LDI  c0,  53         ; FAIL: Test 5 (POP 1) -> 0x35
    JMP  END_TEST
T5_CHK2:
    IFEQ c9,  c2, T5_OK
    LDI  c0,  54         ; FAIL: Test 5 (POP 2) -> 0x36
    JMP  END_TEST
T5_OK:
    INC  c1

    ; ------------------------------------------------------------------------
    ; Test 6: ベンチマークループ (1..50 の累積和 = 1275)
    ; ------------------------------------------------------------------------
    LDI  c2,  0          ; sum = 0
    LDI  c3,  1          ; i = 1
    LDI  c4,  51         ; limit = 51 (i == 51 で終了)
BENCH_LOOP:
    IFEQ c3,  c4, BENCH_DONE
    ADD  c2,  c2, c3
    INC  c3
    JMP  BENCH_LOOP
BENCH_DONE:
    LDI  c5,  1275
    IFEQ c2,  c5, T6_OK
    LDI  c0,  6          ; FAIL: Test 6 (LOOP)
    JMP  END_TEST
T6_OK:
    INC  c1              ; 全テスト通過なら c1 = 6, c0 = 0

END_TEST:
    HLT

; ----------------------------------------------------------------------------
; サブルーチン: SUB_CALC
;   c6 = c2 + c3 + 1 を計算して RET
; ----------------------------------------------------------------------------
SUB_CALC:
    ADD  c6,  c2, c3
    INC  c6
    RET

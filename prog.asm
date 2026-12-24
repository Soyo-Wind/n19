; ============================================================================
; n19_processor 用 疑似 Dhrystone 2.1 ベンチマーク (dhrystone_n19.asm)
;   - 100ループ実行し、サイクル数 N から DMIPS を算出する
;
; レジスタ割り当て:
;   c0  : 終了時の検証出力 (100 なら完走)
;   c1  : ループカウンタ (0..100)
;   c2  : ループ上限 (100)
;   c3  : 構造体ベースアドレス (0x0800)
;   c4  : 配列ベースアドレス (0x0808)
;   c5..c11 : 作業用 / 引数 / 戻り値
; ============================================================================

MAIN:
    LDI  c0,  0
    LDI  c1,  0          ; i = 0
    LDI  c2,  100        ; LOOPS = 100
    LDI  c3,  2048       ; 0x0800 (構造体領域)
    LDI  c4,  2056       ; 0x0808 (配列領域)
    LDI  c5,  1          ; Int_1_Loc = 1
    LDI  c6,  2          ; Int_2_Loc = 2
    LDI  c7,  3          ; Int_3_Loc = 3

    ; 構造体・配列の初期値セット
    ST   c3,  c5         ; mem[0x0800] = 1
    ST   c4,  c6         ; mem[0x0808] = 2

DHRY_LOOP:
    IFEQ c1,  c2, DHRY_DONE

    ; --- 1. Proc_1 相当: 構造体コピー (メモリ LD_IND / ST) + 分岐 ---
    LD_IND c8, c3        ; c8 = *Ptr_Comp (LD_IND: 2〜3clkペナルティ)
    ADD  c8,  c8, c5
    ST   c3,  c8         ; *Ptr_Comp = c8

    ; --- 2. Proc_5 / Proc_4 相当: 文字比較・条件分岐 ---
    LDI  c9,  65         ; 'A'
    LDI  c10, 66         ; 'B'
    IFEQ c9,  c10, SKIP_BRANCH ; 不成立分岐 (1clk 素通り)
    INC  c9              ; 'B' に更新
SKIP_BRANCH:
    IFEQ c9,  c10, DO_FUNC     ; 成立分岐 (フラッシュ発生)
    JMP  AFTER_FUNC

DO_FUNC:
    ; --- 3. Func_1 / Proc_7 相当: サブルーチン呼び出し + 演算 ---
    PUSH c5              ; 引数退避 (BRAM write)
    PUSH c6
    CALL PROC_7          ; c11 = c5 + c6 + 3
    POP  c6              ; 復帰 (BRAM read)
    POP  c5

AFTER_FUNC:
    ; --- 4. Proc_8 相当: 配列アクセス (メモリストア & ロード) ---
    ST   c4,  c11        ; Arr_1_Glob[0] = c11
    LD_IND c8, c4        ; c8 = Arr_1_Glob[0]
    ADD  c8,  c8, c7
    ST   c4,  c8

    ; --- 5. Proc_3 / 整数乗除算相当 (MUL / DIV 比率を控えめに再現) ---
    MUL  c9,  c5, c6     ; c9 = Int_1 * Int_2 (3clk)
    LDI  c10, 7
    ADD  c9,  c9, c10
    DIV  c11, c9, c10    ; c11 = c9 / 7 (32clk マルチサイクル)
    SUB  c11, c11, c5

    ; --- 6. Func_2 相当: 2つ目のサブルーチン (文字列長/一致チェック模擬) ---
    CALL FUNC_2          ; c8 の値を更新

    ; --- 7. ループカウンタ更新 & ジャンプ ---
    INC  c1
    JMP  DHRY_LOOP

DHRY_DONE:
    MOV  c0,  c1         ; c0 = 100 (0x64) で完走確認
    HLT

; ----------------------------------------------------------------------------
; PROC_7: c11 = c5 + c6 + 3
; ----------------------------------------------------------------------------
PROC_7:
    ADD  c11, c5, c6
    INC  c11
    INC  c11
    INC  c11
    RET

; ----------------------------------------------------------------------------
; FUNC_2: 簡易比較 & 演算 (条件分岐 + 構造体参照)
; ----------------------------------------------------------------------------
FUNC_2:
    LD_IND c9, c3
    LDI  c10, 0
    IFEQ c9,  c10, F2_ZERO
    ADD  c8,  c8, c9
    RET
F2_ZERO:
    LDI  c8,  1
    RET

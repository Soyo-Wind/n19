; ============================================================================
; bubble_sort.asm - バブルソート (8要素・昇順)
; 入力: mem[0x100 .. 0x107] (in-place でソート)
; 出力: mem[0x200 .. 0x207] (結果確認用コピー)
;
; キャッシュ割り当て:
;   c0  = i (外側ループカウンタ / 0..7)
;   c1  = j (内側ループカウンタ / 0..7-i)
;   c2  = base (0x100)
;   c3  = n_minus_1 (7)
;   c4  = limit (内側ループ終了値 = 7 - i)
;   c5  = ptr_j   (&arr[j])
;   c6  = ptr_j1  (&arr[j+1])
;   c7  = val_j   (arr[j])
;   c8  = val_j1  (arr[j+1])
;   c9  = diff    (val_j1 - val_j)
;   c10 = sign    (1 なら val_j1 < val_j なのでスワップ)
;   c11 = 31      (符号ビットシフト量)
;   c12 = 1       (スワップ判定・加算用)
;   c13 = out_ptr (0x200..)
;   c14 = end_ptr (0x108)
; ============================================================================

    LDI c0, 0           ; i = 0
    LDI c2, 0x100       ; base = 0x100
    LDI c3, 7           ; n - 1 = 7
    LDI c11, 31         ; 符号ビット位置
    LDI c12, 1          ; 定数 1

outer_loop:
    IFEQ c0, c3, copy_start ; i == 7 ならソート完了
    SUB  c4, c3, c0         ; limit = 7 - i
    LDI  c1, 0              ; j = 0

inner_loop:
    IFEQ   c1, c4, outer_next ; j == limit なら内側ループ終了
    ADD    c5, c2, c1         ; ptr_j  = base + j
    ADD    c6, c5, c12        ; ptr_j1 = ptr_j + 1
    LD_IND c7, [c5]           ; val_j  = arr[j]
    LD_IND c8, [c6]           ; val_j1 = arr[j+1]

    ; val_j1 < val_j ならスワップ
    SUB    c9, c8, c7         ; diff = val_j1 - val_j
    RSHIFT c10, c9, c11       ; sign = (diff < 0) ? 1 : 0
    IFEQ   c10, c12, do_swap
    JMP    inner_next

do_swap:
    ST [c5], c8               ; arr[j]   = val_j1
    ST [c6], c7               ; arr[j+1] = val_j

inner_next:
    INC c1                    ; j++
    JMP inner_loop

outer_next:
    INC c0                    ; i++
    JMP outer_loop

; --- 結果確認のため mem[0x200..0x207] に書き出し ---
copy_start:
    LDI c5, 0x100             ; src_ptr = 0x100
    LDI c13, 0x200            ; out_ptr = 0x200
    LDI c14, 0x108            ; end_ptr = 0x108

copy_loop:
    IFEQ   c5, c14, done
    LD_IND c7, [c5]
    ST     [c13], c7
    INC    c5
    INC    c13
    JMP    copy_loop

done:
    HLT

.org 0x100
    .word 64
    .word 34
    .word 25
    .word 12
    .word 22
    .word 11
    .word 90
    .word 1

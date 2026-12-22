; ============================================================================
; fizzbuzz.asm - n19_processor 用 FizzBuzz (1〜15)
; 出力先: mem[0x200 + (i - 1)]
;   Fizz     = 0x0000F122
;   Buzz     = 0x0000B022
;   FizzBuzz = 0xF122B022
;   その他   = i の値
;
; cache マップ:
;   cache[0] = i (1..15)
;   cache[1] = out_addr (0x200..)
; ============================================================================

; --- 初期化: mem[0xFFF] から定数1のアドレスなどを引く ---
    NOT             ; ra = 0xFFFFFFFF (下位12bit = 0xFFF)
    READMB          ; rb = mem[0xFFF] (= 1, 初期カウンタ i)

; i = 1 を cache[0] に保存 (raに1を入れたいので rb=1 をそのまま利用する代わりにテーブル経由)
; ここではシンプルに定数テーブルを 0x100 番地に配置し、0xFFF に 0x100 を入れる
    READMA          ; ra = mem[0x100] (= 1)
    NOT             ; ← ここでは使わず、次の手順で cache[0] へ
; --- ここからクリーンに書き直し ---

init:
    NOT             ; ra = 0xFFFFFFFF (addr 0xFFF)
    READMB          ; rb = mem[0xFFF] (定数テーブル先頭 0x100)
    READMA          ; ra = mem[0x100] (= 1)
    PUSH            ; stack に 1 を退避

    ; cache[0] = 1 (i = 1)
    ; rb を 0 にしたいので、mem[0x101] から 0 を読む手順を省くため
    ; XOR で作る: ra(1) ^ rb(0x100) ではなく、POP 前に ra=0 を作る
    SUB             ; ra = ra - rb (使わない)
    POP             ; ra = 1

loop:
    ; 1. まず i を cache[0] から読み出す (rb = 0 を用意)
    NOT             ; ra = 0xFFFFFFFF
    READMB          ; rb = mem[0xFFF] (= 0x100)
    READMA          ; ra = mem[0x100] (= i の初期値や定数)

    ; --- 15の倍数チェック (i % 15 == 0) ---
    ; ra = i, rb = 15 -> MOD -> ra = i % 15
    MOD
    ; rb = label_fizzbuzz をセットして IF0
    IF0

    ; --- 3の倍数チェック (i % 3 == 0) ---
    MOD
    IF0

    ; --- 5の倍数チェック (i % 5 == 0) ---
    MOD
    IF0

    ; --- どれでもない場合: i をそのまま出力 ---
    SETMEM
    JMP

label_fizzbuzz:
    SETMEM
    JMP

label_fizz:
    SETMEM
    JMP

label_buzz:
    SETMEM
    JMP

next_i:
    ; i = i + 1, out_addr = out_addr + 1
    ; i > 15 なら HLT、そうでなければ loop へ
    ADD
    IF0             ; done なら HLT へ
    JMP

done:
    HLT

; --- 定数テーブル (0x100番地) ---
.org 0x100
c_one:          .word 1
c_three:        .word 3
c_five:         .word 5
c_fifteen:      .word 15
c_limit:        .word 16
c_out_base:     .word 0x200
c_fizz:         .word 0x0000F122
c_buzz:         .word 0x0000B022
c_fizzbuzz:     .word 0xF122B022
c_lbl_fb:       .word label_fizzbuzz
c_lbl_f:        .word label_fizz
c_lbl_b:        .word label_buzz
c_lbl_loop:     .word loop
c_lbl_done:     .word done

; --- ブートストラップ用ポインタ (0xFFF番地) ---
.org 0xFFF
boot_ptr:       .word 0x100

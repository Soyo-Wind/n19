`timescale 1ns/1ps

module n19_processor #(
    parameter DATA_W      = 32,   // データ幅
    parameter ADDR_W      = 12,   // メモリ空間（4Kワード）
    parameter STACK_DEPTH = 256,  // 非再帰コールスタック（200〜500段）
    parameter CAC_SIZE    = 64    // 配列キャッシュ（データバッファ最大値）
)(
    // 処理ブロック用クロック・リセット
    input  wire              clk_sys,
    input  wire              rst_n,

    // 割り込みブロック用クロック・検出信号（別クロックドメイン）
    input  wire              clk_int,
    input  wire              int_err_raw,

    // 外部メモリ（自己改変コードもここ経由）
    output reg  [ADDR_W-1:0] mem_addr,
    output reg  [DATA_W-1:0] mem_wdata,
    output reg               mem_we,
    output reg               mem_flush,
    input  wire [DATA_W-1:0] mem_rdata,

    // デバッグ用モニタ
    output wire [DATA_W-1:0] dbg_ra,
    output wire [DATA_W-1:0] dbg_rb,
    output wire [ADDR_W-1:0] dbg_pc,
    output wire              dbg_halted
);

    // ------------------------------------------------------------------------
    // Verilog-2001 用 clog2
    // ------------------------------------------------------------------------
    function integer clog2;
        input integer value;
        begin
            value = value - 1;
            for (clog2 = 0; value > 0; clog2 = clog2 + 1)
                value = value >> 1;
        end
    endfunction

    localparam SP_W      = clog2(STACK_DEPTH);
    localparam CAC_IDX_W = clog2(CAC_SIZE);

    // ------------------------------------------------------------------------
    // 1. 命令セット
    // ------------------------------------------------------------------------
    localparam [4:0]
        OP_ADD      = 5'd0,
        OP_SUB      = 5'd1,
        OP_DIV      = 5'd2,
        OP_MUL      = 5'd3,
        OP_MOD      = 5'd4,
        OP_LSHIFT   = 5'd5,
        OP_RSHIFT   = 5'd6,
        OP_AND      = 5'd7,
        OP_OR       = 5'd8,
        OP_NOT      = 5'd9,
        OP_XOR      = 5'd10,
        OP_JMP      = 5'd11,
        OP_IF0      = 5'd12,
        OP_SETEXP   = 5'd13,
        OP_SETMEM   = 5'd14,
        OP_SETCAC   = 5'd15,
        OP_CALL     = 5'd16,
        OP_RET      = 5'd17,
        OP_FLUSHMEM = 5'd18,
        OP_FLUSHCAC = 5'd19,
        OP_POP      = 5'd20,
        OP_PUSH     = 5'd21,
        OP_CLI      = 5'd22,
        OP_READMA   = 5'd23, // memory -> ra (addr: rb)
        OP_READMB   = 5'd24, // memory -> rb (addr: ra)
        OP_READCA   = 5'd25, // cache  -> ra (idx:  rb)
        OP_READCB   = 5'd26, // cache  -> rb (idx:  ra)
        OP_PEAK     = 5'd27,
        OP_STI      = 5'd28, // 割り込み許可
        OP_HLT      = 5'd29,
        OP_SWAP     = 5'd30,
        OP_ONE      = 5'd31;

    // ------------------------------------------------------------------------
    // 2. 内部レジスタ・メモリ系
    // ------------------------------------------------------------------------
    reg [DATA_W-1:0] ra, rb;             // レジスタ
    reg [ADDR_W-1:0] pc;                 // プログラムカウンタ
    reg [ADDR_W-1:0] exp_vec;            // 例外ジャンプ先
    reg              int_en;             // 割り込み許可フラグ
    reg              halted;             // halt flag

    // メモリ読み出し・フェッチ用ステートマシン定義
    localparam [1:0]
        ST_FETCH    = 2'd0, // 命令実行（mem_rdata に pc の命令が揃っている状態）
        ST_MEM_WAIT = 2'd1, // データアドレス取り込み待ち（1clk）
        ST_RELOAD   = 2'd2, // データ取り込み & 次命令アドレス出力（1clk）
        ST_IFETCH   = 2'd3; // 次命令が mem_rdata に出てくるのを待つ（1clk）

    reg [1:0] state;
    reg       read_to_b;   // 0: raへ取り込み, 1: rbへ取り込み
    reg       mem_read_en; // 1: データ読み出し時のみ ra/rb を更新

    // コールスタック（BRAM推論される形）
    reg [DATA_W-1:0] call_stack [0:STACK_DEPTH-1];
    reg [SP_W:0]     sp; // スタックポインタ

    // 小さめキャッシュ（配列：データともポインタとも解釈可能）
    reg [DATA_W-1:0] cache_arr [0:CAC_SIZE-1];

    // 命令フェッチ用（上位5bitをopcodeとしてデコード）
    // 残りビットは将来の即値や拡張用に予約
    wire [DATA_W-1:0] instr;
    wire [4:0]        op;
    assign instr = mem_rdata;
    assign op    = instr[DATA_W-1 : DATA_W-5];

    assign dbg_ra = ra;
    assign dbg_rb = rb;
    assign dbg_pc = pc;
    assign dbg_halted = halted;

    // ------------------------------------------------------------------------
    // 3. 割り込みブロック（別クロックドメイン）と CDC（クロック乗せ換え）
    //    ここは極力いじらない
    // ------------------------------------------------------------------------
    reg int_latched;
    always @(posedge clk_int or negedge rst_n) begin
        if (!rst_n)
            int_latched <= 1'b0;
        else if (int_err_raw)
            int_latched <= 1'b1; // エラー・例外検出をラッチ
        else
            int_latched <= 1'b0;
    end

    // clk_sys 側への2段FFシンクロナイザ（メタスタビリティ防止）
    reg int_sync1, int_sync2;
    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            int_sync1 <= 1'b0;
            int_sync2 <= 1'b0;
        end else begin
            int_sync1 <= int_latched;
            int_sync2 <= int_sync1;
        end
    end

    wire int_trigger;
    assign int_trigger = int_sync2 & int_en;

    // ------------------------------------------------------------------------
    // 4. 処理ブロック
    // ------------------------------------------------------------------------
    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            ra          <= {DATA_W{1'b0}};
            rb          <= {DATA_W{1'b0}};
            pc          <= {ADDR_W{1'b0}};
            exp_vec     <= {ADDR_W{1'b0}};
            halted      <= 1'b0;
            int_en      <= 1'b0;
            sp          <= {(SP_W+1){1'b0}};
            state       <= ST_IFETCH; // リセット直後は 0x000 の命令待ちから開始
            read_to_b   <= 1'b0;
            mem_read_en <= 1'b0;
            mem_we      <= 1'b0;
            mem_flush   <= 1'b0;
            mem_addr    <= {ADDR_W{1'b0}};
            mem_wdata   <= {DATA_W{1'b0}};
        end else begin
            // 毎サイクルのデフォルト値
            mem_we    <= 1'b0;
            mem_flush <= 1'b0;

            case (state)
                // --- 1clk目: 同期RAMがデータアドレスをサンプリングするのを待つ ---
                ST_MEM_WAIT: begin
                    mem_addr <= pc;
                    state    <= ST_RELOAD;
                end

                // --- 2clk目: データ読み出し完了（必要なら ra/rb に取り込む） ---
                ST_RELOAD: begin
                    if (mem_read_en) begin
                        if (read_to_b)
                            rb <= mem_rdata;
                        else
                            ra <= mem_rdata;
                        mem_read_en <= 1'b0;
                    end
                    mem_addr <= pc;
                    state    <= ST_IFETCH;
                end

                // --- 3clk目: pc の命令が mem_rdata に出てくるのを待つ ---
                ST_IFETCH: begin
                    mem_addr <= pc;
                    state    <= ST_FETCH;
                end

                // --- 通常実行（ST_FETCH） ---
                default: begin
                    // 例外・割り込み処理
                    if (int_trigger) begin
                        if (sp < STACK_DEPTH) begin
                            call_stack[sp] <= {{(DATA_W-ADDR_W){1'b0}}, pc};
                            sp             <= sp + 1'b1;
                        end
                        pc          <= exp_vec;
                        mem_addr    <= exp_vec;
                        int_en      <= 1'b0;
                        mem_read_en <= 1'b0;
                        state       <= ST_IFETCH;
                    end else begin
                        // 次命令のアドレスをセットして1clk待ちへ（二重実行・読み飛ばしを防止）
                        pc       <= pc + 1'b1;
                        mem_addr <= pc + 1'b1;
                        state    <= ST_IFETCH;

                        case (op)
                            // --- 演算・ビット操作 ---
                            OP_ADD:    ra <= ra + rb;
                            OP_SUB:    ra <= ra - rb;
                            OP_MUL:    ra <= ra * rb;
                            OP_DIV:    ra <= (rb != {DATA_W{1'b0}}) ? (ra / rb) : {DATA_W{1'b0}};
                            OP_MOD:    ra <= (rb != {DATA_W{1'b0}}) ? (ra % rb) : {DATA_W{1'b0}};
                            OP_LSHIFT: ra <= ra << rb[4:0];
                            OP_RSHIFT: ra <= ra >> rb[4:0];
                            OP_AND:    ra <= ra & rb;
                            OP_OR:     ra <= ra | rb;
                            OP_NOT:    ra <= ~ra;
                            OP_XOR:    ra <= ra ^ rb;
                            OP_SWAP: begin
                                ra    <= rb;
                                rb    <= ra;
                                state <= ST_IFETCH;
                            end
                            OP_ONE: begin
                                ra    <= {{(DATA_W-1){1'b0}}, 1'b1};
                                state <= ST_IFETCH;
                            end

                            // --- 制御・ジャンプ ---
                            OP_JMP: begin
                                pc       <= ra[ADDR_W-1:0];
                                mem_addr <= ra[ADDR_W-1:0];
                            end
                            OP_IF0: if (ra == {DATA_W{1'b0}}) begin
                                pc       <= rb[ADDR_W-1:0];
                                mem_addr <= rb[ADDR_W-1:0];
                            end

                            // --- 割り込み制御 ---
                            OP_SETEXP: exp_vec <= ra[ADDR_W-1:0];
                            OP_CLI:    int_en  <= 1'b0;
                            OP_STI:    int_en  <= 1'b1;
                            OP_HLT: begin
                                halted <= 1'b1;
                                pc     <= pc; // pcを進めずにその場で止める
                                state  <= ST_FETCH;
                            end

                            // --- メモリ操作 ---
                            OP_SETMEM: begin
                                mem_addr  <= rb[ADDR_W-1:0];
                                mem_wdata <= ra;
                                mem_we    <= 1'b1;
                                mem_read_en <= 1'b0;
                                state     <= ST_MEM_WAIT;
                            end
                            OP_FLUSHMEM: mem_flush <= 1'b1;

                            // --- キャッシュ（配列）操作 ---
                            OP_SETCAC:   cache_arr[rb[CAC_IDX_W-1:0]] <= ra;
                            OP_FLUSHCAC: ;

                            // --- コールスタック操作 ---
                            OP_CALL: begin
                                if (sp < STACK_DEPTH) begin
                                    call_stack[sp] <= {{(DATA_W-ADDR_W){1'b0}}, (pc + {{(ADDR_W-1){1'b0}}, 1'b1})};
                                    sp             <= sp + 1'b1;
                                end
                                pc       <= ra[ADDR_W-1:0];
                                mem_addr <= ra[ADDR_W-1:0];
                            end
                            OP_RET: begin
                                if (sp > {(SP_W+1){1'b0}}) begin
                                    sp       <= sp - 1'b1;
                                    pc       <= call_stack[sp - 1'b1][ADDR_W-1:0];
                                    mem_addr <= call_stack[sp - 1'b1][ADDR_W-1:0];
                                end
                            end
                            OP_PUSH: begin
                                if (sp < STACK_DEPTH) begin
                                    call_stack[sp] <= ra;
                                    sp             <= sp + 1'b1;
                                end
                            end
                            OP_POP: begin
                                if (sp > {(SP_W+1){1'b0}}) begin
                                    sp <= sp - 1'b1;
                                    ra <= call_stack[sp - 1'b1];
                                end
                            end
                            OP_PEAK: begin
                                if (sp > {(SP_W+1){1'b0}})
                                    ra <= call_stack[sp - 1'b1];
                            end

                            // --- メモリ読み出し（同期RAM用2clkウェイト） ---
                            OP_READMA: begin
                                mem_addr    <= rb[ADDR_W-1:0];
                                read_to_b   <= 1'b0;
                                mem_read_en <= 1'b1;
                                state       <= ST_MEM_WAIT;
                            end
                            OP_READMB: begin
                                mem_addr    <= ra[ADDR_W-1:0];
                                read_to_b   <= 1'b1;
                                mem_read_en <= 1'b1;
                                state       <= ST_MEM_WAIT;
                            end

                            // --- キャッシュ（配列）読み出し ---
                            OP_READCA: ra <= cache_arr[rb[CAC_IDX_W-1:0]];
                            OP_READCB: rb <= cache_arr[ra[CAC_IDX_W-1:0]];

                            default: ; // 未定義命令（改変用スロット）
                        endcase
                    end
                end
            endcase
        end
    end
endmodule

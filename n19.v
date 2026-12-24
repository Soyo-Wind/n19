`timescale 1ns/1ps

module n19_processor #(
    parameter DATA_W      = 32,   // データ幅
    parameter ADDR_W      = 12,   // メモリ空間（4Kワード）
    parameter STACK_DEPTH = 256,  // 非再帰コールスタック
    parameter CAC_SIZE    = 32    // キャッシュ（実質レジスタファイル 0..31）
)(
    // 処理ブロック用クロック・リセット
    input  wire              clk_sys,
    input  wire              rst_n,

    // 割り込みブロック用クロック・検出信号（別クロックドメイン）
    input  wire              clk_int,
    input  wire              int_err_raw,

    // 外部メモリ（デュアルポートRAM: ポートA = 命令フェッチ専用）
    output reg  [ADDR_W-1:0] instr_addr,
    input  wire [DATA_W-1:0] instr_rdata,

    // 外部メモリ（デュアルポートRAM: ポートB = データ LD/ST 専用）
    output reg  [ADDR_W-1:0] data_addr,
    output reg  [DATA_W-1:0] data_wdata,
    output reg               data_we,
    output reg               mem_flush,
    input  wire [DATA_W-1:0] data_rdata,

    // デバッグ用モニタ（bench.v互換のため c0, c1 を出力）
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

    localparam SP_W = clog2(STACK_DEPTH);

    // ------------------------------------------------------------------------
    // 1. 命令セット（32bit固定長）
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
        OP_IFEQ     = 5'd12,
        OP_SETEXP   = 5'd13,
        OP_ST       = 5'd14,
        OP_LD       = 5'd15,
        OP_CALL     = 5'd16,
        OP_RET      = 5'd17,
        OP_FLUSHMEM = 5'd18,
        OP_FLUSHCAC = 5'd19,
        OP_POP      = 5'd20,
        OP_PUSH     = 5'd21,
        OP_CLI      = 5'd22,
        OP_LD_IND   = 5'd23,
        OP_LDI      = 5'd24,
        OP_MOV      = 5'd25,
        OP_ST_ABS   = 5'd26,
        OP_PEAK     = 5'd27,
        OP_STI      = 5'd28,
        OP_HLT      = 5'd29,
        OP_SWAP     = 5'd30,
        OP_INC      = 5'd31;

    // ------------------------------------------------------------------------
    // 2. ステート定義（素直なバイナリエンコード）
    // ------------------------------------------------------------------------
    localparam [3:0]
        ST_IFETCH   = 4'd0,  // instr_addr 出力待ち
        ST_EXEC     = 4'd1,  // 命令デコード・実行
        ST_LD_WAIT  = 4'd2,  // データRAM読み出し待ち
        ST_LD_CAP   = 4'd3,  // データRAM読み出し取り込み
        ST_STK_WAIT = 4'd4,  // スタックBRAM読み出し待ち
        ST_STK_WB   = 4'd5,  // スタック読み出し書き戻し
        ST_DIV      = 4'd6,  // 除算・剰余（32clk）
        ST_HLT      = 4'd7;  // 停止

    localparam [1:0]
        STK_OP_POP  = 2'd0,
        STK_OP_RET  = 2'd1,
        STK_OP_PEAK = 2'd2;

    reg [3:0]        state;
    reg [ADDR_W-1:0] pc;
    reg [ADDR_W-1:0] exp_vec;
    reg              int_en;
    reg              halted;
    reg [4:0]        load_dst;
    reg [1:0]        stk_op;

    // コールスタック（BRAM 推論用）
    (* ram_style = "block" *)
    reg [DATA_W-1:0] call_stack [0:STACK_DEPTH-1];
    reg [SP_W:0]     sp;

    reg              stk_we;
    reg [SP_W-1:0]   stk_waddr;
    reg [DATA_W-1:0] stk_wdata;
    reg [SP_W-1:0]   stk_raddr;
    reg [DATA_W-1:0] stk_rdata;

    always @(posedge clk_sys) begin
        if (stk_we)
            call_stack[stk_waddr] <= stk_wdata;
        stk_rdata <= call_stack[stk_raddr];
    end

    // レジスタファイル（キャッシュ）
    reg [DATA_W-1:0] cache_arr [0:CAC_SIZE-1];

    // マルチサイクル除算・剰余用
    reg [5:0]        div_cnt;
    reg [DATA_W-1:0] div_rem;
    reg [DATA_W-1:0] div_quot;
    reg [DATA_W-1:0] div_divisor;
    reg              div_is_mod;

    wire [DATA_W-1:0] div_rem_next = {div_rem[DATA_W-2:0], div_quot[DATA_W-1]};
    wire [DATA_W:0]   div_sub      = {1'b0, div_rem_next} - {1'b0, div_divisor};

    // 命令デコード
    wire [4:0]  op    = instr_rdata[31:27];
    wire [4:0]  dst   = instr_rdata[26:22];
    wire [4:0]  srcA  = instr_rdata[21:17];
    wire [4:0]  srcB  = instr_rdata[16:12];
    wire [16:0] imm17 = instr_rdata[16:0];

    wire [DATA_W-1:0] reg_a   = cache_arr[srcA];
    wire [DATA_W-1:0] reg_b   = cache_arr[srcB];
    wire [DATA_W-1:0] reg_dst = cache_arr[dst];

    // デバッグ出力
    assign dbg_ra     = cache_arr[0];
    assign dbg_rb     = cache_arr[1];
    assign dbg_pc     = pc;
    assign dbg_halted = halted;

    // ------------------------------------------------------------------------
    // 3. 割り込みブロック（別クロックドメイン）と CDC
    // ------------------------------------------------------------------------
    reg int_latched;
    always @(posedge clk_int or negedge rst_n) begin
        if (!rst_n)
            int_latched <= 1'b0;
        else
            int_latched <= int_err_raw;
    end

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

    wire int_pending = int_sync2 & int_en;

    // ------------------------------------------------------------------------
    // 4. メインFSM（1命令ずつ素直に実行）
    // ------------------------------------------------------------------------
    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            state      <= ST_IFETCH;
            pc         <= {ADDR_W{1'b0}};
            exp_vec    <= {ADDR_W{1'b0}};
            int_en     <= 1'b0;
            halted     <= 1'b0;
            sp         <= {(SP_W+1){1'b0}};
            instr_addr <= {ADDR_W{1'b0}};
            data_addr  <= {ADDR_W{1'b0}};
            data_wdata <= {DATA_W{1'b0}};
            data_we    <= 1'b0;
            mem_flush  <= 1'b0;
            stk_we     <= 1'b0;
        end else begin
            data_we   <= 1'b0;
            mem_flush <= 1'b0;
            stk_we    <= 1'b0;

            case (state)
                // --- 命令フェッチ待ち（instr_addr -> instr_rdata の 1clk） ---
                ST_IFETCH: begin
                    if (int_pending) begin
                        if (sp < STACK_DEPTH) begin
                            stk_we    <= 1'b1;
                            stk_waddr <= sp[SP_W-1:0];
                            stk_wdata <= {{(DATA_W-ADDR_W){1'b0}}, pc};
                            sp        <= sp + 1'b1;
                        end
                        pc         <= exp_vec;
                        instr_addr <= exp_vec;
                        int_en     <= 1'b0;
                        state      <= ST_IFETCH;
                    end else begin
                        state <= ST_EXEC;
                    end
                end

                // --- 命令実行 ---
                ST_EXEC: begin
                    // デフォルトで次の命令へ
                    pc         <= pc + 1'b1;
                    instr_addr <= pc + 1'b1;
                    state      <= ST_IFETCH;

                    case (op)
                        // --- 算術・論理（1clk） ---
                        OP_ADD:    cache_arr[dst] <= reg_a + reg_b;
                        OP_SUB:    cache_arr[dst] <= reg_a - reg_b;
                        OP_MUL:    cache_arr[dst] <= reg_a * reg_b;
                        OP_LSHIFT: cache_arr[dst] <= reg_a << reg_b[4:0];
                        OP_RSHIFT: cache_arr[dst] <= reg_a >> reg_b[4:0];
                        OP_AND:    cache_arr[dst] <= reg_a & reg_b;
                        OP_OR:     cache_arr[dst] <= reg_a | reg_b;
                        OP_NOT:    cache_arr[dst] <= ~reg_a;
                        OP_XOR:    cache_arr[dst] <= reg_a ^ reg_b;
                        OP_INC:    cache_arr[dst] <= reg_dst + 1'b1;
                        OP_MOV:    cache_arr[dst] <= reg_a;
                        OP_LDI:    cache_arr[dst] <= {{(DATA_W-17){1'b0}}, imm17};
                        OP_SWAP: begin
                            cache_arr[dst]  <= reg_a;
                            cache_arr[srcA] <= reg_dst;
                        end

                        // --- 除算・剰余（マルチサイクル） ---
                        OP_DIV, OP_MOD: begin
                            load_dst    <= dst;
                            div_is_mod  <= (op == OP_MOD);
                            div_rem     <= {DATA_W{1'b0}};
                            div_quot    <= reg_a;
                            div_divisor <= reg_b;
                            div_cnt     <= 6'd32;
                            state       <= ST_DIV;
                        end

                        // --- 分岐・ジャンプ ---
                        OP_JMP: begin
                            pc         <= imm17[ADDR_W-1:0];
                            instr_addr <= imm17[ADDR_W-1:0];
                        end
                        OP_IFEQ: if (reg_dst == reg_a) begin
                            pc         <= imm17[ADDR_W-1:0];
                            instr_addr <= imm17[ADDR_W-1:0];
                        end

                        // --- 割り込み・停止 ---
                        OP_SETEXP: exp_vec <= imm17[ADDR_W-1:0];
                        OP_CLI:    int_en  <= 1'b0;
                        OP_STI:    int_en  <= 1'b1;
                        OP_HLT: begin
                            halted     <= 1'b1;
                            pc         <= pc;
                            instr_addr <= pc;
                            state      <= ST_HLT;
                        end

                        // --- メモリ操作 ---
                        OP_ST: begin
                            data_addr  <= reg_dst[ADDR_W-1:0];
                            data_wdata <= reg_a;
                            data_we    <= 1'b1;
                        end
                        OP_ST_ABS: begin
                            data_addr  <= imm17[ADDR_W-1:0];
                            data_wdata <= reg_dst;
                            data_we    <= 1'b1;
                        end
                        OP_FLUSHMEM: mem_flush <= 1'b1;
                        OP_FLUSHCAC: ;

                        OP_LD: begin
                            data_addr <= imm17[ADDR_W-1:0];
                            load_dst  <= dst;
                            state     <= ST_LD_WAIT;
                        end
                        OP_LD_IND: begin
                            data_addr <= reg_a[ADDR_W-1:0];
                            load_dst  <= dst;
                            state     <= ST_LD_WAIT;
                        end

                        // --- コールスタック操作 ---
                        OP_CALL: begin
                            if (sp < STACK_DEPTH) begin
                                stk_we    <= 1'b1;
                                stk_waddr <= sp[SP_W-1:0];
                                stk_wdata <= {{(DATA_W-ADDR_W){1'b0}}, pc + 1'b1};
                                sp        <= sp + 1'b1;
                            end
                            pc         <= imm17[ADDR_W-1:0];
                            instr_addr <= imm17[ADDR_W-1:0];
                        end
                        OP_PUSH: if (sp < STACK_DEPTH) begin
                            stk_we    <= 1'b1;
                            stk_waddr <= sp[SP_W-1:0];
                            stk_wdata <= reg_dst;
                            sp        <= sp + 1'b1;
                        end
                        OP_RET: if (sp > 0) begin
                            sp        <= sp - 1'b1;
                            stk_raddr <= sp[SP_W-1:0] - 1'b1;
                            stk_op    <= STK_OP_RET;
                            state     <= ST_STK_WAIT;
                        end
                        OP_POP: if (sp > 0) begin
                            sp        <= sp - 1'b1;
                            stk_raddr <= sp[SP_W-1:0] - 1'b1;
                            load_dst  <= dst;
                            stk_op    <= STK_OP_POP;
                            state     <= ST_STK_WAIT;
                        end
                        OP_PEAK: if (sp > 0) begin
                            stk_raddr <= sp[SP_W-1:0] - 1'b1;
                            load_dst  <= dst;
                            stk_op    <= STK_OP_PEAK;
                            state     <= ST_STK_WAIT;
                        end

                        default: ;
                    endcase
                end

                // --- データRAM読み出し待ち ---
                ST_LD_WAIT: state <= ST_LD_CAP;

                ST_LD_CAP: begin
                    cache_arr[load_dst] <= data_rdata;
                    state               <= ST_IFETCH;
                end

                // --- スタックBRAM読み出し待ち ---
                ST_STK_WAIT: state <= ST_STK_WB;

                ST_STK_WB: begin
                    case (stk_op)
                        STK_OP_POP, STK_OP_PEAK: cache_arr[load_dst] <= stk_rdata;
                        STK_OP_RET: begin
                            pc         <= stk_rdata[ADDR_W-1:0];
                            instr_addr <= stk_rdata[ADDR_W-1:0];
                        end
                        default: ;
                    endcase
                    state <= ST_IFETCH;
                end

                // --- 除算・剰余 ---
                ST_DIV: begin
                    if (div_divisor == {DATA_W{1'b0}}) begin
                        cache_arr[load_dst] <= {DATA_W{1'b0}};
                        state               <= ST_IFETCH;
                    end else if (div_cnt == 6'd0) begin
                        cache_arr[load_dst] <= div_is_mod ? div_rem : div_quot;
                        state               <= ST_IFETCH;
                    end else begin
                        div_cnt <= div_cnt - 6'd1;
                        if (!div_sub[DATA_W]) begin
                            div_rem  <= div_sub[DATA_W-1:0];
                            div_quot <= {div_quot[DATA_W-2:0], 1'b1};
                        end else begin
                            div_rem  <= div_rem_next;
                            div_quot <= {div_quot[DATA_W-2:0], 1'b0};
                        end
                    end
                end

                // --- 停止 ---
                ST_HLT: state <= ST_HLT;

                default: state <= ST_IFETCH;
            endcase
        end
    end
endmodule

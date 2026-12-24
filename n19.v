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
    // 1. 命令セット（32bit固定長・限定CISC）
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
    // 2. 内部レジスタ・メモリ系
    // ------------------------------------------------------------------------
    reg [ADDR_W-1:0] pc;
    reg [ADDR_W-1:0] pc_plus1;
    reg [ADDR_W-1:0] exp_vec;
    reg              int_en;
    reg              halted;

    // 12bit 手動ワンホットエンコード
    localparam [11:0]
        ST_IFETCH   = 12'b0000_0000_0001,
        ST_FETCH    = 12'b0000_0000_0010,
        ST_LD_WAIT  = 12'b0000_0000_0100,
        ST_LD_CAP   = 12'b0000_0000_1000,
        ST_STK_WAIT = 12'b0000_0001_0000,
        ST_STK_CAP  = 12'b0000_0010_0000,
        ST_DIV      = 12'b0000_0100_0000,
        ST_SWAP     = 12'b0000_1000_0000,
        ST_MUL      = 12'b0001_0000_0000,
        ST_MUL_ADD  = 12'b0010_0000_0000,
        ST_EXEC     = 12'b0100_0000_0000,
        ST_STK_WB   = 12'b1000_0000_0000;

    localparam [1:0]
        STK_OP_POP  = 2'd0,
        STK_OP_RET  = 2'd1,
        STK_OP_PEAK = 2'd2;

    reg [11:0] state;
    reg [4:0]  load_dst;
    reg [1:0]  stk_op;

    // コールスタック（BRAM 推論用: 同期ライト / 同期リード）
    (* ram_style = "block" *)
    reg [DATA_W-1:0] call_stack [0:STACK_DEPTH-1];
    reg [SP_W:0]     sp;

    reg              stk_we;
    reg [SP_W-1:0]   stk_waddr;
    reg [DATA_W-1:0] stk_wdata;
    reg [SP_W-1:0]   stk_raddr;
    reg [DATA_W-1:0] stk_rdata;
    reg [DATA_W-1:0] stk_cap_data;

    always @(posedge clk_sys) begin
        if (stk_we)
            call_stack[stk_waddr] <= stk_wdata;
        stk_rdata <= call_stack[stk_raddr];
    end

    // キャッシュ配列
    reg [DATA_W-1:0] cache_arr [0:CAC_SIZE-1];

    // SWAP 用一時レジスタ
    reg [4:0]        swap_dst;
    reg [DATA_W-1:0] swap_data;

    // MUL パイプライン用レジスタ
    reg [DATA_W-1:0] mul_a;
    reg [DATA_W-1:0] mul_b;
    reg [DATA_W-1:0] mul_ll;
    reg [15:0]       mul_lh;
    reg [15:0]       mul_hl;

    // マルチサイクル除算・剰余用レジスタ
    reg [5:0]        div_cnt;
    reg [DATA_W-1:0] div_rem;
    reg [DATA_W-1:0] div_quot;
    reg [DATA_W-1:0] div_divisor;
    reg              div_is_mod;

    wire [DATA_W-1:0] div_rem_next = {div_rem[DATA_W-2:0], div_quot[DATA_W-1]};
    wire [DATA_W:0]   div_sub      = {1'b0, div_rem_next} - {1'b0, div_divisor};

    // 命令デコード（ポートAから）
    wire [DATA_W-1:0] instr = instr_rdata;
    wire [4:0]  op    = instr[31:27];
    wire [4:0]  dst   = instr[26:22];
    wire [4:0]  srcA  = instr[21:17];
    wire [4:0]  srcB  = instr[16:12];
    wire [16:0] imm17 = instr[16:0];

    // FETCH段での事前デコード（OP_SWAPはフラッシュされるため除外）
    wire next_is_alu = (
        op == OP_ADD    || op == OP_SUB    ||
        op == OP_LSHIFT || op == OP_RSHIFT ||
        op == OP_AND    || op == OP_OR     ||
        op == OP_NOT    || op == OP_XOR    ||
        op == OP_INC    || op == OP_MOV    ||
        op == OP_LDI
    );

    // パイプラインレジスタ
    reg              exec_valid;
    reg              exec_is_alu;
    reg              exec_is_sub;
    reg              exec_is_inc;
    reg [4:0]        exec_op;
    reg [4:0]        exec_dst;
    reg [4:0]        exec_srcA;
    reg [16:0]       exec_imm17;
    reg [DATA_W-1:0] exec_a;
    reg [DATA_W-1:0] exec_b;
    reg [DATA_W-1:0] exec_dst_val;

    (* keep = "true", nomerge = "true" *) reg [DATA_W-1:0] exec_a_alu;

    // cache_arr 読み出し共通ワイヤー
    wire [DATA_W-1:0] reg_a   = cache_arr[srcA];
    wire [DATA_W-1:0] reg_b   = cache_arr[srcB];
    wire [DATA_W-1:0] reg_dst = cache_arr[dst];

    // --- 32bit 加減算器 ---
    wire [DATA_W-1:0] alu_a_mux   = exec_is_inc ? exec_dst_val : exec_a;
    wire [DATA_W-1:0] alu_b_mux   = exec_is_inc ? 32'd1 :
                                    exec_is_sub ? ~exec_b : exec_b;
    wire              alu_cin     = exec_is_sub;
    wire [DATA_W-1:0] alu_add_res = alu_a_mux + alu_b_mux + alu_cin;

    wire wb_en = exec_valid && exec_is_alu && (state == ST_EXEC);
    reg [DATA_W-1:0] wb_data;
    always @(*) begin
        case (exec_op)
            OP_ADD, OP_SUB, OP_INC: wb_data = alu_add_res;
            OP_LSHIFT:              wb_data = exec_a_alu << exec_b[4:0];
            OP_RSHIFT:              wb_data = exec_a_alu >> exec_b[4:0];
            OP_AND:                 wb_data = exec_a_alu & exec_b;
            OP_OR:                  wb_data = exec_a_alu | exec_b;
            OP_NOT:                 wb_data = ~exec_a_alu;
            OP_XOR:                 wb_data = exec_a_alu ^ exec_b;
            OP_MOV:                 wb_data = exec_a_alu;
            OP_LDI:                 wb_data = {{(DATA_W-17){1'b0}}, exec_imm17};
            default:                wb_data = {DATA_W{1'b0}};
        endcase
    end

    wire [DATA_W-1:0] fwd_a   = (wb_en && (srcA == exec_dst)) ? wb_data : reg_a;
    wire [DATA_W-1:0] fwd_b   = (wb_en && (srcB == exec_dst)) ? wb_data : reg_b;
    wire [DATA_W-1:0] fwd_dst = (wb_en && (dst  == exec_dst)) ? wb_data : reg_dst;

    // bench.v 互換モニタ
    assign dbg_ra     = cache_arr[0];
    assign dbg_rb     = cache_arr[1];
    assign dbg_pc     = pc;
    assign dbg_halted = halted;

    // ------------------------------------------------------------------------
    // 3. 割り込みブロック（別クロックドメイン）と CDC（ファンアウト分散用複製）
    // ------------------------------------------------------------------------
    reg int_latched;
    always @(posedge clk_int or negedge rst_n) begin
        if (!rst_n)
            int_latched <= 1'b0;
        else if (int_err_raw)
            int_latched <= 1'b1;
        else
            int_latched <= 1'b0;
    end

    reg int_sync1, int_sync2;
    (* keep = "true", nomerge = "true" *) reg int_pending_pc;
    (* keep = "true", nomerge = "true" *) reg int_pending_exec;
    (* keep = "true", nomerge = "true" *) reg int_pending_stk;
    (* keep = "true", nomerge = "true" *) reg int_pending_ctrl;

    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            int_sync1        <= 1'b0;
            int_sync2        <= 1'b0;
            int_pending_pc   <= 1'b0;
            int_pending_exec <= 1'b0;
            int_pending_stk  <= 1'b0;
            int_pending_ctrl <= 1'b0;
        end else begin
            int_sync1        <= int_latched;
            int_sync2        <= int_sync1;
            int_pending_pc   <= int_sync2 & int_en;
            int_pending_exec <= int_sync2 & int_en;
            int_pending_stk  <= int_sync2 & int_en;
            int_pending_ctrl <= int_sync2 & int_en;
        end
    end

    // ------------------------------------------------------------------------
    // 4. 処理ブロック
    // ------------------------------------------------------------------------
    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            pc              <= {ADDR_W{1'b0}};
            pc_plus1        <= {{(ADDR_W-1){1'b0}}, 1'b1};
            exp_vec         <= {ADDR_W{1'b0}};
            halted          <= 1'b0;
            int_en          <= 1'b0;
            sp              <= {(SP_W+1){1'b0}};
            state           <= ST_IFETCH;
            load_dst        <= 5'd0;
            stk_op          <= STK_OP_POP;
            stk_we          <= 1'b0;
            stk_waddr       <= {SP_W{1'b0}};
            stk_wdata       <= {DATA_W{1'b0}};
            stk_raddr       <= {SP_W{1'b0}};
            div_cnt         <= 6'd0;
            div_rem         <= {DATA_W{1'b0}};
            div_quot        <= {DATA_W{1'b0}};
            div_divisor     <= {DATA_W{1'b0}};
            div_is_mod      <= 1'b0;
            instr_addr      <= {ADDR_W{1'b0}};
            data_addr       <= {ADDR_W{1'b0}};
            data_wdata      <= {DATA_W{1'b0}};
            data_we         <= 1'b0;
            mem_flush       <= 1'b0;
            swap_dst        <= 5'd0;
            swap_data       <= {DATA_W{1'b0}};
            mul_a           <= {DATA_W{1'b0}};
            mul_b           <= {DATA_W{1'b0}};
            mul_ll          <= {DATA_W{1'b0}};
            mul_lh          <= 16'd0;
            mul_hl          <= 16'd0;
            exec_valid      <= 1'b0;
            exec_op         <= 5'd0;
            exec_dst        <= 5'd0;
            exec_srcA       <= 5'd0;
            exec_imm17      <= 17'd0;
            exec_a          <= {DATA_W{1'b0}};
            exec_a_alu      <= {DATA_W{1'b0}};
            exec_b          <= {DATA_W{1'b0}};
            exec_dst_val    <= {DATA_W{1'b0}};
            stk_cap_data    <= {DATA_W{1'b0}};
            exec_is_alu     <= 1'b0;
            exec_is_sub     <= 1'b0;
            exec_is_inc     <= 1'b0;
        end else begin
            data_we   <= 1'b0;
            mem_flush <= 1'b0;
            stk_we    <= 1'b0;

            case (state)
                // --- リセット直後・分岐直後: ポートAの命令出力を1clk待ち ---
                ST_IFETCH: begin
                    exec_valid <= 1'b0;
                    if (!halted) begin
                        instr_addr <= pc_plus1;
                        state      <= ST_FETCH;
                    end
                end

                // --- パイプライン充填: 最初の1命令目をラッチして ST_EXEC へ ---
                ST_FETCH: begin
                    exec_valid      <= 1'b1;
                    exec_is_alu     <= next_is_alu;
                    exec_op         <= op;
                    exec_is_sub     <= (op == OP_SUB);
                    exec_is_inc     <= (op == OP_INC);
                    exec_dst        <= dst;
                    exec_srcA       <= srcA;
                    exec_imm17      <= imm17;
                    exec_a          <= reg_a;
                    exec_a_alu      <= reg_a;
                    exec_b          <= reg_b;
                    exec_dst_val    <= reg_dst;
                    pc              <= pc_plus1;
                    pc_plus1        <= pc_plus1 + 1'b1;
                    instr_addr      <= pc_plus1 + 1'b1;
                    state           <= ST_EXEC;
                end

                // --- LD / LD_IND ---
                ST_LD_WAIT: begin
                    state <= ST_LD_CAP;
                end

                ST_LD_CAP: begin
                    cache_arr[load_dst] <= data_rdata;
                    instr_addr          <= pc;
                    state               <= ST_IFETCH;
                end

                // --- call_stack (BRAM) ---
                ST_STK_WAIT: begin
                    state <= ST_STK_CAP;
                end

                ST_STK_CAP: begin
                    stk_cap_data <= stk_rdata;
                    state        <= ST_STK_WB;
                end

                ST_STK_WB: begin
                    case (stk_op)
                        STK_OP_POP, STK_OP_PEAK: begin
                            cache_arr[load_dst] <= stk_cap_data;
                            instr_addr          <= pc;
                            state               <= ST_IFETCH;
                        end
                        STK_OP_RET: begin
                            pc         <= stk_cap_data[ADDR_W-1:0];
                            pc_plus1   <= stk_cap_data[ADDR_W-1:0] + 1'b1;
                            instr_addr <= stk_cap_data[ADDR_W-1:0];
                            state      <= ST_IFETCH;
                        end
                        default: begin
                            instr_addr <= pc;
                            state      <= ST_IFETCH;
                        end
                    endcase
                end

                // --- 除算・剰余（DIV / MOD 共通: 32クロック） ---
                ST_DIV: begin
                    if (div_divisor == {DATA_W{1'b0}}) begin
                        cache_arr[load_dst] <= {DATA_W{1'b0}};
                        instr_addr          <= pc;
                        state               <= ST_IFETCH;
                    end else if (div_cnt == 6'd0) begin
                        cache_arr[load_dst] <= div_is_mod ? div_rem : div_quot;
                        instr_addr          <= pc;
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

                // --- SWAP 2クロック目 ---
                ST_SWAP: begin
                    cache_arr[swap_dst] <= swap_data;
                    instr_addr          <= pc;
                    state               <= ST_IFETCH;
                end

                // --- MUL 2クロック目 ---
                ST_MUL: begin
                    mul_ll <= mul_a[15:0]  * mul_b[15:0];
                    mul_lh <= mul_a[15:0]  * mul_b[31:16];
                    mul_hl <= mul_a[31:16] * mul_b[15:0];
                    state  <= ST_MUL_ADD;
                end

                // --- MUL 3クロック目 ---
                ST_MUL_ADD: begin
                    cache_arr[load_dst] <= mul_ll + {mul_lh + mul_hl, 16'd0};
                    instr_addr          <= pc;
                    state               <= ST_IFETCH;
                end

                // --- オーバーラップ実行 (ST_EXEC) ---
                default: begin
                    // ========================================================
                    // (A) データ系・オペランド系（int_pending を見ずに更新）
                    //     data_we / state が立たなければ後続で無視されるため安全
                    // ========================================================
                    if (exec_valid) begin
                        case (exec_op)
                            OP_MUL: begin
                                mul_a    <= exec_a;
                                mul_b    <= exec_b;
                                load_dst <= exec_dst;
                            end
                            OP_DIV, OP_MOD: begin
                                load_dst    <= exec_dst;
                                div_is_mod  <= (exec_op == OP_MOD);
                                div_rem     <= {DATA_W{1'b0}};
                                div_quot    <= exec_a;
                                div_divisor <= exec_b;
                                div_cnt     <= 6'd32;
                            end
                            OP_SWAP: begin
                                swap_dst  <= exec_srcA;
                                swap_data <= exec_dst_val;
                            end
                            OP_ST: begin
                                data_addr  <= exec_dst_val[ADDR_W-1:0];
                                data_wdata <= exec_a;
                            end
                            OP_ST_ABS: begin
                                data_addr  <= exec_imm17[ADDR_W-1:0];
                                data_wdata <= exec_dst_val;
                            end
                            OP_LD: begin
                                data_addr <= exec_imm17[ADDR_W-1:0];
                                load_dst  <= exec_dst;
                            end
                            OP_LD_IND: begin
                                data_addr <= exec_a[ADDR_W-1:0];
                                load_dst  <= exec_dst;
                            end
                            OP_POP, OP_PEAK: begin
                                load_dst <= exec_dst;
                            end
                            default: ;
                        endcase
                    end

                    // ========================================================
                    // (B) PC / instr_addr 系（int_pending_pc で分岐）
                    // ========================================================
                    if (int_pending_pc) begin
                        pc         <= exp_vec;
                        pc_plus1   <= exp_vec + 1'b1;
                        instr_addr <= exp_vec;
                    end else begin
                        pc         <= pc_plus1;
                        pc_plus1   <= pc_plus1 + 1'b1;
                        instr_addr <= pc_plus1 + 1'b1;
                        if (exec_valid) begin
                            case (exec_op)
                                OP_MUL, OP_DIV, OP_MOD, OP_SWAP,
                                OP_LD, OP_LD_IND: begin
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    instr_addr <= pc;
                                end
                                OP_RET, OP_POP, OP_PEAK: if (sp > 0) begin
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    instr_addr <= pc;
                                end
                                OP_JMP, OP_CALL: begin
                                    pc         <= exec_imm17[ADDR_W-1:0];
                                    pc_plus1   <= exec_imm17[ADDR_W-1:0] + 1'b1;
                                    instr_addr <= exec_imm17[ADDR_W-1:0];
                                end
                                OP_IFEQ: if (exec_dst_val == exec_a) begin
                                    pc         <= exec_imm17[ADDR_W-1:0];
                                    pc_plus1   <= exec_imm17[ADDR_W-1:0] + 1'b1;
                                    instr_addr <= exec_imm17[ADDR_W-1:0];
                                end
                                OP_HLT: begin
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                end
                                default: ;
                            endcase
                        end
                    end

                    // ========================================================
                    // (C) パイプライン次命令ラッチ（int_pending_exec で分岐）
                    // ========================================================
                    if (int_pending_exec) begin
                        exec_valid <= 1'b0;
                    end else begin
                        exec_valid   <= 1'b1;
                        exec_is_alu  <= next_is_alu;
                        exec_op      <= op;
                        exec_is_sub  <= (op == OP_SUB);
                        exec_is_inc  <= (op == OP_INC);
                        exec_dst     <= dst;
                        exec_srcA    <= srcA;
                        exec_imm17   <= imm17;
                        exec_a       <= fwd_a;
                        exec_a_alu   <= fwd_a;
                        exec_b       <= fwd_b;
                        exec_dst_val <= fwd_dst;
                        if (exec_valid) begin
                            case (exec_op)
                                OP_MUL, OP_DIV, OP_MOD, OP_SWAP,
                                OP_JMP, OP_CALL, OP_HLT,
                                OP_LD, OP_LD_IND: begin
                                    exec_valid <= 1'b0;
                                end
                                OP_IFEQ: if (exec_dst_val == exec_a) begin
                                    exec_valid <= 1'b0;
                                end
                                OP_RET, OP_POP, OP_PEAK: if (sp > 0) begin
                                    exec_valid <= 1'b0;
                                end
                                default: ;
                            endcase
                        end
                    end

                    // ========================================================
                    // (D) スタック系（int_pending_stk で分岐）
                    // ========================================================
                    if (int_pending_stk) begin
                        if (sp < STACK_DEPTH) begin
                            stk_we    <= 1'b1;
                            stk_waddr <= sp[SP_W-1:0];
                            stk_wdata <= {{(DATA_W-ADDR_W){1'b0}}, pc};
                            sp        <= sp + 1'b1;
                        end
                    end else if (exec_valid) begin
                        case (exec_op)
                            OP_CALL: if (sp < STACK_DEPTH) begin
                                stk_we    <= 1'b1;
                                stk_waddr <= sp[SP_W-1:0];
                                stk_wdata <= {{(DATA_W-ADDR_W){1'b0}}, pc};
                                sp        <= sp + 1'b1;
                            end
                            OP_PUSH: if (sp < STACK_DEPTH) begin
                                stk_we    <= 1'b1;
                                stk_waddr <= sp[SP_W-1:0];
                                stk_wdata <= exec_dst_val;
                                sp        <= sp + 1'b1;
                            end
                            OP_RET: if (sp > 0) begin
                                sp        <= sp - 1'b1;
                                stk_raddr <= sp[SP_W-1:0] - 1'b1;
                                stk_op    <= STK_OP_RET;
                            end
                            OP_POP: if (sp > 0) begin
                                sp        <= sp - 1'b1;
                                stk_raddr <= sp[SP_W-1:0] - 1'b1;
                                stk_op    <= STK_OP_POP;
                            end
                            OP_PEAK: if (sp > 0) begin
                                stk_raddr <= sp[SP_W-1:0] - 1'b1;
                                stk_op    <= STK_OP_PEAK;
                            end
                            default: ;
                        endcase
                    end

                    // ========================================================
                    // (E) 制御・ライトバック系（int_pending_ctrl で分岐）
                    // ========================================================
                    if (int_pending_ctrl) begin
                        int_en <= 1'b0;
                        state  <= ST_IFETCH;
                    end else begin
                        state <= ST_EXEC;
                        if (exec_valid) begin
                            case (exec_op)
                                OP_ADD, OP_SUB, OP_LSHIFT, OP_RSHIFT,
                                OP_AND, OP_OR, OP_NOT, OP_XOR,
                                OP_INC, OP_MOV, OP_LDI: begin
                                    cache_arr[exec_dst] <= wb_data;
                                end
                                OP_SWAP: begin
                                    cache_arr[exec_dst] <= exec_a;
                                    state               <= ST_SWAP;
                                end
                                OP_MUL:          state <= ST_MUL;
                                OP_DIV, OP_MOD:  state <= ST_DIV;
                                OP_JMP, OP_CALL: state <= ST_IFETCH;
                                OP_IFEQ: if (exec_dst_val == exec_a) state <= ST_IFETCH;
                                OP_SETEXP:       exp_vec <= exec_imm17[ADDR_W-1:0];
                                OP_CLI:          int_en  <= 1'b0;
                                OP_STI:          int_en  <= 1'b1;
                                OP_HLT: begin
                                    halted <= 1'b1;
                                    state  <= ST_IFETCH;
                                end
                                OP_ST, OP_ST_ABS: data_we <= 1'b1;
                                OP_FLUSHMEM:      mem_flush <= 1'b1;
                                OP_LD, OP_LD_IND: state <= ST_LD_WAIT;
                                OP_RET, OP_POP, OP_PEAK: if (sp > 0) state <= ST_STK_WAIT;
                                default: ;
                            endcase
                        end
                    end
                end
            endcase
        end
    end
endmodule

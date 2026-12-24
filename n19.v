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
        OP_ADD      = 5'd0,  // c[dst] = c[srcA] + c[srcB]
        OP_SUB      = 5'd1,  // c[dst] = c[srcA] - c[srcB]
        OP_DIV      = 5'd2,  // c[dst] = c[srcA] / c[srcB]
        OP_MUL      = 5'd3,  // c[dst] = c[srcA] * c[srcB]
        OP_MOD      = 5'd4,  // c[dst] = c[srcA] % c[srcB]
        OP_LSHIFT   = 5'd5,  // c[dst] = c[srcA] << c[srcB][4:0]
        OP_RSHIFT   = 5'd6,  // c[dst] = c[srcA] >> c[srcB][4:0]
        OP_AND      = 5'd7,  // c[dst] = c[srcA] & c[srcB]
        OP_OR       = 5'd8,  // c[dst] = c[srcA] | c[srcB]
        OP_NOT      = 5'd9,  // c[dst] = ~c[srcA]
        OP_XOR      = 5'd10, // c[dst] = c[srcA] ^ c[srcB]
        OP_JMP      = 5'd11, // pc = imm17
        OP_IFEQ     = 5'd12, // if (c[dst] == c[srcA]) pc = imm17
        OP_SETEXP   = 5'd13, // exp_vec = imm17
        OP_ST       = 5'd14, // mem[c[dst]] = c[srcA]
        OP_LD       = 5'd15, // c[dst] = mem[imm17]
        OP_CALL     = 5'd16, // push(pc+1), pc = imm17
        OP_RET      = 5'd17, // pc = pop()
        OP_FLUSHMEM = 5'd18, // mem_flush = 1
        OP_FLUSHCAC = 5'd19, // (reserved)
        OP_POP      = 5'd20, // c[dst] = pop()
        OP_PUSH     = 5'd21, // push(c[dst])
        OP_CLI      = 5'd22, // int_en = 0
        OP_LD_IND   = 5'd23, // c[dst] = mem[c[srcA]]
        OP_LDI      = 5'd24, // c[dst] = imm17 (ゼロ拡張)
        OP_MOV      = 5'd25, // c[dst] = c[srcA]
        OP_ST_ABS   = 5'd26, // mem[imm17] = c[dst]
        OP_PEAK     = 5'd27, // c[dst] = stack[sp-1]
        OP_STI      = 5'd28, // int_en = 1
        OP_HLT      = 5'd29, // halt
        OP_SWAP     = 5'd30, // c[dst] <-> c[srcA]
        OP_INC      = 5'd31; // c[dst] = c[dst] + 1

    // ------------------------------------------------------------------------
    // 2. 内部レジスタ・メモリ系
    // ------------------------------------------------------------------------
    reg [ADDR_W-1:0] pc;
    reg [ADDR_W-1:0] pc_plus1; // pc + 2 加算器廃止用の事前計算レジスタ
    reg [ADDR_W-1:0] exp_vec;
    reg              int_en;
    reg              halted;

    // 12bit 手動ワンホットエンコード
    localparam [11:0]
        ST_IFETCH   = 12'b0000_0000_0001, // 分岐直後・リセット直後の1clk待ち
        ST_FETCH    = 12'b0000_0000_0010, // パイプライン充填: 1命令目をラッチ
        ST_LD_WAIT  = 12'b0000_0000_0100, // data_addr が RAM に届くのを待つ
        ST_LD_CAP   = 12'b0000_0000_1000, // DP16KD の出力を FF にラッチ
        ST_STK_WAIT = 12'b0000_0001_0000, // stk_raddr が BRAM に届くのを待つ
        ST_STK_CAP  = 12'b0000_0010_0000, // stk_rdata を取り込む
        ST_DIV      = 12'b0000_0100_0000, // 除算・剰余（マルチサイクル 32clk）
        ST_SWAP     = 12'b0000_1000_0000, // SWAP 2クロック目
        ST_MUL      = 12'b0001_0000_0000, // MUL 2クロック目（部分積を計算＆ラッチ）
        ST_MUL_ADD  = 12'b0010_0000_0000, // MUL 3クロック目（部分積を加算＆書き戻し）
        ST_EXEC     = 12'b0100_0000_0000, // オーバーラップ実行 (EXEC + 次命令FETCH)
        ST_STK_WB   = 12'b1000_0000_0000; // ラッチ済みデータを cache_arr / pc へ書き戻し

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

    // キャッシュ配列（レジスタ廃止用）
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

    // FETCH段での事前デコード（ST_EXECでの12個比較を削除）
    wire next_is_alu = (
        op == OP_ADD    || op == OP_SUB    ||
        op == OP_LSHIFT || op == OP_RSHIFT ||
        op == OP_AND    || op == OP_OR     ||
        op == OP_NOT    || op == OP_XOR    ||
        op == OP_INC    || op == OP_MOV    ||
        op == OP_LDI    || op == OP_SWAP
    );

    // パイプラインレジスタ
    reg              exec_valid;
    reg              exec_is_alu;
    reg              exec_is_sub; // OP_SUB かどうかの事前デコードFF
    reg              exec_is_inc; // OP_INC かどうかの事前デコードFF
    reg              exec_ifeq_taken;
    reg [4:0]        exec_op;
    reg [4:0]        exec_dst;
    reg [4:0]        exec_srcA;
    reg [16:0]       exec_imm17;
    reg [DATA_W-1:0] exec_a;
    reg [DATA_W-1:0] exec_b;
    reg [DATA_W-1:0] exec_dst_val;

    (* keep = "true" *) reg [DATA_W-1:0] exec_a_alu; // ALU / wb_data 専用複製
    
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
            OP_SWAP:                wb_data = exec_a_alu;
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
    // 3. 割り込みブロック（別クロックドメイン）と CDC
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

    reg int_sync1, int_sync2, int_pending;
    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            int_sync1   <= 1'b0;
            int_sync2   <= 1'b0;
            int_pending <= 1'b0;
        end else begin
            int_sync1   <= int_latched;
            int_sync2   <= int_sync1;
            int_pending <= int_sync2 & int_en; // 1clk FF で受けて制御パスを分離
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
            exec_ifeq_taken <= 1'b0;
        end else begin
            data_we   <= 1'b0;
            mem_flush <= 1'b0;
            stk_we    <= 1'b0;

            case (state)
                // --- リセット直後・分岐直後: ポートAの命令出力を1clk待ち ---
                ST_IFETCH: begin
                    exec_valid <= 1'b0;
                    instr_addr <= pc_plus1;
                    state      <= ST_FETCH;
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
                    exec_ifeq_taken <= (op == OP_IFEQ) && (reg_dst == reg_a);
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

                // --- オーバーラップ実行 (ST_EXEC: EXEC + 次命令FETCHを同時実行) ---
                default: begin
                    if (int_pending) begin
                        if (sp < STACK_DEPTH) begin
                            stk_we    <= 1'b1;
                            stk_waddr <= sp[SP_W-1:0];
                            stk_wdata <= {{(DATA_W-ADDR_W){1'b0}}, pc};
                            sp        <= sp + 1'b1;
                        end
                        pc         <= exp_vec;
                        pc_plus1   <= exp_vec + 1'b1;
                        instr_addr <= exp_vec;
                        int_en     <= 1'b0;
                        exec_valid <= 1'b0;
                        state      <= ST_IFETCH;
                    end else begin
                        // 次命令を同時にラッチ（フォワーディング適用）
                        exec_valid   <= 1'b1;
                        exec_is_alu  <= next_is_alu;
                        exec_op      <= op;
                        exec_is_sub <= (op == OP_SUB);
                        exec_is_inc <= (op == OP_INC);
                        exec_dst     <= dst;
                        exec_srcA    <= srcA;
                        exec_imm17   <= imm17;
                        exec_a       <= fwd_a;
                        exec_a_alu   <= fwd_a;
                        exec_b       <= fwd_b;
                        exec_dst_val <= fwd_dst;
                        pc           <= pc_plus1;
                        pc_plus1     <= pc_plus1 + 1'b1;
                        instr_addr   <= pc_plus1 + 1'b1;
                        state        <= ST_EXEC;
                        exec_ifeq_taken <= (op == OP_IFEQ) && (fwd_dst == fwd_a);

                        if (exec_valid) begin
                            case (exec_op)
                                // --- 1clk ALU（wb_data を流用） ---
                                OP_ADD, OP_SUB, OP_LSHIFT, OP_RSHIFT,
                                OP_AND, OP_OR, OP_NOT, OP_XOR,
                                OP_INC, OP_MOV, OP_LDI: begin
                                    cache_arr[exec_dst] <= wb_data;
                                end

                                // --- マルチサイクル命令（次命令フラッシュ + pc維持） ---
                                OP_MUL: begin
                                    mul_a      <= exec_a;
                                    mul_b      <= exec_b;
                                    load_dst   <= exec_dst;
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    exec_valid <= 1'b0;
                                    instr_addr <= pc;
                                    state      <= ST_MUL;
                                end
                                OP_DIV, OP_MOD: begin
                                    load_dst    <= exec_dst;
                                    div_is_mod  <= (exec_op == OP_MOD);
                                    div_rem     <= {DATA_W{1'b0}};
                                    div_quot    <= exec_a;
                                    div_divisor <= exec_b;
                                    div_cnt     <= 6'd32;
                                    pc          <= pc;
                                    pc_plus1    <= pc_plus1;
                                    exec_valid  <= 1'b0;
                                    instr_addr  <= pc;
                                    state       <= ST_DIV;
                                end
                                OP_SWAP: begin
                                    cache_arr[exec_dst] <= exec_a;
                                    swap_dst            <= exec_srcA;
                                    swap_data           <= exec_dst_val;
                                    pc                  <= pc;
                                    pc_plus1            <= pc_plus1;
                                    exec_valid          <= 1'b0;
                                    instr_addr          <= pc;
                                    state               <= ST_SWAP;
                                end

                                // --- 分岐・ジャンプ ---
                                OP_JMP: begin
                                    pc         <= exec_imm17[ADDR_W-1:0];
                                    pc_plus1   <= exec_imm17[ADDR_W-1:0] + 1'b1;
                                    instr_addr <= exec_imm17[ADDR_W-1:0];
                                    exec_valid <= 1'b0;
                                    state      <= ST_IFETCH;
                                end
                                
                                OP_IFEQ: if (exec_ifeq_taken) begin
                                    pc         <= exec_imm17[ADDR_W-1:0];
                                    pc_plus1   <= exec_imm17[ADDR_W-1:0] + 1'b1;
                                    instr_addr <= exec_imm17[ADDR_W-1:0];
                                    exec_valid <= 1'b0;
                                    state      <= ST_IFETCH;
                                end

                                // --- 割り込み制御 ---
                                OP_SETEXP: exp_vec <= exec_imm17[ADDR_W-1:0];
                                OP_CLI:    int_en  <= 1'b0;
                                OP_STI:    int_en  <= 1'b1;
                                OP_HLT: begin
                                    halted     <= 1'b1;
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    exec_valid <= 1'b0;
                                    state      <= ST_IFETCH;
                                end

                                // --- メモリ書き込み ---
                                OP_ST: begin
                                    data_addr  <= exec_dst_val[ADDR_W-1:0];
                                    data_wdata <= exec_a;
                                    data_we    <= 1'b1;
                                end
                                OP_ST_ABS: begin
                                    data_addr  <= exec_imm17[ADDR_W-1:0];
                                    data_wdata <= exec_dst_val;
                                    data_we    <= 1'b1;
                                end
                                OP_FLUSHMEM: mem_flush <= 1'b1;
                                OP_FLUSHCAC: ;

                                // --- メモリ読み出し ---
                                OP_LD: begin
                                    data_addr  <= exec_imm17[ADDR_W-1:0];
                                    load_dst   <= exec_dst;
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    exec_valid <= 1'b0;
                                    instr_addr <= pc;
                                    state      <= ST_LD_WAIT;
                                end
                                OP_LD_IND: begin
                                    data_addr  <= exec_a[ADDR_W-1:0];
                                    load_dst   <= exec_dst;
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    exec_valid <= 1'b0;
                                    instr_addr <= pc;
                                    state      <= ST_LD_WAIT;
                                end

                                // --- コールスタック操作 ---
                                OP_CALL: begin
                                    if (sp < STACK_DEPTH) begin
                                        stk_we    <= 1'b1;
                                        stk_waddr <= sp[SP_W-1:0];
                                        stk_wdata <= {{(DATA_W-ADDR_W){1'b0}}, pc};
                                        sp        <= sp + 1'b1;
                                    end
                                    pc         <= exec_imm17[ADDR_W-1:0];
                                    pc_plus1   <= exec_imm17[ADDR_W-1:0] + 1'b1;
                                    instr_addr <= exec_imm17[ADDR_W-1:0];
                                    exec_valid <= 1'b0;
                                    state      <= ST_IFETCH;
                                end
                                OP_RET: if (sp > 0) begin
                                    sp         <= sp - 1'b1;
                                    stk_raddr  <= sp[SP_W-1:0] - 1'b1;
                                    stk_op     <= STK_OP_RET;
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    exec_valid <= 1'b0;
                                    instr_addr <= pc;
                                    state      <= ST_STK_WAIT;
                                end
                                OP_PUSH: if (sp < STACK_DEPTH) begin
                                    stk_we    <= 1'b1;
                                    stk_waddr <= sp[SP_W-1:0];
                                    stk_wdata <= exec_dst_val;
                                    sp        <= sp + 1'b1;
                                end
                                OP_POP: if (sp > 0) begin
                                    sp         <= sp - 1'b1;
                                    stk_raddr  <= sp[SP_W-1:0] - 1'b1;
                                    load_dst   <= exec_dst;
                                    stk_op     <= STK_OP_POP;
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    exec_valid <= 1'b0;
                                    instr_addr <= pc;
                                    state      <= ST_STK_WAIT;
                                end
                                OP_PEAK: if (sp > 0) begin
                                    stk_raddr  <= sp[SP_W-1:0] - 1'b1;
                                    load_dst   <= exec_dst;
                                    stk_op     <= STK_OP_PEAK;
                                    pc         <= pc;
                                    pc_plus1   <= pc_plus1;
                                    exec_valid <= 1'b0;
                                    instr_addr <= pc;
                                    state      <= ST_STK_WAIT;
                                end

                                default: ;
                            endcase
                        end
                    end
                end
            endcase
        end
    end
endmodule

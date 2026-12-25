`timescale 1ns/1ps

// ============================================================================
// トップモジュール（bench.v 完全互換）
//   - n19_lite_core  : 100MHz+ 狙いの軽量高速コア（CPI≈1）
//   - n19_heavy_unit : 2clk=1step (ce_half) の重い演算専用ユニット
// ============================================================================
module n19_processor #(
    parameter DATA_W      = 32,
    parameter ADDR_W      = 12,
    parameter STACK_DEPTH = 256,
    parameter CAC_SIZE    = 32
)(
    input  wire              clk_sys,
    input  wire              rst_n,

    input  wire              clk_int,
    input  wire              int_err_raw,

    output wire [ADDR_W-1:0] instr_addr,
    input  wire [DATA_W-1:0] instr_rdata,

    output wire [ADDR_W-1:0] data_addr,
    output wire [DATA_W-1:0] data_wdata,
    output wire              data_we,
    output wire              mem_flush,
    input  wire [DATA_W-1:0] data_rdata,

    output wire [DATA_W-1:0] dbg_ra,
    output wire [DATA_W-1:0] dbg_rb,
    output wire [ADDR_W-1:0] dbg_pc,
    output wire              dbg_halted
);
    // コア ↔ 重い演算ユニット間インターフェース
    wire              heavy_req_valid;
    wire [4:0]        heavy_req_op;
    wire [DATA_W-1:0] heavy_req_a;
    wire [DATA_W-1:0] heavy_req_b;
    wire              heavy_resp_valid;
    wire [DATA_W-1:0] heavy_resp_data;

    n19_lite_core #(
        .DATA_W      (DATA_W),
        .ADDR_W      (ADDR_W),
        .STACK_DEPTH (STACK_DEPTH),
        .CAC_SIZE    (CAC_SIZE)
    ) u_lite_core (
        .clk_sys          (clk_sys),
        .rst_n            (rst_n),
        .clk_int          (clk_int),
        .int_err_raw      (int_err_raw),
        .instr_addr       (instr_addr),
        .instr_rdata      (instr_rdata),
        .data_addr        (data_addr),
        .data_wdata       (data_wdata),
        .data_we          (data_we),
        .mem_flush        (mem_flush),
        .data_rdata       (data_rdata),
        .heavy_req_valid  (heavy_req_valid),
        .heavy_req_op     (heavy_req_op),
        .heavy_req_a      (heavy_req_a),
        .heavy_req_b      (heavy_req_b),
        .heavy_resp_valid (heavy_resp_valid),
        .heavy_resp_data  (heavy_resp_data),
        .dbg_ra           (dbg_ra),
        .dbg_rb           (dbg_rb),
        .dbg_pc           (dbg_pc),
        .dbg_halted       (dbg_halted)
    );

    n19_heavy_unit #(
        .DATA_W (DATA_W)
    ) u_heavy_unit (
        .clk_sys    (clk_sys),
        .rst_n      (rst_n),
        .req_valid  (heavy_req_valid),
        .req_op     (heavy_req_op),
        .req_a      (heavy_req_a),
        .req_b      (heavy_req_b),
        .resp_valid (heavy_resp_valid),
        .resp_data  (heavy_resp_data)
    );
endmodule


// ============================================================================
// 1. 重い演算ユニット（同一クロック clk_sys、ce_half で 2clk = 1step 動作）
//    担当命令: MUL, DIV, MOD, LSHIFT, RSHIFT
// ============================================================================// ============================================================================
// 1. 重い演算ユニット（同一クロック clk_sys、ce_half で 2clk = 1step 動作）
//    担当命令: MUL (2step化), DIV, MOD, LSHIFT, RSHIFT
// ============================================================================
module n19_heavy_unit #(
    parameter DATA_W = 32
)(
    input  wire              clk_sys,
    input  wire              rst_n,

    input  wire              req_valid,
    input  wire [4:0]        req_op,
    input  wire [DATA_W-1:0] req_a,
    input  wire [DATA_W-1:0] req_b,

    output reg               resp_valid,
    output reg  [DATA_W-1:0] resp_data
);
    localparam [4:0]
        OP_DIV    = 5'd2,
        OP_MUL    = 5'd3,
        OP_MOD    = 5'd4,
        OP_LSHIFT = 5'd5,
        OP_RSHIFT = 5'd6;

    localparam [2:0]
        H_IDLE    = 3'd0,
        H_SHIFT   = 3'd1,
        H_MUL     = 3'd2,
        H_DIV     = 3'd3,
        H_DONE    = 3'd4,
        H_MUL_ADD = 3'd5;

    // 2クロックに1回だけ 1 になるイネーブル（重い演算の 1step = clk_sys の 2clk）
    reg ce_half;
    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n)
            ce_half <= 1'b0;
        else
            ce_half <= ~ce_half;
    end

    // リクエストは 1clk パルスでも取りこぼさないよう高速側でラッチ
    reg              pending;
    reg [4:0]        op_lat;
    reg [DATA_W-1:0] a_lat;
    reg [DATA_W-1:0] b_lat;

    // MUL 部分積パイプライン用レジスタ
    reg [DATA_W-1:0] mul_ll;
    reg [15:0]       mul_lh;
    reg [15:0]       mul_hl;

    reg [2:0]        h_state;
    reg [5:0]        div_cnt;
    reg [DATA_W-1:0] div_rem;
    reg [DATA_W-1:0] div_quot;
    reg [DATA_W-1:0] div_divisor;
    reg              div_is_mod;

    wire [DATA_W-1:0] div_rem_next = {div_rem[DATA_W-2:0], div_quot[DATA_W-1]};
    wire [DATA_W:0]   div_sub      = {1'b0, div_rem_next} - {1'b0, div_divisor};

    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            pending    <= 1'b0;
            h_state    <= H_IDLE;
            resp_valid <= 1'b0;
            resp_data  <= {DATA_W{1'b0}};
        end else begin
            resp_valid <= 1'b0;

            // リクエスト受け付け（clk_sys の毎クロックで監視）
            if (req_valid) begin
                pending <= 1'b1;
                op_lat  <= req_op;
                a_lat   <= req_a;
                b_lat   <= req_b;
            end

            // 重い演算ステートマシンは 2クロックに1回（ce_half）だけ進む
            if (ce_half) begin
                case (h_state)
                    H_IDLE: begin
                        if (pending) begin
                            pending <= 1'b0;
                            case (op_lat)
                                OP_LSHIFT, OP_RSHIFT: h_state <= H_SHIFT;
                                OP_MUL:               h_state <= H_MUL;
                                OP_DIV, OP_MOD: begin
                                    div_is_mod  <= (op_lat == OP_MOD);
                                    div_rem     <= {DATA_W{1'b0}};
                                    div_quot    <= a_lat;
                                    div_divisor <= b_lat;
                                    div_cnt     <= 6'd32;
                                    h_state     <= H_DIV;
                                end
                                default: begin
                                    resp_data  <= {DATA_W{1'b0}};
                                    resp_valid <= 1'b1;
                                end
                            endcase
                        end
                    end

                    H_SHIFT: begin
                        resp_data <= (op_lat == OP_RSHIFT) ? (a_lat >> b_lat[4:0])
                                                           : (a_lat << b_lat[4:0]);
                        h_state   <= H_DONE;
                    end

                    // MUL 1ステップ目: 部分積を計算して FF にラッチ
                    H_MUL: begin
                        mul_ll  <= a_lat[15:0]  * b_lat[15:0];
                        mul_lh  <= a_lat[15:0]  * b_lat[31:16];
                        mul_hl  <= a_lat[31:16] * b_lat[15:0];
                        h_state <= H_MUL_ADD;
                    end

                    // MUL 2ステップ目: 部分積を加算して出力
                    H_MUL_ADD: begin
                        resp_data <= mul_ll + {mul_lh + mul_hl, 16'd0};
                        h_state   <= H_DONE;
                    end

                    H_DIV: begin
                        if (div_divisor == {DATA_W{1'b0}}) begin
                            resp_data <= {DATA_W{1'b0}};
                            h_state   <= H_DONE;
                        end else if (div_cnt == 6'd0) begin
                            resp_data <= div_is_mod ? div_rem : div_quot;
                            h_state   <= H_DONE;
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

                    H_DONE: begin
                        resp_valid <= 1'b1;
                        h_state    <= H_IDLE;
                    end

                    default: h_state <= H_IDLE;
                endcase
            end
        end
    end
endmodule


// ============================================================================
// 2. 軽量・高速コア（100MHz+ 狙い、CPI ≈ 1）
//    担当命令: ADD, SUB, AND, OR, NOT, XOR, INC, MOV, LDI, SWAP,
//              JMP, IFEQ, CALL, RET, PUSH, POP, PEAK, LD, LD_IND, ST, ST_ABS,
//              SETEXP, CLI, STI, FLUSHMEM, FLUSHCAC, HLT
// ============================================================================
module n19_lite_core #(
    parameter DATA_W      = 32,
    parameter ADDR_W      = 12,
    parameter STACK_DEPTH = 256,
    parameter CAC_SIZE    = 32
)(
    input  wire              clk_sys,
    input  wire              rst_n,

    input  wire              clk_int,
    input  wire              int_err_raw,

    output reg  [ADDR_W-1:0] instr_addr,
    input  wire [DATA_W-1:0] instr_rdata,

    output reg  [ADDR_W-1:0] data_addr,
    output reg  [DATA_W-1:0] data_wdata,
    output reg               data_we,
    output reg               mem_flush,
    input  wire [DATA_W-1:0] data_rdata,

    // 重い演算ユニットへのオフロード I/F
    output reg               heavy_req_valid,
    output reg  [4:0]        heavy_req_op,
    output reg  [DATA_W-1:0] heavy_req_a,
    output reg  [DATA_W-1:0] heavy_req_b,
    input  wire              heavy_resp_valid,
    input  wire [DATA_W-1:0] heavy_resp_data,

    output wire [DATA_W-1:0] dbg_ra,
    output wire [DATA_W-1:0] dbg_rb,
    output wire [ADDR_W-1:0] dbg_pc,
    output wire              dbg_halted
);
    function integer clog2;
        input integer value;
        begin
            value = value - 1;
            for (clog2 = 0; value > 0; clog2 = clog2 + 1)
                value = value >> 1;
        end
    endfunction

    localparam SP_W = clog2(STACK_DEPTH);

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

    reg [ADDR_W-1:0] pc;
    reg [ADDR_W-1:0] pc_plus1;
    reg [ADDR_W-1:0] exp_vec;
    reg              int_en;
    reg              halted;

    localparam [9:0]
        ST_IFETCH     = 10'b00_0000_0001,
        ST_FETCH      = 10'b00_0000_0010,
        ST_LD_WAIT    = 10'b00_0000_0100,
        ST_LD_CAP     = 10'b00_0000_1000,
        ST_STK_WAIT   = 10'b00_0001_0000,
        ST_STK_CAP    = 10'b00_0010_0000,
        ST_STK_WB     = 10'b00_0100_0000,
        ST_SWAP       = 10'b00_1000_0000,
        ST_HEAVY_WAIT = 10'b01_0000_0000,
        ST_EXEC       = 10'b10_0000_0000;

    localparam [1:0]
        STK_OP_POP  = 2'd0,
        STK_OP_RET  = 2'd1,
        STK_OP_PEAK = 2'd2;

    reg [9:0] state;
    reg [4:0] load_dst;
    reg [1:0] stk_op;

    // コールスタック（BRAM 推論用）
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

    reg [DATA_W-1:0] cache_arr [0:CAC_SIZE-1];
    reg [4:0]        swap_dst;
    reg [DATA_W-1:0] swap_data;

    wire [DATA_W-1:0] instr = instr_rdata;
    wire [4:0]  op    = instr[31:27];
    wire [4:0]  dst   = instr[26:22];
    wire [4:0]  srcA  = instr[21:17];
    wire [4:0]  srcB  = instr[16:12];
    wire [16:0] imm17 = instr[16:0];

    wire next_is_alu = (
        op == OP_ADD || op == OP_SUB ||
        op == OP_AND || op == OP_OR  ||
        op == OP_NOT || op == OP_XOR ||
        op == OP_INC || op == OP_MOV ||
        op == OP_LDI
    );
    wire next_is_heavy = (
        op == OP_MUL    || op == OP_DIV    || op == OP_MOD ||
        op == OP_LSHIFT || op == OP_RSHIFT
    );

    reg              exec_valid;
    reg              exec_is_alu;
    reg              exec_is_sub;
    reg              exec_is_hlt;
    reg              exec_is_flush;
    reg              exec_is_st;
    reg              exec_is_st_abs;
    reg              exec_is_ld;
    reg              exec_is_ld_ind;
    reg              exec_is_heavy;
    reg              exec_is_swap;
    reg              exec_is_jmp;
    reg              exec_is_ifeq;
    reg              exec_is_call;
    reg              exec_is_ret;
    reg              exec_is_push;
    reg              exec_is_pop;
    reg              exec_is_peak;
    reg              exec_is_setexp;
    reg              exec_is_cli;
    reg              exec_is_sti;

    reg [4:0]        exec_op;
    reg [4:0]        exec_dst;
    reg [4:0]        exec_srcA;
    reg [16:0]       exec_imm17;
    reg [DATA_W-1:0] exec_a;
    reg [DATA_W-1:0] exec_b;
    reg [DATA_W-1:0] exec_dst_val;

    wire [DATA_W-1:0] reg_a   = cache_arr[srcA];
    wire [DATA_W-1:0] reg_b   = cache_arr[srcB];
    wire [DATA_W-1:0] reg_dst = cache_arr[dst];

    // CCU2C に直結
    wire [DATA_W-1:0] alu_add_res = exec_a + exec_b + exec_is_sub;

    wire wb_en = exec_valid && exec_is_alu && (state == ST_EXEC);
    reg [DATA_W-1:0] wb_data;
    always @(*) begin
        case (exec_op)
            OP_ADD, OP_SUB, OP_INC: wb_data = alu_add_res;
            OP_AND:                 wb_data = exec_a & exec_b;
            OP_OR:                  wb_data = exec_a | exec_b;
            OP_NOT:                 wb_data = ~exec_a;
            OP_XOR:                 wb_data = exec_a ^ exec_b;
            OP_MOV:                 wb_data = exec_a;
            OP_LDI:                 wb_data = {{(DATA_W-17){1'b0}}, exec_imm17};
            default:                wb_data = {DATA_W{1'b0}};
        endcase
    end

    wire [DATA_W-1:0] fwd_a   = (wb_en && (srcA == exec_dst)) ? wb_data : reg_a;
    wire [DATA_W-1:0] fwd_b   = (wb_en && (srcB == exec_dst)) ? wb_data : reg_b;
    wire [DATA_W-1:0] fwd_dst = (wb_en && (dst  == exec_dst)) ? wb_data : reg_dst;

    assign dbg_ra     = cache_arr[0];
    assign dbg_rb     = cache_arr[1];
    assign dbg_pc     = pc;
    assign dbg_halted = halted;

    // 割り込み CDC
    reg int_latched;
    always @(posedge clk_int or negedge rst_n) begin
        if (!rst_n)
            int_latched <= 1'b0;
        else
            int_latched <= int_err_raw;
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
            int_pending <= int_sync2 & int_en;
        end
    end

    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            pc              <= {ADDR_W{1'b0}};
            pc_plus1        <= {{(ADDR_W-1){1'b0}}, 1'b1};
            exp_vec         <= {ADDR_W{1'b0}};
            halted          <= 1'b0;
            int_en          <= 1'b0;
            sp              <= {(SP_W+1){1'b0}};
            state           <= ST_IFETCH;
            exec_valid      <= 1'b0;
            instr_addr      <= {ADDR_W{1'b0}};
            data_we         <= 1'b0;
            mem_flush       <= 1'b0;
            stk_we          <= 1'b0;
            heavy_req_valid <= 1'b0;
        end else begin
            data_we         <= 1'b0;
            mem_flush       <= 1'b0;
            stk_we          <= 1'b0;
            heavy_req_valid <= 1'b0;

            case (state)
                ST_IFETCH: begin
                    exec_valid <= 1'b0;
                    if (!halted) begin
                        instr_addr <= pc_plus1;
                        state      <= ST_FETCH;
                    end
                end

                ST_FETCH: begin
                    exec_valid     <= 1'b1;
                    exec_is_alu    <= next_is_alu;
                    exec_is_sub    <= (op == OP_SUB);
                    exec_is_hlt    <= (op == OP_HLT);
                    exec_is_flush  <= (op == OP_FLUSHMEM);
                    exec_is_st     <= (op == OP_ST);
                    exec_is_st_abs <= (op == OP_ST_ABS);
                    exec_is_ld     <= (op == OP_LD);
                    exec_is_ld_ind <= (op == OP_LD_IND);
                    exec_is_heavy  <= next_is_heavy;
                    exec_is_swap   <= (op == OP_SWAP);
                    exec_is_jmp    <= (op == OP_JMP);
                    exec_is_ifeq   <= (op == OP_IFEQ);
                    exec_is_call   <= (op == OP_CALL);
                    exec_is_ret    <= (op == OP_RET);
                    exec_is_push   <= (op == OP_PUSH);
                    exec_is_pop    <= (op == OP_POP);
                    exec_is_peak   <= (op == OP_PEAK);
                    exec_is_setexp <= (op == OP_SETEXP);
                    exec_is_cli    <= (op == OP_CLI);
                    exec_is_sti    <= (op == OP_STI);

                    exec_op        <= op;
                    exec_dst       <= dst;
                    exec_srcA      <= srcA;
                    exec_imm17     <= imm17;
                    exec_a         <= (op == OP_INC) ? reg_dst : reg_a;
                    exec_b         <= (op == OP_INC) ? 32'd1   :
                                      (op == OP_SUB) ? ~reg_b  : reg_b;
                    exec_dst_val   <= reg_dst;
                    pc             <= pc_plus1;
                    pc_plus1       <= pc_plus1 + 1'b1;
                    instr_addr     <= pc_plus1 + 1'b1;
                    state          <= ST_EXEC;
                end

                ST_LD_WAIT: state <= ST_LD_CAP;

                ST_LD_CAP: begin
                    cache_arr[load_dst] <= data_rdata;
                    instr_addr          <= pc;
                    state               <= ST_IFETCH;
                end

                ST_STK_WAIT: state <= ST_STK_CAP;

                ST_STK_CAP: begin
                    stk_cap_data <= stk_rdata;
                    state        <= ST_STK_WB;
                end

                ST_STK_WB: begin
                    case (stk_op)
                        STK_OP_POP, STK_OP_PEAK: begin
                            cache_arr[load_dst] <= stk_cap_data;
                            instr_addr          <= pc;
                        end
                        STK_OP_RET: begin
                            pc         <= stk_cap_data[ADDR_W-1:0];
                            pc_plus1   <= stk_cap_data[ADDR_W-1:0] + 1'b1;
                            instr_addr <= stk_cap_data[ADDR_W-1:0];
                        end
                        default: instr_addr <= pc;
                    endcase
                    state <= ST_IFETCH;
                end

                ST_SWAP: begin
                    cache_arr[swap_dst] <= swap_data;
                    instr_addr          <= pc;
                    state               <= ST_IFETCH;
                end

                ST_HEAVY_WAIT: begin
                    if (heavy_resp_valid) begin
                        cache_arr[load_dst] <= heavy_resp_data;
                        instr_addr          <= pc;
                        state               <= ST_IFETCH;
                    end
                end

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
                        exec_valid     <= 1'b1;
                        exec_is_alu    <= next_is_alu;
                        exec_is_sub    <= (op == OP_SUB);
                        exec_is_hlt    <= (op == OP_HLT);
                        exec_is_flush  <= (op == OP_FLUSHMEM);
                        exec_is_st     <= (op == OP_ST);
                        exec_is_st_abs <= (op == OP_ST_ABS);
                        exec_is_ld     <= (op == OP_LD);
                        exec_is_ld_ind <= (op == OP_LD_IND);
                        exec_is_heavy  <= next_is_heavy;
                        exec_is_swap   <= (op == OP_SWAP);
                        exec_is_jmp    <= (op == OP_JMP);
                        exec_is_ifeq   <= (op == OP_IFEQ);
                        exec_is_call   <= (op == OP_CALL);
                        exec_is_ret    <= (op == OP_RET);
                        exec_is_push   <= (op == OP_PUSH);
                        exec_is_pop    <= (op == OP_POP);
                        exec_is_peak   <= (op == OP_PEAK);
                        exec_is_setexp <= (op == OP_SETEXP);
                        exec_is_cli    <= (op == OP_CLI);
                        exec_is_sti    <= (op == OP_STI);

                        exec_op        <= op;
                        exec_dst       <= dst;
                        exec_srcA      <= srcA;
                        exec_imm17     <= imm17;
                        exec_a         <= (op == OP_INC) ? fwd_dst : fwd_a;
                        exec_b         <= (op == OP_INC) ? 32'd1   :
                                          (op == OP_SUB) ? ~fwd_b  : fwd_b;
                        exec_dst_val   <= fwd_dst;
                        pc             <= pc_plus1;
                        pc_plus1       <= pc_plus1 + 1'b1;
                        instr_addr     <= pc_plus1 + 1'b1;
                        state          <= ST_EXEC;

                        if (exec_valid) begin
                            // ★ data_we / mem_flush / halted は 1bit フラグ直結（else if の外に隔離）
                            data_we   <= exec_is_st | exec_is_st_abs;
                            mem_flush <= exec_is_flush;
                            if (exec_is_hlt)
                                halted <= 1'b1;

                            if (exec_is_alu) begin
                                cache_arr[exec_dst] <= wb_data;
                            end else if (exec_is_heavy) begin
                                heavy_req_valid <= 1'b1;
                                heavy_req_op    <= exec_op;
                                heavy_req_a     <= exec_a;
                                heavy_req_b     <= exec_b;
                                load_dst        <= exec_dst;
                                pc              <= pc;
                                pc_plus1        <= pc_plus1;
                                exec_valid      <= 1'b0;
                                instr_addr      <= pc;
                                state           <= ST_HEAVY_WAIT;
                            end else if (exec_is_swap) begin
                                cache_arr[exec_dst] <= exec_a;
                                swap_dst            <= exec_srcA;
                                swap_data           <= exec_dst_val;
                                pc                  <= pc;
                                pc_plus1            <= pc_plus1;
                                exec_valid          <= 1'b0;
                                instr_addr          <= pc;
                                state               <= ST_SWAP;
                            end else if (exec_is_jmp) begin
                                pc         <= exec_imm17[ADDR_W-1:0];
                                pc_plus1   <= exec_imm17[ADDR_W-1:0] + 1'b1;
                                instr_addr <= exec_imm17[ADDR_W-1:0];
                                exec_valid <= 1'b0;
                                state      <= ST_IFETCH;
                            end else if (exec_is_setexp) begin
                                exp_vec <= exec_imm17[ADDR_W-1:0];
                            end else if (exec_is_cli) begin
                                int_en <= 1'b0;
                            end else if (exec_is_sti) begin
                                int_en <= 1'b1;
                            end else if (exec_is_hlt) begin
                                pc         <= pc;
                                pc_plus1   <= pc_plus1;
                                exec_valid <= 1'b0;
                                state      <= ST_IFETCH;
                            end else if (exec_is_st) begin
                                data_addr  <= exec_dst_val[ADDR_W-1:0];
                                data_wdata <= exec_a;
                            end else if (exec_is_st_abs) begin
                                data_addr  <= exec_imm17[ADDR_W-1:0];
                                data_wdata <= exec_dst_val;
                            end else if (exec_is_flush) begin
                                ;
                            end else if (exec_is_ld) begin
                                data_addr  <= exec_imm17[ADDR_W-1:0];
                                load_dst   <= exec_dst;
                                pc         <= pc;
                                pc_plus1   <= pc_plus1;
                                exec_valid <= 1'b0;
                                instr_addr <= pc;
                                state      <= ST_LD_WAIT;
                            end else if (exec_is_ld_ind) begin
                                data_addr  <= exec_a[ADDR_W-1:0];
                                load_dst   <= exec_dst;
                                pc         <= pc;
                                pc_plus1   <= pc_plus1;
                                exec_valid <= 1'b0;
                                instr_addr <= pc;
                                state      <= ST_LD_WAIT;
                            end else if (exec_is_call) begin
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
                            end else if (exec_is_ret && (sp > 0)) begin
                                sp         <= sp - 1'b1;
                                stk_raddr  <= sp[SP_W-1:0] - 1'b1;
                                stk_op     <= STK_OP_RET;
                                pc         <= pc;
                                pc_plus1   <= pc_plus1;
                                exec_valid <= 1'b0;
                                instr_addr <= pc;
                                state      <= ST_STK_WAIT;
                            end else if (exec_is_push && (sp < STACK_DEPTH)) begin
                                stk_we    <= 1'b1;
                                stk_waddr <= sp[SP_W-1:0];
                                stk_wdata <= exec_dst_val;
                                sp        <= sp + 1'b1;
                            end else if (exec_is_pop && (sp > 0)) begin
                                sp         <= sp - 1'b1;
                                stk_raddr  <= sp[SP_W-1:0] - 1'b1;
                                load_dst   <= exec_dst;
                                stk_op     <= STK_OP_POP;
                                pc         <= pc;
                                pc_plus1   <= pc_plus1;
                                exec_valid <= 1'b0;
                                instr_addr <= pc;
                                state      <= ST_STK_WAIT;
                            end else if (exec_is_peak && (sp > 0)) begin
                                stk_raddr  <= sp[SP_W-1:0] - 1'b1;
                                load_dst   <= exec_dst;
                                stk_op     <= STK_OP_PEAK;
                                pc         <= pc;
                                pc_plus1   <= pc_plus1;
                                exec_valid <= 1'b0;
                                instr_addr <= pc;
                                state      <= ST_STK_WAIT;
                            end else if (exec_is_ifeq && (exec_dst_val == exec_a)) begin
                                // ★ 32bit 比較を伴う分岐を else if の最末尾へ隔離
                                pc         <= exec_imm17[ADDR_W-1:0];
                                pc_plus1   <= exec_imm17[ADDR_W-1:0] + 1'b1;
                                instr_addr <= exec_imm17[ADDR_W-1:0];
                                exec_valid <= 1'b0;
                                state      <= ST_IFETCH;
                            end
                        end
                    end
                end
            endcase
        end
    end
endmodule

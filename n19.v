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

    // 外部メモリ
    output reg  [ADDR_W-1:0] mem_addr,
    output reg  [DATA_W-1:0] mem_wdata,
    output reg               mem_we,
    output reg               mem_flush,
    input  wire [DATA_W-1:0] mem_rdata,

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
    //    [31:27] op (5b)
    //    [26:22] dst (5b)
    //    [21:17] srcA (5b)
    //    [16:12] srcB (5b)  /  [16:0] imm17 (17b)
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
    reg [ADDR_W-1:0] exp_vec;
    reg              int_en;
    reg              halted;

    localparam [1:0]
        ST_FETCH    = 2'd0,
        ST_MEM_WAIT = 2'd1,
        ST_RELOAD   = 2'd2,
        ST_IFETCH   = 2'd3;

    reg [1:0] state;
    reg [4:0] load_dst;    // メモリ読み出し結果を書き込むキャッシュ番号
    reg       mem_read_en;

    // コールスタック
    reg [DATA_W-1:0] call_stack [0:STACK_DEPTH-1];
    reg [SP_W:0]     sp;

    // キャッシュ配列（レジスタ廃止のためこれが唯一の作業領域）
    reg [DATA_W-1:0] cache_arr [0:CAC_SIZE-1];

    // 命令デコード
    wire [DATA_W-1:0] instr = mem_rdata;
    wire [4:0]  op    = instr[31:27];
    wire [4:0]  dst   = instr[26:22];
    wire [4:0]  srcA  = instr[21:17];
    wire [4:0]  srcB  = instr[16:12];
    wire [16:0] imm17 = instr[16:0];

    // bench.v 互換モニタ（c0, c1 の値を出す）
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

    wire int_trigger = int_sync2 & int_en;

    // ------------------------------------------------------------------------
    // 4. 処理ブロック
    // ------------------------------------------------------------------------
    integer i;
    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < CAC_SIZE; i = i + 1)
                cache_arr[i] <= {DATA_W{1'b0}};
            pc          <= {ADDR_W{1'b0}};
            exp_vec     <= {ADDR_W{1'b0}};
            halted      <= 1'b0;
            int_en      <= 1'b0;
            sp          <= {(SP_W+1){1'b0}};
            state       <= ST_IFETCH;
            load_dst    <= 5'd0;
            mem_read_en <= 1'b0;
            mem_we      <= 1'b0;
            mem_flush   <= 1'b0;
            mem_addr    <= {ADDR_W{1'b0}};
            mem_wdata   <= {DATA_W{1'b0}};
        end else begin
            mem_we    <= 1'b0;
            mem_flush <= 1'b0;

            case (state)
                // --- 1clk目: 同期RAMがデータアドレスをサンプリング ---
                ST_MEM_WAIT: begin
                    mem_addr <= pc;         // 次のクロックで ram[pc] を読ませる
                    state    <= ST_RELOAD;
                end

                // --- 2clk目: データ読み出し完了（必要なら cache_arr へ） ---
                ST_RELOAD: begin
                    if (mem_read_en) begin
                        cache_arr[load_dst] <= mem_rdata;
                        mem_read_en         <= 1'b0;
                    end
                    mem_addr <= pc;         // 念のためもう一度 pc を出す
                    state    <= ST_IFETCH;
                end

                // --- 3clk目: ram[pc] が mem_rdata に出るのを待ちつつ、pc+1 を先読み ---
                ST_IFETCH: begin
                    mem_addr <= pc + 1'b1;
                    state    <= ST_FETCH;
                end

                // --- 通常実行（ST_FETCH: mem_rdata には ram[pc] が揃っている） ---
                default: begin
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
                        pc       <= pc + 1'b1;
                        mem_addr <= pc + 2'd2;
                        state    <= ST_FETCH;

                        case (op)
                            // --- 演算・ビット操作 ---
                            OP_ADD:    cache_arr[dst] <= cache_arr[srcA] + cache_arr[srcB];
                            OP_SUB:    cache_arr[dst] <= cache_arr[srcA] - cache_arr[srcB];
                            OP_MUL:    cache_arr[dst] <= cache_arr[srcA] * cache_arr[srcB];
                            OP_DIV:    cache_arr[dst] <= (cache_arr[srcB] != 0) ? (cache_arr[srcA] / cache_arr[srcB]) : 0;
                            OP_MOD:    cache_arr[dst] <= (cache_arr[srcB] != 0) ? (cache_arr[srcA] % cache_arr[srcB]) : 0;
                            OP_LSHIFT: cache_arr[dst] <= cache_arr[srcA] << cache_arr[srcB][4:0];
                            OP_RSHIFT: cache_arr[dst] <= cache_arr[srcA] >> cache_arr[srcB][4:0];
                            OP_AND:    cache_arr[dst] <= cache_arr[srcA] & cache_arr[srcB];
                            OP_OR:     cache_arr[dst] <= cache_arr[srcA] | cache_arr[srcB];
                            OP_NOT:    cache_arr[dst] <= ~cache_arr[srcA];
                            OP_XOR:    cache_arr[dst] <= cache_arr[srcA] ^ cache_arr[srcB];
                            OP_INC:    cache_arr[dst] <= cache_arr[dst] + 32'd1;
                            OP_MOV:    cache_arr[dst] <= cache_arr[srcA];
                            OP_SWAP: begin
                                cache_arr[dst]  <= cache_arr[srcA];
                                cache_arr[srcA] <= cache_arr[dst];
                            end
                            OP_LDI:    cache_arr[dst] <= {{(DATA_W-17){1'b0}}, imm17};

                            // --- 制御・ジャンプ ---
                            OP_JMP: begin
                                pc       <= imm17[ADDR_W-1:0];
                                mem_addr <= imm17[ADDR_W-1:0];
                                state    <= ST_RELOAD;
                            end
                            OP_IFEQ: if (cache_arr[dst] == cache_arr[srcA]) begin
                                pc       <= imm17[ADDR_W-1:0];
                                mem_addr <= imm17[ADDR_W-1:0];
                                state    <= ST_RELOAD;
                            end

                            // --- 割り込み制御 ---
                            OP_SETEXP: exp_vec <= imm17[ADDR_W-1:0];
                            OP_CLI:    int_en  <= 1'b0;
                            OP_STI:    int_en  <= 1'b1;
                            OP_HLT: begin
                                halted <= 1'b1;
                                pc     <= pc;
                                state  <= ST_FETCH;
                            end

                            // --- メモリ書き込み ---
                            OP_ST: begin
                                mem_addr    <= cache_arr[dst][ADDR_W-1:0];
                                mem_wdata   <= cache_arr[srcA];
                                mem_we      <= 1'b1;
                                mem_read_en <= 1'b0;
                                state       <= ST_MEM_WAIT;
                            end
                            OP_ST_ABS: begin
                                mem_addr    <= imm17[ADDR_W-1:0];
                                mem_wdata   <= cache_arr[dst];
                                mem_we      <= 1'b1;
                                mem_read_en <= 1'b0;
                                state       <= ST_MEM_WAIT;
                            end
                            OP_FLUSHMEM: mem_flush <= 1'b1;
                            OP_FLUSHCAC: ;

                            // --- メモリ読み出し ---
                            OP_LD: begin
                                mem_addr    <= imm17[ADDR_W-1:0];
                                load_dst    <= dst;
                                mem_read_en <= 1'b1;
                                state       <= ST_MEM_WAIT;
                            end
                            OP_LD_IND: begin
                                mem_addr    <= cache_arr[srcA][ADDR_W-1:0];
                                load_dst    <= dst;
                                mem_read_en <= 1'b1;
                                state       <= ST_MEM_WAIT;
                            end

                            // --- コールスタック操作 ---
                            OP_CALL: begin
                                if (sp < STACK_DEPTH) begin
                                    call_stack[sp] <= {{(DATA_W-ADDR_W){1'b0}}, (pc + 1'b1)};
                                    sp             <= sp + 1'b1;
                                end
                                pc       <= imm17[ADDR_W-1:0];
                                mem_addr <= imm17[ADDR_W-1:0];
                                state    <= ST_RELOAD;
                            end
                            OP_RET: begin
                                if (sp > 0) begin
                                    sp       <= sp - 1'b1;
                                    pc       <= call_stack[sp - 1'b1][ADDR_W-1:0];
                                    mem_addr <= call_stack[sp - 1'b1][ADDR_W-1:0];
                                    state    <= ST_RELOAD;
                                end
                            end
                            OP_PUSH: begin
                                if (sp < STACK_DEPTH) begin
                                    call_stack[sp] <= cache_arr[dst];
                                    sp             <= sp + 1'b1;
                                end
                            end
                            OP_POP: begin
                                if (sp > 0) begin
                                    sp             <= sp - 1'b1;
                                    cache_arr[dst] <= call_stack[sp - 1'b1];
                                end
                            end
                            OP_PEAK: begin
                                if (sp > 0)
                                    cache_arr[dst] <= call_stack[sp - 1'b1];
                            end

                            default: ;
                        endcase
                    end
                end
            endcase
        end
    end
endmodule

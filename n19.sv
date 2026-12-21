module n19_processor #(
    parameter int DATA_W      = 32,   // データ幅（改変ポイント）
    parameter int ADDR_W      = 12,   // メモリ空間（4Kワード）
    parameter int STACK_DEPTH = 256,  // 非再帰コールスタック（200〜500段）
    parameter int CAC_SIZE    = 64    // 配列キャッシュ（データバッファ最大値）
)(
    // 処理ブロック用クロック・リセット
    input  logic              clk_sys,
    input  logic              rst_n,

    // 割り込みブロック用クロック・検出信号（別クロックドメイン）
    input  logic              clk_int,
    input  logic              int_err_raw,

    // 外部メモリ（自己改変コードもここ経由）
    output logic [ADDR_W-1:0] mem_addr,
    output logic [DATA_W-1:0] mem_wdata,
    output logic              mem_we,
    output logic              mem_flush,
    input  logic [DATA_W-1:0] mem_rdata,

    // デバッグ用モニタ
    output logic [DATA_W-1:0] dbg_ra,
    output logic [DATA_W-1:0] dbg_rb,
    output logic [ADDR_W-1:0] dbg_pc
);

    // ------------------------------------------------------------------------
    // 1. 命令セット定義（26命令 / 5bit opcode）
    //    ※ 改変時はここに命令を足し、下の case 文に追加する
    // ------------------------------------------------------------------------
    typedef enum logic [4:0] {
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
        OP_PEAK     = 5'd27
    } opcode_t;

    // ------------------------------------------------------------------------
    // 2. 内部レジスタ・メモリ系（ここが原型コアのすべて）
    // ------------------------------------------------------------------------
    logic [DATA_W-1:0] ra, rb;             // 2レジスタ（基本は ra = instruct(ra, rb)）
    logic [ADDR_W-1:0] pc;                 // プログラムカウンタ
    logic [ADDR_W-1:0] exp_vec;            // 処理ブロックが決める例外ジャンプ先
    logic              int_en;             // 割り込み許可フラグ（cliで制御）

    // コールスタック（BRAM推論される形）
    logic [DATA_W-1:0] call_stack [0:STACK_DEPTH-1];
    logic [$clog2(STACK_DEPTH):0] sp;      // スタックポインタ

    // 小さめキャッシュ（配列：データともポインタとも解釈可能）
    logic [DATA_W-1:0] cache_arr [0:CAC_SIZE-1];

    // 命令フェッチ用（上位5bitをopcodeとしてデコード）
    // 残りビットは将来の即値や拡張用に予約
    logic [DATA_W-1:0] instr;
    opcode_t op;
    assign instr = mem_rdata;
    assign op    = opcode_t'(instr[DATA_W-1 : DATA_W-5]);

    assign dbg_ra = ra;
    assign dbg_rb = rb;
    assign dbg_pc = pc;

    // ------------------------------------------------------------------------
    // 3. 割り込みブロック（別クロックドメイン）と CDC（クロック乗せ換え）
    //    ここは極力いじらない
    // ------------------------------------------------------------------------
    logic int_latched;
    always_ff @(posedge clk_int or negedge rst_n) begin
        if (!rst_n)
            int_latched <= 1'b0;
        else if (int_err_raw)
            int_latched <= 1'b1; // エラー・例外検出をラッチ
        else
            int_latched <= 1'b0;
    end

    // clk_sys 側への2段FFシンクロナイザ（メタスタビリティ防止）
    logic int_sync1, int_sync2;
    always_ff @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            int_sync1 <= 1'b0;
            int_sync2 <= 1'b0;
        end else begin
            int_sync1 <= int_latched;
            int_sync2 <= int_sync1;
        end
    end
    logic int_trigger;
    assign int_trigger = int_sync2 & int_en;

    // ------------------------------------------------------------------------
    // 4. 処理ブロック（基本は1サイクル実行 / ra = instruct(ra, rb)）
    // ------------------------------------------------------------------------
    always_ff @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            ra        <= '0;
            rb        <= '0;
            pc        <= '0;
            exp_vec   <= '0;
            int_en    <= 1'b0;
            sp        <= '0;
            mem_we    <= 1'b0;
            mem_flush <= 1'b0;
            mem_addr  <= '0;
            mem_wdata <= '0;
        end else begin
            // 毎サイクルのデフォルト値
            mem_we    <= 1'b0;
            mem_flush <= 1'b0;
            mem_addr  <= pc;

            // 例外・割り込み処理（復帰先を積んで exp_vec へジャンプ）
            if (int_trigger) begin
                if (sp < STACK_DEPTH) begin
                    call_stack[sp] <= DATA_W'(pc);
                    sp             <= sp + 1'b1;
                end
                pc     <= exp_vec;
                int_en <= 1'b0; // 多重割り込み防止
            end else begin
                // 通常実行
                pc <= pc + 1'b1;

                case (op)
                    // --- 演算・ビット操作（ra = instruct(ra, rb)） ---
                    OP_ADD:    ra <= ra + rb;
                    OP_SUB:    ra <= ra - rb;
                    OP_MUL:    ra <= ra * rb;
                    OP_DIV:    ra <= (rb != '0) ? (ra / rb) : '0; // ※実機ではマルチサイクル推奨
                    OP_MOD:    ra <= (rb != '0) ? (ra % rb) : '0;
                    OP_LSHIFT: ra <= ra << rb[4:0];
                    OP_RSHIFT: ra <= ra >> rb[4:0];
                    OP_AND:    ra <= ra & rb;
                    OP_OR:     ra <= ra | rb;
                    OP_NOT:    ra <= ~ra;
                    OP_XOR:    ra <= ra ^ rb;

                    // --- 制御・ジャンプ ---
                    OP_JMP:    pc <= ra[ADDR_W-1:0];
                    OP_IF0:    if (ra == '0) pc <= rb[ADDR_W-1:0];

                    // --- 割り込み制御 ---
                    OP_SETEXP: exp_vec <= ra[ADDR_W-1:0]; // ジャンプ先は処理ブロックが決定
                    OP_CLI:    int_en  <= 1'b0;

                    // --- メモリ操作（自己改変の土台） ---
                    OP_SETMEM: begin
                        mem_addr  <= rb[ADDR_W-1:0];
                        mem_wdata <= ra;
                        mem_we    <= 1'b1;
                    end
                    OP_READMEM: begin
                        mem_addr <= rb[ADDR_W-1:0];
                        ra       <= mem_rdata; // ※同期RAMなら1clkウェイトが必要
                    end
                    OP_FLUSHMEM: mem_flush <= 1'b1;

                    // --- キャッシュ（配列）操作 ---
                    OP_SETCAC:   cache_arr[rb[$clog2(CAC_SIZE)-1:0]] <= ra;
                    OP_READCAC:  ra <= cache_arr[rb[$clog2(CAC_SIZE)-1:0]];
                    OP_FLUSHCAC: ; // キャッシュ整合性フック（必要に応じて実装）

                    // --- コールスタック操作 ---
                    OP_CALL: begin
                        if (sp < STACK_DEPTH) begin
                            call_stack[sp] <= DATA_W'(pc + 1'b1);
                            sp             <= sp + 1'b1;
                        end
                        pc <= ra[ADDR_W-1:0];
                    end
                    OP_RET: begin
                        if (sp > '0) begin
                            sp <= sp - 1'b1;
                            pc <= call_stack[sp - 1'b1][ADDR_W-1:0];
                        end
                    end
                    OP_PUSH: begin
                        if (sp < STACK_DEPTH) begin
                            call_stack[sp] <= ra;
                            sp             <= sp + 1'b1;
                        end
                    end
                    OP_POP: begin
                        if (sp > '0) begin
                            sp <= sp - 1'b1;
                            ra <= call_stack[sp - 1'b1];
                        end
                    end
                    OP_PEAK: begin
                        if (sp > '0)
                            ra <= call_stack[sp - 1'b1];
                    end
                  
                    // --- メモリ読み出し ---
                    OP_READMA: begin
                        mem_addr <= rb[ADDR_W-1:0];
                        ra       <= mem_rdata;
                    end
                    OP_READMB: begin
                        mem_addr <= ra[ADDR_W-1:0];
                        rb       <= mem_rdata;
                    end

                    // --- キャッシュ（配列）読み出し ---
                    OP_READCA: begin
                        ra <= cache_arr[rb[$clog2(CAC_SIZE)-1:0]];
                    end
                    OP_READCB: begin
                        rb <= cache_arr[ra[$clog2(CAC_SIZE)-1:0]];
                    end

                    default: ; // 未定義命令（改変用スロット）
                endcase
            end
        end
    end

endmodule

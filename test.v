`timescale 1ns/1ps

module tb_n19_processor;

    // パラメータ定義
    localparam DATA_W      = 32;
    localparam ADDR_W      = 12;
    localparam STACK_DEPTH = 256;
    localparam CAC_SIZE    = 64;
    localparam MEM_DEPTH   = (1 << ADDR_W);

    // クロック・リセット・割り込み信号
    reg               clk_sys;
    reg               clk_int;
    reg               rst_n;
    reg               int_err_raw;

    // メモリバス
    wire [ADDR_W-1:0] mem_addr;
    wire [DATA_W-1:0] mem_wdata;
    wire              mem_we;
    wire              mem_flush;
    reg  [DATA_W-1:0] mem_rdata;

    // デバッグ出力
    wire [DATA_W-1:0] dbg_ra;
    wire [DATA_W-1:0] dbg_rb;
    wire [ADDR_W-1:0] dbg_pc;

    // ------------------------------------------------------------------------
    // 1. オペコード定義（n19_processor と同じ）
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
        OP_READMA   = 5'd23,
        OP_READMB   = 5'd24,
        OP_READCA   = 5'd25,
        OP_READCB   = 5'd26,
        OP_PEAK     = 5'd27,
        OP_STI      = 5'd28,
        OP_NOP      = 5'd31; // 未定義スロットをNOPとして利用

    // 命令エンコード用関数（上位5bitにopcode、下位27bitは0）
    function [DATA_W-1:0] enc;
        input [4:0] op;
        begin
            enc = {op, {(DATA_W-5){1'b0}}};
        end
    endfunction

    // ------------------------------------------------------------------------
    // 2. DUT（n19_processor）のインスタンス化
    // ------------------------------------------------------------------------
    n19_processor #(
        .DATA_W      (DATA_W),
        .ADDR_W      (ADDR_W),
        .STACK_DEPTH (STACK_DEPTH),
        .CAC_SIZE    (CAC_SIZE)
    ) dut (
        .clk_sys     (clk_sys),
        .rst_n       (rst_n),
        .clk_int     (clk_int),
        .int_err_raw (int_err_raw),
        .mem_addr    (mem_addr),
        .mem_wdata   (mem_wdata),
        .mem_we      (mem_we),
        .mem_flush   (mem_flush),
        .mem_rdata   (mem_rdata),
        .dbg_ra      (dbg_ra),
        .dbg_rb      (dbg_rb),
        .dbg_pc      (dbg_pc)
    );

    // ------------------------------------------------------------------------
    // 3. 同期RAMモデル（1サイクルレイテンシ）
    // ------------------------------------------------------------------------
    reg [DATA_W-1:0] sync_ram [0:MEM_DEPTH-1];

    always @(posedge clk_sys) begin
        if (mem_we) begin
            sync_ram[mem_addr] <= mem_wdata;
        end
        mem_rdata <= sync_ram[mem_addr];
    end

    // ------------------------------------------------------------------------
    // 4. クロック生成（別クロックドメインを模擬）
    // ------------------------------------------------------------------------
    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys;   // 100MHz (周期10ns)

    initial clk_int = 1'b0;
    always #13 clk_int = ~clk_int;  // 約38.5MHz (周期26ns、非同期)

    // ------------------------------------------------------------------------
    // 5. テストシナリオ
    // ------------------------------------------------------------------------
    integer i;

    initial begin
        // 波形ダンプ設定（GTKWave等で使用）
        $dumpfile("tb_n19_processor.vcd");
        $dumpvars(0, tb_n19_processor);

        // 初期化
        rst_n       = 1'b0;
        int_err_raw = 1'b0;
        mem_rdata   = {DATA_W{1'b0}};

        for (i = 0; i < MEM_DEPTH; i = i + 1) begin
            sync_ram[i] = enc(OP_NOP);
        end

        // --- テスト用データ配置（アドレス 0x100〜） ---
        sync_ram[12'h100] = 32'd10;      // 数値 10
        sync_ram[12'h101] = 32'd20;      // 数値 20
        sync_ram[12'h102] = 32'h0000_0050; // 例外ハンドラアドレス (0x050)
        sync_ram[12'h103] = 32'h0000_0200; // データ書き込み先アドレス (0x200)

        // --- テストプログラム配置（アドレス 0x000〜） ---
        // ※ 即値ロード命令がないため、初期値として ra/rb に直接セットするか
        //    データ領域から読む前提でテストします。
        sync_ram[12'h000] = enc(OP_NOP);
        sync_ram[12'h001] = enc(OP_NOP);
        // テスト1: メモリ 0x100(ra=10) と 0x101(rb=20) を読む
        sync_ram[12'h002] = enc(OP_READMB); // rb <- mem[ra] (ra=0x100 のとき rb=10)
        sync_ram[12'h003] = enc(OP_ADD);    // ra <- ra + rb
        sync_ram[12'h004] = enc(OP_PUSH);   // スタックへ保存
        sync_ram[12'h005] = enc(OP_SETCAC); // cache[rb] <- ra
        sync_ram[12'h006] = enc(OP_READCA); // ra <- cache[rb]
        sync_ram[12'h007] = enc(OP_POP);    // スタックから復帰
        // テスト2: 割り込みベクタ設定 & 割り込み許可
        sync_ram[12'h008] = enc(OP_SETEXP); // exp_vec <- ra[ADDR_W-1:0]
        sync_ram[12'h009] = enc(OP_STI);    // int_en <- 1
        sync_ram[12'h00A] = enc(OP_NOP);
        sync_ram[12'h00B] = enc(OP_NOP);
        sync_ram[12'h00C] = enc(OP_NOP);
        sync_ram[12'h00D] = enc(OP_NOP);
        sync_ram[12'h00E] = enc(OP_NOP);

        // 例外ハンドラ（アドレス 0x050〜）
        sync_ram[12'h050] = enc(OP_NOT);    // 割り込み突入確認用（ra をビット反転）
        sync_ram[12'h051] = enc(OP_RET);    // 割り込み元へ復帰

        // 状態モニタ
        $monitor("t=%0t | pc=0x%03h | st=%0d | int_en=%b | ra=0x%08h | rb=0x%08h | mem_addr=0x%03h | we=%b",
                 $time, dbg_pc, dut.state, dut.int_en, dbg_ra, dbg_rb, mem_addr, mem_we);

        // リセット解除
        #20;
        rst_n = 1'b1;

        // テスト用に ra=0x100 を初期注入（即値ロード命令がまだ無いため）
        @(posedge clk_sys);
        force dut.ra = 32'h0000_0100;
        @(posedge clk_sys);
        release dut.ra;

        // OP_SETEXP / OP_STI が実行されるあたりまで待機
        repeat (16) @(posedge clk_sys);

        // 割り込み信号（clk_int ドメイン）を数サイクル発生
        $display("=== Triggering interrupt (int_err_raw = 1) ===");
        @(posedge clk_int);
        int_err_raw = 1'b1;
        repeat (2) @(posedge clk_int);
        int_err_raw = 1'b0;

        // 割り込み処理と復帰を観察
        repeat (20) @(posedge clk_sys);

        $display("=== Simulation Finished ===");
        $finish;
    end

endmodule

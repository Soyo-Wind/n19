`timescale 1ns/1ps

module tb_n19;

    localparam DATA_W      = 32;
    localparam ADDR_W      = 12;
    localparam MEM_DEPTH   = (1 << ADDR_W);
    localparam STACK_DEPTH = 256;
    localparam CAC_SIZE    = 32;    // n19_processor の 5bit 指定 (0..31) に合わせる
    localparam MAX_CYCLES  = 5000;  // 限定CISC版は数百サイクルで完了
    integer cycle_cnt;

    reg clk_sys;
    reg clk_int;
    reg rst_n;
    reg int_err_raw;

    // ポートA: 命令フェッチ専用バス（リードオンリー）
    wire [ADDR_W-1:0] instr_addr;
    reg  [DATA_W-1:0] instr_rdata;

    // ポートB: データ読み書き専用バス (LD / ST)
    wire [ADDR_W-1:0] data_addr;
    wire [DATA_W-1:0] data_wdata;
    wire              data_we;
    wire              mem_flush;
    reg  [DATA_W-1:0] data_rdata;

    // デバッグ出力（n19.v 互換: c0=dbg_ra, c1=dbg_rb）
    wire [DATA_W-1:0] dbg_ra;
    wire [DATA_W-1:0] dbg_rb;
    wire [ADDR_W-1:0] dbg_pc;
    wire              dbg_halted;

    n19_processor #(
        .DATA_W(DATA_W),
        .ADDR_W(ADDR_W),
        .STACK_DEPTH(STACK_DEPTH),
        .CAC_SIZE(CAC_SIZE)
    ) uut (
        .clk_sys     (clk_sys),
        .rst_n       (rst_n),
        .clk_int     (clk_int),
        .int_err_raw (int_err_raw),
        .instr_addr  (instr_addr),
        .instr_rdata (instr_rdata),
        .data_addr   (data_addr),
        .data_wdata  (data_wdata),
        .data_we     (data_we),
        .mem_flush   (mem_flush),
        .data_rdata  (data_rdata),
        .dbg_ra      (dbg_ra),
        .dbg_rb      (dbg_rb),
        .dbg_pc      (dbg_pc),
        .dbg_halted  (dbg_halted)
    );

    reg [DATA_W-1:0] ram [0:MEM_DEPTH-1];

    integer i;
    initial begin
        // 未初期化による X 伝播を防ぐためゼロクリア
        for (i = 0; i < MEM_DEPTH; i = i + 1) begin
            ram[i] = {DATA_W{1'b0}};
        end

        $display("[TB] Loading prog.hex ...");
        $readmemh("prog.hex", ram);
    end

    // ポートA: 同期リード（命令フェッチを裏で常時実行）
    always @(posedge clk_sys) begin
        instr_rdata <= ram[instr_addr];
    end

    // ポートB: 同期リード/ライト（LD/ST が命令フェッチを止めない）
    always @(posedge clk_sys) begin
        if (data_we) begin
            ram[data_addr] <= data_wdata;
            $display("[%0t] MEM_WRITE addr=0x%03h data=0x%08h", $time, data_addr, data_wdata);
        end
        data_rdata <= ram[data_addr];
    end

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys;    // 100 MHz (周期 10ns)

    initial clk_int = 1'b0;
    always #13 clk_int = ~clk_int;   // 非同期クロック (~38.5 MHz)

    initial begin
        // GTKWave等で確認するための波形出力
        $dumpfile("tb_n19.vcd");
        $dumpvars(0, tb_n19);

        // 初期化
        rst_n       = 1'b0;
        int_err_raw = 1'b0;

        // リセット保持
        repeat (5) @(posedge clk_sys);
        rst_n = 1'b1;
        $display("[TB] Reset released.");

        // モニタ（命令側・データ側の両方を表示）
        $monitor("[%0t] PC=0x%03h C0=0x%08h C1=0x%08h | i_addr=0x%03h i_rdata=0x%08h | d_addr=0x%03h d_rdata=0x%08h we=%b",
                 $time, dbg_pc, dbg_ra, dbg_rb, instr_addr, instr_rdata, data_addr, data_rdata, data_we);

        cycle_cnt = 0;
        while (!dbg_halted && cycle_cnt < MAX_CYCLES) begin
            @(posedge clk_sys);
            cycle_cnt = cycle_cnt + 1;
        end

        if (dbg_halted) begin
            $display("[PASS] Halted by HLT at cycle %0d (PC=0x%03h, C0=0x%08h, C1=0x%08h)",
                     cycle_cnt, dbg_pc, dbg_ra, dbg_rb);
            $display("SIMULATION_PASSED");
        end else begin
            $display("[FAIL] Timeout after %0d cycles! (PC=0x%03h)", MAX_CYCLES, dbg_pc);
            $display("SIMULATION_FAILED");
        end

        $finish;
    end
endmodule

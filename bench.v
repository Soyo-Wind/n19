`timescale 1ns/1ps

module tb_n19;

    localparam DATA_W      = 32;
    localparam ADDR_W      = 12;
    localparam MEM_DEPTH   = (1 << ADDR_W);
    localparam STACK_DEPTH = 256;
    localparam CAC_SIZE    = 64;

    reg clk_sys;
    reg clk_int;
    reg rst_n;
    reg int_err_raw;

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
        .mem_addr    (mem_addr),
        .mem_wdata   (mem_wdata),
        .mem_we      (mem_we),
        .mem_flush   (mem_flush),
        .mem_rdata   (mem_rdata),
        .dbg_ra      (dbg_ra),
        .dbg_rb      (dbg_rb),
        .dbg_pc      (dbg_pc)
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

    always @(posedge clk_sys) begin
        if (mem_we) begin
            ram[mem_addr] <= mem_wdata;
            $display("[%0t] MEM_WRITE addr=0x%03h data=0x%08h", $time, mem_addr, mem_wdata);
        end
        // 同期リード：翌クロックで mem_rdata に確定する
        mem_rdata <= ram[mem_addr];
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

        // モニタ（必要に応じてコメントアウト）
        $monitor("[%0t] PC=0x%03h RA=0x%08h RB=0x%08h | mem_addr=0x%03h mem_rdata=0x%08h we=%b",
                 $time, dbg_pc, dbg_ra, dbg_rb, mem_addr, mem_rdata, mem_we);

        // 一定サイクル実行
        repeat (200) @(posedge clk_sys);

        // 必要があれば...
        // @(posedge clk_int);
        // int_err_raw = 1'b1;
        // @(posedge clk_int);
        // int_err_raw = 1'b0;
        // repeat (50) @(posedge clk_sys);

        if (dbg_pc > 0) begin
            $display("[PASS] PC advanced to 0x%03h (RA=0x%08h, RB=0x%08h)", dbg_pc, dbg_ra, dbg_rb);
            $display("SIMULATION_PASSED");
        end else begin
            $display("[FAIL] PC did not advance! (PC=0x%03h)", dbg_pc);
            $display("SIMULATION_FAILED");
        end

        $finish;
    end

endmodule

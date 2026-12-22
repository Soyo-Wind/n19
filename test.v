`timescale 1ns/1ps

module tb_n19_processor;

    localparam DATA_W      = 32;
    localparam ADDR_W      = 12;
    localparam STACK_DEPTH = 256;
    localparam CAC_SIZE    = 64;
    localparam MEM_DEPTH   = (1 << ADDR_W);

    reg               clk_sys;
    reg               clk_int;
    reg               rst_n;
    reg               int_err_raw;

    wire [ADDR_W-1:0] mem_addr;
    wire [DATA_W-1:0] mem_wdata;
    wire              mem_we;
    wire              mem_flush;
    reg  [DATA_W-1:0] mem_rdata;

    wire [DATA_W-1:0] dbg_ra;
    wire [DATA_W-1:0] dbg_rb;
    wire [ADDR_W-1:0] dbg_pc;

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
        OP_NOP      = 5'd31;

    function [DATA_W-1:0] enc;
        input [4:0] op;
        begin
            enc = {op, {(DATA_W-5){1'b0}}};
        end
    endfunction

    integer pass_cnt;
    integer fail_cnt;
    integer saw_int_handler;

    task check_eq;
        input [DATA_W-1:0] actual;
        input [DATA_W-1:0] expected;
        input [7:0]        test_id;
        begin
            if (actual === expected) begin
                $display("PASS %0d", test_id);
                pass_cnt = pass_cnt + 1;
            end else begin
                $display("FAIL %0d", test_id);
                fail_cnt = fail_cnt + 1;
            end
        end
    endtask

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

    reg [DATA_W-1:0] sync_ram [0:MEM_DEPTH-1];

    always @(posedge clk_sys) begin
        if (mem_we) begin
            sync_ram[mem_addr] <= mem_wdata;
        end
        mem_rdata <= sync_ram[mem_addr];
    end

    initial clk_sys = 1'b0;
    always #5 clk_sys = ~clk_sys;

    initial clk_int = 1'b0;
    always #13 clk_int = ~clk_int;

    always @(posedge clk_sys) begin
        if (rst_n && dbg_pc == 12'h050) begin
            saw_int_handler <= 1;
        end
    end

    integer i;
    integer wait_cycles;

    initial begin
        $dumpfile("tb_n19_processor.vcd");
        $dumpvars(0, tb_n19_processor);

        rst_n           = 1'b0;
        int_err_raw     = 1'b0;
        mem_rdata       = {DATA_W{1'b0}};
        pass_cnt        = 0;
        fail_cnt        = 0;
        saw_int_handler = 0;

        for (i = 0; i < MEM_DEPTH; i = i + 1) begin
            sync_ram[i] = enc(OP_NOP);
        end

        sync_ram[12'h100] = 32'd10;

        sync_ram[12'h000] = enc(OP_NOP);
        sync_ram[12'h001] = enc(OP_NOP);
        sync_ram[12'h002] = enc(OP_READMB);
        sync_ram[12'h003] = enc(OP_ADD);
        sync_ram[12'h004] = enc(OP_PUSH);
        sync_ram[12'h005] = enc(OP_SETCAC);
        sync_ram[12'h006] = enc(OP_READCA);
        sync_ram[12'h007] = enc(OP_POP);
        sync_ram[12'h008] = enc(OP_SETEXP);
        sync_ram[12'h009] = enc(OP_STI);
        sync_ram[12'h00A] = enc(OP_NOP);
        sync_ram[12'h00B] = enc(OP_NOP);

        sync_ram[12'h050] = enc(OP_NOT);
        sync_ram[12'h051] = enc(OP_RET);

        #20;
        rst_n = 1'b1;

        @(posedge clk_sys);
        force dut.ra = 32'h0000_0100;
        @(posedge clk_sys);
        release dut.ra;

        wait_cycles = 0;
        while (dbg_pc < 12'h004 && wait_cycles < 30) begin
            @(posedge clk_sys);
            wait_cycles = wait_cycles + 1;
        end

        @(posedge clk_sys);
        check_eq("READMB_rb", dbg_rb, 32'd10);
        check_eq("ADD_ra",    dbg_ra, 32'h0000_010A);
        $monitor("t=%0t | pc=0x%03h | st=%0d | op=%0d | ra=0x%08h | rb=0x%08h | addr=0x%03h | rdata=0x%08h",
                 $time, dbg_pc, dut.state, dut.op, dbg_ra, dbg_rb, mem_addr, mem_rdata);

        wait_cycles = 0;
        while (dbg_pc < 12'h008 && wait_cycles < 30) begin
            @(posedge clk_sys);
            wait_cycles = wait_cycles + 1;
        end
        @(posedge clk_sys);
        check_eq("CACHE_STACK_ra", dbg_ra, 32'h0000_010A);
        $monitor("t=%0t | pc=0x%03h | st=%0d | op=%0d | ra=0x%08h | rb=0x%08h | addr=0x%03h | rdata=0x%08h",
                 $time, dbg_pc, dut.state, dut.op, dbg_ra, dbg_rb, mem_addr, mem_rdata);

        force dut.ra = 32'h0000_0050;
        @(posedge clk_sys);
        release dut.ra;

        wait_cycles = 0;
        while (dut.int_en !== 1'b1 && wait_cycles < 20) begin
            @(posedge clk_sys);
            wait_cycles = wait_cycles + 1;
        end
        check_eq("STI_int_en", {{(DATA_W-1){1'b0}}, dut.int_en}, 32'd1);
        $monitor("t=%0t | pc=0x%03h | st=%0d | op=%0d | ra=0x%08h | rb=0x%08h | addr=0x%03h | rdata=0x%08h",
                 $time, dbg_pc, dut.state, dut.op, dbg_ra, dbg_rb, mem_addr, mem_rdata);

        @(posedge clk_int);
        int_err_raw = 1'b1;
        repeat (2) @(posedge clk_int);
        int_err_raw = 1'b0;

        wait_cycles = 0;
        while (saw_int_handler == 0 && wait_cycles < 30) begin
            @(posedge clk_sys);
            wait_cycles = wait_cycles + 1;
        end
        check_eq(saw_int_handler, 32'd1, 8'd5);
        check_eq({{(DATA_W-1){1'b0}}, dut.int_en}, 32'd0, 8'd6);
        $monitor("t=%0t | pc=0x%03h | st=%0d | op=%0d | ra=0x%08h | rb=0x%08h | addr=0x%03h | rdata=0x%08h",
                 $time, dbg_pc, dut.state, dut.op, dbg_ra, dbg_rb, mem_addr, mem_rdata);

        $display("SUMMARY PASS=%0d FAIL=%0d", pass_cnt, fail_cnt);

        if (fail_cnt > 0) begin
            $display("SIMULATION_FAILED");
        end else begin
            $display("SIMULATION_PASSED");
        end

        $finish;
    end

endmodule

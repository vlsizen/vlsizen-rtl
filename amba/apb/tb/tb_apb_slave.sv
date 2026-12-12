// VLSIZEN - AMBA APB Video 1
// Testbench: acts as the APB master and checks the slave.
//
// Scenarios (in the same order you will see them in GTKWave):
//   1. Write REG0, no wait states
//   2. Read  REG0
//   3. Write REG3, 2 wait states (PREADY low)
//   4. Read  REG3, 2 wait states
//   5. Byte write with PSTRB on REG1
//   6. Read  ID (read-only register)
//   7. Write ID          -> PSLVERR
//   8. Read bad address  -> PSLVERR
//
// Run (from the amba/apb/ folder):
//   make sim     -> compile + run, prints PASS/FAIL
//   make waves   -> open GTKWave
//   make lint    -> Verilator lint

`timescale 1ns/1ps

module tb_apb_slave;

    logic        PCLK;
    logic        PRESETn;
    logic        PSEL;
    logic        PENABLE;
    logic        PWRITE;
    logic [7:0]  PADDR;
    logic [31:0] PWDATA;
    logic [3:0]  PSTRB;
    logic [31:0] PRDATA;
    logic        PREADY;
    logic        PSLVERR;

    // Just for the waveform: which test is running
    logic [7:0]  test_no;

    int errors = 0;

    apb_slave #(.WAIT_CYCLES(2)) dut (
        .PCLK    (PCLK),
        .PRESETn (PRESETn),
        .PSEL    (PSEL),
        .PENABLE (PENABLE),
        .PWRITE  (PWRITE),
        .PADDR   (PADDR),
        .PWDATA  (PWDATA),
        .PSTRB   (PSTRB),
        .PRDATA  (PRDATA),
        .PREADY  (PREADY),
        .PSLVERR (PSLVERR)
    );

    // 100 MHz clock
    initial PCLK = 1'b0;
    always #5 PCLK = ~PCLK;

    // ------------------------------------------------------------
    // APB WRITE task
    //   edge 1 : SETUP  -> PSEL=1, PENABLE=0, address + data
    //   edge 2 : ACCESS -> PENABLE=1
    //   then   : wait until PREADY=1 at a rising edge
    // ------------------------------------------------------------
    task automatic apb_write(input logic [7:0]  addr,
                             input logic [31:0] data,
                             input logic [3:0]  strb,
                             input logic        exp_err);
        // SETUP phase
        @(posedge PCLK);
        PSEL    <= 1'b1;
        PENABLE <= 1'b0;
        PWRITE  <= 1'b1;
        PADDR   <= addr;
        PWDATA  <= data;
        PSTRB   <= strb;

        // ACCESS phase
        @(posedge PCLK);
        PENABLE <= 1'b1;

        // Wait for PREADY
        @(posedge PCLK);
        while (!PREADY) @(posedge PCLK);

        if (PSLVERR !== exp_err) begin
            $display("[%0t] FAIL write 0x%02h : PSLVERR=%b expected %b", $time, addr, PSLVERR, exp_err);
            errors++;
        end else
            $display("[%0t] PASS write 0x%02h = 0x%08h strb=%b pslverr=%b", $time, addr, data, strb, PSLVERR);

        // Back to IDLE
        PSEL    <= 1'b0;
        PENABLE <= 1'b0;
        PWRITE  <= 1'b0;
        PSTRB   <= 4'b0000;
    endtask

    // ------------------------------------------------------------
    // APB READ task - same phases, PWRITE=0.
    // PRDATA is sampled at the edge where PREADY=1.
    // ------------------------------------------------------------
    task automatic apb_read(input logic [7:0]  addr,
                            input logic [31:0] exp_data,
                            input logic        exp_err);
        logic [31:0] rdata;

        // SETUP phase
        @(posedge PCLK);
        PSEL    <= 1'b1;
        PENABLE <= 1'b0;
        PWRITE  <= 1'b0;
        PADDR   <= addr;

        // ACCESS phase
        @(posedge PCLK);
        PENABLE <= 1'b1;

        // Wait for PREADY
        @(posedge PCLK);
        while (!PREADY) @(posedge PCLK);

        rdata = PRDATA;
        if (PSLVERR !== exp_err || (!exp_err && rdata !== exp_data)) begin
            $display("[%0t] FAIL read  0x%02h : got 0x%08h pslverr=%b, expected 0x%08h pslverr=%b",
                     $time, addr, rdata, PSLVERR, exp_data, exp_err);
            errors++;
        end else
            $display("[%0t] PASS read  0x%02h = 0x%08h pslverr=%b", $time, addr, rdata, PSLVERR);

        // Back to IDLE
        PSEL    <= 1'b0;
        PENABLE <= 1'b0;
    endtask

    initial begin
        $dumpfile("apb_waves.vcd");
        $dumpvars(0, tb_apb_slave);

        // Idle bus during reset
        PRESETn = 1'b0;
        PSEL    = 1'b0;
        PENABLE = 1'b0;
        PWRITE  = 1'b0;
        PADDR   = '0;
        PWDATA  = '0;
        PSTRB   = '0;
        test_no = 0;

        repeat (3) @(posedge PCLK);
        PRESETn <= 1'b1;
        @(posedge PCLK);

        test_no = 1; apb_write(8'h00, 32'hDEAD_BEEF, 4'b1111, 1'b0);
        test_no = 2; apb_read (8'h00, 32'hDEAD_BEEF,          1'b0);

        test_no = 3; apb_write(8'h0C, 32'h1234_5678, 4'b1111, 1'b0);
        test_no = 4; apb_read (8'h0C, 32'h1234_5678,          1'b0);

        // Fill REG1 with FFs, then change only byte 0
        test_no = 5; apb_write(8'h04, 32'hFFFF_FFFF, 4'b1111, 1'b0);
                     apb_write(8'h04, 32'h0000_00AA, 4'b0001, 1'b0);
                     apb_read (8'h04, 32'hFFFF_FFAA,          1'b0);

        test_no = 6; apb_read (8'h10, 32'hA9B0_2026,          1'b0);

        test_no = 7; apb_write(8'h10, 32'h0000_0000, 4'b1111, 1'b1);
                     apb_read (8'h10, 32'hA9B0_2026,          1'b0);  // ID unchanged

        test_no = 8; apb_read (8'h20, 32'h0000_0000,          1'b1);

        repeat (3) @(posedge PCLK);

        if (errors == 0) $display("\n*** ALL TESTS PASSED ***\n");
        else             $display("\n*** %0d TEST(S) FAILED ***\n", errors);
        $finish;
    end

endmodule

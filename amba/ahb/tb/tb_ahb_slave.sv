// VLSIZEN - AMBA AHB Video 1 (Part 1)
// Testbench: acts as the AHB-Lite master and checks the slave.
// It also builds a small bus around TWO slaves (decoder + mux), so the
// waves show HSEL, HREADYOUT of each slave, the mux select and HREADY.
//
//   slave 1 (dut)  : our memory      0x0000_0000 - 0x0000_003F
//   slave 2 (dut2) : a second copy   0x0000_0100 - 0x0000_013F
//
// The master here is PIPELINED, like a real one: while transfer N is in
// its data phase, transfer N+1 is already in its address phase.
//
// Scenarios (in the same order you will see them in GTKWave):
//   1. Single write 0x00 (no wait states)
//   2. Single read  0x00
//   3. Back-to-back: write 0x04, write 0x08, read 0x04, read 0x08
//   4. Write + read the SLOW half (0x20): HREADY low for 2 cycles,
//      the next address is held on the bus while we wait
//   5. Byte write (HSIZE=0) at 0x05 and halfword write (HSIZE=1) at 0x0A
//   6. Two slaves: slave 2 sees its HSEL while slave 1 is waiting,
//      but takes its address only when HREADY = 1. The mux select
//      follows the slave that is in the data phase.
//
// Run (from the amba/ahb/ folder):
//   make sim     -> compile + run, prints PASS/FAIL
//   make waves   -> open GTKWave
//   make lint    -> Verilator lint

`timescale 1ns/1ps

module tb_ahb_slave;

    // HTRANS
    localparam logic [1:0] IDLE   = 2'b00;
    localparam logic [1:0] NONSEQ = 2'b10;

    // HSIZE
    localparam logic [2:0] BYTE = 3'b000;
    localparam logic [2:0] HALF = 3'b001;
    localparam logic [2:0] WORD = 3'b010;

    logic        HCLK;
    logic        HRESETn;
    logic [31:0] HADDR;
    logic [1:0]  HTRANS;
    logic        HWRITE;
    logic [2:0]  HSIZE;
    logic [2:0]  HBURST;
    logic [3:0]  HPROT;
    logic        HMASTLOCK;
    logic [31:0] HWDATA;
    logic        HREADY;     // bus: from the mux to the master AND every slave
    logic [31:0] HRDATA;     // bus: from the mux to the master
    logic        HRESP;      // bus: from the mux to the master

    // Decoder outputs (address phase)
    logic        HSEL_s1, HSEL_s2;
    // Each slave's own outputs (into the mux)
    logic        HREADYOUT_s1, HREADYOUT_s2;
    logic [31:0] HRDATA_s1,    HRDATA_s2;
    logic        HRESP_s1,     HRESP_s2;
    // Mux select: which slave is in the DATA phase (HSEL, registered)
    logic [1:0]  mux_sel;    // 01 = slave 1, 10 = slave 2, 00 = none

    // Just for the waveform: which test is running
    logic [7:0]  test_no;

    int errors = 0;

    // ------------------------------------------------------------
    // The bus around the two slaves
    //   1. Decoder (address phase): one HSEL per slave, from HADDR.
    //   2. Mux select: HSEL saved at the edge where HREADY = 1, so it
    //      points at the slave that is now in its DATA phase.
    //   3. Mux: passes that slave's HREADYOUT / HRDATA / HRESP on.
    //      Nothing in the data phase -> HREADY = 1, OKAY.
    // ------------------------------------------------------------
    assign HSEL_s1 = (HADDR[31:6] == 26'h0);   // 0x000 - 0x03F
    assign HSEL_s2 = (HADDR[31:6] == 26'h4);   // 0x100 - 0x13F

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn)
            mux_sel <= 2'b00;
        else if (HREADY)
            mux_sel <= {HSEL_s2, HSEL_s1};
    end

    always_comb begin
        case (mux_sel)
            2'b01:   begin HREADY = HREADYOUT_s1; HRDATA = HRDATA_s1; HRESP = HRESP_s1; end
            2'b10:   begin HREADY = HREADYOUT_s2; HRDATA = HRDATA_s2; HRESP = HRESP_s2; end
            default: begin HREADY = 1'b1;         HRDATA = '0;        HRESP = 1'b0;     end
        endcase
    end

    // Slave 1: our memory
    ahb_slave #(.WAIT_CYCLES(2)) dut (
        .HCLK      (HCLK),
        .HRESETn   (HRESETn),
        .HSEL      (HSEL_s1),
        .HADDR     (HADDR),
        .HTRANS    (HTRANS),
        .HWRITE    (HWRITE),
        .HSIZE     (HSIZE),
        .HBURST    (HBURST),
        .HPROT     (HPROT),
        .HMASTLOCK (HMASTLOCK),
        .HWDATA    (HWDATA),
        .HREADY    (HREADY),
        .HRDATA    (HRDATA_s1),
        .HREADYOUT (HREADYOUT_s1),
        .HRESP     (HRESP_s1)
    );

    // Slave 2: a second copy of the same memory at 0x100
    ahb_slave #(.WAIT_CYCLES(2)) dut2 (
        .HCLK      (HCLK),
        .HRESETn   (HRESETn),
        .HSEL      (HSEL_s2),
        .HADDR     (HADDR),
        .HTRANS    (HTRANS),
        .HWRITE    (HWRITE),
        .HSIZE     (HSIZE),
        .HBURST    (HBURST),
        .HPROT     (HPROT),
        .HMASTLOCK (HMASTLOCK),
        .HWDATA    (HWDATA),
        .HREADY    (HREADY),
        .HRDATA    (HRDATA_s2),
        .HREADYOUT (HREADYOUT_s2),
        .HRESP     (HRESP_s2)
    );

    // Just for the waveform: some memory words of slave 1
    logic [31:0] s1_mem_00, s1_mem_04, s1_mem_08, s1_mem_10, s1_mem_20, s2_mem_04;
    assign s1_mem_00 = dut.mem[0];
    assign s1_mem_04 = dut.mem[1];
    assign s1_mem_08 = dut.mem[2];
    assign s1_mem_10 = dut.mem[4];
    assign s1_mem_20 = dut.mem[8];
    assign s2_mem_04 = dut2.mem[1];

    // 100 MHz clock
    initial HCLK = 1'b0;
    always #5 HCLK = ~HCLK;

    // ------------------------------------------------------------
    // Transfer list. Fill it with add_write / add_read,
    // then call run_transfers to send them back-to-back.
    // ------------------------------------------------------------
    localparam int MAX_OPS = 16;
    int          n_ops = 0;
    logic        op_write [MAX_OPS];
    logic [31:0] op_addr  [MAX_OPS];
    logic [2:0]  op_size  [MAX_OPS];
    logic [31:0] op_data  [MAX_OPS];   // write: HWDATA, read: expected HRDATA

    task automatic add_write(input logic [31:0] addr, input logic [2:0] size,
                             input logic [31:0] data);
        op_write[n_ops] = 1'b1;
        op_addr[n_ops]  = addr;
        op_size[n_ops]  = size;
        op_data[n_ops]  = data;
        n_ops++;
    endtask

    task automatic add_read(input logic [31:0] addr, input logic [31:0] exp_data);
        op_write[n_ops] = 1'b0;
        op_addr[n_ops]  = addr;
        op_size[n_ops]  = WORD;
        op_data[n_ops]  = exp_data;
        n_ops++;
    endtask

    // Address for the log: 0x04 for slave 1, 0x104 for slave 2
    function automatic logic [8*5-1:0] addr_str(input logic [31:0] a);
        logic [8*5-1:0] txt;
        if (a < 32'h100) $sformat(txt, "0x%02h", a[7:0]);
        else             $sformat(txt, "0x%03h", a[11:0]);
        return txt;
    endfunction

    // Called at the clock edge where a data phase ends (HREADY = 1)
    task automatic check(input int d);
        if (op_write[d]) begin
            if (HRESP !== 1'b0) begin
                $display("[%0t] FAIL write %0s : HRESP=%b", $time, addr_str(op_addr[d]), HRESP);
                errors++;
            end else
                $display("[%0t] PASS write %0s = 0x%08h hsize=%0d", $time, addr_str(op_addr[d]), op_data[d], op_size[d]);
        end else begin
            if (HRESP !== 1'b0 || HRDATA !== op_data[d]) begin
                $display("[%0t] FAIL read  %0s : got 0x%08h hresp=%b, expected 0x%08h",
                         $time, addr_str(op_addr[d]), HRDATA, HRESP, op_data[d]);
                errors++;
            end else
                $display("[%0t] PASS read  %0s = 0x%08h", $time, addr_str(op_addr[d]), HRDATA);
        end
    endtask

    // ------------------------------------------------------------
    // Pipelined AHB master.
    // Each loop is one clock cycle:
    //   - drive the ADDRESS phase of transfer a
    //   - drive HWDATA for the DATA phase of transfer d (if a write)
    //   - at the clock edge, if HREADY = 1:
    //       data phase of d is done -> check it
    //       address phase of a is accepted -> a moves to the data phase
    //     if HREADY = 0: hold everything (wait state)
    // ------------------------------------------------------------
    task automatic run_transfers();
        int a = 0;        // next transfer for the address phase
        int d = 0;        // transfer in the data phase
        bit d_valid = 0;  // is there one?

        while (a < n_ops || d_valid) begin
            // ADDRESS phase
            if (a < n_ops) begin
                HTRANS <= NONSEQ;
                HADDR  <= op_addr[a];
                HWRITE <= op_write[a];
                HSIZE  <= op_size[a];
            end else begin
                HTRANS <= IDLE;
                HWRITE <= 1'b0;
            end

            // DATA phase (write data is one cycle after its address)
            if (d_valid && op_write[d])
                HWDATA <= op_data[d];

            @(posedge HCLK);
            if (HREADY) begin
                if (d_valid) check(d);
                if (a < n_ops) begin
                    d_valid = 1;
                    d       = a;
                    a++;
                end else
                    d_valid = 0;
            end
        end

        HTRANS <= IDLE;
        HWRITE <= 1'b0;
        n_ops = 0;
    endtask

    task automatic idle_cycles(input int n);
        HTRANS <= IDLE;
        HWRITE <= 1'b0;
        repeat (n) @(posedge HCLK);
    endtask

    initial begin
        $timeformat(-9, 0, " ns", 0);
        $dumpfile("ahb_waves.vcd");
        $dumpvars(0, tb_ahb_slave);

        // Idle bus during reset
        HRESETn   = 1'b0;
        HADDR     = '0;
        HTRANS    = IDLE;
        HWRITE    = 1'b0;
        HSIZE     = WORD;
        HBURST    = 3'b000;   // SINGLE
        HPROT     = 4'b0011;  // data access, privileged (the usual default)
        HMASTLOCK = 1'b0;
        HWDATA    = '0;
        test_no   = 0;

        repeat (3) @(posedge HCLK);
        HRESETn <= 1'b1;
        @(posedge HCLK);

        // 1. Single write
        test_no = 1;
        add_write(32'h00, WORD, 32'hDEAD_BEEF);
        run_transfers(); idle_cycles(2);

        // 2. Single read
        test_no = 2;
        add_read(32'h00, 32'hDEAD_BEEF);
        run_transfers(); idle_cycles(2);

        // 3. Pipelining: four transfers back-to-back, one per clock
        test_no = 3;
        add_write(32'h04, WORD, 32'h1111_1111);
        add_write(32'h08, WORD, 32'h2222_2222);
        add_read (32'h04, 32'h1111_1111);
        add_read (32'h08, 32'h2222_2222);
        run_transfers(); idle_cycles(2);

        // 4. Slow half: 2 wait states on each transfer
        test_no = 4;
        add_write(32'h20, WORD, 32'h1234_5678);
        add_read (32'h20, 32'h1234_5678);
        run_transfers(); idle_cycles(2);

        // 5. Narrow writes: master puts the data on the right byte lane
        test_no = 5;
        add_write(32'h05, BYTE, 32'h0000_AA00);   // byte 0x05     -> lane 1
        add_write(32'h0A, HALF, 32'hBEEF_0000);   // halfword 0x0A -> lanes 2,3
        add_read (32'h04, 32'h1111_AA11);
        add_read (32'h08, 32'hBEEF_2222);
        run_transfers(); idle_cycles(2);

        // 6. Two slaves. A = slow write on slave 1 (2 wait states),
        //    B = write on slave 2 right behind it. During A's waits,
        //    HSEL_s2 is already 1, but slave 2 must wait for HREADY.
        //    Then read both back: the mux select switches 01 -> 10 -> 01.
        test_no = 6;
        add_write(32'h020, WORD, 32'hFACE_0001);   // A: slave 1, slow
        add_write(32'h104, WORD, 32'h0BAD_F00D);   // B: slave 2
        add_read (32'h104, 32'h0BAD_F00D);         // slave 2
        add_read (32'h020, 32'hFACE_0001);         // slave 1, slow
        run_transfers(); idle_cycles(3);

        if (errors == 0) $display("\n*** ALL TESTS PASSED ***\n");
        else             $display("\n*** %0d TEST(S) FAILED ***\n", errors);
        $finish;
    end

endmodule

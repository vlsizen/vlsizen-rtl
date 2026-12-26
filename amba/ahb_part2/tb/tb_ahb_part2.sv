// VLSIZEN - AMBA AHB Video 2 (Part 2)
// Testbench: a pipelined AHB-Lite master that sends BURSTS.
//
//   slave 1        0x000 - 0x3FF   the memory slave from Part 1, not changed
//   slave 2        0x400 - 0x7FF   a second copy
//   default slave  everything else -> ERROR
//   (each slave has 64 bytes; they repeat inside its 1 KB region)
//
// Tests:
//   1. INCR4 write 0x10, then INCR4 read 0x10
//   2. WRAP4 read, start 0x18: 0x18, 0x1C, 0x10, 0x14
//   3. INCR4 write 0x00 with one BUSY in the middle, then read back
//   4. INCR4 write to 0x800 (nobody there): ERROR, the master cancels
//      the rest and carries on with a normal read
//
// Run: make sim | make waves | make lint

`timescale 1ns/1ps

module tb_ahb_part2;

    localparam logic [1:0] IDLE = 2'b00, BUSY = 2'b01, NONSEQ = 2'b10, SEQ = 2'b11;
    localparam logic [2:0] SINGLE = 3'b000, INCR   = 3'b001, WRAP4  = 3'b010, INCR4  = 3'b011,
                           WRAP8  = 3'b100, INCR8  = 3'b101, WRAP16 = 3'b110, INCR16 = 3'b111;
    localparam logic [2:0] WORD = 3'b010;

    logic        HCLK, HRESETn;
    logic [31:0] HADDR, HWDATA, HRDATA;
    logic [1:0]  HTRANS;
    logic        HWRITE;
    logic [2:0]  HSIZE, HBURST;
    logic        HREADY, HRESP;

    logic        HSEL_s1, HSEL_s2, HSEL_def;
    logic        HREADYOUT_s1, HREADYOUT_s2, HREADYOUT_def;
    logic        HRESP_s1, HRESP_s2, HRESP_def;
    logic [31:0] HRDATA_s1, HRDATA_s2;

    logic [7:0]  test_no;          // just for the waveform
    logic [8*6-1:0] htrans_txt;    // HTRANS as text (set to ASCII in GTKWave)
    int errors = 0;

    always_comb
        case (HTRANS)
            IDLE:    htrans_txt = "IDLE";
            BUSY:    htrans_txt = "BUSY";
            NONSEQ:  htrans_txt = "NONSEQ";
            default: htrans_txt = "SEQ";
        endcase

    ahb_bus bus (.*);

    ahb_slave s1 (
        .HSEL(HSEL_s1), .HPROT(4'b0011), .HMASTLOCK(1'b0),
        .HRDATA(HRDATA_s1), .HREADYOUT(HREADYOUT_s1), .HRESP(HRESP_s1), .*);

    ahb_slave s2 (
        .HSEL(HSEL_s2), .HPROT(4'b0011), .HMASTLOCK(1'b0),
        .HRDATA(HRDATA_s2), .HREADYOUT(HREADYOUT_s2), .HRESP(HRESP_s2), .*);

    ahb_default_slave sdef (
        .HSEL(HSEL_def), .HREADYOUT(HREADYOUT_def), .HRESP(HRESP_def), .*);

    // Next-address logic, shared by the burst builder below
    logic [31:0] ba_addr, ba_next;
    logic [2:0]  ba_size, ba_burst;
    ahb_burst_addr burst_addr (.addr(ba_addr), .hsize(ba_size), .hburst(ba_burst), .next_addr(ba_next));

    initial HCLK = 1'b0;
    always #5 HCLK = ~HCLK;

    // ------------------------------------------------------------
    // Beat list: one entry per address phase
    // ------------------------------------------------------------
    localparam int MAX = 64;
    int          n = 0;
    logic [1:0]  q_trans [MAX];
    logic [31:0] q_addr  [MAX];
    logic        q_write [MAX];
    logic [2:0]  q_burst [MAX];
    logic [31:0] q_data  [MAX];    // write data, or expected read data
    logic        q_err   [MAX];    // ERROR expected

    task automatic push(input logic [1:0] trans, input logic [31:0] addr, input logic wr,
                        input logic [2:0] burst, input logic [31:0] data, input logic err);
        q_trans[n] = trans;  q_addr[n] = addr;  q_write[n] = wr;
        q_burst[n] = burst;  q_data[n] = data;  q_err[n]   = err;
        n++;
    endtask

    // data[i] = base + (address / 4 within 64 bytes), so every word is different
    // and a wrong address always gives wrong data.
    function automatic logic [31:0] pat(input logic [31:0] base, input logic [31:0] addr);
        return base + {26'd0, addr[5:0]};
    endfunction

    // busy_at: put one BUSY before this beat (0 = none)
    task automatic burst4(input logic wr, input logic [2:0] burst, input logic [31:0] start,
                          input logic [31:0] base, input int busy_at, input logic err);
        logic [31:0] a;
        a = start;
        for (int i = 0; i < 4; i++) begin
            if (i != 0 && i == busy_at) push(BUSY, a, wr, burst, 32'h0, 1'b0);
            push((i == 0) ? NONSEQ : SEQ, a, wr, burst, pat(base, a), err);
            ba_addr = a; ba_size = WORD; ba_burst = burst;
            #0.1 a = ba_next;                       // the next-address RTL
        end
    endtask

    task automatic check(input int d);
        if (q_trans[d] == BUSY) begin
            if (HRESP !== 1'b0) begin errors++; $display("[%0t] FAIL BUSY: HRESP=%b", $time, HRESP); end
        end else if (HRESP !== q_err[d]) begin
            errors++; $display("[%0t] FAIL 0x%03h : HRESP=%b, expected %b", $time, q_addr[d][11:0], HRESP, q_err[d]);
        end else if (q_err[d])
            $display("[%0t] PASS %s 0x%03h ERROR, as expected", $time, q_write[d] ? "write" : "read ", q_addr[d][11:0]);
        else if (!q_write[d] && HRDATA !== q_data[d]) begin
            errors++; $display("[%0t] FAIL read  0x%03h : got 0x%08h, expected 0x%08h", $time, q_addr[d][11:0], HRDATA, q_data[d]);
        end else
            $display("[%0t] PASS %s 0x%03h = 0x%08h", $time, q_write[d] ? "write" : "read ", q_addr[d][11:0], q_write[d] ? HWDATA : HRDATA);
    endtask

    // ------------------------------------------------------------
    // Pipelined master (same idea as Part 1, plus ERROR handling)
    //   a = beat in the address phase, d = beat in the data phase
    // ------------------------------------------------------------
    task automatic run();
        int a = 0, d = 0;
        bit d_valid = 0;
        while (a < n || d_valid) begin
            if (a < n) begin
                HTRANS <= q_trans[a];  HADDR  <= q_addr[a];
                HWRITE <= q_write[a];  HBURST <= q_burst[a];
            end else begin
                HTRANS <= IDLE; HWRITE <= 1'b0; HBURST <= SINGLE;
            end
            if (d_valid && q_write[d] && q_trans[d] != BUSY) HWDATA <= q_data[d];

            @(posedge HCLK);
            if (HREADY) begin
                if (d_valid) check(d);
                d_valid = (a < n);
                d = a;
                if (a < n) a++;
            end else if (HRESP) begin
                // First ERROR cycle: cancel the rest of this burst.
                // HTRANS goes to IDLE for the second ERROR cycle.
                while (a < n && q_trans[a] != NONSEQ) a++;
                HTRANS <= IDLE;
                @(posedge HCLK);                 // second ERROR cycle ends here
                if (!HREADY || !HRESP) begin errors++; $display("[%0t] FAIL: no second ERROR cycle", $time); end
                check(d);
                d_valid = 0;
            end
        end
        HTRANS <= IDLE; HWRITE <= 1'b0; HBURST <= SINGLE;
        n = 0;
        repeat (2) @(posedge HCLK);
    endtask

    // ------------------------------------------------------------
    // Next-address RTL against a simple loop model, every burst type
    // ------------------------------------------------------------
    task automatic check_burst_addr();
        int beats, bytes, blk, checks;
        logic [31:0] exp_a;
        checks = 0;
        for (int b = 0; b < 8; b++)
            for (int s = 0; s < 3; s++)
                for (int st = 0; st < 256; st += (1 << s)) begin
                    beats = (b == 2 || b == 3) ? 4 : (b == 4 || b == 5) ? 8 : 16;
                    bytes = 1 << s;  blk = beats * bytes;
                    exp_a = st + bytes;
                    if ((b == 2 || b == 4 || b == 6) && (exp_a % blk == 0)) exp_a = exp_a - blk;
                    ba_addr = st; ba_size = s[2:0]; ba_burst = b[2:0];
                    #0.01;
                    checks++;
                    if (ba_next !== exp_a) begin
                        errors++; $display("FAIL next_addr burst=%0d size=%0d addr=0x%0h: 0x%0h, expected 0x%0h", b, s, st, ba_next, exp_a);
                    end
                end
        $display("next-address check: %0d cases", checks);
    endtask

    initial begin
        $timeformat(-9, 0, " ns", 0);
        $dumpfile("ahb_part2.vcd");
        $dumpvars(0, tb_ahb_part2);
        HRESETn = 1'b0; HADDR = '0; HTRANS = IDLE; HWRITE = 1'b0; HSIZE = WORD;
        HBURST = SINGLE; HWDATA = '0; test_no = 0;
        check_burst_addr();
        repeat (3) @(posedge HCLK);
        HRESETn <= 1'b1;
        @(posedge HCLK);

        burst4(1, INCR4, 32'h010, 32'hA000_0000, 0, 0);
        burst4(0, INCR4, 32'h010, 32'hA000_0000, 0, 0);
        test_no = 1; run();

        burst4(0, WRAP4, 32'h018, 32'hA000_0000, 0, 0);
        test_no = 2; run();

        burst4(1, INCR4, 32'h000, 32'hB000_0000, 2, 0);
        burst4(0, INCR4, 32'h000, 32'hB000_0000, 0, 0);
        test_no = 3; run();

        burst4(1, INCR4, 32'h800, 32'hC000_0000, 0, 1);
        push(NONSEQ, 32'h010, 0, SINGLE, pat(32'hA000_0000, 32'h10), 0);
        test_no = 4; run();

        if (errors == 0) $display("\n*** ALL TESTS PASSED ***\n");
        else             $display("\n*** %0d CHECK(S) FAILED ***\n", errors);
        $finish;
    end

    // Protocol check: every ERROR takes two cycles.
    // First HRESP = 1 with HREADY = 0, then HRESP = 1 with HREADY = 1.
    logic err_first;
    always @(posedge HCLK) begin
        if (HRESETn && HRESP && HREADY && !err_first) begin
            errors++; $display("[%0t] FAIL: ERROR without its first cycle (HREADY = 0)", $time);
        end
        err_first <= HRESETn & HRESP & ~HREADY;
    end

    // One line per clock, used to double-check the slides (+trace)
    always @(posedge HCLK)
        if (HRESETn && $test$plusargs("trace"))
            $display("T %0t t%0d %s A=%03h W=%b B=%0d WD=%08h RD=%08h RDY=%b RESP=%b sel=%b", $time, test_no,
                     htrans_txt, HADDR[11:0], HWRITE, HBURST, HWDATA, HRDATA, HREADY, HRESP, bus.mux_sel);

endmodule

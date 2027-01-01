// VLSIZEN - AMBA AHB Video 3
// Testbench: AHB master -> AHB bus -> bridge -> two APB peripherals
//
//   0x000 - 0x3FF   AHB memory (the slave from AHB Part 1, not changed)
//   0x400 - 0x7FF   the bridge:
//       0x400 - 0x4FF   APB peripheral 1 (from the APB episode, not changed)
//       0x500 - 0x5FF   APB peripheral 2 (same block, never slow)
//       0x600 - 0x7FF   nobody -> error
//   0x800 and up    AHB default slave -> error
//
// Tests:
//   1. Write 0x400, with a read of the ID (0x410) right behind it
//   2. Slow register 0x40C: PREADY = 0 becomes HREADY = 0
//   3. Byte write to 0x401 (PSTRB), then read 0x400 back
//   4. INCR4 write to 0x500: one AHB burst = four APB transfers
//   5. Write to the read-only ID 0x410: PSLVERR becomes a 2-cycle ERROR
// After that: random transfers (no waves), checked against a model.
//
// Run: make sim | make waves | make lint

`timescale 1ns/1ps

module tb_ahb_apb_bridge;

    localparam logic [1:0] IDLE = 2'b00, BUSY = 2'b01, NONSEQ = 2'b10, SEQ = 2'b11;
    localparam logic [2:0] SINGLE = 3'b000, INCR4 = 3'b011;
    localparam logic [2:0] BYTE = 3'b000, HALF = 3'b001, WORD = 3'b010;
    localparam logic [31:0] ID1 = 32'h1111_2027, ID2 = 32'h2222_2027;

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

    logic        PSEL, PENABLE, PWRITE, PREADY, PSLVERR;
    logic [31:0] PADDR, PWDATA, PRDATA;
    logic [3:0]  PSTRB;
    logic        PSEL_1, PSEL_2, PREADY_1, PREADY_2, PSLVERR_1, PSLVERR_2;
    logic [31:0] PRDATA_1, PRDATA_2;

    logic [7:0]     test_no;       // just for the waveform
    logic [8*6-1:0] htrans_txt;    // HTRANS and FSM state as text (ASCII in GTKWave)
    logic [8*6-1:0] state_txt;
    int errors = 0;
    bit quiet  = 0;

    always_comb begin
        case (HTRANS)
            IDLE:    htrans_txt = "IDLE";
            BUSY:    htrans_txt = "BUSY";
            NONSEQ:  htrans_txt = "NONSEQ";
            default: htrans_txt = "SEQ";
        endcase
        case (bridge.state)
            2'd0:    state_txt = "IDLE";
            2'd1:    state_txt = "SETUP";
            2'd2:    state_txt = "ACCESS";
            default: state_txt = "ERROR";
        endcase
    end

    // ---------------- AHB side ----------------
    ahb_bus bus (.*);

    ahb_slave mem (
        .HSEL(HSEL_s1), .HPROT(4'b0011), .HMASTLOCK(1'b0),
        .HRDATA(HRDATA_s1), .HREADYOUT(HREADYOUT_s1), .HRESP(HRESP_s1), .*);

    ahb_default_slave sdef (
        .HSEL(HSEL_def), .HREADYOUT(HREADYOUT_def), .HRESP(HRESP_def), .*);

    // The bridge takes the place of slave 2
    ahb_apb_bridge bridge (
        .HSEL(HSEL_s2),
        .HRDATA(HRDATA_s2), .HREADYOUT(HREADYOUT_s2), .HRESP(HRESP_s2), .*);

    // ---------------- APB side ----------------
    apb_bus pbus (.*);

    apb_slave #(.ID_VALUE(ID1), .WAIT_CYCLES(2)) p1 (
        .PCLK(HCLK), .PRESETn(HRESETn), .PSEL(PSEL_1), .PADDR(PADDR[7:0]),
        .PRDATA(PRDATA_1), .PREADY(PREADY_1), .PSLVERR(PSLVERR_1), .*);

    apb_slave #(.ID_VALUE(ID2), .WAIT_CYCLES(0)) p2 (
        .PCLK(HCLK), .PRESETn(HRESETn), .PSEL(PSEL_2), .PADDR(PADDR[7:0]),
        .PRDATA(PRDATA_2), .PREADY(PREADY_2), .PSLVERR(PSLVERR_2), .*);

    initial HCLK = 1'b0;
    always #5 HCLK = ~HCLK;

    // ------------------------------------------------------------
    // Transfer list: one entry per address phase
    // ------------------------------------------------------------
    localparam int MAX = 4096;
    int          n = 0;
    logic [1:0]  q_trans [MAX];
    logic [31:0] q_addr  [MAX];
    logic        q_write [MAX];
    logic [2:0]  q_size  [MAX];
    logic [2:0]  q_burst [MAX];
    logic [31:0] q_data  [MAX];

    task automatic push(input logic [1:0] trans, input logic [31:0] addr, input logic wr,
                        input logic [2:0] size, input logic [2:0] burst, input logic [31:0] data);
        q_trans[n] = trans;  q_addr[n]  = addr;   q_write[n] = wr;
        q_size[n]  = size;   q_burst[n] = burst;  q_data[n]  = data;
        n++;
    endtask

    // ------------------------------------------------------------
    // Model: what should be in the memory and in the registers?
    // ------------------------------------------------------------
    logic [31:0] m_mem [16];
    logic [31:0] m_reg [2][4];
    int          n_apb_exp = 0, n_apb = 0;     // APB transfers: expected / seen

    function automatic logic exp_error(input logic [31:0] a, input logic wr);
        if (a < 32'h400) return 1'b0;                      // AHB memory
        if (a >= 32'h600) return 1'b1;                     // nobody there
        if (a[7:2] > 6'd4) return 1'b1;                    // hole in the register map
        return wr & (a[7:2] == 6'd4);                      // ID is read-only
    endfunction

    function automatic logic [31:0] exp_read(input logic [31:0] a);
        if (a < 32'h400)   return m_mem[a[5:2]];
        if (a[7:2] == 6'd4) return a[8] ? ID2 : ID1;
        return m_reg[a[8]][a[3:2]];
    endfunction

    task automatic model_write(input logic [31:0] a, input logic [2:0] size, input logic [31:0] data);
        for (int b = 0; b < 4; b++)
            if (b >= int'(a[1:0]) && b < int'(a[1:0]) + (1 << size)) begin
                if (a < 32'h400) m_mem[a[5:2]][b*8 +: 8] = data[b*8 +: 8];
                else             m_reg[a[8]][a[3:2]][b*8 +: 8] = data[b*8 +: 8];
            end
    endtask

    // Called at the end of every data phase
    task automatic check(input int d);
        logic        e;
        logic [31:0] a;
        a = q_addr[d];
        e = exp_error(a, q_write[d]);
        if (!q_trans[d][1]) begin                          // IDLE or BUSY
            if (HRESP !== 1'b0) begin errors++; $display("[%0t] FAIL IDLE/BUSY: HRESP=%b", $time, HRESP); end
        end else begin
            if (a >= 32'h400 && a < 32'h800) n_apb_exp++;
            if (HRESP !== e) begin
                errors++; $display("[%0t] FAIL 0x%03h : HRESP=%b, expected %b", $time, a[11:0], HRESP, e);
            end else if (!e && !q_write[d] && HRDATA !== exp_read(a)) begin
                errors++; $display("[%0t] FAIL read  0x%03h : got 0x%08h, expected 0x%08h", $time, a[11:0], HRDATA, exp_read(a));
            end else if (!quiet) begin
                if (e) $display("[%0t] PASS %s 0x%03h ERROR, as expected", $time, q_write[d] ? "write" : "read ", a[11:0]);
                else   $display("[%0t] PASS %s 0x%03h = 0x%08h", $time, q_write[d] ? "write" : "read ", a[11:0], q_write[d] ? HWDATA : HRDATA);
            end
            if (!e && q_write[d]) model_write(a, q_size[d], q_data[d]);
        end
    endtask

    // ------------------------------------------------------------
    // Pipelined master (from Part 2)
    //   a = transfer in the address phase, d = transfer in the data phase
    //   keep_going = 1: after an ERROR, do not cancel the next transfer
    // ------------------------------------------------------------
    task automatic drive(input int a);
        if (a < n) begin
            HTRANS <= q_trans[a];  HADDR <= q_addr[a];  HWRITE <= q_write[a];
            HSIZE  <= q_size[a];   HBURST <= q_burst[a];
        end else begin
            HTRANS <= IDLE; HWRITE <= 1'b0; HBURST <= SINGLE;
        end
    endtask

    task automatic run(input bit keep_going);
        int a = 0, d = 0;
        bit d_valid = 0;
        while (a < n || d_valid) begin
            drive(a);
            if (d_valid && q_write[d] && q_trans[d][1]) HWDATA <= q_data[d];
            @(posedge HCLK);
            if (HREADY) begin
                if (d_valid) check(d);
                d_valid = (a < n);
                d = a;
                if (a < n) a++;
            end else if (HRESP && !keep_going) begin
                // First ERROR cycle: cancel the rest of this burst and
                // drive IDLE during the second ERROR cycle.
                while (a < n && !(q_trans[a] == NONSEQ || q_trans[a] == IDLE)) a++;
                HTRANS <= IDLE;
                @(posedge HCLK);
                if (!HREADY || !HRESP) begin errors++; $display("[%0t] FAIL: no second ERROR cycle", $time); end
                check(d);
                d_valid = 0;
            end
        end
        drive(n);
        n = 0;
        repeat (2) @(posedge HCLK);
    endtask

    // ------------------------------------------------------------
    // Random transfers: all sizes, all regions, IDLE gaps
    // ------------------------------------------------------------
    task automatic random_list(input int count);
        logic [31:0] a;
        logic [2:0]  s;
        for (int i = 0; i < count; i++) begin
            if ($urandom_range(9) == 0) push(IDLE, 32'h0, 0, WORD, SINGLE, 0);
            s = 3'($urandom_range(2));
            case ($urandom_range(9))
                0, 1:    a = $urandom_range(63);                        // AHB memory
                2:       a = 32'h600 + $urandom_range(511);             // hole behind the bridge
                3:       a = 32'h800 + $urandom_range(255);             // AHB default slave
                default: a = 32'h400 + 256*$urandom_range(1) + $urandom_range(23);
            endcase
            a = (a >> s) << s;                                          // aligned
            if ($urandom_range(7) == 0 && a[3:0] == 0 && a < 32'h600) begin   // a burst, sometimes with BUSY
                for (int b = 0; b < 4; b++) begin
                    if (b != 0 && $urandom_range(3) == 0) push(BUSY, a + 4*b, 1, WORD, INCR4, 0);
                    push(b == 0 ? NONSEQ : SEQ, a + 4*b, 1, WORD, INCR4, $urandom);
                end
            end else
                push(NONSEQ, a, 1'($urandom_range(1)), s, SINGLE, $urandom);
        end
    endtask

    initial begin
        $timeformat(-9, 0, " ns", 0);
        $dumpfile("ahb_apb_bridge.vcd");
        $dumpvars(0, tb_ahb_apb_bridge);
        for (int i = 0; i < 16; i++) m_mem[i] = '0;
        for (int p = 0; p < 2; p++) for (int r = 0; r < 4; r++) m_reg[p][r] = '0;
        HRESETn = 1'b0; HADDR = '0; HTRANS = IDLE; HWRITE = 1'b0; HSIZE = WORD;
        HBURST = SINGLE; HWDATA = '0; test_no = 0;
        repeat (3) @(posedge HCLK);
        HRESETn <= 1'b1;
        @(posedge HCLK);

        push(NONSEQ, 32'h400, 1, WORD, SINGLE, 32'hA1A1_A1A1);
        push(NONSEQ, 32'h410, 0, WORD, SINGLE, 0);
        test_no = 1; run(0);

        push(NONSEQ, 32'h40C, 1, WORD, SINGLE, 32'hB2B2_B2B2);
        push(NONSEQ, 32'h40C, 0, WORD, SINGLE, 0);
        test_no = 2; run(0);

        push(NONSEQ, 32'h401, 1, BYTE, SINGLE, 32'h0000_CC00);
        push(NONSEQ, 32'h400, 0, WORD, SINGLE, 0);
        test_no = 3; run(0);

        for (int i = 0; i < 4; i++)
            push(i == 0 ? NONSEQ : SEQ, 32'h500 + 4*i, 1, WORD, INCR4, 32'hD000_0000 + i);
        test_no = 4; run(0);

        push(NONSEQ, 32'h410, 1, WORD, SINGLE, 32'hEEEE_EEEE);
        push(NONSEQ, 32'h400, 0, WORD, SINGLE, 0);
        test_no = 5; run(0);

        // Random transfers. Not in the waves, so the file stays small.
        $dumpoff;
        quiet = 1; test_no = 6;
        random_list(1500); run(0);          // master cancels after an ERROR
        random_list(1500); run(1);          // master continues after an ERROR
        $display("random transfers: 3000 steps, %0d APB transfers", n_apb);

        if (n_apb !== n_apb_exp) begin errors++; $display("FAIL: %0d APB transfers, expected %0d", n_apb, n_apb_exp); end
        if (errors == 0) $display("\n*** ALL TESTS PASSED ***\n");
        else             $display("\n*** %0d CHECK(S) FAILED ***\n", errors);
        $finish;
    end

    // ------------------------------------------------------------
    // Protocol checks, every clock
    // ------------------------------------------------------------
    logic        p_sel, p_en, p_rdy, p_wr, err_first;
    logic [31:0] p_addr, p_wdata;
    logic [3:0]  p_strb;

    task automatic rule(input logic ok, input string msg);
        if (!ok) begin errors++; $display("[%0t] FAIL rule: %s", $time, msg); end
    endtask

    always @(posedge HCLK) if (HRESETn) begin
        rule(!(PSEL_1 && PSEL_2), "two PSEL at the same time");
        rule(!(PENABLE && !PSEL), "PENABLE without PSEL");
        if (PSEL && !PENABLE)            rule(!(p_sel && !p_en), "SETUP longer than one clock");
        if (PENABLE)                     rule(p_sel, "ACCESS without SETUP");
        if (p_sel && !p_en)              rule(PSEL && PENABLE, "no ACCESS after SETUP");
        if (p_sel && p_en && !p_rdy)     rule(PSEL && PENABLE, "ACCESS ended before PREADY");
        if (p_sel && p_en && p_rdy)      rule(!PENABLE, "PENABLE high after the end");
        if (p_sel && !(p_en && p_rdy)) begin
            rule(PADDR == p_addr && PWRITE == p_wr && PSTRB == p_strb, "address or control changed");
            if (PWRITE) rule(PWDATA == p_wdata, "PWDATA changed");
        end
        if (PSEL && !PWRITE)             rule(PSTRB == 4'b0000, "PSTRB must be 0 for a read");
        rule(!(HRESP && HREADY && !err_first), "ERROR without its first cycle");
        if (PSEL && PENABLE && PREADY) n_apb++;
    end

    always @(posedge HCLK) begin
        p_sel <= PSEL & HRESETn;  p_en <= PENABLE;  p_rdy <= PREADY;  p_wr <= PWRITE;
        p_addr <= PADDR;  p_wdata <= PWDATA;  p_strb <= PSTRB;
        err_first <= HRESETn & HRESP & ~HREADY;
    end

    // Nobody may stop the bus for ever
    int stuck = 0;
    always @(posedge HCLK) begin
        stuck <= (HRESETn && !HREADY) ? stuck + 1 : 0;
        if (stuck > 50) begin
            $display("[%0t] FAIL: HREADY = 0 for 50 clocks, the bus hangs", $time);
            $finish;
        end
    end

    // One line per clock, used for the timing diagrams on the slides (+trace)
    always @(posedge HCLK)
        if (HRESETn && test_no < 6 && $test$plusargs("trace"))
            $display("T %0t t%0d %s A=%03h W=%b S=%0d WD=%08h RD=%08h RDY=%b RESP=%b ST=%s PSEL=%b PEN=%b PA=%03h PWD=%08h PRD=%08h PS=%b PRDY=%b PERR=%b",
                     $time, test_no, htrans_txt, HADDR[11:0], HWRITE, HSIZE, HWDATA, HRDATA, HREADY, HRESP,
                     state_txt, PSEL, PENABLE, PADDR[11:0], PWDATA, PRDATA, PSTRB, PREADY, PSLVERR);

endmodule

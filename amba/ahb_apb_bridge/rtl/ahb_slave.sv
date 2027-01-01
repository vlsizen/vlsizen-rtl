// VLSIZEN - AMBA AHB Video 1 (Part 1)
// AHB-Lite slave: a small 64-byte memory.
//
// Names - all mean the same thing:
//   Master  = Manager       (the CPU / DMA that starts transfers)
//   Slave   = Subordinate   (this block)
//
// Memory map (offset inside this slave, 16 words of 32 bits):
//   0x00 - 0x1F   FAST  -> no wait states
//   0x20 - 0x3F   SLOW  -> WAIT_CYCLES wait states (HREADYOUT low)
//
// The big idea of AHB: every transfer has two phases,
//   ADDRESS phase : master drives HADDR, HTRANS, HWRITE, HSIZE
//   DATA    phase : one cycle later, HWDATA / HRDATA move
// and the ADDRESS phase of the next transfer overlaps the DATA phase
// of this one. So the slave must REMEMBER the address phase in flops.
//
// Part 1 covers single transfers and wait states.
// Part 2 adds bursts (HBURST / SEQ) and the ERROR response (HRESP).
//
// Run (from the amba/ahb/ folder):
//   make sim     -> compile + run, prints PASS/FAIL
//   make waves   -> open GTKWave
//   make lint    -> Verilator lint

`timescale 1ns/1ps

module ahb_slave #(
    parameter int ADDR_WIDTH  = 32,
    parameter int DATA_WIDTH  = 32,
    parameter int MEM_WORDS   = 16,
    parameter int WAIT_CYCLES = 2
) (
    // Global signals
    input  logic                  HCLK,
    input  logic                  HRESETn,     // active low reset

    // Address phase (from master, through the decoder)
    input  logic                  HSEL,        // decoder: "this address is mine"
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [ADDR_WIDTH-1:0] HADDR,       // slave uses only the low bits; the decoder uses the high bits
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [1:0]            HTRANS,      // IDLE / BUSY / NONSEQ / SEQ
    input  logic                  HWRITE,      // 1 = write, 0 = read
    input  logic [2:0]            HSIZE,       // 0 = byte, 1 = halfword, 2 = word

    // Not needed by this slave (a simple memory can ignore them)
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [2:0]            HBURST,      // burst type - Part 2
    input  logic [3:0]            HPROT,       // protection info
    input  logic                  HMASTLOCK,   // locked sequence
    /* verilator lint_on UNUSEDSIGNAL */

    // Data phase
    input  logic [DATA_WIDTH-1:0] HWDATA,      // write data: one cycle AFTER the address
    input  logic                  HREADY,      // from the bus: previous transfer is done

    // Back to master (through the bus mux)
    output logic [DATA_WIDTH-1:0] HRDATA,
    output logic                  HREADYOUT,   // 0 = I need a wait state
    output logic                  HRESP        // 0 = OKAY, 1 = ERROR (Part 2)
);

    // ------------------------------------------------------------
    // HTRANS encoding
    // ------------------------------------------------------------
    //   IDLE   = 00  no transfer
    //   BUSY   = 01  master pauses inside a burst (Part 2)
    //   NONSEQ = 10  single transfer, or first beat of a burst
    //   SEQ    = 11  next beat of a burst (Part 2)
    localparam logic [1:0] NONSEQ = 2'b10;
    localparam logic [1:0] SEQ    = 2'b11;

    localparam int IDX_WIDTH = $clog2(MEM_WORDS);
    localparam int OFF_WIDTH = IDX_WIDTH + 2;               // byte offset bits (6 for 64 bytes)

    logic [DATA_WIDTH-1:0] mem [MEM_WORDS];

    // ------------------------------------------------------------
    // 1. Is there a real transfer in the ADDRESS phase?
    //    - HSEL     : the address belongs to me
    //    - HTRANS   : NONSEQ or SEQ (IDLE and BUSY carry no data)
    //    - HREADY   : the bus has finished the previous data phase,
    //                 so this address phase is being accepted now
    //    HREADY is the BUS signal, not my own HREADYOUT. Another
    //    slave may be stretching its data phase right now.
    // ------------------------------------------------------------
    logic addr_phase_valid;
    assign addr_phase_valid = HSEL & ((HTRANS == NONSEQ) | (HTRANS == SEQ)) & HREADY;

    // ------------------------------------------------------------
    // 2. Save the address phase in flops.
    //    In the DATA phase HADDR already shows the NEXT transfer,
    //    so we must use these saved copies.
    //    Update only when HREADY = 1 (a new address phase ends).
    // ------------------------------------------------------------
    logic                 dph_valid;    // a transfer is in its data phase
    logic                 dph_write;
    logic [OFF_WIDTH-1:0] dph_addr;
    logic [2:0]           dph_size;

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            dph_valid <= 1'b0;
            dph_write <= 1'b0;
            dph_addr  <= '0;
            dph_size  <= '0;
        end else if (HREADY) begin
            dph_valid <= addr_phase_valid;
            dph_write <= HWRITE;
            dph_addr  <= HADDR[OFF_WIDTH-1:0];
            dph_size  <= HSIZE;
        end
    end

    // ------------------------------------------------------------
    // 3. Wait states (HREADYOUT)
    //    The SLOW half (offset 0x20-0x3F) holds HREADYOUT low for
    //    WAIT_CYCLES cycles of the data phase.
    //    With no transfer in the data phase, HREADYOUT = 1
    //    (IDLE gets a zero-wait OKAY response).
    // ------------------------------------------------------------
    logic       dph_slow;
    logic [3:0] wait_cnt;

    assign dph_slow = dph_valid & dph_addr[OFF_WIDTH-1];

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn)
            wait_cnt <= '0;
        else if (dph_slow && !HREADYOUT)
            wait_cnt <= wait_cnt + 1'b1;
        else
            wait_cnt <= '0;
    end

    assign HREADYOUT = dph_slow ? (wait_cnt == 4'(WAIT_CYCLES)) : 1'b1;

    // Part 1: every transfer is OKAY. Part 2 adds the 2-cycle ERROR.
    assign HRESP = 1'b0;

    // ------------------------------------------------------------
    // 4. Byte lanes from HSIZE + address (AHB has no write strobes)
    //    Little endian: byte at offset 0 is HWDATA[7:0].
    //      byte     at 0x05 -> lane 1 -> 0010
    //      halfword at 0x0A -> lanes 2,3 -> 1100
    //      word     at 0x0C -> all lanes -> 1111
    // ------------------------------------------------------------
    function automatic logic [3:0] byte_lanes(input logic [2:0] size,
                                              input logic [1:0] addr_lsb);
        case (size)
            3'b000:  return 4'b0001 << addr_lsb;                 // byte
            3'b001:  return 4'b0011 << {addr_lsb[1], 1'b0};      // halfword
            default: return 4'b1111;                             // word
        endcase
    endfunction

    logic [3:0] dph_lanes;
    assign dph_lanes = byte_lanes(dph_size, dph_addr[1:0]);

    // ------------------------------------------------------------
    // 5. WRITE - happens at the END of the data phase:
    //    saved address phase was a write, HWDATA is valid now,
    //    and the slave is ready (HREADYOUT = 1).
    // ------------------------------------------------------------
    logic wr_en;
    assign wr_en = dph_valid & dph_write & HREADYOUT;

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            for (int i = 0; i < MEM_WORDS; i++)
                mem[i] <= '0;
        end else if (wr_en) begin
            for (int b = 0; b < DATA_WIDTH/8; b++)
                if (dph_lanes[b])
                    mem[dph_addr[OFF_WIDTH-1:2]][b*8 +: 8] <= HWDATA[b*8 +: 8];
        end
    end

    // ------------------------------------------------------------
    // 6. READ - drive HRDATA in the data phase, from the SAVED address.
    //    The master samples it at the edge where HREADY = 1.
    //    Slow half: data shows up only in the last cycle (HREADYOUT = 1).
    //    Drive 0 otherwise, so the bus is clean in the waves.
    // ------------------------------------------------------------
    logic rd_en;
    assign rd_en  = dph_valid & ~dph_write & HREADYOUT;
    assign HRDATA = rd_en ? mem[dph_addr[OFF_WIDTH-1:2]] : '0;

endmodule

// VLSIZEN - AMBA AHB Video 3
// AHB-to-APB bridge.
//
//   On the AHB side it is a SLAVE  (it answers with HREADYOUT, HRESP, HRDATA)
//   On the APB side it is a MASTER (it drives PSEL, PENABLE, PADDR, ...)
//
// One AHB transfer becomes one APB transfer:
//
//   AHB address phase -> SETUP -> ACCESS -> (ACCESS again while PREADY = 0)
//
// The AHB data phase lasts as long as the APB transfer. The bridge keeps
// HREADYOUT = 0 until APB is done, so the AHB master waits.
//
// Both sides use the same clock (PCLK = HCLK).

`timescale 1ns/1ps

module ahb_apb_bridge (
    input  logic        HCLK,
    input  logic        HRESETn,

    // AHB side: we are a slave
    input  logic        HSEL,
    input  logic [31:0] HADDR,
    input  logic [1:0]  HTRANS,
    input  logic        HWRITE,
    input  logic [2:0]  HSIZE,
    input  logic [31:0] HWDATA,
    input  logic        HREADY,        // bus HREADY
    output logic        HREADYOUT,
    output logic        HRESP,
    output logic [31:0] HRDATA,

    // APB side: we are the master
    output logic        PSEL,
    output logic        PENABLE,
    output logic        PWRITE,
    output logic [31:0] PADDR,
    output logic [31:0] PWDATA,
    output logic [3:0]  PSTRB,
    input  logic [31:0] PRDATA,
    input  logic        PREADY,
    input  logic        PSLVERR
);

    localparam logic [1:0] NONSEQ = 2'b10;
    localparam logic [1:0] SEQ    = 2'b11;

    // ------------------------------------------------------------
    // 1. Is a new transfer for us accepted at this clock edge?
    //    (same check as in the AHB slave from Part 1)
    // ------------------------------------------------------------
    logic start;
    assign start = HSEL & ((HTRANS == NONSEQ) | (HTRANS == SEQ)) & HREADY;

    // ------------------------------------------------------------
    // 2. Byte lanes: AHB says HSIZE + address, APB wants PSTRB
    // ------------------------------------------------------------
    logic [1:0] lane;
    logic [3:0] strb;
    assign lane = HADDR[1:0];

    always_comb
        case (HSIZE)
            3'b000:  strb = 4'b0001 << lane;       // byte
            3'b001:  strb = 4'b0011 << lane;       // halfword (lane is 0 or 2)
            default: strb = 4'b1111;               // word
        endcase

    // ------------------------------------------------------------
    // 3. Save the address phase. HADDR moves on after this edge,
    //    but APB needs the same address until the end.
    // ------------------------------------------------------------
    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            PADDR  <= '0;
            PWRITE <= 1'b0;
            PSTRB  <= '0;
        end else if (start) begin
            PADDR  <= {HADDR[31:2], 2'b00};     // word address, PSTRB picks the bytes
            PWRITE <= HWRITE;
            PSTRB  <= HWRITE ? strb : 4'b0000;  // APB4: PSTRB = 0 for reads
        end
    end

    // ------------------------------------------------------------
    // 4. State machine
    // ------------------------------------------------------------
    typedef enum logic [1:0] {IDLE, SETUP, ACCESS, ERROR} state_t;
    state_t state, next;

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) state <= IDLE;
        else          state <= next;
    end

    always_comb begin
        next = IDLE;
        case (state)
            SETUP:   next = ACCESS;                    // always one clock
            ACCESS:  if (!PREADY)      next = ACCESS;  // peripheral is slow
                     else if (PSLVERR) next = ERROR;
                     else if (start)   next = SETUP;   // next transfer is waiting
            default: if (start)        next = SETUP;   // IDLE and ERROR
        endcase
    end

    // ------------------------------------------------------------
    // 5. APB outputs
    //    HWDATA is valid in the AHB data phase = SETUP and ACCESS.
    //    HREADY = 0 makes the master hold it, so no register is needed.
    // ------------------------------------------------------------
    assign PSEL    = (state == SETUP) | (state == ACCESS);
    assign PENABLE = (state == ACCESS);
    assign PWDATA  = HWDATA;

    // ------------------------------------------------------------
    // 6. AHB answer
    //    An APB error is ONE cycle, an AHB ERROR is TWO:
    //      last ACCESS cycle : HRESP = 1, HREADYOUT = 0
    //      ERROR state       : HRESP = 1, HREADYOUT = 1
    // ------------------------------------------------------------
    logic apb_error;
    assign apb_error = (state == ACCESS) & PREADY & PSLVERR;

    always_comb
        case (state)
            SETUP:   HREADYOUT = 1'b0;
            ACCESS:  HREADYOUT = PREADY & ~PSLVERR;
            default: HREADYOUT = 1'b1;                 // IDLE and ERROR
        endcase

    assign HRESP  = apb_error | (state == ERROR);
    assign HRDATA = PRDATA;

endmodule

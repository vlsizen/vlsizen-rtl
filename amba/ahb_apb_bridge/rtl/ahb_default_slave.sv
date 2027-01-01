// VLSIZEN - AMBA AHB Video 2 (Part 2)
// Default slave: answers for every address that belongs to nobody.
//
//   NONSEQ / SEQ  -> ERROR response, always two cycles:
//                      cycle 1: HRESP = 1, HREADYOUT = 0
//                      cycle 2: HRESP = 1, HREADYOUT = 1
//   IDLE / BUSY   -> OKAY, no wait state

`timescale 1ns/1ps

module ahb_default_slave (
    input  logic       HCLK,
    input  logic       HRESETn,
    input  logic       HSEL,        // wired to HSEL_def: nobody else owns this address
    input  logic [1:0] HTRANS,
    input  logic       HREADY,       // bus HREADY
    output logic       HREADYOUT,
    output logic       HRESP
);

    typedef enum logic [1:0] {OKAY, ERR1, ERR2} state_t;
    state_t state;

    localparam logic [1:0] NONSEQ = 2'b10;
    localparam logic [1:0] SEQ    = 2'b11;

    logic bad_access;
    assign bad_access = HSEL & ((HTRANS == NONSEQ) | (HTRANS == SEQ)) & HREADY;

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn)
            state <= OKAY;
        else if (state == ERR1)
            state <= ERR2;                        // second cycle
        else
            state <= bad_access ? ERR1 : OKAY;    // a new transfer?
    end

    assign HREADYOUT = (state != ERR1);
    assign HRESP     = (state != OKAY);

endmodule

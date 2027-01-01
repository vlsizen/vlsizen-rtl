// VLSIZEN - AMBA AHB Video 3
// The APB side of the bus: one PSEL per peripheral + answer mux.
//
//   peripheral 1   0x400 - 0x4FF
//   peripheral 2   0x500 - 0x5FF
//   nobody         0x600 - 0x7FF   -> error
//
// Compare with ahb_bus.sv: there the select had to be SAVED for the mux.
// Here PADDR stays the same for the whole transfer, so the same select
// works for the request and for the answer. No register.

`timescale 1ns/1ps

module apb_bus (
    // From the bridge
    input  logic        PSEL,
    input  logic        PENABLE,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [31:0] PADDR,          // the decoder needs only bits 9:8
    /* verilator lint_on UNUSEDSIGNAL */

    // One select per peripheral
    output logic        PSEL_1,
    output logic        PSEL_2,

    // From the peripherals
    input  logic        PREADY_1,  PREADY_2,
    input  logic        PSLVERR_1, PSLVERR_2,
    input  logic [31:0] PRDATA_1,  PRDATA_2,

    // To the bridge
    output logic        PREADY,
    output logic        PSLVERR,
    output logic [31:0] PRDATA
);

    logic [1:0] region;
    assign region = PADDR[9:8];         // 256 bytes per peripheral

    assign PSEL_1 = PSEL & (region == 2'd0);
    assign PSEL_2 = PSEL & (region == 2'd1);

    always_comb
        case (region)
            2'd0:    begin PREADY = PREADY_1; PSLVERR = PSLVERR_1;      PRDATA = PRDATA_1; end
            2'd1:    begin PREADY = PREADY_2; PSLVERR = PSLVERR_2;      PRDATA = PRDATA_2; end
            default: begin PREADY = 1'b1;     PSLVERR = PSEL & PENABLE; PRDATA = '0;       end
        endcase

endmodule

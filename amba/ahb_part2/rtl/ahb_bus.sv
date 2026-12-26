// VLSIZEN - AMBA AHB Video 2 (Part 2)
// The AHB-Lite bus: address decoder + response mux.
//
//   slave 1        0x0000_0000 - 0x0000_03FF   (1 KB)
//   slave 2        0x0000_0400 - 0x0000_07FF   (1 KB)
//   default slave  everything else             (answers ERROR)
//
// 1 KB is the smallest region AHB allows per slave. An incrementing
// burst never crosses a 1 KB boundary, so it never changes slave.

`timescale 1ns/1ps

module ahb_bus (
    input  logic        HCLK,
    input  logic        HRESETn,

    // Address phase, from the master
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [31:0] HADDR,          // the decoder needs only bits 31:10
    /* verilator lint_on UNUSEDSIGNAL */

    // Decoder outputs
    output logic        HSEL_s1,
    output logic        HSEL_s2,
    output logic        HSEL_def,

    // Data phase, from each slave
    input  logic        HREADYOUT_s1, HREADYOUT_s2, HREADYOUT_def,
    input  logic        HRESP_s1,     HRESP_s2,     HRESP_def,
    input  logic [31:0] HRDATA_s1,    HRDATA_s2,

    // To the master (HREADY also goes to every slave)
    output logic        HREADY,
    output logic        HRESP,
    output logic [31:0] HRDATA
);

    // ------------------------------------------------------------
    // 1. Decoder: ADDRESS phase, pure combinational
    // ------------------------------------------------------------
    assign HSEL_s1  = (HADDR[31:10] == 22'd0);
    assign HSEL_s2  = (HADDR[31:10] == 22'd1);
    assign HSEL_def = ~(HSEL_s1 | HSEL_s2);

    // ------------------------------------------------------------
    // 2. Remember who was selected: moves HSEL to the DATA phase
    // ------------------------------------------------------------
    logic [2:0] mux_sel;     // {default, slave 2, slave 1}

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn)
            mux_sel <= 3'b000;
        else if (HREADY)
            mux_sel <= {HSEL_def, HSEL_s2, HSEL_s1};
    end

    // ------------------------------------------------------------
    // 3. Mux: DATA phase, the saved select picks the answer
    // ------------------------------------------------------------
    always_comb begin
        case (mux_sel)
            3'b001:  begin HREADY = HREADYOUT_s1;  HRESP = HRESP_s1;  HRDATA = HRDATA_s1; end
            3'b010:  begin HREADY = HREADYOUT_s2;  HRESP = HRESP_s2;  HRDATA = HRDATA_s2; end
            3'b100:  begin HREADY = HREADYOUT_def; HRESP = HRESP_def; HRDATA = '0;        end
            default: begin HREADY = 1'b1;          HRESP = 1'b0;      HRDATA = '0;        end
        endcase
    end

endmodule

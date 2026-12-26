// VLSIZEN - AMBA AHB Video 2 (Part 2)
// Next address of a burst (used by the MASTER for every SEQ beat).
//
//   INCR / INCR4 / INCR8 / INCR16 : address + size
//   WRAP4 / WRAP8 / WRAP16        : same, but it stays inside a block of
//                                   beats x size bytes
//   Example: WRAP4, word, start 0x18 -> block is 16 bytes (0x10-0x1F)
//            0x18, 0x1C, 0x10, 0x14

`timescale 1ns/1ps

module ahb_burst_addr (
    input  logic [31:0] addr,        // address of this beat
    input  logic [2:0]  hsize,       // 0 = byte, 1 = halfword, 2 = word
    input  logic [2:0]  hburst,
    output logic [31:0] next_addr    // address of the next beat
);

    localparam logic [2:0] WRAP4  = 3'b010;
    localparam logic [2:0] WRAP8  = 3'b100;
    localparam logic [2:0] WRAP16 = 3'b110;

    logic [31:0] incr;       // plain increment
    logic [31:0] wrap_mask;  // 1 = this address bit may change

    assign incr = addr + (32'd1 << hsize);

    always_comb begin
        case (hburst)
            WRAP4:   wrap_mask = (32'd4  << hsize) - 32'd1;
            WRAP8:   wrap_mask = (32'd8  << hsize) - 32'd1;
            WRAP16:  wrap_mask = (32'd16 << hsize) - 32'd1;
            default: wrap_mask = '1;              // INCR types: all bits may change
        endcase
    end

    // Upper bits stay, lower bits count
    assign next_addr = (addr & ~wrap_mask) | (incr & wrap_mask);

endmodule

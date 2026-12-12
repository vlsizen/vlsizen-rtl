// VLSIZEN - AMBA APB Video 1
// APB slave (APB4 style) with a small register bank.
//
// Names - all mean the same thing:
//   Master  = Manager     = Requester   (the APB bridge)
//   Slave   = Subordinate = Completer   (this block)
//
// Register map (32-bit registers, word aligned):
//   0x00  REG0     RW
//   0x04  REG1     RW
//   0x08  REG2     RW
//   0x0C  REG3     RW   "slow" register -> adds WAIT_CYCLES wait states
//   0x10  ID       RO   write to it -> PSLVERR
//   other address       -> PSLVERR
//
// Run (from the amba/apb/ folder):
//   make sim     -> compile + run, prints PASS/FAIL
//   make waves   -> open GTKWave
//   make lint    -> Verilator lint

`timescale 1ns/1ps

module apb_slave #(
    parameter int          ADDR_WIDTH  = 8,
    parameter int          DATA_WIDTH  = 32,
    parameter int          WAIT_CYCLES = 2,
    parameter logic [31:0] ID_VALUE    = 32'hA9B0_2026
) (
    // Global signals
    input  logic                    PCLK,
    input  logic                    PRESETn,      // active low reset

    // From master (APB bridge)
    input  logic                    PSEL,         // "this transfer is for me"
    input  logic                    PENABLE,      // 0 = setup phase, 1 = access phase
    input  logic                    PWRITE,       // 1 = write, 0 = read
    input  logic [ADDR_WIDTH-1:0]   PADDR,
    input  logic [DATA_WIDTH-1:0]   PWDATA,
    input  logic [DATA_WIDTH/8-1:0] PSTRB,        // byte lanes to write (APB4)

    // Back to master
    output logic [DATA_WIDTH-1:0]   PRDATA,
    output logic                    PREADY,       // 0 = wait state, 1 = transfer done
    output logic                    PSLVERR       // 1 = transfer failed
);

    // ------------------------------------------------------------
    // Register addresses
    // ------------------------------------------------------------
    localparam logic [ADDR_WIDTH-1:0] ADDR_REG0 = 'h00;
    localparam logic [ADDR_WIDTH-1:0] ADDR_REG1 = 'h04;
    localparam logic [ADDR_WIDTH-1:0] ADDR_REG2 = 'h08;
    localparam logic [ADDR_WIDTH-1:0] ADDR_REG3 = 'h0C;
    localparam logic [ADDR_WIDTH-1:0] ADDR_ID   = 'h10;

    logic [DATA_WIDTH-1:0] reg0, reg1, reg2, reg3;

    // ------------------------------------------------------------
    // 1. Which phase are we in?
    //    SETUP  : PSEL=1, PENABLE=0  (address/control are presented)
    //    ACCESS : PSEL=1, PENABLE=1  (transfer happens when PREADY=1)
    // ------------------------------------------------------------
    logic access_phase;
    assign access_phase = PSEL & PENABLE;

    // ------------------------------------------------------------
    // 2. Address decode + error check
    // ------------------------------------------------------------
    logic addr_valid;
    logic write_to_ro;

    always_comb begin
        case (PADDR)
            ADDR_REG0, ADDR_REG1, ADDR_REG2, ADDR_REG3, ADDR_ID: addr_valid = 1'b1;
            default:                                            addr_valid = 1'b0;
        endcase
    end

    assign write_to_ro = PWRITE & (PADDR == ADDR_ID);

    // ------------------------------------------------------------
    // 3. Wait states (PREADY)
    //    Only REG3 is slow. The counter runs while we are in the
    //    access phase and PREADY is still low.
    // ------------------------------------------------------------
    logic slow_access;
    logic [3:0] wait_cnt;

    assign slow_access = access_phase & (PADDR == ADDR_REG3);

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn)
            wait_cnt <= '0;
        else if (access_phase && !PREADY)
            wait_cnt <= wait_cnt + 1'b1;
        else
            wait_cnt <= '0;
    end

    assign PREADY = slow_access ? (wait_cnt == 4'(WAIT_CYCLES)) : 1'b1;

    // ------------------------------------------------------------
    // 4. PSLVERR - only meaningful in the last cycle of the transfer
    //    (PSEL & PENABLE & PREADY), so we gate it with that.
    // ------------------------------------------------------------
    assign PSLVERR = access_phase & PREADY & (~addr_valid | write_to_ro);

    // ------------------------------------------------------------
    // 5. WRITE - the most important line of this video.
    //    Data is saved ONLY when all of these are true:
    //    PSEL & PENABLE & PWRITE & PREADY  (and no error)
    // ------------------------------------------------------------
    logic wr_en;
    assign wr_en = access_phase & PWRITE & PREADY & ~PSLVERR;

    // Byte-wise write using PSTRB
    function automatic logic [DATA_WIDTH-1:0] apply_strb(
        input logic [DATA_WIDTH-1:0]   old_val,
        input logic [DATA_WIDTH-1:0]   new_val,
        input logic [DATA_WIDTH/8-1:0] strb
    );
        logic [DATA_WIDTH-1:0] result;
        result = old_val;
        for (int i = 0; i < DATA_WIDTH/8; i++) begin
            if (strb[i])
                result[i*8 +: 8] = new_val[i*8 +: 8];
        end
        return result;
    endfunction

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            reg0 <= '0;
            reg1 <= '0;
            reg2 <= '0;
            reg3 <= '0;
        end else if (wr_en) begin
            case (PADDR)
                ADDR_REG0: reg0 <= apply_strb(reg0, PWDATA, PSTRB);
                ADDR_REG1: reg1 <= apply_strb(reg1, PWDATA, PSTRB);
                ADDR_REG2: reg2 <= apply_strb(reg2, PWDATA, PSTRB);
                ADDR_REG3: reg3 <= apply_strb(reg3, PWDATA, PSTRB);
                default:   ; // ID is read-only, nothing to write
            endcase
        end
    end

    // ------------------------------------------------------------
    // 6. READ - combinational mux. The master samples PRDATA
    //    at the clock edge where PREADY = 1.
    //    Drive 0 when not reading, so the bus is clean in the waves.
    //    REG3 acts like a slow peripheral (memory, CDC register, FIFO):
    //    its data shows up only in the last access cycle (PREADY = 1).
    // ------------------------------------------------------------
    always_comb begin
        PRDATA = '0;
        if (PSEL && !PWRITE) begin
            case (PADDR)
                ADDR_REG0: PRDATA = reg0;
                ADDR_REG1: PRDATA = reg1;
                ADDR_REG2: PRDATA = reg2;
                ADDR_REG3: PRDATA = (access_phase && PREADY) ? reg3 : '0;  // slow
                ADDR_ID:   PRDATA = ID_VALUE;
                default:   PRDATA = '0;
            endcase
        end
    end

endmodule

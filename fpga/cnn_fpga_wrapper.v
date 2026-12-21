`timescale 1ns/1ps

// ============================================================
// Module : cnn_fpga_wrapper
// Lang   : Pure Verilog-2001
// Purpose: Vendor/board-facing FPGA wrapper keeping all board
//          I/O adaptation outside the portable cnn_top core.
// ============================================================
module cnn_fpga_wrapper (
    input  wire              CLOCK_50,
    input  wire              KEY0_RST_N,
    input  wire              START_SW,
    input  wire              PIXEL_VALID_IN,
    output wire              PIXEL_READY_OUT,
    input  wire signed [7:0] PIXEL_DATA_IN,
    input  wire        [5:0] PIXEL_INDEX_IN,
    output wire              DONE_LED,
    output wire        [3:0] CLASS_LED
);

    cnn_top u_cnn_core (
        .clk         (CLOCK_50),
        .rst_n       (KEY0_RST_N),
        .start       (START_SW),
        .pixel_valid (PIXEL_VALID_IN),
        .pixel_ready (PIXEL_READY_OUT),
        .pixel_data  (PIXEL_DATA_IN),
        .pixel_index (PIXEL_INDEX_IN),
        .done        (DONE_LED),
        .class_out   (CLASS_LED)
    );

endmodule

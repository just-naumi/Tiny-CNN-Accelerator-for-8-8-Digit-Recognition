`timescale 1ns/1ps

// ============================================================
// Module : mac_unit
// Lang   : Pure Verilog-2001 (Synthesizable)
// Purpose: Shared signed INT8 x INT8 -> INT32 Multiply-Accumulate.
// Area   : True 8x8 signed multiplier (instead of 16x16),
//          single shared 32-bit accumulator reused across
//          both Convolution and Fully Connected layers.
//
// Control priority on posedge clk (async active-low rst_n):
//   1. !rst_n    -> acc_out <= 0
//   2. acc_clear -> acc_out <= 0
//   3. acc_load  -> acc_out <= acc_load_data (layer bias)
//   4. mac_en    -> acc_out <= acc_out + (operand_a * operand_b)
//   5. otherwise -> hold acc_out
// ============================================================
module mac_unit (
    input  wire               clk,
    input  wire               rst_n,

    input  wire               acc_clear,
    input  wire               acc_load,
    input  wire signed [31:0] acc_load_data,

    input  wire               mac_en,
    input  wire signed [7:0]  operand_a,
    input  wire signed [7:0]  operand_b,

    output reg  signed [31:0] acc_out
);

    // Compact 8x8 signed multiplier -> 16-bit signed product.
    // Max magnitude: (-128) * (-128) = +16384 (fits in signed 16-bit).
    wire signed [15:0] product_int16;
    wire signed [31:0] product_int32;
    wire signed [31:0] acc_next;

    assign product_int16 = operand_a * operand_b;
    assign product_int32 = {{16{product_int16[15]}}, product_int16};
    assign acc_next      = acc_out + product_int32;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_out <= 32'sd0;
        end else if (acc_clear) begin
            acc_out <= 32'sd0;
        end else if (acc_load) begin
            acc_out <= acc_load_data;
        end else if (mac_en) begin
            acc_out <= acc_next;
        end
    end

endmodule

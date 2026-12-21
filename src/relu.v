`timescale 1ns/1ps

// ============================================================
// Module : relu
// Lang   : Pure Verilog-2001 (Synthesizable)
// Purpose: ReLU activation + fixed-point requantization
//          with exact round-to-nearest, ties-to-even, saturated
//          to signed INT8 [0, 127].
// Params : multiplier = 4553684, right_shift = 31
//          (from model/artifacts/quantized/quantization_params.json)
// Area   : Early clamp (<=0 -> 0) and early saturation
//          (>=60129 -> 127) narrow the constant multiplier
//          operand from 32-bit to 16-bit.
// ============================================================
module relu (
    input  wire               clk,
    input  wire               rst_n,

    input  wire               in_valid,
    output wire               in_ready,
    input  wire signed [31:0] in_data,
    input  wire        [6:0]  in_index,

    output reg                out_valid,
    input  wire               out_ready,
    output reg  signed [7:0]  out_data,
    output reg         [6:0]  out_index
);

    localparam [22:0]        REQUANT_MULTIPLIER   = 23'd4553684;
    localparam [30:0]        ROUND_HALF           = 31'd1073741824;
    localparam signed [31:0] SATURATION_THRESHOLD = 32'sd60129;

    // Pure hardware combinational datapath (no SV function automatic)
    wire        is_neg_or_zero;
    wire        is_saturated;
    wire [15:0] pos_acc;
    wire [38:0] product;
    wire [7:0]  quotient;
    wire [30:0] remainder;
    wire        round_up;
    wire [7:0]  rounded_val;
    reg  signed [7:0] requant_out;

    assign is_neg_or_zero = (in_data <= 32'sd0);
    assign is_saturated   = (in_data >= SATURATION_THRESHOLD);
    assign pos_acc        = (is_neg_or_zero || is_saturated) ? 16'd0 : in_data[15:0];

    // 16-bit unsigned x 23-bit constant -> 39-bit product
    assign product   = pos_acc * REQUANT_MULTIPLIER;
    assign quotient  = product[38:31];
    assign remainder = product[30:0];

    // Round-to-nearest, ties-to-even
    assign round_up    = (remainder > ROUND_HALF) ||
                         ((remainder == ROUND_HALF) && quotient[0]);
    assign rounded_val = quotient + {7'd0, round_up};

    always @(*) begin
        if (is_neg_or_zero) begin
            requant_out = 8'sd0;
        end else if (is_saturated || (rounded_val > 8'd127)) begin
            requant_out = 8'sd127;
        end else begin
            requant_out = $signed({1'b0, rounded_val[6:0]});
        end
    end

    // Valid/ready handshake
    assign in_ready = (~out_valid) | out_ready;

    // Single registered output stage
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_valid <= 1'b0;
            out_data  <= 8'sd0;
            out_index <= 7'd0;
        end else if (in_ready) begin
            out_valid <= in_valid;
            if (in_valid) begin
                out_data  <= requant_out;
                out_index <= in_index;
            end
        end
    end

endmodule


`timescale 1ns/1ps

// ============================================================
// Module : relu
// Stage  : 3.4.1
//
// Purpose:
// - Apply ReLU to signed INT32 Conv accumulator.
// - Perform fixed-point requantization.
// - Apply round-to-nearest, ties-to-even.
// - Saturate output to signed INT8 range [0,127].
//
// Quantization parameters:
// - Multiplier = 4553684
// - Right shift = 31
//
// Arithmetic:
// 1. ReLU:
//      positive_acc = max(0, accumulator)
//
// 2. Requantization:
//      product = positive_acc * 4553684
//      quotient = product / 2^31
//
// 3. Round to nearest, ties to even.
//
// 4. Saturate to [0,127].
//
// Pipeline:
// - One registered output stage.
// - Supports valid/ready handshake.
// - Holds output stable during backpressure.
// ============================================================

module relu (

    // --------------------------------------------------------
    // 1. CLOCK AND RESET
    // --------------------------------------------------------

    input logic clk,
    input logic rst_n,


    // --------------------------------------------------------
    // 2. INPUT INTERFACE
    // --------------------------------------------------------

    input logic in_valid,
    output logic in_ready,

    input logic signed [31:0] in_data,
    input logic [6:0] in_index,


    // --------------------------------------------------------
    // 3. OUTPUT INTERFACE
    // --------------------------------------------------------

    output logic out_valid,
    input logic out_ready,

    output logic signed [7:0] out_data,
    output logic [6:0] out_index

);


    // ========================================================
    // 4. QUANTIZATION CONSTANTS
    // ========================================================

    // Fixed-point multiplier from quantization_params.json.

    localparam [22:0] REQUANT_MULTIPLIER =
        23'd4553684;

    localparam integer RIGHT_SHIFT = 31;

    localparam [30:0] ROUND_HALF =
        31'd1073741824;

    // Exact first accumulator value whose rounded requantized result
    // reaches 128 and therefore saturates to the output maximum 127.
    localparam signed [31:0] SATURATION_THRESHOLD = 32'sd60129;


    // ========================================================
    // 5. REQUANTIZATION FUNCTION
    // ========================================================

    function automatic signed [7:0] relu_requantize;

        input signed [31:0] accumulator;

        reg [15:0] positive_accumulator;
        reg [38:0] product;
        reg [7:0] quotient;
        reg [30:0] remainder;
        reg [7:0] rounded_value;

        begin

            positive_accumulator = 16'd0;
            product = 39'd0;
            quotient = 8'd0;
            remainder = 31'd0;
            rounded_value = 8'd0;

            // ReLU: zero and negative accumulators map directly to zero.
            if (accumulator <= 32'sd0) begin

                relu_requantize = 8'sd0;

            end

            // Early saturation: for this exact multiplier and shift,
            // every accumulator >= 60129 rounds to at least 128.
            // The final INT8 output is therefore 127 without multiplying.
            else if (accumulator >= SATURATION_THRESHOLD) begin

                relu_requantize = 8'sd127;

            end

            else begin

                // This branch guarantees 1 <= accumulator <= 60128,
                // so the positive value fits in 16 bits.
                positive_accumulator = accumulator[15:0];

                // 16-bit value * 23-bit constant, held in 39 bits.
                // The explicit zero extension preserves the full product.
                product = {23'd0, positive_accumulator} *
                          {16'd0, REQUANT_MULTIPLIER};

                // Divide by 2^31 and retain the 31-bit remainder.
                quotient = product[RIGHT_SHIFT +: 8];
                remainder = product[30:0];
                rounded_value = quotient;

                // Round-to-nearest, ties-to-even.
                if (remainder > ROUND_HALF) begin

                    rounded_value = quotient + 8'd1;

                end

                else if ((remainder == ROUND_HALF) && quotient[0]) begin

                    rounded_value = quotient + 8'd1;

                end

                // Defensive saturation check; reachable values in this
                // branch are already guaranteed to round to <= 127.
                if (rounded_value > 8'd127) begin

                    relu_requantize = 8'sd127;

                end

                else begin

                    relu_requantize =
                        $signed({1'b0, rounded_value[6:0]});

                end

            end

        end

    endfunction


    // ========================================================
    // 6. VALID/READY HANDSHAKE
    // ========================================================

    // Input can be accepted when:
    // 1. Output register is empty, OR
    // 2. Downstream accepts the current output.

    assign in_ready = (~out_valid) | out_ready;


    // ========================================================
    // 7. REGISTERED OUTPUT PIPELINE
    // ========================================================

    always_ff @(posedge clk or negedge rst_n) begin

        // ----------------------------------------------------
        // Active-low asynchronous reset.
        // ----------------------------------------------------

        if (!rst_n) begin

            out_valid <= 1'b0;

            out_data <= 8'sd0;

            out_index <= 7'd0;

        end


        // ----------------------------------------------------
        // Update only when the output register can advance.
        // ----------------------------------------------------

        else if (in_ready) begin

            // Output validity follows accepted input validity.
            out_valid <= in_valid;


            // Capture new data only when input is valid.
            if (in_valid) begin

                // Perform ReLU + requantization.
                out_data <= relu_requantize(in_data);

                // Preserve the original Conv output index.
                out_index <= in_index;

            end

        end

        // When in_ready is 0:
        // All output registers retain their previous values.

    end


endmodule

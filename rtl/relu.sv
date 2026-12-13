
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

    localparam signed [63:0] REQUANT_MULTIPLIER =
        64'sd4553684;

    localparam integer RIGHT_SHIFT = 31;

    localparam [30:0] ROUND_HALF =
        31'd1073741824;


    // ========================================================
    // 5. REQUANTIZATION FUNCTION
    // ========================================================

    function automatic signed [7:0] relu_requantize;

        input signed [31:0] accumulator;

        reg signed [63:0] positive_accumulator;
        reg signed [63:0] product;
        reg [63:0] quotient;
        reg [30:0] remainder;
        reg [63:0] rounded_value;

        begin

            // ------------------------------------------------
            // STEP 1: RELU
            // ------------------------------------------------

            // Negative values become zero.
            if (accumulator < 0) begin

                positive_accumulator = 64'sd0;

            end

            else begin

                // The input is already nonnegative.
                // Extend it to signed INT64 without changing value.
                positive_accumulator =
                    $signed({32'd0, accumulator});

            end


            // ------------------------------------------------
            // STEP 2: FIXED-POINT MULTIPLICATION
            // ------------------------------------------------

            // Use signed INT64 to prevent intermediate overflow.
            //
            // Maximum positive INT32 multiplied by 4553684
            // fits safely in signed INT64.

            product =
                positive_accumulator * REQUANT_MULTIPLIER;


            // ------------------------------------------------
            // STEP 3: INTEGER QUOTIENT
            // ------------------------------------------------

            // Divide by 2^31 using a logical right shift.
            // Product is nonnegative after ReLU.

            quotient =
                $unsigned(product) >> RIGHT_SHIFT;


            // ------------------------------------------------
            // STEP 4: EXTRACT REMAINDER
            // ------------------------------------------------

            // The lower 31 bits represent the remainder
            // after division by 2^31.

            remainder = product[30:0];


            // ------------------------------------------------
            // STEP 5: ROUND-TO-NEAREST, TIES-TO-EVEN
            // ------------------------------------------------

            // Start with the truncated integer quotient.

            rounded_value = quotient;


            // Case 1:
            // Remainder is greater than one half.
            // Round upward.

            if (remainder > ROUND_HALF) begin

                rounded_value = quotient + 64'd1;

            end


            // Case 2:
            // Remainder is exactly one half.
            //
            // Round upward only if quotient is odd.
            // This makes the final result an even number.

            else if (
                (remainder == ROUND_HALF) &&
                quotient[0]
            ) begin

                rounded_value = quotient + 64'd1;

            end


            // Case 3:
            // Remainder is below one half.
            // Keep the truncated quotient.


            // ------------------------------------------------
            // STEP 6: SATURATION
            // ------------------------------------------------

            // Output maximum is 127.
            // Values above 127 are clipped.

            if (rounded_value > 64'd127) begin

                relu_requantize = 8'sd127;

            end

            else begin

                // Rounded value is now guaranteed to be 0..127.
                // Add one zero sign bit to form positive signed INT8.

                relu_requantize =
                    $signed({1'b0, rounded_value[6:0]});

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

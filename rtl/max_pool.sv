
`timescale 1ns/1ps

// ============================================================
// Module : max_pool
// Stage  : 3.4.2
//
// Purpose:
// 1. Receive 72 ReLU activation values.
// 2. Store activations in an internal buffer.
// 3. Perform 2x2 MaxPool with stride 2.
// 4. Generate 18 INT8 output values.
//
// Input feature map  : 2 x 6 x 6
// Output feature map : 2 x 3 x 3
//
// Input index:
//   0 - 71
//
// Output index:
//   0 - 17
//
// Output ordering:
//   Channel-major (NCHW)
//
// FSM:
//   COLLECT -> POOL -> COLLECT
// ============================================================

module max_pool (

    // --------------------------------------------------------
    // 1. CLOCK AND RESET
    // --------------------------------------------------------

    input wire clk,
    input wire rst_n,

    // --------------------------------------------------------
    // 2. INPUT INTERFACE
    // --------------------------------------------------------

    input wire in_valid,
    output wire in_ready,

    input wire signed [7:0] in_data,
    input wire [6:0] in_index,

    // --------------------------------------------------------
    // 3. OUTPUT INTERFACE
    // --------------------------------------------------------

    output wire out_valid,
    input wire out_ready,

    output reg signed [7:0] out_data,
    output wire [4:0] out_index

);

    // --------------------------------------------------------
    // 4. PARAMETERS
    // --------------------------------------------------------

    localparam integer INPUT_SIZE  = 72;
    localparam integer OUTPUT_SIZE = 18;

    // --------------------------------------------------------
    // 5. FSM STATE
    // --------------------------------------------------------

    localparam STATE_COLLECT = 1'b0;
    localparam STATE_POOL    = 1'b1;

    reg state;

    // --------------------------------------------------------
    // 6. INTERNAL ACTIVATION BUFFER
    //
    // Stores:
    // 2 channels x 6 rows x 6 columns = 72 values.
    // --------------------------------------------------------

    reg signed [7:0] activation_buffer [0:71];

    // --------------------------------------------------------
    // 7. COUNTERS
    // --------------------------------------------------------

    reg [6:0] input_count;
    reg [4:0] output_count;

    // --------------------------------------------------------
    // 8. INTERNAL MAXPOOL CALCULATION SIGNALS
    // --------------------------------------------------------

    integer channel;
    integer pool_y;
    integer pool_x;
    integer base_index;
    integer output_count_int;

    reg signed [7:0] value_0;
    reg signed [7:0] value_1;
    reg signed [7:0] value_2;
    reg signed [7:0] value_3;
    reg signed [7:0] maximum_value;

    // --------------------------------------------------------
    // 9. HANDSHAKE SIGNALS
    // --------------------------------------------------------

    assign in_ready  = (state == STATE_COLLECT);

    assign out_valid = (state == STATE_POOL);

    assign out_index = output_count;

    // --------------------------------------------------------
    // 10. MAXPOOL ADDRESS CALCULATION
    //
    // Output index:
    //   0-8  : Channel 0
    //   9-17 : Channel 1
    //
    // Each output selects a 2x2 region.
    // --------------------------------------------------------

    always @(*) begin

        // Perluas output_count menjadi 32-bit sebelum kalkulasi.
        output_count_int = {27'b0, output_count};

        channel = output_count_int / 9;

        pool_y = (output_count_int % 9) / 3;

        pool_x = output_count_int % 3;

        // Calculate the top-left input address.
        base_index =
            (channel * 36) +
            (pool_y * 12) +
            (pool_x * 2);

        // Four input positions in the 2x2 window.
        value_0 = activation_buffer[base_index];

        value_1 = activation_buffer[base_index + 1];

        value_2 = activation_buffer[base_index + 6];

        value_3 = activation_buffer[base_index + 7];

        maximum_value = value_0;

        if ($signed(value_1) > $signed(maximum_value))
            maximum_value = value_1;

        if ($signed(value_2) > $signed(maximum_value))
            maximum_value = value_2;

        if ($signed(value_3) > $signed(maximum_value))
            maximum_value = value_3;

        out_data = maximum_value;

    end

    // --------------------------------------------------------
    // 11. MAIN FSM
    // --------------------------------------------------------

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state        <= STATE_COLLECT;

            input_count  <= 7'd0;

            output_count <= 5'd0;

        end

        else begin

            case (state)

                // --------------------------------------------
                // STATE 0: COLLECT
                //
                // Receive and store 72 activation values.
                // --------------------------------------------

                STATE_COLLECT: begin

                    if (in_valid && in_ready) begin

                        // Store activation at its input index.
                        if (in_index < 7'd72) begin

                            activation_buffer[in_index] <= in_data;

                        end

                        // Count accepted input transactions.
                        input_count <= input_count + 1'b1;

                        // After 72 inputs, begin pooling.
                        if (input_count == 7'd71) begin

                            state        <= STATE_POOL;

                            output_count <= 5'd0;

                        end

                    end

                end

                // --------------------------------------------
                // STATE 1: POOL
                //
                // Produce 18 pooled values.
                // Hold output while out_ready is LOW.
                // --------------------------------------------

                STATE_POOL: begin

                    if (out_valid && out_ready) begin

                        // Check whether all outputs are sent.
                        if (output_count == 5'd17) begin

                            // Return to input collection.
                            state        <= STATE_COLLECT;

                            input_count  <= 7'd0;

                            output_count <= 5'd0;

                        end

                        else begin

                            output_count <= output_count + 1'b1;

                        end

                    end

                end

                // --------------------------------------------
                // DEFAULT STATE RECOVERY
                // --------------------------------------------

                default: begin

                    state        <= STATE_COLLECT;

                    input_count  <= 7'd0;

                    output_count <= 5'd0;

                end

            endcase

        end

    end

endmodule

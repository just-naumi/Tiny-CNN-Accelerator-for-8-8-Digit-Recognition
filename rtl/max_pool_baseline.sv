
`timescale 1ns/1ps

// ============================================================
// Module : max_pool
// Stage  : 3.4.2 - Fixed Address Logic Optimization
//
// Purpose:
// 1. Receive 72 signed INT8 activations.
// 2. Store activations in an internal buffer.
// 3. Perform 2x2 MaxPooling with stride 2.
// 4. Generate 18 signed INT8 pooled outputs.
//
// Input layout:
//   2 channels x 6 rows x 6 columns
//
// Output layout:
//   2 channels x 3 rows x 3 columns
//
// Address mapping:
//   base_index = channel*36 + pool_y*12 + pool_x*2
//
// Window offsets:
//   +0, +1, +6, +7
//
// Output order:
//   Channel-major (NCHW)
//
// Hardware optimization:
//   - No division operator.
//   - No modulo operator.
//   - No multiplication for address generation.
//   - Fixed lookup table for base addresses.
// ============================================================

module max_pool (
    input wire clk,
    input wire rst_n,

    // Input interface
    input wire in_valid,
    output wire in_ready,
    input wire signed [7:0] in_data,
    input wire [6:0] in_index,

    // Output interface
    output wire out_valid,
    input wire out_ready,
    output wire signed [7:0] out_data,
    output wire [4:0] out_index
);

    // ========================================================
    // STATE DEFINITIONS
    // ========================================================

    localparam [0:0] STATE_COLLECT = 1'b0;
    localparam [0:0] STATE_POOL    = 1'b1;

    reg state;

    // ========================================================
    // INTERNAL REGISTERS
    // ========================================================

    // Buffer for 72 INT8 activations
    reg signed [7:0] activation_buffer [0:71];

    // Number of accepted input activations
    reg [6:0] input_count;

    // Current pooled output index: 0 to 17
    reg [4:0] output_count;

    // Base address for current 2x2 pooling window
    reg [6:0] base_index;

    // Values read from the pooling window
    reg signed [7:0] value_0;
    reg signed [7:0] value_1;
    reg signed [7:0] value_2;
    reg signed [7:0] value_3;

    // Maximum value of the 2x2 window
    reg signed [7:0] maximum_value;

    // ========================================================
    // INPUT / OUTPUT HANDSHAKE
    // ========================================================

    assign in_ready = (state == STATE_COLLECT);

    assign out_valid = (state == STATE_POOL);

    assign out_data = maximum_value;

    assign out_index = output_count;

    // ========================================================
    // FIXED ADDRESS GENERATION
    //
    // Feature map size : 6x6
    // Pooled output    : 3x3
    //
    // Channel 0:
    //   0,  2,  4
    //   12, 14, 16
    //   24, 26, 28
    //
    // Channel 1:
    //   36, 38, 40
    //   48, 50, 52
    //   60, 62, 64
    //
    // Each base address accesses:
    //   base + 0
    //   base + 1
    //   base + 6
    //   base + 7
    // ========================================================

    always @(*) begin

        case (output_count)

            // -----------------------------------------------
            // CHANNEL 0
            // -----------------------------------------------

            // Pooling row 0
            5'd0: base_index = 7'd0;
            5'd1: base_index = 7'd2;
            5'd2: base_index = 7'd4;

            // Pooling row 1
            5'd3: base_index = 7'd12;
            5'd4: base_index = 7'd14;
            5'd5: base_index = 7'd16;

            // Pooling row 2
            5'd6: base_index = 7'd24;
            5'd7: base_index = 7'd26;
            5'd8: base_index = 7'd28;


            // -----------------------------------------------
            // CHANNEL 1
            // -----------------------------------------------

            // Pooling row 0
            5'd9:  base_index = 7'd36;
            5'd10: base_index = 7'd38;
            5'd11: base_index = 7'd40;

            // Pooling row 1
            5'd12: base_index = 7'd48;
            5'd13: base_index = 7'd50;
            5'd14: base_index = 7'd52;

            // Pooling row 2
            5'd15: base_index = 7'd60;
            5'd16: base_index = 7'd62;
            5'd17: base_index = 7'd64;

            // Safe default
            default: base_index = 7'd0;

        endcase

    end

    // ========================================================
    // 2x2 SIGNED MAXIMUM COMPARATOR
    //
    // All four inputs are signed INT8.
    // Every combinational output receives a default value.
    // No latch is inferred by this combinational logic.
    // ========================================================

    always @(*) begin

        // Read four values from current pooling window
        value_0 = activation_buffer[base_index];

        value_1 = activation_buffer[base_index + 7'd1];

        value_2 = activation_buffer[base_index + 7'd6];

        value_3 = activation_buffer[base_index + 7'd7];

        // Initialize maximum with first value
        maximum_value = value_0;

        // Compare second value
        if (value_1 > maximum_value)
            maximum_value = value_1;

        // Compare third value
        if (value_2 > maximum_value)
            maximum_value = value_2;

        // Compare fourth value
        if (value_3 > maximum_value)
            maximum_value = value_3;

    end

    // ========================================================
    // SEQUENTIAL CONTROL
    //
    // STATE_COLLECT:
    //   Accept 72 activations.
    //
    // STATE_POOL:
    //   Send 18 pooled outputs.
    //
    // Output advances only when:
    //   out_valid && out_ready
    // ========================================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state        <= STATE_COLLECT;
            input_count  <= 7'd0;
            output_count <= 5'd0;

        end

        else begin

            case (state)

                // =========================================
                // COLLECT INPUT ACTIVATIONS
                // =========================================

                STATE_COLLECT: begin

                    if (in_valid && in_ready) begin

                        // Store activation using supplied index
                        if (in_index < 7'd72) begin
                            activation_buffer[in_index] <= in_data;
                        end

                        // Count accepted input transactions
                        input_count <= input_count + 7'd1;

                        // Last input activation received
                        if (input_count == 7'd71) begin

                            output_count <= 5'd0;

                            state <= STATE_POOL;

                        end

                    end

                end


                // =========================================
                // GENERATE MAXPOOL OUTPUTS
                // =========================================

                STATE_POOL: begin

                    if (out_valid && out_ready) begin

                        // Last pooled output: index 17
                        if (output_count == 5'd17) begin

                            // Prepare for next input feature map
                            state        <= STATE_COLLECT;
                            input_count  <= 7'd0;
                            output_count <= 5'd0;

                        end

                        else begin

                            // Advance to next pooling window
                            output_count <= output_count + 5'd1;

                        end

                    end

                end


                // =========================================
                // DEFAULT STATE RECOVERY
                // =========================================

                default: begin

                    state        <= STATE_COLLECT;
                    input_count  <= 7'd0;
                    output_count <= 5'd0;

                end

            endcase

        end

    end

endmodule

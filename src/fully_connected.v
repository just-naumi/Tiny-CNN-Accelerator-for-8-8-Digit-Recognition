`timescale 1ns/1ps

// ============================================================
// Module : fully_connected
// Lang   : Pure Verilog-2001 (Synthesizable)
// Purpose: Fully Connected layer (18 INT8 features -> 10 INT32
//          class scores) reusing the single shared MAC unit.
// Area   : MAJOR AREA OPTIMIZATION — eliminates the 320-FF
//          score_buffer[0:9] and its 10:1 32-bit output mux!
//          Each class score is streamed directly from the
//          shared MAC accumulator to Argmax right after its
//          18 MAC cycles finish.
// ============================================================
module fully_connected (
    input  wire               clk,
    input  wire               rst_n,

    input  wire               start,
    output wire               done,

    // Feature input interface from MaxPool (18 x INT8)
    input  wire               in_valid,
    output wire               in_ready,
    input  wire signed [7:0]  in_data,
    input  wire        [4:0]  in_index,

    // Score output stream directly to Argmax (10 x INT32)
    output wire               score_valid,
    input  wire               score_ready,
    output wire signed [31:0] score_data,
    output wire        [3:0]  score_index,

    // Weight ROM interface (180 x INT8 weights, 10 x INT32 biases)
    output wire        [7:0]  fc_w_addr,
    input  wire signed [7:0]  fc_w_data,
    output wire        [3:0]  fc_b_addr,
    input  wire signed [31:0] fc_b_data,

    // Shared MAC interface
    output wire signed [7:0]  mac_operand_a,
    output wire signed [7:0]  mac_operand_b,
    output wire               mac_acc_load,
    output wire               mac_en,
    output wire signed [31:0] mac_acc_in,
    input  wire signed [31:0] mac_acc_out
);

    // FSM states (3-bit encoded, 6 active states)
    localparam [2:0] STATE_IDLE          = 3'd0;
    localparam [2:0] STATE_LOAD_FEATURES = 3'd1;
    localparam [2:0] STATE_BIAS_LOAD     = 3'd2;
    localparam [2:0] STATE_MAC_EXEC      = 3'd3;
    localparam [2:0] STATE_OUTPUT_SCORE  = 3'd4;
    localparam [2:0] STATE_DONE          = 3'd5;

    reg [2:0] state;

    // 18 x signed INT8 feature buffer (144 flip-flops)
    reg signed [7:0] feature_buffer [0:17];

    // Counters
    reg [4:0] feature_count;
    reg [3:0] class_index;
    reg [4:0] feature_index;
    reg [7:0] fc_base_addr;

    // Address & MAC datapath (zero multipliers)
    assign fc_w_addr     = fc_base_addr + {3'b000, feature_index};
    assign fc_b_addr     = class_index;
    assign mac_operand_a = feature_buffer[feature_index];
    assign mac_operand_b = fc_w_data;
    assign mac_acc_in    = fc_b_data;

    // Stream score directly from shared MAC accumulator (saves 320 FFs!)
    assign score_data  = mac_acc_out;
    assign score_index = class_index;

    // Handshake & control outputs
    assign in_ready = (state == STATE_LOAD_FEATURES) &&
                      (feature_count < 5'd18) &&
                      (in_index == feature_count);

    assign score_valid  = (state == STATE_OUTPUT_SCORE);
    assign done         = (state == STATE_DONE);
    assign mac_acc_load = (state == STATE_BIAS_LOAD);
    assign mac_en       = (state == STATE_MAC_EXEC);

    // Sequential FSM
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= STATE_IDLE;
            feature_count <= 5'd0;
            class_index   <= 4'd0;
            feature_index <= 5'd0;
            fc_base_addr  <= 8'd0;
        end else begin
            case (state)
                STATE_IDLE: begin
                    if (start) begin
                        feature_count <= 5'd0;
                        class_index   <= 4'd0;
                        feature_index <= 5'd0;
                        fc_base_addr  <= 8'd0;
                        state         <= STATE_LOAD_FEATURES;
                    end
                end

                STATE_LOAD_FEATURES: begin
                    if (in_valid && in_ready) begin
                        feature_buffer[feature_count] <= in_data;

                        if (feature_count == 5'd17) begin
                            feature_count <= 5'd18;
                            class_index   <= 4'd0;
                            feature_index <= 5'd0;
                            fc_base_addr  <= 8'd0;
                            state         <= STATE_BIAS_LOAD;
                        end else begin
                            feature_count <= feature_count + 5'd1;
                        end
                    end
                end

                STATE_BIAS_LOAD: begin
                    feature_index <= 5'd0;
                    state         <= STATE_MAC_EXEC;
                end

                STATE_MAC_EXEC: begin
                    if (feature_index == 5'd17) begin
                        // Final MAC for this class executes on this edge;
                        // accumulator holds the complete class score next cycle.
                        state <= STATE_OUTPUT_SCORE;
                    end else begin
                        feature_index <= feature_index + 5'd1;
                    end
                end

                STATE_OUTPUT_SCORE: begin
                    // Hold accumulator steady until Argmax accepts the score.
                    if (score_valid && score_ready) begin
                        if (class_index == 4'd9) begin
                            state <= STATE_DONE;
                        end else begin
                            class_index   <= class_index + 4'd1;
                            feature_index <= 5'd0;
                            fc_base_addr  <= fc_base_addr + 8'd18;
                            state         <= STATE_BIAS_LOAD;
                        end
                    end
                end

                STATE_DONE: begin
                    state <= STATE_IDLE;
                end

                default: begin
                    state <= STATE_IDLE;
                end
            endcase
        end
    end

endmodule

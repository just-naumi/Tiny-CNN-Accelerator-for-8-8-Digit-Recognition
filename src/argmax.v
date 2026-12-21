`timescale 1ns/1ps

// ============================================================
// Module : argmax
// Lang   : Pure Verilog-2001 (Synthesizable)
// Purpose: Streaming Argmax over 10 signed INT32 class scores.
//          Strict greater-than comparison breaks ties in favor
//          of the lowest class index.
// Area   : Single 32-bit comparator and one best_score register.
// ============================================================
module argmax (
    input  wire               clk,
    input  wire               rst_n,

    input  wire               start,

    input  wire               score_valid,
    output wire               score_ready,
    input  wire signed [31:0] score_data,
    input  wire        [3:0]  score_index,

    output reg         [3:0]  class_out,
    output wire               done
);

    localparam [1:0] STATE_IDLE    = 2'd0;
    localparam [1:0] STATE_COLLECT = 2'd1;
    localparam [1:0] STATE_DONE    = 2'd2;

    reg [1:0] state;
    reg [3:0] score_count;
    reg signed [31:0] best_score;
    reg [3:0] best_class;

    assign score_ready = (state == STATE_COLLECT) &&
                         (score_index == score_count);
    assign done        = (state == STATE_DONE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= STATE_IDLE;
            score_count <= 4'd0;
            best_score  <= 32'sd0;
            best_class  <= 4'd0;
            class_out   <= 4'd0;
        end else begin
            case (state)
                STATE_IDLE: begin
                    if (start) begin
                        score_count <= 4'd0;
                        best_score  <= 32'sd0;
                        best_class  <= 4'd0;
                        class_out   <= 4'd0;
                        state       <= STATE_COLLECT;
                    end
                end

                STATE_COLLECT: begin
                    if (score_valid && score_ready) begin
                        if ((score_count == 4'd0) || (score_data > best_score)) begin
                            best_score <= score_data;
                            best_class <= score_index;
                        end

                        if (score_count == 4'd9) begin
                            if ((score_count == 4'd0) || (score_data > best_score))
                                class_out <= score_index;
                            else
                                class_out <= best_class;

                            state <= STATE_DONE;
                        end else begin
                            score_count <= score_count + 4'd1;
                        end
                    end
                end

                STATE_DONE: begin
                    state <= STATE_IDLE;
                end

                default: begin
                    state       <= STATE_IDLE;
                    score_count <= 4'd0;
                    best_score  <= 32'sd0;
                    best_class  <= 4'd0;
                    class_out   <= 4'd0;
                end
            endcase
        end
    end

endmodule

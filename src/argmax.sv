
`timescale 1ns/1ps

// ============================================================
// Module : argmax
// Purpose: Find the class index with the highest FC score.
//
// Input:
//   - 10 signed INT32 scores, received sequentially.
//   - score_index must arrive in order 0 through 9.
//
// Output:
//   - class_out: index of the highest score (0-9).
//   - done:      asserted for one clock cycle when complete.
//
// Tie-breaking:
//   - Strict greater-than comparison.
//   - If scores are equal, the first (lowest) index wins.
// ============================================================

module argmax (
    input  wire                    clk,
    input  wire                    rst_n,

    input  wire                    start,

    input  wire                    score_valid,
    output wire                    score_ready,
    input  wire signed [31:0]       score_data,
    input  wire        [3:0]        score_index,

    output reg         [3:0]        class_out,
    output wire                    done
);

    // --------------------------------------------------------
    // FSM state definitions
    // --------------------------------------------------------
    localparam STATE_IDLE    = 2'd0;
    localparam STATE_COLLECT = 2'd1;
    localparam STATE_DONE    = 2'd2;

    reg [1:0] state;

    // --------------------------------------------------------
    // Internal registers
    // --------------------------------------------------------

    // Counts accepted scores: 0 through 9.
    reg [3:0] score_count;

    // Highest score found so far.
    reg signed [31:0] best_score;

    // Class index associated with best_score.
    reg [3:0] best_class;

    // --------------------------------------------------------
    // Handshake and status signals
    // --------------------------------------------------------

    // Accept a score only when:
    // 1. FSM is collecting scores.
    // 2. Incoming index matches the expected index.
    assign score_ready =
        (state == STATE_COLLECT) &&
        (score_index == score_count);

    // DONE is asserted for one clock cycle.
    assign done = (state == STATE_DONE);

    // --------------------------------------------------------
    // Sequential FSM and Argmax computation
    // --------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state       <= STATE_IDLE;
            score_count <= 4'd0;
            best_score  <= 32'sd0;
            best_class  <= 4'd0;
            class_out   <= 4'd0;

        end else begin

            case (state)

                // --------------------------------------------
                // IDLE: Wait for a new operation.
                // --------------------------------------------
                STATE_IDLE: begin

                    if (start) begin

                        score_count <= 4'd0;
                        best_score  <= 32'sd0;
                        best_class  <= 4'd0;
                        class_out   <= 4'd0;

                        state <= STATE_COLLECT;

                    end

                end

                // --------------------------------------------
                // COLLECT: Receive and compare 10 scores.
                // --------------------------------------------
                STATE_COLLECT: begin

                    if (score_valid && score_ready) begin

                        // The first score initializes the maximum.
                        // Later scores replace it only if strictly
                        // greater, preserving the first index on ties.
                        if ((score_count == 4'd0) ||
                            (score_data > best_score)) begin

                            best_score <= score_data;
                            best_class <= score_index;

                        end

                        // The tenth score completes the operation.
                        if (score_count == 4'd9) begin

                            // Account for the current score directly,
                            // because nonblocking assignments update
                            // registers after this clock edge.
                            if ((score_count == 4'd0) ||
                                (score_data > best_score)) begin

                                class_out <= score_index;

                            end else begin

                                class_out <= best_class;

                            end

                            state <= STATE_DONE;

                        end else begin

                            score_count <= score_count + 1'b1;

                        end

                    end

                end

                // --------------------------------------------
                // DONE: Signal that class_out is ready.
                // --------------------------------------------
                STATE_DONE: begin

                    state <= STATE_IDLE;

                end

                // --------------------------------------------
                // Default recovery.
                // --------------------------------------------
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

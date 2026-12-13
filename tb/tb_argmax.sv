
`timescale 1ns/1ps

module tb_argmax;

    // ========================================================
    // Test configuration
    // ========================================================
    localparam IMAGE_COUNT   = 360;
    localparam CLASS_COUNT   = 10;
    localparam TOTAL_SCORES  = IMAGE_COUNT * CLASS_COUNT;

    // ========================================================
    // DUT signals
    // ========================================================
    reg clk;
    reg rst_n;
    reg start;

    reg score_valid;
    wire score_ready;
    reg signed [31:0] score_data;
    reg [3:0] score_index;

    wire [3:0] class_out;
    wire done;

    // ========================================================
    // Golden model memories
    // ========================================================
    reg signed [31:0] fc_score_mem [0:TOTAL_SCORES-1];
    reg [7:0] expected_class_mem [0:IMAGE_COUNT-1];

    // Temporary memory for directed tests
    reg signed [31:0] test_scores [0:9];

    // ========================================================
    // Counters
    // ========================================================
    integer image_number;
    integer feature_number;
    integer score_address;

    integer scores_sent;
    integer images_checked;
    integer value_errors;
    integer directed_errors;

    integer i;

    // ========================================================
    // DUT instantiation
    // ========================================================
    argmax dut (
        .clk         (clk),
        .rst_n       (rst_n),
        .start       (start),

        .score_valid (score_valid),
        .score_ready (score_ready),
        .score_data  (score_data),
        .score_index (score_index),

        .class_out   (class_out),
        .done        (done)
    );

    // ========================================================
    // Clock generation: 10 ns period
    // ========================================================
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // ========================================================
    // Send one score using valid/ready handshake
    // ========================================================
    task send_score;
        input [3:0] index;
        input signed [31:0] value;

        begin

            @(negedge clk);

            score_index = index;
            score_data  = value;
            score_valid = 1'b1;

            #1;

            // Wait until DUT accepts the score.
            while (score_ready !== 1'b1) begin
                @(negedge clk);
                #1;
            end

            // Score is accepted at this rising edge.
            @(posedge clk);

            // Deassert valid after the handshake.
            @(negedge clk);

            score_valid = 1'b0;

        end
    endtask

    // ========================================================
    // Run one Argmax operation with test_scores[0:9]
    // ========================================================
    task run_test;
        input [3:0] expected;
        input integer test_id;

        integer j;

        begin

            // Start a new operation.
            @(negedge clk);
            start = 1'b1;

            @(negedge clk);
            start = 1'b0;

            // Send all 10 class scores.
            for (j = 0; j < CLASS_COUNT; j = j + 1) begin
                send_score(j, test_scores[j]);
            end

            // Wait for completion.
            wait (done === 1'b1);
            #1;

            if (class_out !== expected) begin

                directed_errors = directed_errors + 1;

                $display(
                    "DIRECTED TEST %0d FAILED: expected=%0d actual=%0d",
                    test_id, expected, class_out
                );

            end else begin

                $display(
                    "DIRECTED TEST %0d PASS: class=%0d",
                    test_id, class_out
                );

            end

            // Allow FSM to return to IDLE.
            @(posedge clk);

        end
    endtask

    // ========================================================
    // Main test sequence
    // ========================================================
    initial begin

        $dumpfile("tb/waveforms/tb_argmax.vcd");
        $dumpvars(0, tb_argmax);

        // ----------------------------------------------------
        // Initialize signals and counters
        // ----------------------------------------------------
        rst_n       = 1'b0;
        start       = 1'b0;
        score_valid = 1'b0;
        score_data  = 32'sd0;
        score_index = 4'd0;

        scores_sent     = 0;
        images_checked  = 0;
        value_errors    = 0;
        directed_errors = 0;

        $display("==============================================");
        $display("ARGMAX REGRESSION TEST");
        $display("==============================================");

        // ----------------------------------------------------
        // Load Python golden model data
        // ----------------------------------------------------
        $display("Loading golden model memories...");

        $readmemh(
            "tb/test_vectors/expected_fc_scores.mem",
            fc_score_mem
        );

        $readmemh(
            "tb/test_vectors/expected_classes.mem",
            expected_class_mem
        );

        $display("FC score words      : %0d", TOTAL_SCORES);
        $display("Expected class words: %0d", IMAGE_COUNT);

        // ----------------------------------------------------
        // Reset
        // ----------------------------------------------------
        repeat (5) @(posedge clk);

        @(negedge clk);
        rst_n = 1'b1;

        $display("");
        $display("Reset released.");

        // ====================================================
        // DIRECTED TEST 1: Positive and negative scores
        // Expected winner: class 2
        // ====================================================
        test_scores[0] = 32'sd1200;
        test_scores[1] = -32'sd450;
        test_scores[2] = 32'sd2300;
        test_scores[3] = 32'sd890;
        test_scores[4] = 32'sd1500;
        test_scores[5] = 32'sd300;
        test_scores[6] = -32'sd100;
        test_scores[7] = 32'sd2100;
        test_scores[8] = 32'sd700;
        test_scores[9] = 32'sd1100;

        run_test(4'd2, 1);

        // ====================================================
        // DIRECTED TEST 2: Tie-breaking
        // Classes 2 and 5 both have score 2300.
        // Expected winner: class 2 (first occurrence).
        // ====================================================
        test_scores[0] = 32'sd100;
        test_scores[1] = 32'sd200;
        test_scores[2] = 32'sd2300;
        test_scores[3] = 32'sd500;
        test_scores[4] = 32'sd700;
        test_scores[5] = 32'sd2300;
        test_scores[6] = 32'sd900;
        test_scores[7] = 32'sd1000;
        test_scores[8] = 32'sd400;
        test_scores[9] = 32'sd300;

        run_test(4'd2, 2);

        // ====================================================
        // DIRECTED TEST 3: All scores negative
        // Expected winner: class 7 (-10)
        // ====================================================
        test_scores[0] = -32'sd1000;
        test_scores[1] = -32'sd900;
        test_scores[2] = -32'sd800;
        test_scores[3] = -32'sd700;
        test_scores[4] = -32'sd600;
        test_scores[5] = -32'sd500;
        test_scores[6] = -32'sd100;
        test_scores[7] = -32'sd10;
        test_scores[8] = -32'sd300;
        test_scores[9] = -32'sd200;

        run_test(4'd7, 3);

        // ====================================================
        // DIRECTED TEST 4: INT32 boundary values
        // Expected winner: class 1 (INT32_MAX)
        // ====================================================
        test_scores[0] = 32'sh80000000;
        test_scores[1] = 32'sh7FFFFFFF;
        test_scores[2] = 32'sh80000001;
        test_scores[3] = 32'sd0;
        test_scores[4] = -32'sd1;
        test_scores[5] = 32'sd100;
        test_scores[6] = -32'sd100;
        test_scores[7] = 32'sd200;
        test_scores[8] = 32'sd300;
        test_scores[9] = 32'sd400;

        run_test(4'd1, 4);

        // ====================================================
        // FULL REGRESSION: 360 images
        // ====================================================
        $display("");
        $display("Starting full FC-to-Argmax regression...");

        for (image_number = 0;
             image_number < IMAGE_COUNT;
             image_number = image_number + 1) begin

            // Start a new Argmax operation.
            @(negedge clk);
            start = 1'b1;

            @(negedge clk);
            start = 1'b0;

            // Send 10 FC scores for this image.
            for (feature_number = 0;
                 feature_number < CLASS_COUNT;
                 feature_number = feature_number + 1) begin

                score_address =
                    (image_number * CLASS_COUNT) + feature_number;

                send_score(
                    feature_number,
                    fc_score_mem[score_address]
                );

                scores_sent = scores_sent + 1;

            end

            // Wait until Argmax finishes.
            wait (done === 1'b1);
            #1;

            // Compare RTL prediction with Python golden model.
            if (class_out !== expected_class_mem[image_number][3:0]) begin

                value_errors = value_errors + 1;

                $display(
                    "IMAGE %0d FAILED: expected=%0d actual=%0d",
                    image_number,
                    expected_class_mem[image_number],
                    class_out
                );

            end

            images_checked = images_checked + 1;

            // Progress report every 60 images.
            if ((image_number + 1) % 60 == 0) begin

                $display(
                    "Progress: %0d / %0d images | Scores sent: %0d",
                    image_number + 1,
                    IMAGE_COUNT,
                    scores_sent
                );

            end

            // Allow FSM to return to IDLE.
            @(posedge clk);

        end

        // ====================================================
        // FINAL SUMMARY
        // ====================================================
        $display("");
        $display("==============================================");
        $display("ARGMAX REGRESSION SUMMARY");
        $display("==============================================");

        $display("Images processed : %0d / %0d",
                 images_checked, IMAGE_COUNT);

        $display("Scores sent      : %0d / %0d",
                 scores_sent, TOTAL_SCORES);

        $display("Directed errors  : %0d", directed_errors);
        $display("Regression errors: %0d", value_errors);

        $display("Total errors     : %0d",
                 directed_errors + value_errors);

        if ((images_checked == IMAGE_COUNT) &&
            (scores_sent == TOTAL_SCORES) &&
            (directed_errors == 0) &&
            (value_errors == 0)) begin

            $display("");
            $display("ARGMAX REGRESSION: PASS");
            $display("Directed tests: PASS");
            $display("Golden model comparison: PASS");

        end else begin

            $display("");
            $display("ARGMAX REGRESSION: FAIL");

        end

        $display("==============================================");

        $finish;

    end

    // ========================================================
    // Watchdog
    // ========================================================
    initial begin

        #50000000;

        $display("ERROR: Simulation watchdog timeout!");
        $finish;

    end

endmodule

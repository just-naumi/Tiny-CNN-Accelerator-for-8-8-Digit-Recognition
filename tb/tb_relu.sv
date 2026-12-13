
`timescale 1ns/1ps

// ============================================================
// Testbench : tb_relu
// Stage     : 3.4.1
//
// Purpose:
// 1. Verify ReLU and fixed-point requantization.
// 2. Compare RTL output against Python Golden Model.
// 3. Test negative input, zero input, and INT8 saturation.
// 4. Verify valid/ready handshake and backpressure.
// 5. Verify output index preservation.
//
// Golden data:
// - expected_conv_acc.mem
// - expected_conv_activation.mem
//
// Total tests:
// - 25,920 golden model outputs
// - 3 directed tests
// - 25,923 total outputs
// ============================================================

module tb_relu;

    // --------------------------------------------------------
    // 1. PARAMETERS
    // --------------------------------------------------------

    localparam integer NUM_IMAGES    = 360;
    localparam integer OUTPUTS_IMAGE = 72;
    localparam integer GOLDEN_COUNT  = NUM_IMAGES * OUTPUTS_IMAGE;
    localparam integer DIRECTED_COUNT = 3;
    localparam integer TOTAL_TESTS   = GOLDEN_COUNT + DIRECTED_COUNT;

    // --------------------------------------------------------
    // 2. CLOCK AND RESET
    // --------------------------------------------------------

    reg clk;
    reg rst_n;

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // --------------------------------------------------------
    // 3. DUT INPUT SIGNALS
    // --------------------------------------------------------

    reg                  in_valid;
    wire                 in_ready;
    reg signed [31:0]    in_data;
    reg        [6:0]     in_index;

    // --------------------------------------------------------
    // 4. DUT OUTPUT SIGNALS
    // --------------------------------------------------------

    wire                 out_valid;
    reg                  out_ready;
    wire signed [7:0]    out_data;
    wire        [6:0]    out_index;

    // --------------------------------------------------------
    // 5. DEVICE UNDER TEST
    // --------------------------------------------------------

    relu dut (
        .clk       (clk),
        .rst_n     (rst_n),

        .in_valid  (in_valid),
        .in_ready  (in_ready),
        .in_data   (in_data),
        .in_index  (in_index),

        .out_valid (out_valid),
        .out_ready (out_ready),
        .out_data  (out_data),
        .out_index (out_index)
    );

    // --------------------------------------------------------
    // 6. GOLDEN MODEL MEMORY
    // --------------------------------------------------------

    reg [31:0] expected_conv_acc [0:GOLDEN_COUNT-1];

    reg [7:0] expected_conv_activation [0:GOLDEN_COUNT-1];

    // Test input and expected output.
    reg [31:0] test_input [0:TOTAL_TESTS-1];

    reg [7:0] test_expected [0:TOTAL_TESTS-1];

    reg [6:0] test_index [0:TOTAL_TESTS-1];

    // --------------------------------------------------------
    // 7. TEST COUNTERS
    // --------------------------------------------------------

    integer checked_count;
    integer error_count;
    integer watchdog_count;

    integer i;

    // Backpressure verification counters.
    integer backpressure_cycles;
    integer backpressure_events;
    integer backpressure_error_count;

    // Previous stalled output snapshot.
    reg previous_stall;
    reg signed [7:0] held_data;
    reg [6:0] held_index;

    // --------------------------------------------------------
    // 8. BACKPRESSURE GENERATOR
    //
    // Periodically deassert out_ready to simulate a receiver
    // that cannot always accept output data.
    // --------------------------------------------------------

    reg [2:0] ready_phase;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            ready_phase <= 3'd0;
        else
            ready_phase <= ready_phase + 1'b1;
    end

    always @(*) begin
        out_ready = (ready_phase == 3'd7);
    end

    // --------------------------------------------------------
    // 9. OUTPUT SCOREBOARD
    //
    // Compare output data and index whenever a transfer
    // successfully occurs.
    // --------------------------------------------------------

    always @(posedge clk) begin
        if (rst_n && out_valid && out_ready) begin

            if (checked_count < TOTAL_TESTS) begin

                if (out_data !== $signed(test_expected[checked_count])) begin

                    $display(
                        "ERROR: Data mismatch at test %0d | Expected=%0d | Actual=%0d",
                        checked_count,
                        $signed(test_expected[checked_count]),
                        out_data
                    );

                    error_count = error_count + 1;

                end

                if (out_index !== test_index[checked_count]) begin

                    $display(
                        "ERROR: Index mismatch at test %0d | Expected=%0d | Actual=%0d",
                        checked_count,
                        test_index[checked_count],
                        out_index
                    );

                    error_count = error_count + 1;

                end

                checked_count = checked_count + 1;

            end
            else begin

                $display("ERROR: Unexpected extra output!");
                error_count = error_count + 1;

            end

        end
    end

    // --------------------------------------------------------
    // BACKPRESSURE STABILITY MONITOR
    //
    // Verify that valid, data, and index remain stable
    // while the output is stalled.
    // --------------------------------------------------------

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            previous_stall          = 1'b0;
            held_data               = 8'sd0;
            held_index              = 7'd0;

            backpressure_cycles     = 0;
            backpressure_events     = 0;
            backpressure_error_count = 0;

        end
        else begin

            // Check the output captured during the previous
            // stalled cycle.
            if (previous_stall) begin

                if (out_valid !== 1'b1) begin
                    $display("ERROR: out_valid dropped during stall!");
                    backpressure_error_count =
                        backpressure_error_count + 1;
                end

                if (out_data !== held_data) begin
                    $display("ERROR: out_data changed during stall!");
                    backpressure_error_count =
                        backpressure_error_count + 1;
                end

                if (out_index !== held_index) begin
                    $display("ERROR: out_index changed during stall!");
                    backpressure_error_count =
                        backpressure_error_count + 1;
                end

            end

            // Detect a new or continuing stalled cycle.
            if (out_valid && !out_ready) begin

                if (!previous_stall)
                    backpressure_events = backpressure_events + 1;

                backpressure_cycles = backpressure_cycles + 1;

                // Save the current output.
                held_data  = out_data;
                held_index = out_index;

                previous_stall = 1'b1;

            end
            else begin

                previous_stall = 1'b0;

            end

        end

    end

    // --------------------------------------------------------
    // 10. INPUT DRIVER
    //
    // Keep input stable until in_valid && in_ready.
    // Input is changed on the falling clock edge to avoid
    // race conditions with the DUT.
    // --------------------------------------------------------

    task automatic send_one(input integer test_number);

        begin

            @(negedge clk);

            in_data  = test_input[test_number];
            in_index = test_index[test_number];
            in_valid = 1'b1;

            // Wait until the DUT accepts the input.
            do begin
                @(posedge clk);
            end
            while (in_ready !== 1'b1);

            // Deassert valid on the next falling edge.
            @(negedge clk);

            in_valid = 1'b0;

        end

    endtask

    // --------------------------------------------------------
    // 11. WATCHDOG
    //
    // Prevent simulation from running forever.
    // --------------------------------------------------------

    always @(posedge clk) begin

        if (!rst_n) begin

            watchdog_count = 0;

        end
        else begin

            watchdog_count = watchdog_count + 1;

            if (watchdog_count > 500000 &&
                checked_count < TOTAL_TESTS) begin

                $display("ERROR: WATCHDOG TIMEOUT!");
                $display("Outputs checked: %0d / %0d",
                         checked_count, TOTAL_TESTS);

                $finish;

            end

        end

    end

    // --------------------------------------------------------
    // 12. MAIN TEST SEQUENCE
    // --------------------------------------------------------

    initial begin

        // Initialize signals.
        rst_n     = 1'b0;
        in_valid  = 1'b0;
        in_data   = 32'sd0;
        in_index  = 7'd0;

        checked_count  = 0;
        error_count    = 0;
        watchdog_count = 0;

        // Generate waveform.
        $dumpfile("tb/waveforms/tb_relu.vcd");
        $dumpvars(0, dut);

        // Load Python Golden Model reference files.
        $readmemh(
            "tb/test_vectors/expected_conv_acc.mem",
            expected_conv_acc
        );

        $readmemh(
            "tb/test_vectors/expected_conv_activation.mem",
            expected_conv_activation
        );

        // ----------------------------------------------------
        // 12A. PREPARE GOLDEN MODEL TESTS
        // ----------------------------------------------------

        for (i = 0; i < GOLDEN_COUNT; i = i + 1) begin

            test_input[i]    = expected_conv_acc[i];
            test_expected[i] = expected_conv_activation[i];

            // Preserve output position within each image.
            test_index[i] = i % OUTPUTS_IMAGE;

        end

        // ----------------------------------------------------
        // 12B. DIRECTED TESTS
        // ----------------------------------------------------

        // Test 1: Negative input -> ReLU output must be zero.
        test_input[GOLDEN_COUNT]    = 32'hFFFFFF9C;
        test_expected[GOLDEN_COUNT] = 8'd0;
        test_index[GOLDEN_COUNT]    = 7'd72;

        // Test 2: Zero input -> output must remain zero.
        test_input[GOLDEN_COUNT+1]    = 32'd0;
        test_expected[GOLDEN_COUNT+1] = 8'd0;
        test_index[GOLDEN_COUNT+1]    = 7'd73;

        // Test 3: Maximum positive INT32 -> INT8 saturation.
        test_input[GOLDEN_COUNT+2]    = 32'h7FFFFFFF;
        test_expected[GOLDEN_COUNT+2] = 8'd127;
        test_index[GOLDEN_COUNT+2]    = 7'd74;

        // ----------------------------------------------------
        // 12C. RELEASE RESET
        // ----------------------------------------------------

        repeat (5) @(posedge clk);

        @(negedge clk);
        rst_n = 1'b1;

        $display("");
        $display("==============================================");
        $display("STARTING RELU REGRESSION");
        $display("==============================================");

        // ----------------------------------------------------
        // 12D. SEND ALL TEST VECTORS
        // ----------------------------------------------------

        for (i = 0; i < TOTAL_TESTS; i = i + 1) begin

            send_one(i);

            if ((i + 1) % 3600 == 0) begin

                $display(
                    "Input progress: %0d / %0d",
                    i + 1,
                    TOTAL_TESTS
                );

            end

        end

        // ----------------------------------------------------
        // 12E. WAIT FOR ALL OUTPUTS
        // ----------------------------------------------------

        wait (checked_count == TOTAL_TESTS);

        repeat (5) @(posedge clk);

        // ----------------------------------------------------
        // 12F. FINAL SUMMARY
        // ----------------------------------------------------

        $display("");
        $display("================================================");
        $display("RELU REGRESSION SUMMARY");
        $display("================================================");

        $display(
            "Golden outputs checked : %0d / %0d",
            GOLDEN_COUNT,
            GOLDEN_COUNT
        );

        $display(
            "Directed tests          : %0d / %0d",
            DIRECTED_COUNT,
            DIRECTED_COUNT
        );

        $display(
            "Total outputs checked  : %0d / %0d",
            checked_count,
            TOTAL_TESTS
        );

        $display(
            "Total errors            : %0d",
            error_count
        );

        $display(
            "Backpressure events     : %0d",
            backpressure_events
        );

        $display(
            "Backpressure cycles     : %0d",
            backpressure_cycles
        );

        $display(
            "Backpressure errors     : %0d",
            backpressure_error_count
        );

        if (error_count == 0 &&
            backpressure_error_count == 0 &&
            backpressure_events > 0 &&
            backpressure_cycles > 0 &&
            checked_count == TOTAL_TESTS) begin

            $display("");
            $display("RELU REGRESSION: PASS");
            $display("Golden model comparison: PASS");
            $display("Negative input handling: PASS");
            $display("Zero input handling: PASS");
            $display("INT8 saturation: PASS");
            $display("Valid/ready backpressure: PASS");

        end
        else begin

            $display("");
            $display("RELU REGRESSION: FAIL");

        end

        $display("================================================");

        $finish;

    end

endmodule

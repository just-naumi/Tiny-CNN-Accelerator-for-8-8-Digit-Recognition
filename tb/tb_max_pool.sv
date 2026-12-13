
`timescale 1ns/1ps

// ============================================================
// Testbench : tb_max_pool
// Stage     : 3.4.2
//
// Purpose:
// 1. Load 360 input feature maps from Python Golden Model.
// 2. Send 72 activation values for each image.
// 3. Verify 18 MaxPool outputs for each image.
// 4. Compare all outputs against expected_pool.mem.
// 5. Verify output index ordering.
// 6. Verify valid/ready backpressure stability.
//
// Total input values  : 25,920
// Total output values : 6,480
// ============================================================

module tb_max_pool;

    // --------------------------------------------------------
    // 1. PARAMETERS
    // --------------------------------------------------------

    localparam integer NUM_IMAGES     = 360;
    localparam integer INPUT_SIZE     = 72;
    localparam integer OUTPUT_SIZE    = 18;

    localparam integer TOTAL_INPUTS   = NUM_IMAGES * INPUT_SIZE;
    localparam integer TOTAL_OUTPUTS  = NUM_IMAGES * OUTPUT_SIZE;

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

    reg in_valid;
    wire in_ready;

    reg signed [7:0] in_data;
    reg [6:0] in_index;

    // --------------------------------------------------------
    // 4. DUT OUTPUT SIGNALS
    // --------------------------------------------------------

    wire out_valid;
    reg out_ready;

    wire signed [7:0] out_data;
    wire [4:0] out_index;

    // --------------------------------------------------------
    // 5. TEST VECTOR MEMORY
    // --------------------------------------------------------

    reg [7:0] input_mem [0:TOTAL_INPUTS-1];

    reg [7:0] expected_mem [0:TOTAL_OUTPUTS-1];

    initial begin

        $readmemh(
            "tb/test_vectors/expected_conv_activation.mem",
            input_mem
        );

        $readmemh(
            "tb/test_vectors/expected_pool.mem",
            expected_mem
        );

    end

    // --------------------------------------------------------
    // 6. DEVICE UNDER TEST
    // --------------------------------------------------------

    max_pool dut (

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
    // 7. BACKPRESSURE GENERATOR
    //
    // out_ready is HIGH once every four cycles.
    // This forces the DUT to hold its output during stalls.
    // --------------------------------------------------------

    integer ready_counter;

    always @(negedge clk) begin

        if (!rst_n) begin

            out_ready = 1'b0;

            ready_counter = 0;

        end

        else begin

            ready_counter = ready_counter + 1;

            out_ready = (ready_counter % 4 == 0);

        end

    end

    // --------------------------------------------------------
    // 8. TEST COUNTERS
    // --------------------------------------------------------

    integer inputs_sent;
    integer outputs_checked;

    integer errors;

    integer backpressure_events;
    integer backpressure_errors;

    integer cycle_count;

    // --------------------------------------------------------
    // 9. BACKPRESSURE MONITOR
    //
    // When out_valid = 1 and out_ready = 0:
    // - out_valid must remain HIGH.
    // - out_data must remain unchanged.
    // - out_index must remain unchanged.
    // --------------------------------------------------------

    reg stalled_previous;

    reg signed [7:0] held_data;

    reg [4:0] held_index;

    always @(posedge clk) begin

        if (!rst_n) begin

            stalled_previous = 1'b0;

            held_data = 8'd0;

            held_index = 5'd0;

        end

        else begin

            // Check stability after a previous stalled cycle.
            if (stalled_previous) begin

                if (out_valid !== 1'b1 ||
                    out_data !== held_data ||
                    out_index !== held_index) begin

                    backpressure_errors = backpressure_errors + 1;

                    $display(
                        "BACKPRESSURE ERROR at cycle %0d",
                        cycle_count
                    );

                end

            end

            // Record the current stall condition.
            stalled_previous = (out_valid && !out_ready);

            if (out_valid && !out_ready) begin

                held_data = out_data;

                held_index = out_index;

                backpressure_events = backpressure_events + 1;

            end

        end

    end

    // --------------------------------------------------------
    // 10. OUTPUT GOLDEN MODEL COMPARISON
    // --------------------------------------------------------

    always @(posedge clk) begin

        if (rst_n && out_valid && out_ready) begin

            // Check output index ordering.
            if (out_index !== (outputs_checked % OUTPUT_SIZE)) begin

                errors = errors + 1;

                $display(
                    "INDEX ERROR: output=%0d expected=%0d actual=%0d",
                    outputs_checked,
                    outputs_checked % OUTPUT_SIZE,
                    out_index
                );

            end

            // Compare RTL output against Python Golden Model.
            if (out_data !== expected_mem[outputs_checked]) begin

                errors = errors + 1;

                $display(
                    "DATA ERROR: output=%0d expected=%0d actual=%0d",
                    outputs_checked,
                    $signed(expected_mem[outputs_checked]),
                    $signed(out_data)
                );

            end

            outputs_checked = outputs_checked + 1;

            // Display regression progress.
            if (outputs_checked % 1000 == 0) begin

                $display(
                    "Progress: %0d / %0d outputs checked",
                    outputs_checked,
                    TOTAL_OUTPUTS
                );

            end

        end

    end

    // --------------------------------------------------------
    // 11. WATCHDOG
    //
    // Prevent simulation from running indefinitely.
    // --------------------------------------------------------

    always @(posedge clk) begin

        if (rst_n) begin

            cycle_count = cycle_count + 1;

            if (cycle_count > 2000000) begin

                $display("ERROR: Simulation watchdog timeout.");

                $fatal(1);

            end

        end

    end

    // --------------------------------------------------------
    // 12. MAIN TEST SEQUENCE
    // --------------------------------------------------------

    integer image;
    integer pixel;
    integer memory_index;

    initial begin

        // Initialize testbench signals.
        rst_n = 1'b0;

        in_valid = 1'b0;

        in_data = 8'd0;

        in_index = 7'd0;

        out_ready = 1'b0;

        inputs_sent = 0;

        outputs_checked = 0;

        errors = 0;

        backpressure_events = 0;

        backpressure_errors = 0;

        cycle_count = 0;

        ready_counter = 0;

        // Apply reset.
        repeat (5) @(posedge clk);

        @(negedge clk);

        rst_n = 1'b1;

        $display("");
        $display("========================================");
        $display("       MAXPOOL REGRESSION TEST");
        $display("========================================");
        $display("Images          : %0d", NUM_IMAGES);
        $display("Inputs / image  : %0d", INPUT_SIZE);
        $display("Outputs / image : %0d", OUTPUT_SIZE);
        $display("Total inputs    : %0d", TOTAL_INPUTS);
        $display("Total outputs   : %0d", TOTAL_OUTPUTS);
        $display("----------------------------------------");

        // ----------------------------------------------------
        // Send all 360 images.
        // Each image contains 72 ordered activation values.
        // ----------------------------------------------------

        for (image = 0; image < NUM_IMAGES; image = image + 1) begin

            for (pixel = 0; pixel < INPUT_SIZE; pixel = pixel + 1) begin

                memory_index = image * INPUT_SIZE + pixel;

                // Wait for the next falling clock edge.
                @(negedge clk);

                // Wait until the DUT accepts input.
                while (in_ready !== 1'b1) begin

                    @(negedge clk);

                end

                // Present one activation value.
                in_valid = 1'b1;

                in_data = input_mem[memory_index];

                in_index = pixel;

                // DUT accepts the input at the next rising edge.
                @(posedge clk);

                inputs_sent = inputs_sent + 1;

                // Deassert valid at the following falling edge.
                @(negedge clk);

                in_valid = 1'b0;

            end

            // Display image progress.
            if ((image + 1) % 50 == 0) begin

                $display(
                    "Input progress: %0d / %0d images sent",
                    image + 1,
                    NUM_IMAGES
                );

            end

        end

        // ----------------------------------------------------
        // Wait until all expected outputs are received.
        // ----------------------------------------------------

        wait (outputs_checked == TOTAL_OUTPUTS);

        // Allow one additional clock for final monitoring.
        @(posedge clk);

        // ----------------------------------------------------
        // 13. FINAL TEST REPORT
        // ----------------------------------------------------

        $display("");
        $display("========================================");
        $display("         MAXPOOL TEST SUMMARY");
        $display("========================================");

        $display(
            "Total inputs sent       : %0d / %0d",
            inputs_sent,
            TOTAL_INPUTS
        );

        $display(
            "Golden outputs checked  : %0d / %0d",
            outputs_checked,
            TOTAL_OUTPUTS
        );

        $display(
            "Total errors            : %0d",
            errors
        );

        $display(
            "Backpressure events     : %0d",
            backpressure_events
        );

        $display(
            "Backpressure errors     : %0d",
            backpressure_errors
        );

        $display(
            "Simulation cycles       : %0d",
            cycle_count
        );

        $display("----------------------------------------");

        if (inputs_sent == TOTAL_INPUTS &&
            outputs_checked == TOTAL_OUTPUTS &&
            errors == 0 &&
            backpressure_errors == 0) begin

            $display("MAXPOOL REGRESSION: PASS");

            $display("Golden model comparison: PASS");

            $display("Output index ordering: PASS");

            $display("Valid/ready backpressure: PASS");

        end

        else begin

            $display("MAXPOOL REGRESSION: FAIL");

        end

        $display("========================================");

        $finish;

    end

endmodule

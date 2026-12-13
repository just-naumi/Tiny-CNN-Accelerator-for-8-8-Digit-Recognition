
`timescale 1ns/1ps

module tb_cnn_top;

    // ========================================================
    // 1. TEST CONFIGURATION
    // ========================================================

    localparam integer IMAGE_COUNT  = 360;
    localparam integer PIXELS_PER_IMAGE = 64;

    localparam integer TOTAL_PIXELS =
        IMAGE_COUNT * PIXELS_PER_IMAGE;

    localparam integer TOTAL_CONV_OUTPUTS =
        IMAGE_COUNT * 72;

    localparam integer TOTAL_POOL_OUTPUTS =
        IMAGE_COUNT * 18;

    localparam integer TOTAL_FC_SCORES =
        IMAGE_COUNT * 10;

    localparam integer IMAGE_TIMEOUT = 10000;

    // ========================================================
    // 2. DUT SIGNALS
    // ========================================================

    logic clk;
    logic rst_n;

    logic start;

    logic pixel_valid;
    wire pixel_ready;

    logic signed [7:0] pixel_data;
    logic [5:0] pixel_index;

    wire done;
    wire [3:0] class_out;

    // ========================================================
    // 3. GOLDEN MODEL MEMORIES
    // ========================================================

    logic [7:0] input_mem [0:TOTAL_PIXELS-1];

    logic [7:0] expected_class_mem [0:IMAGE_COUNT-1];

    // ========================================================
    // 4. TEST COUNTERS
    // ========================================================

    integer accepted_pixels;

    integer conv_outputs;
    integer relu_outputs;
    integer pool_outputs;
    integer fc_scores;

    integer images_checked;
    integer correct_predictions;
    integer prediction_errors;

    integer image_number;
    integer pixel_number;
    integer memory_address;

    integer wait_cycles;

    integer errors;

    integer conv_mac_ops;
    integer fc_mac_ops;
    integer mac_overlap_errors;
    integer mac_owner_errors;
    integer mac_to_fc_switches;

    reg previous_fc_mac_select;

    integer i;

    // ========================================================
    // 5. DUT INSTANTIATION
    // ========================================================

    cnn_top dut (
        .clk         (clk),
        .rst_n       (rst_n),

        .start       (start),

        .pixel_valid (pixel_valid),
        .pixel_ready (pixel_ready),

        .pixel_data  (pixel_data),
        .pixel_index (pixel_index),

        .done        (done),
        .class_out   (class_out)
    );

    // ========================================================
    // 6. CLOCK GENERATION
    //
    // Period = 100 ns
    // Frequency = 10 MHz
    // ========================================================

    initial begin
        clk = 1'b0;
        forever #50 clk = ~clk;
    end

    // ========================================================
    // 7. PIPELINE HANDSHAKE MONITOR
    //
    // Count successful transfers at each pipeline stage.
    // ========================================================

    always @(posedge clk) begin

        if (rst_n) begin

            // Convolution -> ReLU
            if (dut.conv_out_valid &&
                dut.conv_out_ready) begin

                conv_outputs <= conv_outputs + 1;

            end

            // ReLU -> MaxPool
            if (dut.relu_out_valid &&
                dut.relu_out_ready) begin

                relu_outputs <= relu_outputs + 1;

            end

            // MaxPool -> Fully Connected
            if (dut.pool_out_valid &&
                dut.pool_out_ready) begin

                pool_outputs <= pool_outputs + 1;

            end

            // Fully Connected -> Argmax
            if (dut.fc_score_valid &&
                dut.fc_score_ready) begin

                fc_scores <= fc_scores + 1;

            end

        end

    end

    // ========================================================
    // 8. TASK: SEND ONE PIXEL
    //
    // Keep valid/data/index stable until a rising-edge
    // handshake occurs.
    // ========================================================

    // ========================================================
    // MAC RESOURCE OWNERSHIP MONITOR
    // ========================================================

    always @(posedge clk) begin

        if (!rst_n) begin

            conv_mac_ops <= 0;
            fc_mac_ops <= 0;

            mac_overlap_errors <= 0;
            mac_owner_errors <= 0;
            mac_to_fc_switches <= 0;

            previous_fc_mac_select <= 1'b0;

        end

        else begin

            // Count actual MAC operations.
            if (dut.conv_mac_en === 1'b1)
                conv_mac_ops <= conv_mac_ops + 1;

            if (dut.fc_mac_en === 1'b1)
                fc_mac_ops <= fc_mac_ops + 1;

            // Both clients must never request the shared MAC
            // during the same clock cycle.
            if (
                (
                    (dut.conv_mac_en === 1'b1) ||
                    (dut.conv_mac_acc_load === 1'b1)
                ) &&
                (
                    (dut.fc_mac_en === 1'b1) ||
                    (dut.fc_mac_acc_load === 1'b1)
                )
            ) begin

                mac_overlap_errors <= mac_overlap_errors + 1;

                $display(
                    "MAC OVERLAP ERROR at time %0t",
                    $time
                );

            end

            // Verify selected MAC owner.
            if (
                (
                    (
                        (dut.conv_mac_en === 1'b1) ||
                        (dut.conv_mac_acc_load === 1'b1)
                    ) &&
                    (dut.fc_mac_select !== 1'b0)
                ) ||
                (
                    (
                        (dut.fc_mac_en === 1'b1) ||
                        (dut.fc_mac_acc_load === 1'b1)
                    ) &&
                    (dut.fc_mac_select !== 1'b1)
                )
            ) begin

                mac_owner_errors <= mac_owner_errors + 1;

                $display(
                    "MAC OWNER ERROR at time %0t | select=%b",
                    $time,
                    dut.fc_mac_select
                );

            end

            // Count Conv -> FC ownership transitions.
            if (
                previous_fc_mac_select == 1'b0 &&
                dut.fc_mac_select == 1'b1
            ) begin

                mac_to_fc_switches <= mac_to_fc_switches + 1;

            end

            previous_fc_mac_select <= dut.fc_mac_select;

        end

    end
    task send_pixel;

        input integer img;
        input integer pix;

        integer accepted;
        integer address;

        begin

            address = img * PIXELS_PER_IMAGE + pix;

            accepted = 0;

            @(negedge clk);

            pixel_index = pix[5:0];

            pixel_data = input_mem[address];

            pixel_valid = 1'b1;

            while (accepted == 0) begin

                @(posedge clk);

                // Check READY at the accepting edge.
                if (pixel_ready === 1'b1) begin

                    accepted = 1;

                    accepted_pixels =
                        accepted_pixels + 1;

                end

                else begin

                    // Keep VALID and DATA unchanged.
                    @(negedge clk);

                end

            end

            // Release VALID after the handshake.
            @(negedge clk);

            pixel_valid = 1'b0;

        end

    endtask

    // ========================================================
    // 9. TASK: START ONE INFERENCE
    // ========================================================

    task start_inference;

        begin

            @(negedge clk);

            start = 1'b1;

            // Top-level accepts START here.
            @(posedge clk);

            // Deassert START before sending pixels.
            @(negedge clk);

            start = 1'b0;

        end

    endtask

    // ========================================================
    // 10. MAIN TEST
    // ========================================================

    initial begin

        // ----------------------------------------------------
        // INITIALIZATION
        // ----------------------------------------------------

        rst_n = 1'b0;

        start = 1'b0;

        pixel_valid = 1'b0;

        pixel_data = 8'sd0;

        pixel_index = 6'd0;

        accepted_pixels = 0;

        conv_outputs = 0;
        relu_outputs = 0;
        pool_outputs = 0;
        fc_scores = 0;

        images_checked = 0;
        correct_predictions = 0;
        prediction_errors = 0;

        errors = 0;

        $display("");
        $display("================================================");
        $display("       FULL CNN END-TO-END REGRESSION");
        $display("================================================");

        $display("Clock frequency : 10 MHz");
        $display("Clock period    : 100 ns");
        $display("Images          : %0d", IMAGE_COUNT);

        // ----------------------------------------------------
        // LOAD GOLDEN MODEL VECTORS
        // ----------------------------------------------------

        $display("");
        $display("Loading input and expected class vectors...");

        $readmemh(
            "testbench/test_vectors/input_images.mem",
            input_mem
        );

        $readmemh(
            "testbench/test_vectors/expected_classes.mem",
            expected_class_mem
        );

        $display("Input vectors loaded.");
        $display("Expected classes loaded.");

        // ----------------------------------------------------
        // RESET
        // ----------------------------------------------------

        repeat (5) @(posedge clk);

        @(negedge clk);

        rst_n = 1'b1;

        $display("");
        $display("RESET RELEASED");
        $display("Starting inference regression...");

        // ----------------------------------------------------
        // PROCESS ALL 360 IMAGES
        // ----------------------------------------------------

        for (image_number = 0;
             image_number < IMAGE_COUNT;
             image_number = image_number + 1) begin

            $display("");
            $display("----------------------------------------");
            $display(
                "IMAGE %0d / %0d",
                image_number + 1,
                IMAGE_COUNT
            );
            $display("----------------------------------------");

            // -----------------------------------------------
            // START INFERENCE
            // -----------------------------------------------

            start_inference();

            // -----------------------------------------------
            // SEND 64 PIXELS
            // -----------------------------------------------

            for (pixel_number = 0;
                 pixel_number < PIXELS_PER_IMAGE;
                 pixel_number = pixel_number + 1) begin

                send_pixel(
                    image_number,
                    pixel_number
                );

            end

            // -----------------------------------------------
            // WAIT FOR CNN COMPLETION
            // -----------------------------------------------

            wait_cycles = 0;

            while ((done !== 1'b1) &&
                   (wait_cycles < IMAGE_TIMEOUT)) begin

                @(posedge clk);

                #1;

                wait_cycles = wait_cycles + 1;

            end

            // -----------------------------------------------
            // TIMEOUT CHECK
            // -----------------------------------------------

            if (done !== 1'b1) begin

                $display("");
                $display("FATAL: CNN INFERENCE TIMEOUT");

                $display(
                    "Image          : %0d",
                    image_number
                );

                $display(
                    "Wait cycles    : %0d",
                    wait_cycles
                );

                $display(
                    "Top FSM state  : %0d",
                    dut.state
                );

                $display(
                    "Conv done      : %b",
                    dut.conv_done
                );

                $display(
                    "FC done        : %b",
                    dut.fc_done
                );

                $display(
                    "Argmax done    : %b",
                    dut.argmax_done
                );

                $fatal(1, "CNN END-TO-END TIMEOUT");

            end

            // -----------------------------------------------
            // COMPARE PREDICTION WITH GOLDEN CLASS
            // -----------------------------------------------

            images_checked = images_checked + 1;

            if (class_out ===
                expected_class_mem[image_number][3:0]) begin

                correct_predictions =
                    correct_predictions + 1;

                $display(
                    "IMAGE %0d PASS | Expected=%0d | Actual=%0d | Cycles=%0d",
                    image_number,
                    expected_class_mem[image_number],
                    class_out,
                    wait_cycles
                );

            end

            else begin

                prediction_errors =
                    prediction_errors + 1;

                $display(
                    "IMAGE %0d FAIL | Expected=%0d | Actual=%0d",
                    image_number,
                    expected_class_mem[image_number],
                    class_out
                );

            end

            // -----------------------------------------------
            // WAIT UNTIL TOP-LEVEL RETURNS TO IDLE
            // -----------------------------------------------

            @(posedge clk);

            #1;

            if (dut.state !== 3'd0) begin

                $display(
                    "ERROR: Top-level did not return to IDLE. State=%0d",
                    dut.state
                );

                errors = errors + 1;

                $fatal(1, "TOP LEVEL REARM FAILURE");

            end

            // Progress report every 30 images.
            if (((image_number + 1) % 30) == 0) begin

                $display("");
                $display(
                    "PROGRESS: %0d / %0d images completed",
                    image_number + 1,
                    IMAGE_COUNT
                );

            end

        end

        // ----------------------------------------------------
        // FINAL REGRESSION SUMMARY
        // ----------------------------------------------------

        $display("");
        $display("================================================");
        $display("           FULL CNN REGRESSION SUMMARY");
        $display("================================================");

        $display("");
        $display("INPUT TRANSACTIONS");

        $display(
            "Accepted pixels       : %0d / %0d",
            accepted_pixels,
            TOTAL_PIXELS
        );

        $display("");
        $display("PIPELINE TRANSACTIONS");

        $display(
            "Convolution outputs   : %0d / %0d",
            conv_outputs,
            TOTAL_CONV_OUTPUTS
        );

        $display(
            "ReLU outputs          : %0d / %0d",
            relu_outputs,
            TOTAL_CONV_OUTPUTS
        );

        $display(
            "MaxPool outputs       : %0d / %0d",
            pool_outputs,
            TOTAL_POOL_OUTPUTS
        );

        $display(
            "Fully Connected scores: %0d / %0d",
            fc_scores,
            TOTAL_FC_SCORES
        );

        $display("");
        $display("PREDICTION RESULTS");

        $display(
            "Images checked        : %0d / %0d",
            images_checked,
            IMAGE_COUNT
        );

        $display(
            "Correct predictions   : %0d",
            correct_predictions
        );

        $display(
            "Prediction errors     : %0d",
            prediction_errors
        );

        // ----------------------------------------------------
        report_fsm_coverage();

        // MAC RESOURCE OWNERSHIP SUMMARY

        $display("");
        $display("MAC RESOURCE OWNERSHIP");

        $display(
            "Conv MAC operations       : %0d / %0d",
            conv_mac_ops,
            IMAGE_COUNT * 648
        );

        $display(
            "FC MAC operations         : %0d / %0d",
            fc_mac_ops,
            IMAGE_COUNT * 180
        );

        $display(
            "MAC overlap errors        : %0d",
            mac_overlap_errors
        );

        $display(
            "MAC ownership errors      : %0d",
            mac_owner_errors
        );

        $display(
            "Conv-to-FC handoffs        : %0d / %0d",
            mac_to_fc_switches,
            IMAGE_COUNT
        );

        // FINAL ASSERTIONS
        // ----------------------------------------------------

        if (conv_mac_ops != IMAGE_COUNT * 648)
            errors = errors + 1;

        if (fc_mac_ops != IMAGE_COUNT * 180)
            errors = errors + 1;

        if (mac_overlap_errors != 0)
            errors = errors + 1;

        if (mac_owner_errors != 0)
            errors = errors + 1;

        if (mac_to_fc_switches != IMAGE_COUNT)
            errors = errors + 1;

        if (accepted_pixels != TOTAL_PIXELS)
            errors = errors + 1;

        if (conv_outputs != TOTAL_CONV_OUTPUTS)
            errors = errors + 1;

        if (relu_outputs != TOTAL_CONV_OUTPUTS)
            errors = errors + 1;

        if (pool_outputs != TOTAL_POOL_OUTPUTS)
            errors = errors + 1;

        if (fc_scores != TOTAL_FC_SCORES)
            errors = errors + 1;

        if (images_checked != IMAGE_COUNT)
            errors = errors + 1;

        if (prediction_errors != 0)
            errors = errors + 1;

        $display("");
        $display("Total verification errors: %0d", errors);

        if (errors == 0) begin

            $display("");
            $display("========================================");
            $display(" FULL CNN END-TO-END REGRESSION: PASS");
            $display(" GOLDEN MODEL COMPARISON: PASS");
            $display("========================================");

            $finish;

        end

        else begin

            $display("");
            $display("========================================");
            $display(" FULL CNN END-TO-END REGRESSION: FAIL");
            $display("========================================");

            $fatal(1, "FULL CNN REGRESSION FAILED");

        end

    end

    // ========================================================
    // 11. GLOBAL WATCHDOG
    //
    // 500 ms simulation-time safety limit.
    // ========================================================

    initial begin

        #500000000;

        $display("");
        $display("FATAL: GLOBAL SIMULATION WATCHDOG");

        $fatal(1, "GLOBAL TIMEOUT");

    end

`include "testbench/fsm_coverage_monitor.svh"

endmodule



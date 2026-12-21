`timescale 1ns/1ps

// ============================================================
// Testbench : tb_cnn_top
// Lang      : Pure Verilog-2001 (ModelSim / Questa / Icarus)
// Purpose   : Self-checking end-to-end regression for cnn_top
//             against Python golden model vectors (360 digits).
//             Checks:
//               - Exact class predictions (0-9) for all 360 images
//               - Handshake transaction counts per pipeline stage
//               - Shared MAC exclusivity (648 Conv + 180 FC ops)
//               - 100% FSM state & transition coverage
//               - VCD waveform capture for image 0
// ============================================================
module tb_cnn_top;

    localparam integer IMAGE_COUNT        = 360;
    localparam integer PIXELS_PER_IMAGE   = 64;
    localparam integer TOTAL_PIXELS       = IMAGE_COUNT * PIXELS_PER_IMAGE;
    localparam integer TOTAL_CONV_OUTPUTS = IMAGE_COUNT * 72;
    localparam integer TOTAL_POOL_OUTPUTS = IMAGE_COUNT * 18;
    localparam integer TOTAL_FC_SCORES    = IMAGE_COUNT * 10;
    localparam integer IMAGE_TIMEOUT      = 10000;

    // DUT signals (pure Verilog-2001 reg/wire)
    reg              clk;
    reg              rst_n;
    reg              start;
    reg              pixel_valid;
    wire             pixel_ready;
    reg signed [7:0] pixel_data;
    reg        [5:0] pixel_index;
    wire             done;
    wire       [3:0] class_out;

    // Golden model memories
    reg [7:0] input_mem          [0:TOTAL_PIXELS-1];
    reg [7:0] expected_class_mem [0:IMAGE_COUNT-1];

    // Counters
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
    integer wait_cycles;
    integer errors;

    integer conv_mac_ops;
    integer fc_mac_ops;
    integer mac_overlap_errors;
    integer mac_owner_errors;
    integer mac_to_fc_switches;
    reg     previous_fc_mac_select;

    // DUT instantiation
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

    // 10 MHz clock (100 ns period)
    initial begin
        clk = 1'b0;
        forever #50 clk = ~clk;
    end

    // VCD waveform dump (top-level ports + key internal state)
    initial begin
        $dumpfile("tb/waveforms/tb_cnn_top.vcd");
        $dumpvars(0, tb_cnn_top.clk, tb_cnn_top.rst_n, tb_cnn_top.start,
                  tb_cnn_top.pixel_valid, tb_cnn_top.pixel_ready,
                  tb_cnn_top.pixel_data, tb_cnn_top.pixel_index,
                  tb_cnn_top.done, tb_cnn_top.class_out,
                  tb_cnn_top.dut.state, tb_cnn_top.dut.fc_mac_select);
    end

    // Pipeline handshake monitor
    always @(posedge clk) begin
        if (rst_n) begin
            if (dut.conv_out_valid && dut.conv_out_ready)
                conv_outputs <= conv_outputs + 1;

            if (dut.relu_out_valid && dut.relu_out_ready)
                relu_outputs <= relu_outputs + 1;

            if (dut.pool_out_valid && dut.pool_out_ready)
                pool_outputs <= pool_outputs + 1;

            if (dut.fc_score_valid && dut.fc_score_ready)
                fc_scores <= fc_scores + 1;
        end
    end

    // Shared MAC ownership monitor
    always @(posedge clk) begin
        if (!rst_n) begin
            conv_mac_ops           <= 0;
            fc_mac_ops             <= 0;
            mac_overlap_errors     <= 0;
            mac_owner_errors       <= 0;
            mac_to_fc_switches     <= 0;
            previous_fc_mac_select <= 1'b0;
        end else begin
            if (dut.conv_mac_en === 1'b1)
                conv_mac_ops <= conv_mac_ops + 1;

            if (dut.fc_mac_en === 1'b1)
                fc_mac_ops <= fc_mac_ops + 1;

            if (((dut.conv_mac_en === 1'b1) || (dut.conv_mac_acc_load === 1'b1)) &&
                ((dut.fc_mac_en === 1'b1)   || (dut.fc_mac_acc_load === 1'b1))) begin
                mac_overlap_errors <= mac_overlap_errors + 1;
                $display("MAC OVERLAP ERROR at time %0t", $time);
            end

            if ((((dut.conv_mac_en === 1'b1) || (dut.conv_mac_acc_load === 1'b1)) &&
                 (dut.fc_mac_select !== 1'b0)) ||
                (((dut.fc_mac_en === 1'b1)   || (dut.fc_mac_acc_load === 1'b1)) &&
                 (dut.fc_mac_select !== 1'b1))) begin
                mac_owner_errors <= mac_owner_errors + 1;
                $display("MAC OWNER ERROR at time %0t | select=%b",
                         $time, dut.fc_mac_select);
            end

            if (previous_fc_mac_select == 1'b0 && dut.fc_mac_select == 1'b1)
                mac_to_fc_switches <= mac_to_fc_switches + 1;

            previous_fc_mac_select <= dut.fc_mac_select;
        end
    end

    // Task: send one pixel with valid/ready handshake
    task send_pixel;
        input integer img;
        input integer pix;
        integer accepted;
        integer address;
        begin
            address  = img * PIXELS_PER_IMAGE + pix;
            accepted = 0;

            @(negedge clk);
            pixel_index = pix[5:0];
            pixel_data  = input_mem[address];
            pixel_valid = 1'b1;

            while (accepted == 0) begin
                @(posedge clk);
                if (pixel_ready === 1'b1) begin
                    accepted        = 1;
                    accepted_pixels = accepted_pixels + 1;
                end else begin
                    @(negedge clk);
                end
            end

            @(negedge clk);
            pixel_valid = 1'b0;
        end
    endtask

    // Task: pulse start for one cycle
    task start_inference;
        begin
            @(negedge clk);
            start = 1'b1;
            @(posedge clk);
            @(negedge clk);
            start = 1'b0;
        end
    endtask

    // Main regression sequence
    initial begin
        rst_n               = 1'b0;
        start               = 1'b0;
        pixel_valid         = 1'b0;
        pixel_data          = 8'sd0;
        pixel_index         = 6'd0;
        accepted_pixels     = 0;
        conv_outputs        = 0;
        relu_outputs        = 0;
        pool_outputs        = 0;
        fc_scores           = 0;
        images_checked      = 0;
        correct_predictions = 0;
        prediction_errors   = 0;
        errors              = 0;

        $display("");
        $display("================================================");
        $display("   TINY 8x8 CNN VERILOG-2001 REGRESSION TEST");
        $display("================================================");
        $display("Clock : 10 MHz (100 ns period)");
        $display("Images: %0d (digits 0-9)", IMAGE_COUNT);

        $readmemh("tb/test_vectors/input_images.mem", input_mem);
        $readmemh("tb/test_vectors/expected_classes.mem", expected_class_mem);

        repeat (5) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        for (image_number = 0; image_number < IMAGE_COUNT; image_number = image_number + 1) begin
            start_inference();

            for (pixel_number = 0; pixel_number < PIXELS_PER_IMAGE; pixel_number = pixel_number + 1) begin
                send_pixel(image_number, pixel_number);
            end

            wait_cycles = 0;
            while ((done !== 1'b1) && (wait_cycles < IMAGE_TIMEOUT)) begin
                @(posedge clk);
                #1;
                wait_cycles = wait_cycles + 1;
            end

            if (done !== 1'b1) begin
                $display("FATAL: TIMEOUT on image %0d after %0d cycles (state=%0d)",
                         image_number, wait_cycles, dut.state);
                $finish;
            end

            images_checked = images_checked + 1;
            if (class_out === expected_class_mem[image_number][3:0]) begin
                correct_predictions = correct_predictions + 1;
            end else begin
                prediction_errors = prediction_errors + 1;
                $display("IMAGE %0d FAIL | Expected=%0d | Actual=%0d",
                         image_number, expected_class_mem[image_number], class_out);
            end

            // Wait for top-level FSM to return to IDLE
            @(posedge clk);
            #1;
            if (dut.state !== 3'd0) begin
                $display("ERROR: Top-level did not return to IDLE. State=%0d", dut.state);
                errors = errors + 1;
                $finish;
            end

            if (((image_number + 1) % 60) == 0) begin
                $display("PROGRESS: %0d / %0d images passed (cycles/img ~ %0d)",
                         image_number + 1, IMAGE_COUNT, wait_cycles);
            end
        end

        // Summary
        $display("");
        $display("================================================");
        $display("           FULL CNN REGRESSION SUMMARY");
        $display("================================================");
        $display("Accepted pixels       : %0d / %0d", accepted_pixels, TOTAL_PIXELS);
        $display("Convolution outputs   : %0d / %0d", conv_outputs, TOTAL_CONV_OUTPUTS);
        $display("ReLU outputs          : %0d / %0d", relu_outputs, TOTAL_CONV_OUTPUTS);
        $display("MaxPool outputs       : %0d / %0d", pool_outputs, TOTAL_POOL_OUTPUTS);
        $display("Fully Connected scores: %0d / %0d", fc_scores, TOTAL_FC_SCORES);
        $display("Images checked        : %0d / %0d", images_checked, IMAGE_COUNT);
        $display("Correct predictions   : %0d", correct_predictions);
        $display("Prediction errors     : %0d", prediction_errors);

        report_fsm_coverage();

        $display("");
        $display("MAC RESOURCE OWNERSHIP");
        $display("Conv MAC operations   : %0d / %0d", conv_mac_ops, IMAGE_COUNT * 648);
        $display("FC MAC operations     : %0d / %0d", fc_mac_ops, IMAGE_COUNT * 180);
        $display("MAC overlap errors    : %0d", mac_overlap_errors);
        $display("MAC ownership errors  : %0d", mac_owner_errors);
        $display("Conv-to-FC handoffs   : %0d / %0d", mac_to_fc_switches, IMAGE_COUNT);

        if (conv_mac_ops       != IMAGE_COUNT * 648) errors = errors + 1;
        if (fc_mac_ops         != IMAGE_COUNT * 180) errors = errors + 1;
        if (mac_overlap_errors != 0)                 errors = errors + 1;
        if (mac_owner_errors   != 0)                 errors = errors + 1;
        if (mac_to_fc_switches != IMAGE_COUNT)       errors = errors + 1;
        if (accepted_pixels    != TOTAL_PIXELS)      errors = errors + 1;
        if (conv_outputs       != TOTAL_CONV_OUTPUTS) errors = errors + 1;
        if (relu_outputs       != TOTAL_CONV_OUTPUTS) errors = errors + 1;
        if (pool_outputs       != TOTAL_POOL_OUTPUTS) errors = errors + 1;
        if (fc_scores          != TOTAL_FC_SCORES)   errors = errors + 1;
        if (images_checked     != IMAGE_COUNT)       errors = errors + 1;
        if (prediction_errors  != 0)                 errors = errors + 1;

        $display("");
        $display("Total verification errors: %0d", errors);
        if (errors == 0) begin
            $display("========================================");
            $display(" FULL CNN END-TO-END REGRESSION: PASS");
            $display(" GOLDEN MODEL COMPARISON: PASS");
            $display("========================================");
        end else begin
            $display("========================================");
            $display(" FULL CNN END-TO-END REGRESSION: FAIL");
            $display("========================================");
        end

        $finish;
    end

    // Global watchdog (500 ms)
    initial begin
        #500000000;
        $display("FATAL: GLOBAL SIMULATION WATCHDOG");
        $finish;
    end

    `include "tb/fsm_coverage_monitor.vh"

endmodule

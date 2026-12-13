
`timescale 1ns/1ps

// ============================================================
// Testbench : tb_convolution_regression
// Stage     : 3.3.3
//
// Purpose:
// - Test seluruh 360 gambar dari Python Integer Golden Model.
// - Memeriksa 72 raw Conv accumulator setiap gambar.
// - Memeriksa urutan output index 0..71.
// - Membandingkan seluruh hasil dengan expected_conv_acc.mem.
// - Menggunakan watchdog untuk mendeteksi timeout.
//
// Total expected comparisons:
// 360 images x 72 outputs = 25,920 outputs.
// ============================================================

module tb_convolution_regression;

    // ========================================================
    // 1. TESTBENCH SIGNALS
    // ========================================================

    logic clk;
    logic rst_n;
    logic start;

    // Input pixel interface.
    logic [5:0] pixel_addr;
    logic signed [7:0] pixel_data;

    // Convolution weight interface.
    logic [4:0] conv_w_addr;
    logic signed [7:0] conv_w_data;

    logic [1:0] conv_b_addr;
    logic signed [31:0] conv_b_data;

    // Shared MAC interface.
    logic mac_en;
    logic mac_acc_load;

    logic signed [31:0] mac_acc_load_data;
    logic signed [7:0] mac_operand_a;
    logic signed [7:0] mac_operand_b;
    logic signed [31:0] mac_acc_out;

    // Convolution output interface.
    logic out_valid;
    logic out_ready;
    logic [6:0] out_index;

    logic signed [31:0] out_data;
    logic done;


    // ========================================================
    // 2. TEST VECTOR MEMORY
    // ========================================================

    // 360 images x 64 pixels.
    logic signed [7:0] input_images_mem [0:23039];

    // 360 images x 72 raw Conv outputs.
    logic signed [31:0] expected_conv_acc_mem [0:25919];

    // Buffer for one active 8x8 image.
    logic signed [7:0] sample_pixels [0:63];


    // ========================================================
    // 3. GLOBAL COUNTERS
    // ========================================================

    integer sample_index;
    integer total_outputs;
    integer total_errors;

    integer bp_cycle_count;
    integer bp_stall_cycles;
    integer bp_stability_errors;

    reg bp_stall_active;
    reg signed [31:0] bp_held_data;
    reg [6:0] bp_held_index;


    // ========================================================
    // 4. MODULE INSTANTIATION
    // ========================================================

    // Weight ROM:
    // Loads the four quantized weight/bias memory files.

    weight_rom u_rom (

        .conv_w_addr (conv_w_addr),
        .conv_w_data (conv_w_data),

        .conv_b_addr (conv_b_addr),
        .conv_b_data (conv_b_data),

        .fc_w_addr (8'd0),
        .fc_w_data (),

        .fc_b_addr (4'd0),
        .fc_b_data ()

    );


    // Shared MAC:
    // One MAC instance is used by the Convolution Engine.

    mac_unit u_mac (

        .clk (clk),
        .rst_n (rst_n),

        .acc_clear (1'b0),

        .acc_load (mac_acc_load),
        .acc_load_data (mac_acc_load_data),

        .mac_en (mac_en),

        .operand_a (mac_operand_a),
        .operand_b (mac_operand_b),

        .acc_out (mac_acc_out)

    );


    // Convolution Engine.

    convolution dut (

        .clk (clk),
        .rst_n (rst_n),
        .start (start),

        .pixel_addr (pixel_addr),
        .pixel_data (pixel_data),

        .conv_w_addr (conv_w_addr),
        .conv_w_data (conv_w_data),

        .conv_b_addr (conv_b_addr),
        .conv_b_data (conv_b_data),

        .mac_en (mac_en),
        .mac_acc_load (mac_acc_load),
        .mac_acc_load_data (mac_acc_load_data),

        .mac_operand_a (mac_operand_a),
        .mac_operand_b (mac_operand_b),
        .mac_acc_out (mac_acc_out),

        .out_valid (out_valid),
        .out_ready (out_ready),

        .out_index (out_index),
        .out_data (out_data),

        .done (done)

    );


    // ========================================================
    // 5. INPUT PIXEL MEMORY CONNECTION
    // ========================================================

    // Asynchronous read:
    // The Convolution Engine provides an address.
    // The corresponding INT8 pixel is returned immediately.

    assign pixel_data = sample_pixels[pixel_addr];


    // ========================================================
    // 6. CLOCK GENERATOR
    // ========================================================

    // Clock period = 10 ns.
    // Simulation clock frequency = 100 MHz.

    always #5 clk = ~clk;


    // ========================================================
    // 7. TASK: RUN ONE COMPLETE IMAGE
    // ========================================================

    // Deterministic output backpressure
    always @(negedge clk) begin
        if (!rst_n)
            out_ready = 1'b1;
        else
            out_ready = ((bp_cycle_count % 17) < 5);
    end

    // Output stability monitor
    always @(posedge clk) begin
        if (!rst_n) begin
            bp_cycle_count = 0;
            bp_stall_cycles = 0;
            bp_stability_errors = 0;
            bp_stall_active = 0;
            bp_held_data = 0;
            bp_held_index = 0;
        end
        else begin
            bp_cycle_count = bp_cycle_count + 1;

            if (bp_stall_active) begin
                if (out_valid !== 1'b1 ||
                    out_data !== bp_held_data ||
                    out_index !== bp_held_index) begin
                    bp_stability_errors = bp_stability_errors + 1;
                    $display("CONV STABILITY ERROR cycle=%0d", bp_cycle_count);
                end
            end

            if (out_valid && !out_ready) begin
                bp_held_data = out_data;
                bp_held_index = out_index;
                bp_stall_active = 1'b1;
                bp_stall_cycles = bp_stall_cycles + 1;
            end
            else begin
                bp_stall_active = 1'b0;
            end
        end
    end
    task automatic run_one_sample (
        input integer current_sample
    );

        integer i;
        integer outputs_received;
        integer cycle_count;
        integer expected_addr;

        begin

            // ------------------------------------------------
            // Load 64 pixels of the selected image.
            //
            // Image address:
            // sample_index * 64 + pixel_index
            // ------------------------------------------------

            for (i = 0; i < 64; i = i + 1) begin

                sample_pixels[i] =
                    input_images_mem[current_sample * 64 + i];

            end


            // ------------------------------------------------
            // Start one Convolution operation.
            //
            // Wait for a falling edge so input signals
            // are stable before the next rising edge.
            // ------------------------------------------------

            @(negedge clk);
            start = 1'b1;

            @(negedge clk);
            start = 1'b0;


            // ------------------------------------------------
            // Initialize local counters.
            // ------------------------------------------------

            outputs_received = 0;
            cycle_count = 0;


            // ------------------------------------------------
            // Wait until the Convolution Engine asserts done.
            // ------------------------------------------------

            while (done !== 1'b1) begin

                // Sample valid-ready handshake at rising edge.
                @(posedge clk);
                cycle_count = cycle_count + 1;

                if (
                    out_valid === 1'b1 &&
                    out_ready === 1'b1
                ) begin

                    // Reject unexpected extra output words.
                    if (outputs_received >= 72) begin

                        total_errors = total_errors + 1;

                        $display(
                            "ERROR: Too many outputs, sample=%0d",
                            current_sample
                        );

                    end

                    else begin

                        // ------------------------------------
                        // Check output index sequence.
                        //
                        // Expected:
                        // 0, 1, 2, ... 71
                        // ------------------------------------

                        if (out_index !== outputs_received[6:0]) begin

                            if (total_errors < 20) begin

                                $display(
                                    "ERROR INDEX: sample=%0d expected=%0d actual=%0d",
                                    current_sample,
                                    outputs_received,
                                    out_index
                                );

                            end

                            total_errors = total_errors + 1;

                        end


                        // ------------------------------------
                        // Calculate expected memory address.
                        //
                        // One image contains 72 Conv outputs.
                        // ------------------------------------

                        expected_addr =
                            current_sample * 72 + outputs_received;


                        // ------------------------------------
                        // Compare signed INT32 result
                        // with Python golden model.
                        // ------------------------------------

                        if (
                            out_data !==
                            expected_conv_acc_mem[expected_addr]
                        ) begin

                            if (total_errors < 20) begin

                                $display(
                                    "ERROR DATA: sample=%0d output=%0d expected=%0d actual=%0d",
                                    current_sample,
                                    outputs_received,
                                    expected_conv_acc_mem[expected_addr],
                                    out_data
                                );

                            end

                            total_errors = total_errors + 1;

                        end


                        // Count one checked output.
                        outputs_received = outputs_received + 1;

                        total_outputs = total_outputs + 1;

                    end

                end


                // --------------------------------------------
                // Watchdog:
                // A single image should finish within 1200
                // clock cycles in this architecture.
                // --------------------------------------------

                if (cycle_count > 3000) begin

                    $fatal(
                        1,
                        "TIMEOUT: sample=%0d did not complete",
                        current_sample
                    );

                end

            end


            // ------------------------------------------------
            // Check that exactly 72 outputs were received.
            // ------------------------------------------------

            if (outputs_received != 72) begin

                $display(
                    "ERROR COUNT: sample=%0d expected=72 actual=%0d",
                    current_sample,
                    outputs_received
                );

                total_errors = total_errors + 1;

            end

        end

    endtask


    // ========================================================
    // 8. MAIN REGRESSION SEQUENCE
    // ========================================================

    initial begin

        // ----------------------------------------------------
        // Initialize signals.
        // ----------------------------------------------------

        clk = 1'b0;

        rst_n = 1'b0;
        start = 1'b0;

        out_ready = 1'b1;

        total_outputs = 0;
        total_errors = 0;
        bp_cycle_count = 0;
        bp_stall_cycles = 0;
        bp_stability_errors = 0;
        bp_stall_active = 0;

        for (integer j = 0; j < 64; j = j + 1) begin
            sample_pixels[j] = 8'sd0;
        end


        // ----------------------------------------------------
        // Load all Python test vectors.
        // ----------------------------------------------------

        $readmemh(
            "testbench/test_vectors/input_images.mem",
            input_images_mem
        );

        $readmemh(
            "testbench/test_vectors/expected_conv_acc.mem",
            expected_conv_acc_mem
        );


        // ----------------------------------------------------
        // Apply reset.
        // ----------------------------------------------------

        #20;

        @(negedge clk);

        rst_n = 1'b1;


        // ----------------------------------------------------
        // Run all 360 test images.
        // ----------------------------------------------------

        $display("");
        $display("================================================");
        $display("Stage 3.3.3 ??? Full Convolution Regression");
        $display("================================================");

        for (
            sample_index = 0;
            sample_index < 360;
            sample_index = sample_index + 1
        ) begin

            run_one_sample(sample_index);


            // Display progress every 60 images.

            if ((sample_index + 1) % 60 == 0) begin

                $display(
                    "Progress: %0d / 360 images | outputs checked: %0d",
                    sample_index + 1,
                    total_outputs
                );

            end

        end


        // ====================================================
        // 9. FINAL REGRESSION SUMMARY
        // ====================================================

        $display("");
        $display("================================================");
        $display("FULL CONVOLUTION REGRESSION SUMMARY");
        $display("================================================");

        $display("Images processed : %0d / 360", sample_index);
        $display("Outputs checked  : %0d / 25920", total_outputs);
        $display("Backpressure stall cycles: %0d", bp_stall_cycles);
        $display("Stability errors          : %0d", bp_stability_errors);

        if (bp_stall_cycles == 0)
            total_errors = total_errors + 1;

        if (bp_stability_errors != 0)
            total_errors = total_errors + bp_stability_errors;

        $display("Total errors     : %0d", total_errors);

        if (
            sample_index == 360 &&
            total_outputs == 25920 &&
            total_errors == 0
        ) begin

            $display("");
            $display("FULL CONVOLUTION REGRESSION: PASS");
            $display("All 360 images matched Python Golden Model.");

            $finish;

        end

        else begin

            $fatal(
                1,
                "FULL CONVOLUTION REGRESSION: FAIL"
            );

        end

    end

endmodule





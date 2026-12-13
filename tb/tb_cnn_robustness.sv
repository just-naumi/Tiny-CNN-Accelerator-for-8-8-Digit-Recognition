`timescale 1ns/1ps

module tb_cnn_robustness;

    // ============================================================
    // 1. KONFIGURASI TEST
    // ============================================================

    localparam integer IMAGE_COUNT       = 360;
    localparam integer PIXELS_PER_IMAGE  = 64;
    localparam integer TOTAL_PIXELS      = IMAGE_COUNT * PIXELS_PER_IMAGE;
    localparam integer TIMEOUT_CYCLES    = 10000;

    // ============================================================
    // 2. SIGNAL TESTBENCH
    // ============================================================

    logic clk;
    logic rst_n;

    logic start;

    logic pixel_valid;
    wire pixel_ready;

    logic signed [7:0] pixel_data;
    logic [5:0] pixel_index;

    wire done;
    wire [3:0] class_out;

    // ============================================================
    // 3. GOLDEN MODEL MEMORY
    // ============================================================

    logic [7:0] input_mem [0:TOTAL_PIXELS-1];
    logic [7:0] expected_class_mem [0:IMAGE_COUNT-1];

    // ============================================================
    // 4. COUNTER DAN VARIABLE
    // ============================================================

    integer i;
    integer cycles;
    integer errors;

    integer accepted_pixels;
    integer final_prediction;

    // ============================================================
    // 5. DUT
    // ============================================================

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

    // ============================================================
    // 6. CLOCK GENERATOR
    //
    // Periode 100 ns = 10 MHz
    // ============================================================

    initial begin
        clk = 1'b0;
        forever #50 clk = ~clk;
    end

    // ============================================================
    // 7. TASK: RESET DUT
    //
    // Reset aktif LOW.
    // ============================================================

    task reset_dut;
        begin
            $display("");
            $display("[RESET] Asserting reset...");

            // Hentikan transaksi input.
            @(negedge clk);

            start       = 1'b0;
            pixel_valid = 1'b0;
            pixel_data  = 8'sd0;
            pixel_index = 6'd0;

            // Assert asynchronous reset.
            rst_n = 1'b0;

            // Beri waktu beberapa clock untuk reset.
            repeat (3) @(posedge clk);

            #1;

            // Pastikan top-level kembali IDLE.
            if (dut.state !== 3'd0) begin
                $fatal(
                    1,
                    "[RESET FAIL] Top FSM state=%0d, expected IDLE",
                    dut.state
                );
            end

            // Pastikan counter input kembali nol.
            if (dut.pixel_count !== 7'd0) begin
                $fatal(
                    1,
                    "[RESET FAIL] pixel_count=%0d, expected 0",
                    dut.pixel_count
                );
            end

            // Release reset pada falling edge.
            @(negedge clk);
            rst_n = 1'b1;

            repeat (2) @(posedge clk);

            $display("[RESET PASS] Top FSM returned to IDLE.");
        end
    endtask

    // ============================================================
    // 8. TASK: START INFERENCE
    // ============================================================

    task start_inference;
        begin
            @(negedge clk);
            start = 1'b1;

            // Top-level menerima start pada rising edge.
            @(posedge clk);

            @(negedge clk);
            start = 1'b0;

            // Pastikan top-level masuk LOAD_IMAGE.
            #1;

            if (dut.state !== 3'd1) begin
                $fatal(
                    1,
                    "[START FAIL] Expected LOAD_IMAGE, state=%0d",
                    dut.state
                );
            end
        end
    endtask

    // ============================================================
    // 9. TASK: KIRIM SATU PIXEL
    //
    // Data dan index dipertahankan sampai handshake.
    // ============================================================

    task send_pixel;
        input integer pixel_number;

        integer accepted;
        integer address;

        begin
            accepted = 0;
            address = pixel_number;

            @(negedge clk);

            pixel_index = pixel_number[5:0];
            pixel_data  = input_mem[address];
            pixel_valid = 1'b1;

            while (accepted == 0) begin
                @(posedge clk);

                if (pixel_ready === 1'b1) begin
                    accepted = 1;
                    accepted_pixels = accepted_pixels + 1;
                end
                else begin
                    @(negedge clk);
                end
            end

            @(negedge clk);
            pixel_valid = 1'b0;
        end
    endtask

    // ============================================================
    // 10. TASK: KIRIM SELURUH 64 PIXEL IMAGE 0
    // ============================================================

    task send_complete_image;
        integer p;
        begin
            for (p = 0; p < PIXELS_PER_IMAGE; p = p + 1) begin
                send_pixel(p);
            end

            $display("[INPUT] All 64 pixels accepted.");
        end
    endtask

    // ============================================================
    // 11. TASK: TUNGGU DUT SELESAI
    // ============================================================

    task wait_for_done;
        integer timeout_count;

        begin
            timeout_count = 0;

            while ((done !== 1'b1) &&
                   (timeout_count < TIMEOUT_CYCLES)) begin

                @(posedge clk);
                #1;

                timeout_count = timeout_count + 1;
            end

            if (done !== 1'b1) begin
                $fatal(
                    1,
                    "[INFERENCE FAIL] Timeout. Top state=%0d",
                    dut.state
                );
            end
        end
    endtask

    // ============================================================
    // 12. MAIN TEST
    // ============================================================

    initial begin

        // --------------------------------------------------------
        // INITIALIZATION
        // --------------------------------------------------------

        rst_n = 1'b0;

        start       = 1'b0;
        pixel_valid = 1'b0;
        pixel_data  = 8'sd0;
        pixel_index = 6'd0;

        errors = 0;
        accepted_pixels = 0;
        final_prediction = -1;

        $display("");
        $display("==================================================");
        $display("       CNN PROTOCOL ROBUSTNESS TEST");
        $display("==================================================");

        // --------------------------------------------------------
        // LOAD GOLDEN VECTORS
        // --------------------------------------------------------

        $display("");
        $display("[SETUP] Loading golden vectors...");

        $readmemh(
            "tb/test_vectors/input_images.mem",
            input_mem
        );

        $readmemh(
            "tb/test_vectors/expected_classes.mem",
            expected_class_mem
        );

        $display(
            "[SETUP] Image 0 expected class = %0d",
            expected_class_mem[0]
        );

        // --------------------------------------------------------
        // RELEASE INITIAL RESET
        // --------------------------------------------------------

        repeat (5) @(posedge clk);

        @(negedge clk);
        rst_n = 1'b1;

        repeat (2) @(posedge clk);

        // ========================================================
        // TEST 1: RESET DURING PIXEL LOADING
        // ========================================================

        $display("");
        $display("==================================================");
        $display("TEST 1: RESET DURING PIXEL LOADING");
        $display("==================================================");

        start_inference();

        // Kirim 8 pixel pertama.
        for (i = 0; i < 8; i = i + 1) begin
            send_pixel(i);
        end

        if (dut.pixel_count !== 7'd8) begin
            $fatal(
                1,
                "[TEST 1 FAIL] Expected pixel_count=8, actual=%0d",
                dut.pixel_count
            );
        end

        $display("[TEST 1] Reset while receiving pixel 9.");

        reset_dut();

        if (dut.pixel_count !== 7'd0) begin
            $fatal(1, "[TEST 1 FAIL] Pixel counter did not reset.");
        end

        $display("[TEST 1 PASS] Reset during pixel loading.");

        // ========================================================
        // TEST 2: WRONG PIXEL INDEX MUST BE REJECTED
        // ========================================================

        $display("");
        $display("==================================================");
        $display("TEST 2: WRONG PIXEL INDEX");
        $display("==================================================");

        start_inference();

        // Pixel pertama seharusnya memiliki index 0.
        // Kita sengaja mengirim index 1.
        @(negedge clk);

        pixel_valid = 1'b1;
        pixel_index = 6'd1;
        pixel_data  = input_mem[1];

        @(posedge clk);
        #1;

        if (pixel_ready !== 1'b0) begin
            $fatal(
                1,
                "[TEST 2 FAIL] Wrong pixel index was accepted."
            );
        end

        if (dut.pixel_count !== 7'd0) begin
            $fatal(
                1,
                "[TEST 2 FAIL] pixel_count changed after invalid index."
            );
        end

        $display("[TEST 2 PASS] Wrong index 1 rejected.");

        // Hentikan transaksi yang salah.
        @(negedge clk);
        pixel_valid = 1'b0;

        // Kirim image lengkap dengan index yang benar.
        send_complete_image();

        // ========================================================
        // TEST 3: RESET DURING CONVOLUTION
        // ========================================================

        $display("");
        $display("==================================================");
        $display("TEST 3: RESET DURING CONVOLUTION");
        $display("==================================================");

        cycles = 0;

        // Tunggu sampai pipeline berjalan dan MAC masih
        // dimiliki oleh Convolution.
        while (!(
            dut.state == 3'd3 &&
            dut.fc_mac_select == 1'b0
        ) && cycles < TIMEOUT_CYCLES) begin

            @(posedge clk);
            #1;

            cycles = cycles + 1;
        end

        if (cycles >= TIMEOUT_CYCLES) begin
            $fatal(
                1,
                "[TEST 3 FAIL] Convolution phase not detected."
            );
        end

        // Beri beberapa siklus agar Conv benar-benar berjalan.
        repeat (10) @(posedge clk);

        if (dut.conv_done !== 1'b0) begin
            $fatal(
                1,
                "[TEST 3 FAIL] Convolution already completed."
            );
        end

        $display(
            "[TEST 3] Reset during Conv. Top state=%0d",
            dut.state
        );

        reset_dut();

        $display("[TEST 3 PASS] Reset during Convolution.");

        // ========================================================
        // TEST 4: RESET DURING FULLY CONNECTED MAC EXECUTION
        // ========================================================

        $display("");
        $display("==================================================");
        $display("TEST 4: RESET DURING FC MAC EXECUTION");
        $display("==================================================");

        // Mulai inference baru setelah reset sebelumnya.
        start_inference();
        send_complete_image();

        cycles = 0;

        // Tunggu sampai:
        // 1. Top-level memilih FC sebagai pemilik shared MAC.
        // 2. FC FSM berada pada STATE_MAC_EXEC (3).
        while (!(
            dut.fc_mac_select == 1'b1 &&
            dut.u_fully_connected.state == 3'd3
        ) && cycles < TIMEOUT_CYCLES) begin

            @(posedge clk);
            #1;

            cycles = cycles + 1;
        end

        if (cycles >= TIMEOUT_CYCLES) begin
            $fatal(
                1,
                "[TEST 4 FAIL] FC MAC_EXEC phase not detected."
            );
        end

        $display(
            "[TEST 4] FC MAC_EXEC detected. FC state=%0d",
            dut.u_fully_connected.state
        );

        reset_dut();

        // Pastikan FC FSM ikut kembali ke IDLE.
        if (dut.u_fully_connected.state !== 3'd0) begin
            $fatal(
                1,
                "[TEST 4 FAIL] FC FSM did not return to IDLE."
            );
        end

        $display("[TEST 4 PASS] Reset during FC MAC execution.");

        // ========================================================
        // TEST 5: INFERENCE RECOVERY AFTER MULTIPLE RESETS
        // ========================================================

        $display("");
        $display("==================================================");
        $display("TEST 5: INFERENCE AFTER RESET RECOVERY");
        $display("==================================================");

        start_inference();
        send_complete_image();

        wait_for_done();

        final_prediction = class_out;

        $display("");
        $display("Expected class : %0d", expected_class_mem[0]);
        $display("Actual class   : %0d", final_prediction);

        if (class_out !== expected_class_mem[0][3:0]) begin
            $fatal(
                1,
                "[TEST 5 FAIL] Prediction mismatch after reset recovery."
            );
        end

        $display("[TEST 5 PASS] Inference recovered successfully.");

        // --------------------------------------------------------
        // FINAL SUMMARY
        // --------------------------------------------------------

        $display("");
        $display("==================================================");
        $display("       ROBUSTNESS TEST SUMMARY");
        $display("==================================================");

        $display("Test 1: Reset during pixel loading       PASS");
        $display("Test 2: Wrong pixel index rejection      PASS");
        $display("Test 3: Reset during Convolution         PASS");
        $display("Test 4: Reset during FC MAC execution    PASS");
        $display("Test 5: Inference after reset recovery   PASS");

        $display("");
        $display("Final prediction : %0d", final_prediction);
        $display("Expected class   : %0d", expected_class_mem[0]);

        $display("");
        $display("CNN PROTOCOL ROBUSTNESS: PASS");
        $display("RESET RECOVERY: PASS");
        $display("==================================================");

        $finish;
    end

    // ============================================================
    // 13. GLOBAL WATCHDOG
    // ============================================================

    initial begin
        #500000000;

        $fatal(
            1,
            "[FATAL] Global robustness test watchdog timeout."
        );
    end

endmodule
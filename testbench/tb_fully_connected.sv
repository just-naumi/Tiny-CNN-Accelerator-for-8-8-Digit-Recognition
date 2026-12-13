
`timescale 1ns/1ps

// ============================================================
// Module : tb_fully_connected
// Stage  : 3.5.2
//
// Purpose:
// 1. Test Fully Connected RTL.
// 2. Connect FC with Weight ROM.
// 3. Connect FC with shared MAC.
// 4. Feed 18 features from expected_pool.mem.
// 5. Compare 10 scores with expected_fc_scores.mem.
// 6. Test all 360 images.
//
// Expected:
// - 360 images
// - 18 input features per image
// - 10 output scores per image
// - 3600 score comparisons
// ============================================================

module tb_fully_connected;

    // --------------------------------------------------------
    // 1. TEST PARAMETERS
    // --------------------------------------------------------

    localparam integer IMAGE_COUNT   = 360;
    localparam integer FEATURE_COUNT = 18;
    localparam integer CLASS_COUNT   = 10;

    localparam integer TOTAL_FEATURES =
        IMAGE_COUNT * FEATURE_COUNT;

    localparam integer TOTAL_SCORES =
        IMAGE_COUNT * CLASS_COUNT;


    // --------------------------------------------------------
    // 2. CLOCK AND RESET
    // --------------------------------------------------------

    reg clk;
    reg rst_n;


    // --------------------------------------------------------
    // 3. FC CONTROL
    // --------------------------------------------------------

    reg start;
    wire done;


    // --------------------------------------------------------
    // 4. FC INPUT INTERFACE
    // --------------------------------------------------------

    reg in_valid;
    wire in_ready;

    reg signed [7:0] in_data;
    reg [4:0] in_index;


    // --------------------------------------------------------
    // 5. FC OUTPUT INTERFACE
    // --------------------------------------------------------

    wire score_valid;
    reg score_ready;

    wire signed [31:0] score_data;
    wire [3:0] score_index;


    // --------------------------------------------------------
    // 6. FC WEIGHT ROM INTERFACE
    // --------------------------------------------------------

    wire [7:0] fc_w_addr;
    wire signed [7:0] fc_w_data;

    wire [3:0] fc_b_addr;
    wire signed [31:0] fc_b_data;


    // --------------------------------------------------------
    // 7. SHARED MAC INTERFACE
    // --------------------------------------------------------

    wire signed [7:0] mac_operand_a;
    wire signed [7:0] mac_operand_b;

    wire mac_acc_load;
    wire mac_en;

    wire signed [31:0] mac_acc_in;
    wire signed [31:0] mac_acc_out;


    // --------------------------------------------------------
    // 8. GOLDEN MODEL MEMORY
    // --------------------------------------------------------

    // 6480 signed INT8 features.
    reg signed [7:0] pool_mem [0:6479];

    // 3600 signed INT32 expected scores.
    reg signed [31:0] expected_score_mem [0:3599];


    // --------------------------------------------------------
    // 9. TEST COUNTERS
    // --------------------------------------------------------

    integer image_idx;
    integer feature_idx;

    integer score_seen;
    integer total_errors;
    integer index_errors;
    integer value_errors;

    integer cycle_count;
    integer stall_cycles;
    integer stability_errors;

    reg stall_active;
    reg signed [31:0] held_score;
    reg [3:0] held_score_index;


    // --------------------------------------------------------
    // 10. CLOCK GENERATOR
    // --------------------------------------------------------

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end


    // --------------------------------------------------------
    // --------------------------------------------------------
    // 10A. DETERMINISTIC OUTPUT BACKPRESSURE
    // --------------------------------------------------------

    always @(negedge clk) begin
        if (!rst_n)
            score_ready = 1'b1;
        else
            score_ready = ((cycle_count % 13) < 4);
    end

    // --------------------------------------------------------
    // 10B. OUTPUT STABILITY MONITOR
    // --------------------------------------------------------

    always @(posedge clk) begin
        if (!rst_n) begin
            cycle_count = 0;
            stall_cycles = 0;
            stability_errors = 0;
            stall_active = 0;
            held_score = 0;
            held_score_index = 0;
        end
        else begin
            cycle_count = cycle_count + 1;

            if (stall_active) begin
                if (score_valid !== 1'b1 ||
                    score_data !== held_score ||
                    score_index !== held_score_index) begin

                    stability_errors = stability_errors + 1;

                    $display(
                        "BACKPRESSURE STABILITY ERROR at cycle %0d",
                        cycle_count
                    );
                end
            end

            if (score_valid && !score_ready) begin
                held_score = score_data;
                held_score_index = score_index;
                stall_active = 1;
                stall_cycles = stall_cycles + 1;
            end
            else begin
                stall_active = 0;
            end
        end
    end
    // 11. FULLY CONNECTED MODULE
    // --------------------------------------------------------

    fully_connected dut (

        .clk(clk),
        .rst_n(rst_n),

        .start(start),
        .done(done),

        .in_valid(in_valid),
        .in_ready(in_ready),

        .in_data(in_data),
        .in_index(in_index),

        .score_valid(score_valid),
        .score_ready(score_ready),

        .score_data(score_data),
        .score_index(score_index),

        .fc_w_addr(fc_w_addr),
        .fc_w_data(fc_w_data),

        .fc_b_addr(fc_b_addr),
        .fc_b_data(fc_b_data),

        .mac_operand_a(mac_operand_a),
        .mac_operand_b(mac_operand_b),

        .mac_acc_load(mac_acc_load),
        .mac_en(mac_en),

        .mac_acc_in(mac_acc_in),
        .mac_acc_out(mac_acc_out)

    );


    // --------------------------------------------------------
    // 12. WEIGHT ROM
    // --------------------------------------------------------

    weight_rom u_weight_rom (

        // Conv ports are unused in this testbench.
        .conv_w_addr(5'd0),
        .conv_w_data(),

        .conv_b_addr(2'd0),
        .conv_b_data(),

        // FC ports.
        .fc_w_addr(fc_w_addr),
        .fc_w_data(fc_w_data),

        .fc_b_addr(fc_b_addr),
        .fc_b_data(fc_b_data)

    );


    // --------------------------------------------------------
    // 13. SHARED MAC UNIT
    // --------------------------------------------------------

    mac_unit u_mac (

        .clk(clk),
        .rst_n(rst_n),

        .acc_clear(1'b0),

        .acc_load(mac_acc_load),
        .acc_load_data(mac_acc_in),

        .mac_en(mac_en),

        .operand_a(mac_operand_a),
        .operand_b(mac_operand_b),

        .acc_out(mac_acc_out)

    );


    // --------------------------------------------------------
    // 14. TASK: SEND ONE FEATURE
    // --------------------------------------------------------

    task send_feature;

        input integer image_number;
        input integer feature_number;

        integer memory_address;

        begin

            memory_address =
                image_number * FEATURE_COUNT +
                feature_number;

            // Set input signals on falling clock edge.
            @(negedge clk);

            in_index = feature_number;
            in_data  = pool_mem[memory_address];
            in_valid = 1'b1;

            // Wait until FC is ready to accept this feature.
            #1;

            while (in_ready !== 1'b1) begin
                @(negedge clk);
                #1;
            end

            // Feature is accepted on the next rising edge.
            @(posedge clk);

            // Deassert valid after the handshake.
            @(negedge clk);

            in_valid = 1'b0;

        end

    endtask


    // --------------------------------------------------------
    // 15. SCORE OUTPUT MONITOR
    // --------------------------------------------------------

    always @(posedge clk) begin

        if (rst_n && score_valid && score_ready) begin

            // Check that output does not exceed expected count.
            if (score_seen < TOTAL_SCORES) begin

                // Check class index ordering.
                if (score_index !== (score_seen % CLASS_COUNT)) begin

                    if (index_errors < 20) begin

                        $display(
                            "INDEX ERROR: score=%0d expected_class=%0d actual_class=%0d",
                            score_seen,
                            score_seen % CLASS_COUNT,
                            score_index
                        );

                    end

                    index_errors = index_errors + 1;
                    total_errors = total_errors + 1;

                end

                // Compare RTL score with Python golden score.
                if (score_data !== expected_score_mem[score_seen]) begin

                    if (value_errors < 20) begin

                        $display(
                            "VALUE ERROR: score=%0d expected=%0d actual=%0d",
                            score_seen,
                            $signed(expected_score_mem[score_seen]),
                            $signed(score_data)
                        );

                    end

                    value_errors = value_errors + 1;
                    total_errors = total_errors + 1;

                end

            end else begin

                $display(
                    "ERROR: Unexpected additional score at index %0d",
                    score_seen
                );

                total_errors = total_errors + 1;

            end

            score_seen = score_seen + 1;

        end

    end


    // --------------------------------------------------------
    // 16. MAIN TEST SEQUENCE
    // --------------------------------------------------------

    initial begin

        // Initialize signals.
        rst_n = 1'b0;

        start = 1'b0;

        in_valid = 1'b0;
        in_data  = 8'sd0;
        in_index = 5'd0;

        // Always accept FC scores.
        score_ready = 1'b1;

        // Initialize counters.
        score_seen = 0;
        total_errors = 0;
        index_errors = 0;
        value_errors = 0;
        cycle_count = 0;
        stall_cycles = 0;
        stability_errors = 0;
        stall_active = 0;


        // ----------------------------------------------------
        // LOAD GOLDEN MODEL FILES
        // ----------------------------------------------------

        $display("==============================================");
        $display("FULLY CONNECTED REGRESSION TEST");
        $display("==============================================");

        $display("Loading golden model memories...");

        $readmemh(
            "testbench/test_vectors/expected_pool.mem",
            pool_mem
        );

        $readmemh(
            "testbench/test_vectors/expected_fc_scores.mem",
            expected_score_mem
        );

        $display("Pool input words    : %0d", TOTAL_FEATURES);
        $display("Expected score words: %0d", TOTAL_SCORES);


        // ----------------------------------------------------
        // RESET SEQUENCE
        // ----------------------------------------------------

        repeat (5) @(posedge clk);

        @(negedge clk);

        rst_n = 1'b1;

        $display("");
        $display("Reset released.");
        $display("Starting FC regression...");
        $display("");


        // ----------------------------------------------------
        // PROCESS ALL 360 IMAGES
        // ----------------------------------------------------

        for (image_idx = 0;
             image_idx < IMAGE_COUNT;
             image_idx = image_idx + 1) begin


            // -----------------------------------------------
            // START ONE IMAGE
            // -----------------------------------------------

            @(negedge clk);

            start = 1'b1;

            @(negedge clk);

            start = 1'b0;


            // -----------------------------------------------
            // SEND 18 FEATURES
            // -----------------------------------------------

            for (feature_idx = 0;
                 feature_idx < FEATURE_COUNT;
                 feature_idx = feature_idx + 1) begin

                send_feature(image_idx, feature_idx);

            end


            // -----------------------------------------------
            // WAIT UNTIL ALL 10 SCORES ARE TRANSMITTED
            // -----------------------------------------------

            wait(done === 1'b1);

            // Wait until FSM has returned to IDLE.
            @(negedge clk);


            // -----------------------------------------------
            // PROGRESS REPORT
            // -----------------------------------------------

            if (((image_idx + 1) % 60) == 0) begin

                $display(
                    "Progress: %0d / %0d images | Scores checked: %0d",
                    image_idx + 1,
                    IMAGE_COUNT,
                    score_seen
                );

            end

        end


        // ----------------------------------------------------
        // FINAL VALIDATION
        // ----------------------------------------------------

        $display("");
        $display("==============================================");
        $display("FULLY CONNECTED REGRESSION SUMMARY");
        $display("==============================================");

        $display("Images processed : %0d", IMAGE_COUNT);

        $display("Input features   : %0d / %0d",
                 TOTAL_FEATURES,
                 TOTAL_FEATURES);

        $display("Scores checked   : %0d / %0d",
                 score_seen,
                 TOTAL_SCORES);

        $display("Index errors     : %0d", index_errors);
        $display("Value errors     : %0d", value_errors);
        $display("Backpressure stall cycles: %0d", stall_cycles);
        $display("Stability errors          : %0d", stability_errors);

        if (stall_cycles == 0)
            total_errors = total_errors + 1;

        if (stability_errors != 0)
            total_errors = total_errors + stability_errors;

        $display("Total errors     : %0d", total_errors);


        // ----------------------------------------------------
        // PASS / FAIL
        // ----------------------------------------------------

        if ((score_seen == TOTAL_SCORES) &&
            (total_errors == 0)) begin

            $display("");
            $display("FULLY CONNECTED REGRESSION: PASS");
            $display("Golden model comparison: PASS");
            $display("Output index ordering: PASS");

        end else begin

            $display("");
            $display("FULLY CONNECTED REGRESSION: FAIL");
            $fatal(1, "FC BACKPRESSURE REGRESSION FAILED");

        end

        $display("==============================================");

        $finish;

    end


    // --------------------------------------------------------
    // 17. WATCHDOG
    // --------------------------------------------------------

    initial begin

        #50000000;

        $display("");
        $display("ERROR: Simulation watchdog timeout.");

        $display("Scores received before timeout: %0d", score_seen);

        $finish;

    end

endmodule


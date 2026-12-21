`timescale 1ns/1ps

// ============================================================
// Testbench : tb_argmax
// Lang      : Pure Verilog-2001
// Purpose   : Verifies argmax.v on negative scores, tie-break
//             (lowest index wins), and image 0 golden scores.
// ============================================================
module tb_argmax;

    reg                clk;
    reg                rst_n;
    reg                start;
    reg                score_valid;
    wire               score_ready;
    reg  signed [31:0] score_data;
    reg         [3:0]  score_index;
    wire        [3:0]  class_out;
    wire               done;

    reg signed [31:0] fc_mem    [0:3599];
    reg        [7:0]  class_mem [0:359];

    integer errors;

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

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task run_case;
        input signed [31:0] s0, s1, s2, s3, s4, s5, s6, s7, s8, s9;
        input [3:0]         expected_class;
        input [8*20-1:0]    label;
        reg signed [31:0] arr [0:9];
        integer k;
        begin
            arr[0]=s0; arr[1]=s1; arr[2]=s2; arr[3]=s3; arr[4]=s4;
            arr[5]=s5; arr[6]=s6; arr[7]=s7; arr[8]=s8; arr[9]=s9;

            @(negedge clk); start = 1'b1;
            @(posedge clk);
            @(negedge clk); start = 1'b0;

            for (k = 0; k < 10; k = k + 1) begin
                score_valid = 1'b1;
                score_data  = arr[k];
                score_index = k[3:0];
                @(posedge clk);
                @(negedge clk);
            end
            score_valid = 1'b0; #1;

            if (!done || class_out !== expected_class) begin
                $display("FAIL [%0s]: exp=%0d got=%0d done=%b",
                         label, expected_class, class_out, done);
                errors = errors + 1;
            end
            @(posedge clk);
        end
    endtask

    initial begin
        $dumpfile("tb/waveforms/tb_argmax.vcd");
        $dumpvars(0, tb_argmax);

        $readmemh("tb/test_vectors/expected_fc_scores.mem", fc_mem);
        $readmemh("tb/test_vectors/expected_classes.mem", class_mem);

        errors      = 0;
        rst_n       = 1'b0;
        start       = 1'b0;
        score_valid = 1'b0;
        score_data  = 32'sd0;
        score_index = 4'd0;

        repeat (3) @(posedge clk);
        @(negedge clk); rst_n = 1'b1;

        // Tie-break: lowest index (2) wins
        run_case(1, 5, 10, 3, 10, 2, 10, -4, 0, 9, 4'd2, "tie_break");

        // All negative: -1 at index 7 wins
        run_case(-100, -50, -20, -30, -90, -10, -5, -1, -8, -99, 4'd7, "all_negative");

        // Golden image 0
        run_case(fc_mem[0], fc_mem[1], fc_mem[2], fc_mem[3], fc_mem[4],
                 fc_mem[5], fc_mem[6], fc_mem[7], fc_mem[8], fc_mem[9],
                 class_mem[0][3:0], "golden_img0");

        if (errors == 0)
            $display("TB_ARGMAX: PASS (tie-break + all-negative + golden)");
        else
            $display("TB_ARGMAX: FAIL (%0d errors)", errors);

        $finish;
    end

endmodule

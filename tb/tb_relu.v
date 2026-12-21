`timescale 1ns/1ps

// ============================================================
// Testbench : tb_relu
// Lang      : Pure Verilog-2001
// Purpose   : Verifies relu.v requantization, early clamp,
//             saturation threshold (60129), backpressure,
//             and all 72 outputs of image 0 vs golden vectors.
// ============================================================
module tb_relu;

    reg                clk;
    reg                rst_n;
    reg                in_valid;
    wire               in_ready;
    reg  signed [31:0] in_data;
    reg         [6:0]  in_index;
    wire               out_valid;
    reg                out_ready;
    wire signed [7:0]  out_data;
    wire        [6:0]  out_index;

    reg signed [31:0] conv_acc_mem [0:25919];
    reg signed [7:0]  exp_relu_mem [0:25919];

    integer i;
    integer errors;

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

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task test_vector;
        input signed [31:0] x;
        input [6:0]         idx;
        input signed [7:0]  expected;
        begin
            @(negedge clk);
            in_valid = 1'b1;
            in_data  = x;
            in_index = idx;
            @(posedge clk); #1;
            if (!out_valid || out_data !== expected || out_index !== idx) begin
                $display("FAIL relu(x=%0d, idx=%0d): exp=%0d got=%0d valid=%b",
                         x, idx, expected, out_data, out_valid);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("tb/waveforms/tb_relu.vcd");
        $dumpvars(0, tb_relu);

        $readmemh("tb/test_vectors/expected_conv_acc.mem", conv_acc_mem);
        $readmemh("tb/test_vectors/expected_conv_activation.mem", exp_relu_mem);

        errors    = 0;
        rst_n     = 1'b0;
        in_valid  = 1'b0;
        in_data   = 32'sd0;
        in_index  = 7'd0;
        out_ready = 1'b1;

        repeat (3) @(posedge clk);
        @(negedge clk); rst_n = 1'b1;

        // Corner cases
        test_vector(-32'sd10000, 7'd0, 8'sd0);
        test_vector(32'sd0,      7'd1, 8'sd0);
        test_vector(32'sd60128,  7'd2, 8'sd127);
        test_vector(32'sd60129,  7'd3, 8'sd127);
        test_vector(32'sd200000, 7'd4, 8'sd127);

        // Backpressure hold check
        @(negedge clk);
        out_ready = 1'b0;
        in_valid  = 1'b1;
        in_data   = 32'sd0;
        in_index  = 7'd5;
        @(posedge clk); #1;
        if (!out_valid || out_data !== 8'sd127 || out_index !== 7'd4) begin
            $display("FAIL backpressure hold: got data=%0d idx=%0d", out_data, out_index);
            errors = errors + 1;
        end
        @(negedge clk); out_ready = 1'b1; in_valid = 1'b0;
        @(posedge clk); #1;

        // Golden image 0 (72 values)
        for (i = 0; i < 72; i = i + 1) begin
            test_vector(conv_acc_mem[i], i[6:0], exp_relu_mem[i]);
        end

        if (errors == 0)
            $display("TB_RELU: PASS (corner cases + backpressure + 72/72 golden)");
        else
            $display("TB_RELU: FAIL (%0d errors)", errors);

        $finish;
    end

endmodule

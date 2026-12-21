`timescale 1ns/1ps

// ============================================================
// Testbench : tb_max_pool
// Lang      : Pure Verilog-2001
// Purpose   : Verifies max_pool.v 2x2 max pooling on all 18
//             outputs of image 0 against expected_pool.mem.
// ============================================================
module tb_max_pool;

    reg               clk;
    reg               rst_n;
    reg               in_valid;
    wire              in_ready;
    reg  signed [7:0] in_data;
    reg         [6:0] in_index;
    wire              out_valid;
    reg               out_ready;
    wire signed [7:0] out_data;
    wire        [4:0] out_index;

    reg signed [7:0] act_mem  [0:25919];
    reg signed [7:0] pool_mem [0:6479];

    integer i;
    integer out_count;
    integer errors;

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

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        $dumpfile("tb/waveforms/tb_max_pool.vcd");
        $dumpvars(0, tb_max_pool);

        $readmemh("tb/test_vectors/expected_conv_activation.mem", act_mem);
        $readmemh("tb/test_vectors/expected_pool.mem", pool_mem);

        errors    = 0;
        out_count = 0;
        rst_n     = 1'b0;
        in_valid  = 1'b0;
        in_data   = 8'sd0;
        in_index  = 7'd0;
        out_ready = 1'b1;

        repeat (3) @(posedge clk);
        @(negedge clk); rst_n = 1'b1;

        // Feed 72 activations
        for (i = 0; i < 72; i = i + 1) begin
            @(negedge clk);
            in_valid = 1'b1;
            in_data  = act_mem[i];
            in_index = i[6:0];
            @(posedge clk);
        end
        @(negedge clk); in_valid = 1'b0;

        // Collect 18 pooled outputs
        for (i = 0; i < 18; i = i + 1) begin
            #1;
            if (!out_valid || out_index !== i[4:0] || out_data !== pool_mem[i]) begin
                $display("FAIL pool[%0d]: exp=%0d got=%0d idx=%0d valid=%b",
                         i, pool_mem[i], out_data, out_index, out_valid);
                errors = errors + 1;
            end
            out_count = out_count + 1;
            @(posedge clk);
        end

        if (errors == 0 && out_count == 18)
            $display("TB_MAX_POOL: PASS (18/18 outputs matched golden model)");
        else
            $display("TB_MAX_POOL: FAIL (%0d errors)", errors);

        $finish;
    end

endmodule

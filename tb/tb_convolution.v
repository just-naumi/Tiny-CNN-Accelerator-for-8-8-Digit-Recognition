`timescale 1ns/1ps

// ============================================================
// Testbench : tb_convolution
// Lang      : Pure Verilog-2001
// Purpose   : Verifies convolution.v (with weight_rom & mac_unit)
//             on image 0 against expected_conv_acc.mem (72 INT32).
// ============================================================
module tb_convolution;

    reg                clk;
    reg                rst_n;
    reg                start;
    wire        [5:0]  pixel_addr;
    wire signed [7:0]  pixel_data;
    wire        [4:0]  conv_w_addr;
    wire signed [7:0]  conv_w_data;
    wire               conv_b_addr;
    wire signed [31:0] conv_b_data;
    wire               mac_en;
    wire               mac_acc_load;
    wire signed [31:0] mac_acc_load_data;
    wire signed [7:0]  mac_operand_a;
    wire signed [7:0]  mac_operand_b;
    wire signed [31:0] mac_acc_out;
    wire               out_valid;
    reg                out_ready;
    wire        [6:0]  out_index;
    wire signed [31:0] out_data;
    wire               done;

    reg signed [7:0]  input_mem     [0:23039];
    reg signed [31:0] expected_conv [0:25919];

    integer out_count;
    integer errors;
    integer timeout;

    assign pixel_data = input_mem[pixel_addr];

    weight_rom u_rom (
        .conv_w_addr (conv_w_addr),
        .conv_w_data (conv_w_data),
        .conv_b_addr (conv_b_addr),
        .conv_b_data (conv_b_data),
        .fc_w_addr   (8'd0),
        .fc_w_data   (),
        .fc_b_addr   (4'd0),
        .fc_b_data   ()
    );

    mac_unit u_mac (
        .clk           (clk),
        .rst_n         (rst_n),
        .acc_clear     (1'b0),
        .acc_load      (mac_acc_load),
        .acc_load_data (mac_acc_load_data),
        .mac_en        (mac_en),
        .operand_a     (mac_operand_a),
        .operand_b     (mac_operand_b),
        .acc_out       (mac_acc_out)
    );

    convolution dut (
        .clk               (clk),
        .rst_n             (rst_n),
        .start             (start),
        .pixel_addr        (pixel_addr),
        .pixel_data        (pixel_data),
        .conv_w_addr       (conv_w_addr),
        .conv_w_data       (conv_w_data),
        .conv_b_addr       (conv_b_addr),
        .conv_b_data       (conv_b_data),
        .mac_en            (mac_en),
        .mac_acc_load      (mac_acc_load),
        .mac_acc_load_data (mac_acc_load_data),
        .mac_operand_a     (mac_operand_a),
        .mac_operand_b     (mac_operand_b),
        .mac_acc_out       (mac_acc_out),
        .out_valid         (out_valid),
        .out_ready         (out_ready),
        .out_index         (out_index),
        .out_data          (out_data),
        .done              (done)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk) begin
        if (rst_n && out_valid && out_ready) begin
            if (out_data !== expected_conv[out_index]) begin
                $display("FAIL conv[%0d]: exp=%0d got=%0d",
                         out_index, expected_conv[out_index], out_data);
                errors = errors + 1;
            end
            out_count = out_count + 1;
        end
    end

    initial begin
        $dumpfile("tb/waveforms/tb_convolution.vcd");
        $dumpvars(0, tb_convolution);

        $readmemh("tb/test_vectors/input_images.mem", input_mem);
        $readmemh("tb/test_vectors/expected_conv_acc.mem", expected_conv);

        errors    = 0;
        out_count = 0;
        rst_n     = 1'b0;
        start     = 1'b0;
        out_ready = 1'b1;

        repeat (3) @(posedge clk);
        @(negedge clk); rst_n = 1'b1;

        @(negedge clk); start = 1'b1;
        @(posedge clk);
        @(negedge clk); start = 1'b0;

        timeout = 0;
        while (!done && timeout < 5000) begin
            @(posedge clk); #1;
            timeout = timeout + 1;
        end

        if (!done) begin
            $display("FAIL: tb_convolution timeout");
            errors = errors + 1;
        end
        if (out_count != 72) begin
            $display("FAIL: expected 72 outputs, got %0d", out_count);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("TB_CONVOLUTION: PASS (72/72 outputs matched golden model)");
        else
            $display("TB_CONVOLUTION: FAIL (%0d errors)", errors);

        $finish;
    end

endmodule

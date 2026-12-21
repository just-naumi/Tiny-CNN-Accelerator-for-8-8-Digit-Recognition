`timescale 1ns/1ps

// ============================================================
// Testbench : tb_weight_rom
// Lang      : Pure Verilog-2001
// Purpose   : Verifies all 210 hardwired CNN parameters in
//             weight_rom.v match model/artifacts/quantized/*.mem
//             and checks safe zero output for out-of-range addr.
// ============================================================
module tb_weight_rom;

    reg  [4:0]         conv_w_addr;
    wire signed [7:0]  conv_w_data;
    reg                conv_b_addr;
    wire signed [31:0] conv_b_data;
    reg  [7:0]         fc_w_addr;
    wire signed [7:0]  fc_w_data;
    reg  [3:0]         fc_b_addr;
    wire signed [31:0] fc_b_data;

    reg signed [7:0]  exp_conv_w [0:17];
    reg signed [31:0] exp_conv_b [0:1];
    reg signed [7:0]  exp_fc_w   [0:179];
    reg signed [31:0] exp_fc_b   [0:9];

    integer i;
    integer errors;

    weight_rom dut (
        .conv_w_addr (conv_w_addr),
        .conv_w_data (conv_w_data),
        .conv_b_addr (conv_b_addr),
        .conv_b_data (conv_b_data),
        .fc_w_addr   (fc_w_addr),
        .fc_w_data   (fc_w_data),
        .fc_b_addr   (fc_b_addr),
        .fc_b_data   (fc_b_data)
    );

    initial begin
        $dumpfile("tb/waveforms/tb_weight_rom.vcd");
        $dumpvars(0, tb_weight_rom);

        errors      = 0;
        conv_w_addr = 5'd0;
        conv_b_addr = 1'b0;
        fc_w_addr   = 8'd0;
        fc_b_addr   = 4'd0;

        $readmemh("model/artifacts/quantized/conv_weights_int8.mem", exp_conv_w);
        $readmemh("model/artifacts/quantized/conv_bias_int32.mem",   exp_conv_b);
        $readmemh("model/artifacts/quantized/fc_weights_int8.mem",   exp_fc_w);
        $readmemh("model/artifacts/quantized/fc_bias_int32.mem",     exp_fc_b);

        for (i = 0; i < 18; i = i + 1) begin
            conv_w_addr = i[4:0]; #1;
            if (conv_w_data !== exp_conv_w[i]) begin
                $display("FAIL conv_w[%0d]: exp=%0d got=%0d", i, exp_conv_w[i], conv_w_data);
                errors = errors + 1;
            end
        end
        conv_w_addr = 5'd18; #1;
        if (conv_w_data !== 8'sd0) begin
            $display("FAIL conv_w OOB: exp=0 got=%0d", conv_w_data);
            errors = errors + 1;
        end

        for (i = 0; i < 2; i = i + 1) begin
            conv_b_addr = i[0]; #1;
            if (conv_b_data !== exp_conv_b[i]) begin
                $display("FAIL conv_b[%0d]: exp=%0d got=%0d", i, exp_conv_b[i], conv_b_data);
                errors = errors + 1;
            end
        end

        for (i = 0; i < 180; i = i + 1) begin
            fc_w_addr = i[7:0]; #1;
            if (fc_w_data !== exp_fc_w[i]) begin
                $display("FAIL fc_w[%0d]: exp=%0d got=%0d", i, exp_fc_w[i], fc_w_data);
                errors = errors + 1;
            end
        end
        fc_w_addr = 8'd180; #1;
        if (fc_w_data !== 8'sd0) begin
            $display("FAIL fc_w OOB: exp=0 got=%0d", fc_w_data);
            errors = errors + 1;
        end

        for (i = 0; i < 10; i = i + 1) begin
            fc_b_addr = i[3:0]; #1;
            if (fc_b_data !== exp_fc_b[i]) begin
                $display("FAIL fc_b[%0d]: exp=%0d got=%0d", i, exp_fc_b[i], fc_b_data);
                errors = errors + 1;
            end
        end
        fc_b_addr = 4'd10; #1;
        if (fc_b_data !== 32'sd0) begin
            $display("FAIL fc_b OOB: exp=0 got=%0d", fc_b_data);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("TB_WEIGHT_ROM: PASS (210/210 params + OOB checks)");
        else
            $display("TB_WEIGHT_ROM: FAIL (%0d errors)", errors);

        $finish;
    end

endmodule

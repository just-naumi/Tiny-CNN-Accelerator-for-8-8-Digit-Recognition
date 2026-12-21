`timescale 1ns/1ps

// ============================================================
// Testbench : tb_mac_unit
// Lang      : Pure Verilog-2001
// Purpose   : Verifies mac_unit.v reset, clear, bias load,
//             hold, priority, and signed 8x8 -> 32 MAC edge cases.
// ============================================================
module tb_mac_unit;

    reg                clk;
    reg                rst_n;
    reg                acc_clear;
    reg                acc_load;
    reg  signed [31:0] acc_load_data;
    reg                mac_en;
    reg  signed [7:0]  operand_a;
    reg  signed [7:0]  operand_b;
    wire signed [31:0] acc_out;

    integer errors;

    mac_unit dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .acc_clear     (acc_clear),
        .acc_load      (acc_load),
        .acc_load_data (acc_load_data),
        .mac_en        (mac_en),
        .operand_a     (operand_a),
        .operand_b     (operand_b),
        .acc_out       (acc_out)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task check_acc;
        input signed [31:0] expected;
        input [8*24-1:0] label;
        begin
            if (acc_out !== expected) begin
                $display("FAIL [%0s]: exp=%0d got=%0d", label, expected, acc_out);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("tb/waveforms/tb_mac_unit.vcd");
        $dumpvars(0, tb_mac_unit);

        errors        = 0;
        rst_n         = 1'b0;
        acc_clear     = 1'b0;
        acc_load      = 1'b0;
        acc_load_data = 32'sd0;
        mac_en        = 1'b0;
        operand_a     = 8'sd0;
        operand_b     = 8'sd0;

        @(posedge clk); #1; check_acc(32'sd0, "reset");
        @(negedge clk); rst_n = 1'b1;

        // Bias load
        acc_load = 1'b1; acc_load_data = -32'sd6097;
        @(posedge clk); #1; check_acc(-32'sd6097, "bias_load");

        // MAC: (-6097) + (10 * -5) = -6147
        @(negedge clk); acc_load = 1'b0; mac_en = 1'b1;
        operand_a = 8'sd10; operand_b = -8'sd5;
        @(posedge clk); #1; check_acc(-32'sd6147, "pos_x_neg");

        // Hold
        @(negedge clk); mac_en = 1'b0; operand_a = 8'sd127; operand_b = 8'sd127;
        @(posedge clk); #1; check_acc(-32'sd6147, "hold");

        // Clear has priority over load and mac_en
        @(negedge clk); acc_clear = 1'b1; acc_load = 1'b1; mac_en = 1'b1; acc_load_data = 32'sd999;
        @(posedge clk); #1; check_acc(32'sd0, "clear_prio");

        // Signed extreme: (-128) * (-128) = +16384
        @(negedge clk); acc_clear = 1'b0; acc_load = 1'b0; mac_en = 1'b1;
        operand_a = -8'sd128; operand_b = -8'sd128;
        @(posedge clk); #1; check_acc(32'sd16384, "neg128_x_neg128");

        // Signed extreme: 16384 + (-128 * 127) = 16384 - 16256 = 128
        @(negedge clk); operand_a = -8'sd128; operand_b = 8'sd127;
        @(posedge clk); #1; check_acc(32'sd128, "neg128_x_pos127");

        if (errors == 0)
            $display("TB_MAC_UNIT: PASS (all signed MAC & priority checks)");
        else
            $display("TB_MAC_UNIT: FAIL (%0d errors)", errors);

        $finish;
    end

endmodule

`timescale 1ns/1ps

// ============================================================
// Testbench : tb_fully_connected
// Lang      : Pure Verilog-2001
// Purpose   : Verifies streaming fully_connected.v (with
//             weight_rom & mac_unit) on image 0 against
//             expected_fc_scores.mem (10 INT32 class scores).
// ============================================================
module tb_fully_connected;

    reg                clk;
    reg                rst_n;
    reg                start;
    wire               done;
    reg                in_valid;
    wire               in_ready;
    reg  signed [7:0]  in_data;
    reg         [4:0]  in_index;
    wire               score_valid;
    reg                score_ready;
    wire signed [31:0] score_data;
    wire        [3:0]  score_index;
    wire        [7:0]  fc_w_addr;
    wire signed [7:0]  fc_w_data;
    wire        [3:0]  fc_b_addr;
    wire signed [31:0] fc_b_data;
    wire signed [7:0]  mac_operand_a;
    wire signed [7:0]  mac_operand_b;
    wire               mac_acc_load;
    wire               mac_en;
    wire signed [31:0] mac_acc_in;
    wire signed [31:0] mac_acc_out;

    reg signed [7:0]  pool_mem     [0:6479];
    reg signed [31:0] exp_fc_score [0:3599];

    integer i;
    integer scores_seen;
    integer errors;
    integer timeout;

    weight_rom u_rom (
        .conv_w_addr (5'd0),
        .conv_w_data (),
        .conv_b_addr (1'b0),
        .conv_b_data (),
        .fc_w_addr   (fc_w_addr),
        .fc_w_data   (fc_w_data),
        .fc_b_addr   (fc_b_addr),
        .fc_b_data   (fc_b_data)
    );

    mac_unit u_mac (
        .clk           (clk),
        .rst_n         (rst_n),
        .acc_clear     (1'b0),
        .acc_load      (mac_acc_load),
        .acc_load_data (mac_acc_in),
        .mac_en        (mac_en),
        .operand_a     (mac_operand_a),
        .operand_b     (mac_operand_b),
        .acc_out       (mac_acc_out)
    );

    fully_connected dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .start         (start),
        .done          (done),
        .in_valid      (in_valid),
        .in_ready      (in_ready),
        .in_data       (in_data),
        .in_index      (in_index),
        .score_valid   (score_valid),
        .score_ready   (score_ready),
        .score_data    (score_data),
        .score_index   (score_index),
        .fc_w_addr     (fc_w_addr),
        .fc_w_data     (fc_w_data),
        .fc_b_addr     (fc_b_addr),
        .fc_b_data     (fc_b_data),
        .mac_operand_a (mac_operand_a),
        .mac_operand_b (mac_operand_b),
        .mac_acc_load  (mac_acc_load),
        .mac_en        (mac_en),
        .mac_acc_in    (mac_acc_in),
        .mac_acc_out   (mac_acc_out)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk) begin
        if (rst_n && score_valid && score_ready) begin
            if (score_data !== exp_fc_score[score_index]) begin
                $display("FAIL fc_score[%0d]: exp=%0d got=%0d",
                         score_index, exp_fc_score[score_index], score_data);
                errors = errors + 1;
            end
            scores_seen = scores_seen + 1;
        end
    end

    initial begin
        $dumpfile("tb/waveforms/tb_fully_connected.vcd");
        $dumpvars(0, tb_fully_connected);

        $readmemh("tb/test_vectors/expected_pool.mem", pool_mem);
        $readmemh("tb/test_vectors/expected_fc_scores.mem", exp_fc_score);

        errors      = 0;
        scores_seen = 0;
        rst_n       = 1'b0;
        start       = 1'b0;
        in_valid    = 1'b0;
        in_data     = 8'sd0;
        in_index    = 5'd0;
        score_ready = 1'b1;

        repeat (3) @(posedge clk);
        @(negedge clk); rst_n = 1'b1;

        @(negedge clk); start = 1'b1;
        @(posedge clk);
        @(negedge clk); start = 1'b0;

        for (i = 0; i < 18; i = i + 1) begin
            @(negedge clk);
            in_valid = 1'b1;
            in_data  = pool_mem[i];
            in_index = i[4:0];
            @(posedge clk);
        end
        @(negedge clk); in_valid = 1'b0;

        timeout = 0;
        while (!done && timeout < 1000) begin
            @(posedge clk); #1;
            timeout = timeout + 1;
        end

        if (!done || scores_seen != 10) begin
            $display("FAIL: done=%b scores_seen=%0d", done, scores_seen);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("TB_FULLY_CONNECTED: PASS (10/10 streamed scores matched golden)");
        else
            $display("TB_FULLY_CONNECTED: FAIL (%0d errors)", errors);

        $finish;
    end

endmodule

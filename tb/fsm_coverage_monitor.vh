// ============================================================
// File   : fsm_coverage_monitor.vh
// Lang   : Pure Verilog-2001
// Purpose: Tracks every reachable FSM state and transition
//          across cnn_top, convolution, max_pool,
//          fully_connected, and argmax.
// ============================================================

reg [4:0]  fsm_top_states;
reg [5:0]  fsm_conv_states;
reg [1:0]  fsm_pool_states;
reg [5:0]  fsm_fc_states;
reg [2:0]  fsm_argmax_states;

reg [24:0] fsm_top_trans;
reg [35:0] fsm_conv_trans;
reg [3:0]  fsm_pool_trans;
reg [35:0] fsm_fc_trans;
reg [8:0]  fsm_argmax_trans;

reg [24:0] exp_top_trans;
reg [35:0] exp_conv_trans;
reg [3:0]  exp_pool_trans;
reg [35:0] exp_fc_trans;
reg [8:0]  exp_argmax_trans;

reg fsm_prev_valid;

reg [2:0] fsm_prev_top;
reg [2:0] fsm_prev_conv;
reg       fsm_prev_pool;
reg [2:0] fsm_prev_fc;
reg [1:0] fsm_prev_argmax;

integer fsm_invalid_states;

function integer fsm_count_bits;
    input [63:0] value;
    integer idx;
    begin
        fsm_count_bits = 0;
        for (idx = 0; idx < 64; idx = idx + 1) begin
            if (value[idx])
                fsm_count_bits = fsm_count_bits + 1;
        end
    end
endfunction

initial begin
    fsm_top_states    = 0;
    fsm_conv_states   = 0;
    fsm_pool_states   = 0;
    fsm_fc_states     = 0;
    fsm_argmax_states = 0;

    fsm_top_trans    = 0;
    fsm_conv_trans   = 0;
    fsm_pool_trans   = 0;
    fsm_fc_trans     = 0;
    fsm_argmax_trans = 0;

    fsm_prev_valid     = 0;
    fsm_invalid_states = 0;

    // CNN TOP: 8 nominal transitions (5 states: 0..4)
    exp_top_trans = 0;
    exp_top_trans[0*5 + 0] = 1'b1; // IDLE -> IDLE
    exp_top_trans[0*5 + 1] = 1'b1; // IDLE -> LOAD_IMAGE
    exp_top_trans[1*5 + 1] = 1'b1; // LOAD_IMAGE -> LOAD_IMAGE
    exp_top_trans[1*5 + 2] = 1'b1; // LOAD_IMAGE -> START_PIPELINE
    exp_top_trans[2*5 + 3] = 1'b1; // START_PIPELINE -> RUN_CNN
    exp_top_trans[3*5 + 3] = 1'b1; // RUN_CNN -> RUN_CNN
    exp_top_trans[3*5 + 4] = 1'b1; // RUN_CNN -> DONE
    exp_top_trans[4*5 + 0] = 1'b1; // DONE -> IDLE

    // CONVOLUTION: 9 nominal transitions (6 states: 0..5)
    exp_conv_trans = 0;
    exp_conv_trans[0*6 + 0] = 1'b1; // IDLE -> IDLE
    exp_conv_trans[0*6 + 1] = 1'b1; // IDLE -> BIAS_LOAD
    exp_conv_trans[1*6 + 2] = 1'b1; // BIAS_LOAD -> MAC_EXEC
    exp_conv_trans[2*6 + 2] = 1'b1; // MAC_EXEC -> MAC_EXEC
    exp_conv_trans[2*6 + 3] = 1'b1; // MAC_EXEC -> OUTPUT
    exp_conv_trans[3*6 + 4] = 1'b1; // OUTPUT -> NEXT_PIXEL
    exp_conv_trans[4*6 + 1] = 1'b1; // NEXT_PIXEL -> BIAS_LOAD
    exp_conv_trans[4*6 + 5] = 1'b1; // NEXT_PIXEL -> DONE
    exp_conv_trans[5*6 + 0] = 1'b1; // DONE -> IDLE

    // MAXPOOL: 4 transitions (2 states: 0..1)
    exp_pool_trans = 0;
    exp_pool_trans[0*2 + 0] = 1'b1; // COLLECT -> COLLECT
    exp_pool_trans[0*2 + 1] = 1'b1; // COLLECT -> POOL
    exp_pool_trans[1*2 + 0] = 1'b1; // POOL -> COLLECT
    exp_pool_trans[1*2 + 1] = 1'b1; // POOL -> POOL

    // FULLY CONNECTED (streaming): 10 nominal transitions (6 states: 0..5)
    exp_fc_trans = 0;
    exp_fc_trans[0*6 + 0] = 1'b1; // IDLE -> IDLE
    exp_fc_trans[0*6 + 1] = 1'b1; // IDLE -> LOAD_FEATURES
    exp_fc_trans[1*6 + 1] = 1'b1; // LOAD_FEATURES -> LOAD_FEATURES
    exp_fc_trans[1*6 + 2] = 1'b1; // LOAD_FEATURES -> BIAS_LOAD
    exp_fc_trans[2*6 + 3] = 1'b1; // BIAS_LOAD -> MAC_EXEC
    exp_fc_trans[3*6 + 3] = 1'b1; // MAC_EXEC -> MAC_EXEC
    exp_fc_trans[3*6 + 4] = 1'b1; // MAC_EXEC -> OUTPUT_SCORE
    exp_fc_trans[4*6 + 2] = 1'b1; // OUTPUT_SCORE -> BIAS_LOAD
    exp_fc_trans[4*6 + 5] = 1'b1; // OUTPUT_SCORE -> DONE
    exp_fc_trans[5*6 + 0] = 1'b1; // DONE -> IDLE

    // ARGMAX: 5 transitions (3 states: 0..2)
    exp_argmax_trans = 0;
    exp_argmax_trans[0*3 + 0] = 1'b1; // IDLE -> IDLE
    exp_argmax_trans[0*3 + 1] = 1'b1; // IDLE -> COLLECT
    exp_argmax_trans[1*3 + 1] = 1'b1; // COLLECT -> COLLECT
    exp_argmax_trans[1*3 + 2] = 1'b1; // COLLECT -> DONE
    exp_argmax_trans[2*3 + 0] = 1'b1; // DONE -> IDLE
end

always @(posedge clk) begin
    if (!rst_n) begin
        fsm_prev_valid <= 1'b0;
    end else begin
        // CNN TOP
        if (dut.state <= 3'd4) begin
            fsm_top_states[dut.state] <= 1'b1;
            if (fsm_prev_valid && fsm_prev_top <= 3'd4)
                fsm_top_trans[fsm_prev_top * 5 + dut.state] <= 1'b1;
        end else begin
            fsm_invalid_states <= fsm_invalid_states + 1;
        end

        // CONVOLUTION
        if (dut.u_convolution.state <= 3'd5) begin
            fsm_conv_states[dut.u_convolution.state] <= 1'b1;
            if (fsm_prev_valid && fsm_prev_conv <= 3'd5)
                fsm_conv_trans[fsm_prev_conv * 6 + dut.u_convolution.state] <= 1'b1;
        end else begin
            fsm_invalid_states <= fsm_invalid_states + 1;
        end

        // MAXPOOL
        if (dut.u_max_pool.state <= 1'b1) begin
            fsm_pool_states[dut.u_max_pool.state] <= 1'b1;
            if (fsm_prev_valid)
                fsm_pool_trans[fsm_prev_pool * 2 + dut.u_max_pool.state] <= 1'b1;
        end else begin
            fsm_invalid_states <= fsm_invalid_states + 1;
        end

        // FULLY CONNECTED
        if (dut.u_fully_connected.state <= 3'd5) begin
            fsm_fc_states[dut.u_fully_connected.state] <= 1'b1;
            if (fsm_prev_valid && fsm_prev_fc <= 3'd5)
                fsm_fc_trans[fsm_prev_fc * 6 + dut.u_fully_connected.state] <= 1'b1;
        end else begin
            fsm_invalid_states <= fsm_invalid_states + 1;
        end

        // ARGMAX
        if (dut.u_argmax.state <= 2'd2) begin
            fsm_argmax_states[dut.u_argmax.state] <= 1'b1;
            if (fsm_prev_valid && fsm_prev_argmax <= 2'd2)
                fsm_argmax_trans[fsm_prev_argmax * 3 + dut.u_argmax.state] <= 1'b1;
        end else begin
            fsm_invalid_states <= fsm_invalid_states + 1;
        end

        fsm_prev_top    <= dut.state;
        fsm_prev_conv   <= dut.u_convolution.state;
        fsm_prev_pool   <= dut.u_max_pool.state;
        fsm_prev_fc     <= dut.u_fully_connected.state;
        fsm_prev_argmax <= dut.u_argmax.state;
        fsm_prev_valid  <= 1'b1;
    end
end

task report_fsm_coverage;
    integer total_states;
    integer fsm_err;
    begin
        fsm_err = 0;
        total_states = fsm_count_bits({59'd0, fsm_top_states}) +
                       fsm_count_bits({58'd0, fsm_conv_states}) +
                       fsm_count_bits({62'd0, fsm_pool_states}) +
                       fsm_count_bits({58'd0, fsm_fc_states}) +
                       fsm_count_bits({61'd0, fsm_argmax_states});

        $display("");
        $display("================================================");
        $display("             FSM COVERAGE REPORT");
        $display("================================================");
        $display("CNN TOP         : States %0d/5 | Transitions %0d/8",
                 fsm_count_bits({59'd0, fsm_top_states}),
                 fsm_count_bits({39'd0, (fsm_top_trans & exp_top_trans)}));
        $display("CONVOLUTION     : States %0d/6 | Transitions %0d/9",
                 fsm_count_bits({58'd0, fsm_conv_states}),
                 fsm_count_bits({28'd0, (fsm_conv_trans & exp_conv_trans)}));
        $display("MAXPOOL         : States %0d/2 | Transitions %0d/4",
                 fsm_count_bits({62'd0, fsm_pool_states}),
                 fsm_count_bits({60'd0, (fsm_pool_trans & exp_pool_trans)}));
        $display("FULLY CONNECTED : States %0d/6 | Transitions %0d/10",
                 fsm_count_bits({58'd0, fsm_fc_states}),
                 fsm_count_bits({28'd0, (fsm_fc_trans & exp_fc_trans)}));
        $display("ARGMAX          : States %0d/3 | Transitions %0d/5",
                 fsm_count_bits({61'd0, fsm_argmax_states}),
                 fsm_count_bits({55'd0, (fsm_argmax_trans & exp_argmax_trans)}));
        $display("TOTAL STATES    : %0d/22", total_states);
        $display("Invalid state samples: %0d", fsm_invalid_states);

        if (fsm_top_states !== 5'b11111 ||
            fsm_conv_states !== 6'b111111 ||
            fsm_pool_states !== 2'b11 ||
            fsm_fc_states !== 6'b111111 ||
            fsm_argmax_states !== 3'b111)
            fsm_err = fsm_err + 1;

        if ((fsm_top_trans & exp_top_trans) !== exp_top_trans)
            fsm_err = fsm_err + 1;
        if ((fsm_conv_trans & exp_conv_trans) !== exp_conv_trans)
            fsm_err = fsm_err + 1;
        if ((fsm_pool_trans & exp_pool_trans) !== exp_pool_trans)
            fsm_err = fsm_err + 1;
        if ((fsm_fc_trans & exp_fc_trans) !== exp_fc_trans)
            fsm_err = fsm_err + 1;
        if ((fsm_argmax_trans & exp_argmax_trans) !== exp_argmax_trans)
            fsm_err = fsm_err + 1;
        if (fsm_invalid_states != 0)
            fsm_err = fsm_err + 1;

        errors = errors + fsm_err;

        if (fsm_err == 0)
            $display("FSM COVERAGE CHECK: PASS");
        else
            $display("FSM COVERAGE CHECK: FAIL");
    end
endtask

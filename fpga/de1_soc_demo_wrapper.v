`timescale 1ns/1ps

// ============================================================
// Module : de1_soc_demo_wrapper
// Board  : Terasic DE1-SoC (Cyclone V 5CSEMA5F31C6N)
// Lang   : Pure Verilog-2001
// Purpose: Live hardware demo wrapper for cnn_top (src/ stays
//          100% untouched and vendor-free).
//
// Controls on DE1-SoC:
//   SW[3:0] : Select test image digit (0..9)
//   KEY[0]  : Reset (active-low push button)
//   KEY[1]  : Start CNN inference (active-low push button)
//
// Outputs on DE1-SoC:
//   HEX5    : Selected input digit (0..9, '-' if >9)
//   HEX0    : Predicted digit from cnn_top.class_out (0..9)
//   LEDR[0] : Done indicator (ON when result is valid)
//   LEDR[4:1]: class_out[3:0] in binary
//   LEDR[9] : Match indicator (ON when predicted == selected)
// ============================================================
module de1_soc_demo_wrapper (
    input  wire       CLOCK_50,
    input  wire [1:0] KEY,
    input  wire [3:0] SW,
    output wire [9:0] LEDR,
    output wire [6:0] HEX0,
    output wire [6:0] HEX5
);

    wire rst_n;
    assign rst_n = KEY[0];

    // Edge-detect synchronized KEY[1] (active-low button press)
    reg key1_sync0, key1_sync1, key1_prev;
    wire start_pulse;

    always @(posedge CLOCK_50 or negedge rst_n) begin
        if (!rst_n) begin
            key1_sync0 <= 1'b1;
            key1_sync1 <= 1'b1;
            key1_prev  <= 1'b1;
        end else begin
            key1_sync0 <= KEY[1];
            key1_sync1 <= key1_sync0;
            key1_prev  <= key1_sync1;
        end
    end

    // Trigger on falling edge (button pressed)
    assign start_pulse = key1_prev & (~key1_sync1);

    // Clamp selected digit to 0..9
    wire [3:0] digit_sel;
    assign digit_sel = (SW <= 4'd9) ? SW : 4'd0;

    // Wrapper feeder FSM
    localparam [2:0] W_IDLE  = 3'd0;
    localparam [2:0] W_START = 3'd1;
    localparam [2:0] W_FEED  = 3'd2;
    localparam [2:0] W_WAIT  = 3'd3;
    localparam [2:0] W_DONE  = 3'd4;

    reg [2:0] w_state;
    reg [5:0] feed_idx;
    reg [3:0] latched_digit;
    reg [3:0] latched_class;
    reg       result_valid;

    wire signed [7:0] rom_pixel;
    de1_soc_image_rom u_img_rom (
        .digit_sel (latched_digit),
        .pixel_idx (feed_idx),
        .pixel_out (rom_pixel)
    );

    wire       core_start;
    wire       core_pixel_valid;
    wire       core_pixel_ready;
    wire       core_done;
    wire [3:0] core_class_out;

    assign core_start       = (w_state == W_START);
    assign core_pixel_valid = (w_state == W_FEED);

    cnn_top u_cnn_core (
        .clk         (CLOCK_50),
        .rst_n       (rst_n),
        .start       (core_start),
        .pixel_valid (core_pixel_valid),
        .pixel_ready (core_pixel_ready),
        .pixel_data  (rom_pixel),
        .pixel_index (feed_idx),
        .done        (core_done),
        .class_out   (core_class_out)
    );

    always @(posedge CLOCK_50 or negedge rst_n) begin
        if (!rst_n) begin
            w_state       <= W_IDLE;
            feed_idx      <= 6'd0;
            latched_digit <= 4'd0;
            latched_class <= 4'd0;
            result_valid  <= 1'b0;
        end else begin
            case (w_state)
                W_IDLE: begin
                    if (start_pulse) begin
                        latched_digit <= digit_sel;
                        feed_idx      <= 6'd0;
                        result_valid  <= 1'b0;
                        w_state       <= W_START;
                    end
                end

                W_START: begin
                    feed_idx <= 6'd0;
                    w_state  <= W_FEED;
                end

                W_FEED: begin
                    if (core_pixel_valid && core_pixel_ready) begin
                        if (feed_idx == 6'd63) begin
                            w_state <= W_WAIT;
                        end else begin
                            feed_idx <= feed_idx + 6'd1;
                        end
                    end
                end

                W_WAIT: begin
                    if (core_done) begin
                        latched_class <= core_class_out;
                        result_valid  <= 1'b1;
                        w_state       <= W_DONE;
                    end
                end

                W_DONE: begin
                    if (start_pulse) begin
                        latched_digit <= digit_sel;
                        feed_idx      <= 6'd0;
                        result_valid  <= 1'b0;
                        w_state       <= W_START;
                    end
                end

                default: w_state <= W_IDLE;
            endcase
        end
    end

    // LED indicators
    assign LEDR[0]   = result_valid;
    assign LEDR[4:1] = result_valid ? latched_class : 4'd0;
    assign LEDR[8:5] = 4'd0;
    assign LEDR[9]   = result_valid && (latched_class == latched_digit);

    // Active-low 7-segment decoder (0..9, blank when invalid)
    function [6:0] seg7;
        input [3:0] val;
        input       en;
        begin
            if (!en) begin
                seg7 = 7'b1111111; // all OFF
            end else begin
                case (val)
                    4'd0: seg7 = 7'b1000000;
                    4'd1: seg7 = 7'b1111001;
                    4'd2: seg7 = 7'b0100100;
                    4'd3: seg7 = 7'b0110000;
                    4'd4: seg7 = 7'b0011001;
                    4'd5: seg7 = 7'b0010010;
                    4'd6: seg7 = 7'b0000010;
                    4'd7: seg7 = 7'b1111000;
                    4'd8: seg7 = 7'b0000000;
                    4'd9: seg7 = 7'b0010000;
                    default: seg7 = 7'b0111111; // '-'
                endcase
            end
        end
    endfunction

    assign HEX5 = seg7(digit_sel, 1'b1);
    assign HEX0 = seg7(latched_class, result_valid);

endmodule

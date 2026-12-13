
`timescale 1ns/1ps

module max_pool (
    input wire clk,
    input wire rst_n,

    input wire in_valid,
    output wire in_ready,
    input wire signed [7:0] in_data,
    input wire [6:0] in_index,

    output wire out_valid,
    input wire out_ready,
    output wire signed [7:0] out_data,
    output wire [4:0] out_index
);

localparam [0:0] STATE_COLLECT = 1'b0;
localparam [0:0] STATE_POOL    = 1'b1;

reg state;

reg signed [7:0] activation_buffer [0:71];

reg [6:0] input_count;
reg [4:0] output_count;

reg signed [7:0] value_0;
reg signed [7:0] value_1;
reg signed [7:0] value_2;
reg signed [7:0] value_3;

reg signed [7:0] pair_max_0;
reg signed [7:0] pair_max_1;

reg signed [7:0] maximum_value;

assign in_ready  = (state == STATE_COLLECT);
assign out_valid = (state == STATE_POOL);
assign out_data  = maximum_value;
assign out_index = output_count;


// ============================================================
// DIRECT BUFFER LOOKUP
// Four pooling addresses are selected directly using
// output_count. No variable base_index or address addition.
// ============================================================

always @(*) begin

    value_0 = 8'sd0;
    value_1 = 8'sd0;
    value_2 = 8'sd0;
    value_3 = 8'sd0;

    case (output_count)

        5'd0: begin
            value_0 = activation_buffer[0];
            value_1 = activation_buffer[1];
            value_2 = activation_buffer[6];
            value_3 = activation_buffer[7];
        end

        5'd1: begin
            value_0 = activation_buffer[2];
            value_1 = activation_buffer[3];
            value_2 = activation_buffer[8];
            value_3 = activation_buffer[9];
        end

        5'd2: begin
            value_0 = activation_buffer[4];
            value_1 = activation_buffer[5];
            value_2 = activation_buffer[10];
            value_3 = activation_buffer[11];
        end

        5'd3: begin
            value_0 = activation_buffer[12];
            value_1 = activation_buffer[13];
            value_2 = activation_buffer[18];
            value_3 = activation_buffer[19];
        end

        5'd4: begin
            value_0 = activation_buffer[14];
            value_1 = activation_buffer[15];
            value_2 = activation_buffer[20];
            value_3 = activation_buffer[21];
        end

        5'd5: begin
            value_0 = activation_buffer[16];
            value_1 = activation_buffer[17];
            value_2 = activation_buffer[22];
            value_3 = activation_buffer[23];
        end

        5'd6: begin
            value_0 = activation_buffer[24];
            value_1 = activation_buffer[25];
            value_2 = activation_buffer[30];
            value_3 = activation_buffer[31];
        end

        5'd7: begin
            value_0 = activation_buffer[26];
            value_1 = activation_buffer[27];
            value_2 = activation_buffer[32];
            value_3 = activation_buffer[33];
        end

        5'd8: begin
            value_0 = activation_buffer[28];
            value_1 = activation_buffer[29];
            value_2 = activation_buffer[34];
            value_3 = activation_buffer[35];
        end

        5'd9: begin
            value_0 = activation_buffer[36];
            value_1 = activation_buffer[37];
            value_2 = activation_buffer[42];
            value_3 = activation_buffer[43];
        end

        5'd10: begin
            value_0 = activation_buffer[38];
            value_1 = activation_buffer[39];
            value_2 = activation_buffer[44];
            value_3 = activation_buffer[45];
        end

        5'd11: begin
            value_0 = activation_buffer[40];
            value_1 = activation_buffer[41];
            value_2 = activation_buffer[46];
            value_3 = activation_buffer[47];
        end

        5'd12: begin
            value_0 = activation_buffer[48];
            value_1 = activation_buffer[49];
            value_2 = activation_buffer[54];
            value_3 = activation_buffer[55];
        end

        5'd13: begin
            value_0 = activation_buffer[50];
            value_1 = activation_buffer[51];
            value_2 = activation_buffer[56];
            value_3 = activation_buffer[57];
        end

        5'd14: begin
            value_0 = activation_buffer[52];
            value_1 = activation_buffer[53];
            value_2 = activation_buffer[58];
            value_3 = activation_buffer[59];
        end

        5'd15: begin
            value_0 = activation_buffer[60];
            value_1 = activation_buffer[61];
            value_2 = activation_buffer[66];
            value_3 = activation_buffer[67];
        end

        5'd16: begin
            value_0 = activation_buffer[62];
            value_1 = activation_buffer[63];
            value_2 = activation_buffer[68];
            value_3 = activation_buffer[69];
        end

        5'd17: begin
            value_0 = activation_buffer[64];
            value_1 = activation_buffer[65];
            value_2 = activation_buffer[70];
            value_3 = activation_buffer[71];
        end

        default: begin
            value_0 = 8'sd0;
            value_1 = 8'sd0;
            value_2 = 8'sd0;
            value_3 = 8'sd0;
        end

    endcase

end


// ============================================================
// BALANCED SIGNED 2x2 MAXIMUM
//
// Level 1:
//   pair_max_0 = max(value_0, value_1)
//   pair_max_1 = max(value_2, value_3)
//
// Level 2:
//   maximum_value = max(pair_max_0, pair_max_1)
//
// Three comparators total, two logic levels.
// ============================================================

always @(*) begin

    // First comparator level

    if (value_0 > value_1)
        pair_max_0 = value_0;
    else
        pair_max_0 = value_1;

    if (value_2 > value_3)
        pair_max_1 = value_2;
    else
        pair_max_1 = value_3;

    // Second comparator level

    if (pair_max_0 > pair_max_1)
        maximum_value = pair_max_0;
    else
        maximum_value = pair_max_1;

end


// ============================================================
// SEQUENTIAL CONTROL
// ============================================================

always @(posedge clk or negedge rst_n) begin

    if (!rst_n) begin

        state        <= STATE_COLLECT;
        input_count  <= 7'd0;
        output_count <= 5'd0;

    end else begin

        case (state)

            STATE_COLLECT: begin

                if (in_valid && in_ready) begin

                    if (in_index < 7'd72)
                        activation_buffer[in_index] <= in_data;

                    input_count <= input_count + 7'd1;

                    if (input_count == 7'd71) begin
                        output_count <= 5'd0;
                        state        <= STATE_POOL;
                    end

                end

            end


            STATE_POOL: begin

                if (out_valid && out_ready) begin

                    if (output_count == 5'd17) begin

                        state        <= STATE_COLLECT;
                        input_count  <= 7'd0;
                        output_count <= 5'd0;

                    end else begin

                        output_count <= output_count + 5'd1;

                    end

                end

            end


            default: begin

                state        <= STATE_COLLECT;
                input_count  <= 7'd0;
                output_count <= 5'd0;

            end

        endcase

    end

end

endmodule

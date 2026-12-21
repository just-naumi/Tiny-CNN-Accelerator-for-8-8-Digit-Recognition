`timescale 1ns/1ps

// ============================================================
// Module : weight_rom
// Lang   : Pure Verilog-2001 (Synthesizable, no $readmemh)
// Purpose: Hardwired combinational constant ROM storing all
//          210 quantized CNN parameters from model/artifacts/.
// Area   : Synthesizes directly to minimized gates/LUTs with
//          zero flip-flops and zero SRAM/vendor primitives.
//          Bit-exact with model/artifacts/quantized/*.mem.
// ============================================================
module weight_rom (
    input  wire        [4:0]  conv_w_addr,
    output reg  signed [7:0]  conv_w_data,

    input  wire               conv_b_addr,
    output reg  signed [31:0] conv_b_data,

    input  wire        [7:0]  fc_w_addr,
    output reg  signed [7:0]  fc_w_data,

    input  wire        [3:0]  fc_b_addr,
    output reg  signed [31:0] fc_b_data
);

    // Conv weights: 18 x signed INT8 (2 filters x 3x3)
    always @(*) begin
        case (conv_w_addr)
            5'd0: conv_w_data = 8'sd38;
            5'd1: conv_w_data = 8'sd118;
            5'd2: conv_w_data = 8'sd69;
            5'd3: conv_w_data = 8'sd97;
            5'd4: conv_w_data = 8'sd89;
            5'd5: conv_w_data = 8'sd3;
            5'd6: conv_w_data = -8'sd56;
            5'd7: conv_w_data = 8'sd22;
            5'd8: conv_w_data = 8'sd81;
            5'd9: conv_w_data = -8'sd6;
            5'd10: conv_w_data = 8'sd23;
            5'd11: conv_w_data = 8'sd11;
            5'd12: conv_w_data = -8'sd39;
            5'd13: conv_w_data = 8'sd91;
            5'd14: conv_w_data = 8'sd60;
            5'd15: conv_w_data = 8'sd64;
            5'd16: conv_w_data = 8'sd127;
            5'd17: conv_w_data = 8'sd108;
            default: conv_w_data = 8'sd0;
        endcase
    end

    // Conv biases: 2 x signed INT32
    always @(*) begin
        case (conv_b_addr)
            1'd0: conv_b_data = -32'sd6097;
            1'd1: conv_b_data = -32'sd23;
            default: conv_b_data = 32'sd0;
        endcase
    end

    // FC weights: 180 x signed INT8 (10 classes x 18 features)
    always @(*) begin
        case (fc_w_addr)
            8'd0: fc_w_data = 8'sd10;
            8'd1: fc_w_data = 8'sd17;
            8'd2: fc_w_data = 8'sd52;
            8'd3: fc_w_data = 8'sd22;
            8'd4: fc_w_data = -8'sd116;
            8'd5: fc_w_data = -8'sd63;
            8'd6: fc_w_data = 8'sd24;
            8'd7: fc_w_data = -8'sd12;
            8'd8: fc_w_data = -8'sd26;
            8'd9: fc_w_data = 8'sd28;
            8'd10: fc_w_data = 8'sd10;
            8'd11: fc_w_data = 8'sd12;
            8'd12: fc_w_data = 8'sd13;
            8'd13: fc_w_data = -8'sd92;
            8'd14: fc_w_data = 8'sd56;
            8'd15: fc_w_data = 8'sd0;
            8'd16: fc_w_data = -8'sd23;
            8'd17: fc_w_data = 8'sd56;
            8'd18: fc_w_data = -8'sd65;
            8'd19: fc_w_data = -8'sd5;
            8'd20: fc_w_data = -8'sd5;
            8'd21: fc_w_data = -8'sd2;
            8'd22: fc_w_data = 8'sd38;
            8'd23: fc_w_data = -8'sd13;
            8'd24: fc_w_data = -8'sd24;
            8'd25: fc_w_data = 8'sd17;
            8'd26: fc_w_data = 8'sd15;
            8'd27: fc_w_data = -8'sd3;
            8'd28: fc_w_data = 8'sd68;
            8'd29: fc_w_data = -8'sd10;
            8'd30: fc_w_data = -8'sd24;
            8'd31: fc_w_data = -8'sd3;
            8'd32: fc_w_data = -8'sd65;
            8'd33: fc_w_data = -8'sd28;
            8'd34: fc_w_data = 8'sd36;
            8'd35: fc_w_data = -8'sd18;
            8'd36: fc_w_data = 8'sd0;
            8'd37: fc_w_data = 8'sd35;
            8'd38: fc_w_data = 8'sd5;
            8'd39: fc_w_data = -8'sd63;
            8'd40: fc_w_data = -8'sd89;
            8'd41: fc_w_data = -8'sd41;
            8'd42: fc_w_data = 8'sd9;
            8'd43: fc_w_data = 8'sd60;
            8'd44: fc_w_data = -8'sd12;
            8'd45: fc_w_data = -8'sd19;
            8'd46: fc_w_data = 8'sd16;
            8'd47: fc_w_data = 8'sd5;
            8'd48: fc_w_data = -8'sd62;
            8'd49: fc_w_data = -8'sd6;
            8'd50: fc_w_data = -8'sd65;
            8'd51: fc_w_data = 8'sd36;
            8'd52: fc_w_data = 8'sd35;
            8'd53: fc_w_data = 8'sd44;
            8'd54: fc_w_data = 8'sd16;
            8'd55: fc_w_data = 8'sd33;
            8'd56: fc_w_data = 8'sd25;
            8'd57: fc_w_data = -8'sd50;
            8'd58: fc_w_data = 8'sd35;
            8'd59: fc_w_data = 8'sd4;
            8'd60: fc_w_data = -8'sd47;
            8'd61: fc_w_data = -8'sd21;
            8'd62: fc_w_data = 8'sd26;
            8'd63: fc_w_data = -8'sd59;
            8'd64: fc_w_data = -8'sd16;
            8'd65: fc_w_data = -8'sd14;
            8'd66: fc_w_data = -8'sd35;
            8'd67: fc_w_data = 8'sd24;
            8'd68: fc_w_data = -8'sd65;
            8'd69: fc_w_data = 8'sd16;
            8'd70: fc_w_data = 8'sd22;
            8'd71: fc_w_data = 8'sd15;
            8'd72: fc_w_data = -8'sd57;
            8'd73: fc_w_data = -8'sd61;
            8'd74: fc_w_data = -8'sd59;
            8'd75: fc_w_data = 8'sd47;
            8'd76: fc_w_data = 8'sd13;
            8'd77: fc_w_data = -8'sd19;
            8'd78: fc_w_data = 8'sd9;
            8'd79: fc_w_data = 8'sd3;
            8'd80: fc_w_data = 8'sd10;
            8'd81: fc_w_data = 8'sd11;
            8'd82: fc_w_data = 8'sd16;
            8'd83: fc_w_data = 8'sd9;
            8'd84: fc_w_data = 8'sd18;
            8'd85: fc_w_data = -8'sd5;
            8'd86: fc_w_data = 8'sd78;
            8'd87: fc_w_data = -8'sd26;
            8'd88: fc_w_data = 8'sd13;
            8'd89: fc_w_data = -8'sd77;
            8'd90: fc_w_data = 8'sd48;
            8'd91: fc_w_data = 8'sd0;
            8'd92: fc_w_data = 8'sd28;
            8'd93: fc_w_data = 8'sd16;
            8'd94: fc_w_data = 8'sd1;
            8'd95: fc_w_data = 8'sd15;
            8'd96: fc_w_data = -8'sd18;
            8'd97: fc_w_data = -8'sd69;
            8'd98: fc_w_data = -8'sd21;
            8'd99: fc_w_data = 8'sd40;
            8'd100: fc_w_data = -8'sd51;
            8'd101: fc_w_data = -8'sd65;
            8'd102: fc_w_data = 8'sd29;
            8'd103: fc_w_data = -8'sd40;
            8'd104: fc_w_data = 8'sd40;
            8'd105: fc_w_data = -8'sd2;
            8'd106: fc_w_data = 8'sd37;
            8'd107: fc_w_data = -8'sd26;
            8'd108: fc_w_data = -8'sd22;
            8'd109: fc_w_data = -8'sd35;
            8'd110: fc_w_data = -8'sd54;
            8'd111: fc_w_data = 8'sd29;
            8'd112: fc_w_data = -8'sd9;
            8'd113: fc_w_data = 8'sd25;
            8'd114: fc_w_data = 8'sd39;
            8'd115: fc_w_data = 8'sd8;
            8'd116: fc_w_data = 8'sd18;
            8'd117: fc_w_data = -8'sd8;
            8'd118: fc_w_data = 8'sd2;
            8'd119: fc_w_data = -8'sd63;
            8'd120: fc_w_data = 8'sd42;
            8'd121: fc_w_data = -8'sd31;
            8'd122: fc_w_data = -8'sd15;
            8'd123: fc_w_data = 8'sd21;
            8'd124: fc_w_data = -8'sd49;
            8'd125: fc_w_data = 8'sd46;
            8'd126: fc_w_data = -8'sd10;
            8'd127: fc_w_data = 8'sd44;
            8'd128: fc_w_data = 8'sd44;
            8'd129: fc_w_data = -8'sd16;
            8'd130: fc_w_data = 8'sd2;
            8'd131: fc_w_data = 8'sd13;
            8'd132: fc_w_data = -8'sd2;
            8'd133: fc_w_data = -8'sd52;
            8'd134: fc_w_data = 8'sd15;
            8'd135: fc_w_data = -8'sd37;
            8'd136: fc_w_data = -8'sd4;
            8'd137: fc_w_data = -8'sd19;
            8'd138: fc_w_data = 8'sd2;
            8'd139: fc_w_data = 8'sd34;
            8'd140: fc_w_data = 8'sd71;
            8'd141: fc_w_data = 8'sd11;
            8'd142: fc_w_data = -8'sd36;
            8'd143: fc_w_data = -8'sd127;
            8'd144: fc_w_data = 8'sd27;
            8'd145: fc_w_data = -8'sd9;
            8'd146: fc_w_data = 8'sd0;
            8'd147: fc_w_data = -8'sd17;
            8'd148: fc_w_data = 8'sd26;
            8'd149: fc_w_data = -8'sd10;
            8'd150: fc_w_data = 8'sd7;
            8'd151: fc_w_data = 8'sd16;
            8'd152: fc_w_data = 8'sd7;
            8'd153: fc_w_data = -8'sd14;
            8'd154: fc_w_data = -8'sd22;
            8'd155: fc_w_data = 8'sd42;
            8'd156: fc_w_data = -8'sd8;
            8'd157: fc_w_data = 8'sd29;
            8'd158: fc_w_data = -8'sd60;
            8'd159: fc_w_data = -8'sd14;
            8'd160: fc_w_data = -8'sd34;
            8'd161: fc_w_data = 8'sd18;
            8'd162: fc_w_data = 8'sd48;
            8'd163: fc_w_data = -8'sd10;
            8'd164: fc_w_data = -8'sd2;
            8'd165: fc_w_data = -8'sd6;
            8'd166: fc_w_data = 8'sd24;
            8'd167: fc_w_data = 8'sd35;
            8'd168: fc_w_data = -8'sd50;
            8'd169: fc_w_data = -8'sd66;
            8'd170: fc_w_data = -8'sd56;
            8'd171: fc_w_data = -8'sd7;
            8'd172: fc_w_data = 8'sd20;
            8'd173: fc_w_data = 8'sd48;
            8'd174: fc_w_data = -8'sd2;
            8'd175: fc_w_data = -8'sd7;
            8'd176: fc_w_data = 8'sd1;
            8'd177: fc_w_data = -8'sd18;
            8'd178: fc_w_data = -8'sd24;
            8'd179: fc_w_data = 8'sd12;
            default: fc_w_data = 8'sd0;
        endcase
    end

    // FC biases: 10 x signed INT32
    always @(*) begin
        case (fc_b_addr)
            4'd0: fc_b_data = -32'sd138;
            4'd1: fc_b_data = -32'sd726;
            4'd2: fc_b_data = 32'sd139;
            4'd3: fc_b_data = 32'sd455;
            4'd4: fc_b_data = 32'sd36;
            4'd5: fc_b_data = 32'sd299;
            4'd6: fc_b_data = -32'sd219;
            4'd7: fc_b_data = 32'sd119;
            4'd8: fc_b_data = -32'sd82;
            4'd9: fc_b_data = -32'sd148;
            default: fc_b_data = 32'sd0;
        endcase
    end

endmodule

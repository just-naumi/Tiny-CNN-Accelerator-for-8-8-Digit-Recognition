`timescale 1ns/1ps  // Satuan waktu 1 ns, presisi 1 ps

// ============================================================
// Testbench : tb_convolution
// Fungsi    : Menguji modul convolution.sv bersama weight_rom.sv dan mac_unit.sv
//             terhadap 72 nilai expected_conv_acc.mem dari Python Golden Model.
// ============================================================
module tb_convolution;

    // ========================================================
    // 1. SINYAL KONTROL & ANTARMUKA
    // ========================================================
    logic               clk;
    logic               rst_n;
    logic               start;

    logic        [5:0]  pixel_addr;
    logic signed [7:0]  pixel_data;

    logic        [4:0]  conv_w_addr;
    logic signed [7:0]  conv_w_data;
    logic        [1:0]  conv_b_addr;
    logic signed [31:0] conv_b_data;

    logic               mac_en;
    logic               mac_acc_load;
    logic signed [31:0] mac_acc_load_data;
    logic signed [7:0]  mac_operand_a;
    logic signed [7:0]  mac_operand_b;
    logic signed [31:0] mac_acc_out;

    logic               out_valid;
    logic               out_ready;
    logic        [6:0]  out_index;
    logic signed [31:0] out_data;
    logic               done;

    // ========================================================
    // 2. MEMORI TEST VECTOR (SAMPEL 0 DARI 360 SAMPEL)
    // ========================================================
    logic signed [7:0]  input_images_mem      [0:23039];  // 360 * 64 piksel
    logic signed [31:0] expected_conv_acc_mem [0:25919];  // 360 * 72 accumulator
    logic signed [7:0]  sample_pixels         [0:63];     // Buffer 64 piksel untuk 1 gambar

    integer i;
    integer outputs_received;
    integer errors;

    // ========================================================
    // 3. INSTANSIASI MODUL (weight_rom + mac_unit + convolution)
    // ========================================================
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

    // Pembacaan piksel asinkron dari buffer sampel
    assign pixel_data = sample_pixels[pixel_addr];

    // Pembangkit clock 100 MHz (periode 10 ns)
    always #5 clk = ~clk;

    // ========================================================
    // 4. PROSES PENGUJIAN OTOMATIS (72 OUTPUT CONV)
    // ========================================================
    initial begin
        clk              = 1'b0;
        rst_n            = 1'b0;
        start            = 1'b0;
        out_ready        = 1'b1;
        outputs_received = 0;
        errors           = 0;

        $dumpfile("tb/waveforms/tb_convolution.vcd");
        $dumpvars(0, tb_convolution);

        // Muat test vector dari Python Golden Model
        $readmemh("tb/test_vectors/input_images.mem", input_images_mem);
        $readmemh("tb/test_vectors/expected_conv_acc.mem", expected_conv_acc_mem);

        // Salin 64 piksel gambar sampel ke-0 ke sample_pixels
        for (i = 0; i < 64; i = i + 1) begin
            sample_pixels[i] = input_images_mem[i];
        end

        // Lepas reset
        #20;
        @(negedge clk);
        rst_n = 1'b1;

        // Kirim pulsa start selama 1 siklus clock
        @(negedge clk);
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        // Pantau setiap output valid sampai sinyal done aktif
        while (!done) begin
            @(posedge clk);
            #1;
            if (out_valid && out_ready) begin
                outputs_received = outputs_received + 1;
                if (out_data !== expected_conv_acc_mem[out_index]) begin
                    $display("ERROR idx=%0d | Expected=%0d | Actual=%0d",
                             out_index, expected_conv_acc_mem[out_index], out_data);
                    errors = errors + 1;
                end
            end
        end

        $display("----------------------------------------");
        $display("Convolution Engine Test Summary");
        $display("----------------------------------------");
        $display("Outputs received : %0d / 72", outputs_received);
        $display("Total errors     : %0d", errors);

        if (outputs_received == 72 && errors == 0) begin
            $display("CONVOLUTION TEST: PASS (72/72 matched)");
            $finish;
        end else begin
            $fatal(1, "CONVOLUTION TEST: FAIL");
        end
    end

endmodule

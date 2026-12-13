`timescale 1ns/1ps  // Satuan waktu 1 ns, presisi 1 ps

// ============================================================
// Testbench : tb_weight_rom
// Fungsi    : Menguji seluruh 210 alamat valid & 4 alamat tidak valid pada weight_rom.sv
// ============================================================
module tb_weight_rom;

    // ========================================================
    // 1. SINYAL PENGHUBUNG KE DUT (Device Under Test)
    // ========================================================
    logic        [4:0]  conv_w_addr;  // Alamat uji untuk Conv weight (0..17)
    logic        [1:0]  conv_b_addr;  // Alamat uji untuk Conv bias (0..1)
    logic        [7:0]  fc_w_addr;    // Alamat uji untuk FC weight (0..179)
    logic        [3:0]  fc_b_addr;    // Alamat uji untuk FC bias (0..9)

    logic signed [7:0]  conv_w_data;  // Data keluaran Conv weight dari ROM
    logic signed [31:0] conv_b_data;  // Data keluaran Conv bias dari ROM
    logic signed [7:0]  fc_w_data;    // Data keluaran FC weight dari ROM
    logic signed [31:0] fc_b_data;    // Data keluaran FC bias dari ROM

    // ========================================================
    // 2. ARRAY REFERENSI (EXPECTED VALUES) DARI FILE .mem
    // ========================================================
    logic signed [7:0]  expected_conv_w [0:17];   // Pembanding 18 bobot Conv
    logic signed [31:0] expected_conv_b [0:1];    // Pembanding 2 bias Conv
    logic signed [7:0]  expected_fc_w   [0:179];  // Pembanding 180 bobot FC
    logic signed [31:0] expected_fc_b   [0:9];    // Pembanding 10 bias FC

    // ========================================================
    // 3. VARIABEL PENGHITUNG LOOP, CHECK, DAN ERROR
    // ========================================================
    integer i;       // Indeks perulangan for
    integer errors;  // Jumlah ketidakcocokan yang ditemukan (target: 0)
    integer checks;  // Total pemeriksaan yang dijalankan (target: 214)

    // ========================================================
    // 4. INSTANSIASI MODUL weight_rom (DUT)
    // ========================================================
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

    // ========================================================
    // 5. PROSES PENGUJIAN OTOMATIS (SELF-CHECKING)
    // ========================================================
    initial begin
        errors = 0;  // Awal simulasi: belum ada error
        checks = 0;  // Awal simulasi: belum ada pemeriksaan

        // Inisialisasi semua alamat ke 0 agar tidak bernilai X (undefined)
        conv_w_addr = 0;
        conv_b_addr = 0;
        fc_w_addr   = 0;
        fc_b_addr   = 0;

        // Rekam seluruh sinyal ke file VCD agar bisa dibuka di GTKWave
        $dumpfile("tb/waveforms/tb_weight_rom.vcd");
        $dumpvars(0, tb_weight_rom);

        // Muat file .mem ke array pembanding di testbench
        $readmemh("model/artifacts/quantized/conv_weights_int8.mem", expected_conv_w);
        $readmemh("model/artifacts/quantized/conv_bias_int32.mem",   expected_conv_b);
        $readmemh("model/artifacts/quantized/fc_weights_int8.mem",   expected_fc_w);
        $readmemh("model/artifacts/quantized/fc_bias_int32.mem",     expected_fc_b);

        #1;  // Tunggu 1 ns agar inisialisasi memori $readmemh stabil

        // ====================================================
        // TEST 1: UJI SELURUH 18 BOBOT CONVOLUTION (0..17)
        // ====================================================
        $display("Testing Conv Weight ROM...");
        for (i = 0; i < 18; i = i + 1) begin
            conv_w_addr = i[4:0];  // Pasang alamat i ke port input
            #1;                    // Tunggu 1 ns agar output kombinasional stabil
            checks = checks + 1;
            // Operator '!==' membandingkan nilai termasuk X/Z secara ketat
            if (conv_w_data !== expected_conv_w[i]) begin
                $display("ERROR Conv Weight addr=%0d expected=%0d actual=%0d", i, expected_conv_w[i], conv_w_data);
                errors = errors + 1;
            end
        end

        // ====================================================
        // TEST 2: UJI SELURUH 2 BIAS CONVOLUTION (0..1)
        // ====================================================
        $display("Testing Conv Bias ROM...");
        for (i = 0; i < 2; i = i + 1) begin
            conv_b_addr = i[1:0];
            #1;
            checks = checks + 1;
            if (conv_b_data !== expected_conv_b[i]) begin
                $display("ERROR Conv Bias addr=%0d expected=%0d actual=%0d", i, expected_conv_b[i], conv_b_data);
                errors = errors + 1;
            end
        end

        // ====================================================
        // TEST 3: UJI SELURUH 180 BOBOT FULLY CONNECTED (0..179)
        // ====================================================
        $display("Testing FC Weight ROM...");
        for (i = 0; i < 180; i = i + 1) begin
            fc_w_addr = i[7:0];
            #1;
            checks = checks + 1;
            if (fc_w_data !== expected_fc_w[i]) begin
                $display("ERROR FC Weight addr=%0d expected=%0d actual=%0d", i, expected_fc_w[i], fc_w_data);
                errors = errors + 1;
            end
        end

        // ====================================================
        // TEST 4: UJI SELURUH 10 BIAS FULLY CONNECTED (0..9)
        // ====================================================
        $display("Testing FC Bias ROM...");
        for (i = 0; i < 10; i = i + 1) begin
            fc_b_addr = i[3:0];
            #1;
            checks = checks + 1;
            if (fc_b_data !== expected_fc_b[i]) begin
                $display("ERROR FC Bias addr=%0d expected=%0d actual=%0d", i, expected_fc_b[i], fc_b_data);
                errors = errors + 1;
            end
        end

        // ====================================================
        // TEST 5: UJI 4 ALAMAT TIDAK VALID (HARUS MENGHASILKAN 0)
        // ====================================================
        $display("Testing invalid addresses...");
        conv_w_addr = 5'd18;   // Di luar batas 0..17
        conv_b_addr = 2'd2;    // Di luar batas 0..1
        fc_w_addr   = 8'd180;  // Di luar batas 0..179
        fc_b_addr   = 4'd10;   // Di luar batas 0..9
        #1;

        checks = checks + 1;
        if (conv_w_data !== 8'sd0) errors = errors + 1;   // Harus 8-bit signed 0

        checks = checks + 1;
        if (conv_b_data !== 32'sd0) errors = errors + 1;  // Harus 32-bit signed 0

        checks = checks + 1;
        if (fc_w_data !== 8'sd0) errors = errors + 1;     // Harus 8-bit signed 0

        checks = checks + 1;
        if (fc_b_data !== 32'sd0) errors = errors + 1;    // Harus 32-bit signed 0

        // ====================================================
        // RINGKASAN HASIL AKHIR
        // ====================================================
        $display("----------------------------------------");
        $display("Weight ROM Test Summary");
        $display("----------------------------------------");
        $display("Total checks : %0d", checks);
        $display("Total errors : %0d", errors);

        if (errors == 0) begin
            $display("WEIGHT ROM TEST: PASS");
            $display("All 210 memory words verified.");
            $display("Invalid address checks: PASS");
            $finish;
        end else begin
            $fatal(1, "WEIGHT ROM TEST: FAIL");
        end
    end

endmodule

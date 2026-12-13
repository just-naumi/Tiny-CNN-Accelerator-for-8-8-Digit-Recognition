`timescale 1ns/1ps  // Satuan waktu 1 ns, presisi 1 ps

// ============================================================
// Testbench : tb_mac_unit
// Fungsi    : Menguji perkalian signed INT8, akumulasi INT32, bias load,
//             clear, hold, batas INT8, dan prioritas kontrol pada mac_unit.sv
// ============================================================
module tb_mac_unit;

    // ========================================================
    // 1. SINYAL TESTBENCH
    // ========================================================
    logic               clk;
    logic               rst_n;
    logic               acc_clear;
    logic               acc_load;
    logic signed [31:0] acc_load_data;
    logic               mac_en;
    logic signed [7:0]  operand_a;
    logic signed [7:0]  operand_b;
    logic signed [31:0] acc_out;

    // ========================================================
    // 2. PENGHITUNG PEMERIKSAAN DAN ERROR
    // ========================================================
    integer checks;
    integer errors;

    // ========================================================
    // 3. INSTANSIASI DUT (mac_unit)
    // ========================================================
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

    // ========================================================
    // 4. PEMBANGKIT CLOCK (Periode = 10 ns -> 100 MHz)
    // ========================================================
    always #5 clk = ~clk;

    // ========================================================
    // 5. TASK PEMERIKSAAN NILAI ACCUMULATOR
    // ========================================================
    task automatic check_value (
        input logic signed [31:0] expected_value,
        input string              test_name
    );
        begin
            checks = checks + 1;
            if (acc_out !== expected_value) begin
                $display("ERROR: %s | Expected=%0d | Actual=%0d", test_name, expected_value, acc_out);
                errors = errors + 1;
            end else begin
                $display("PASS : %s | Accumulator=%0d", test_name, acc_out);
            end
        end
    endtask

    // ========================================================
    // 6. TASK MENJALANKAN 1 SIKLUS CLOCK DAN MEMERIKSA HASIL
    // ========================================================
    task automatic run_cycle (
        input logic               do_clear,
        input logic               do_load,
        input logic               do_mac,
        input logic signed [31:0] load_value,
        input logic signed [7:0]  op_a,
        input logic signed [7:0]  op_b,
        input logic signed [31:0] expected_value,
        input string              test_name
    );
        begin
            @(negedge clk);  // Siapkan sinyal input di tepi turun agar aman dari setup/hold
            acc_clear     = do_clear;
            acc_load      = do_load;
            acc_load_data = load_value;
            mac_en        = do_mac;
            operand_a     = op_a;
            operand_b     = op_b;

            @(posedge clk);  // Tunggu tepi naik clock aktif
            #1;              // Tunggu 1 ns agar output register stabil
            check_value(expected_value, test_name);
        end
    endtask

    // ========================================================
    // 7. SKENARIO PENGUJIAN UTAMA (18 CHECKS)
    // ========================================================
    initial begin
        clk           = 1'b0;
        rst_n         = 1'b1;
        acc_clear     = 1'b0;
        acc_load      = 1'b0;
        acc_load_data = 32'sd0;
        mac_en        = 1'b0;
        operand_a     = 8'sd0;
        operand_b     = 8'sd0;
        checks        = 0;
        errors        = 0;

        $dumpfile("tb/waveforms/tb_mac_unit.vcd");
        $dumpvars(0, tb_mac_unit);

        // TEST 1: Reset asinkron
        #1;
        rst_n = 1'b0;
        #1;
        check_value(32'sd0, "Asynchronous reset");
        @(negedge clk);
        rst_n = 1'b1;

        // TEST 2: Load bias Conv negatif (-6097)
        run_cycle(1'b0, 1'b1, 1'b0, -32'sd6097, 8'sd0, 8'sd0, -32'sd6097, "Load negative Conv bias");

        // TEST 3: Positif x Negatif -> -6097 + (127 * -56) = -13209
        run_cycle(1'b0, 1'b0, 1'b1, 32'sd0, 8'sd127, -8'sd56, -32'sd13209, "Positive x negative accumulation");

        // TEST 4: Negatif x Negatif -> -13209 + (-128 * -128) = 3175
        run_cycle(1'b0, 1'b0, 1'b1, 32'sd0, -8'sd128, -8'sd128, 32'sd3175, "Negative x negative accumulation");

        // TEST 5: Hold saat mac_en = 0 (tetap 3175)
        run_cycle(1'b0, 1'b0, 1'b0, 32'sd0, 8'sd99, 8'sd99, 32'sd3175, "Accumulator hold");

        // TEST 6: Clear accumulator -> 0
        run_cycle(1'b1, 1'b0, 1'b0, 32'sd0, 8'sd0, 8'sd0, 32'sd0, "Accumulator clear");

        // TEST 7: Batas positif maksimum -> 127 * 127 = 16129
        run_cycle(1'b0, 1'b0, 1'b1, 32'sd0, 8'sd127, 8'sd127, 32'sd16129, "Maximum positive product");

        // TEST 8: Clear sebelum uji negatif
        run_cycle(1'b1, 1'b0, 1'b0, 32'sd0, 8'sd0, 8'sd0, 32'sd0, "Clear before negative boundary test");

        // TEST 9: Batas Negatif x Positif -> -128 * 127 = -16256
        run_cycle(1'b0, 1'b0, 1'b1, 32'sd0, -8'sd128, 8'sd127, -32'sd16256, "Negative x positive boundary");

        // TEST 10: Clear
        run_cycle(1'b1, 1'b0, 1'b0, 32'sd0, 8'sd0, 8'sd0, 32'sd0, "Clear before positive x negative test");

        // TEST 11: Batas Positif x Negatif -> 127 * -128 = -16256
        run_cycle(1'b0, 1'b0, 1'b1, 32'sd0, 8'sd127, -8'sd128, -32'sd16256, "Positive x negative boundary");

        // TEST 12: Clear
        run_cycle(1'b1, 1'b0, 1'b0, 32'sd0, 8'sd0, 8'sd0, 32'sd0, "Clear before double negative test");

        // TEST 13: Batas Minimum x Minimum -> -128 * -128 = 16384
        run_cycle(1'b0, 1'b0, 1'b1, 32'sd0, -8'sd128, -8'sd128, 32'sd16384, "Negative minimum x negative minimum");

        // TEST 14: Hold setelah perkalian batas
        run_cycle(1'b0, 1'b0, 1'b0, 32'sd0, 8'sd10, 8'sd10, 32'sd16384, "Hold after boundary multiplication");

        // TEST 15: Prioritas tertinggi acc_clear (clear + load + mac aktif bersamaan -> 0)
        run_cycle(1'b1, 1'b1, 1'b1, 32'sd777, 8'sd2, 8'sd3, 32'sd0, "Clear priority over load and MAC");

        // TEST 16: Prioritas acc_load atas mac_en (load + mac aktif bersamaan -> -1234)
        run_cycle(1'b0, 1'b1, 1'b1, -32'sd1234, 8'sd6, 8'sd5, -32'sd1234, "Load priority over MAC");

        // TEST 17: Akumulasi setelah load -> -1234 + (6 * 5) = -1204
        run_cycle(1'b0, 1'b0, 1'b1, 32'sd0, 8'sd6, 8'sd5, -32'sd1204, "MAC after bias load");

        // TEST 18: Reset asinkron saat accumulator bernilai non-nol
        @(negedge clk);
        rst_n = 1'b0;
        #1;
        check_value(32'sd0, "Reset during nonzero accumulation");

        // RINGKASAN HASIL AKHIR
        $display("");
        $display("========================================");
        $display("MAC UNIT TEST SUMMARY");
        $display("========================================");
        $display("Total checks : %0d", checks);
        $display("Total errors : %0d", errors);

        if (errors == 0) begin
            $display("MAC UNIT TEST: PASS");
            $display("Signed multiplication: PASS");
            $display("INT32 accumulation: PASS");
            $display("Bias loading: PASS");
            $display("Accumulator control: PASS");
            $display("INT8 boundary cases: PASS");
            $finish;
        end else begin
            $fatal(1, "MAC UNIT TEST: FAIL");
        end
    end

endmodule

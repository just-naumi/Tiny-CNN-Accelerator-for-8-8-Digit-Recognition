# Tiny CNN Accelerator untuk Pengenalan Digit 8×8 (INT8)

Akselerator perangkat keras **Convolutional Neural Network (CNN)** berukuran kecil untuk klasifikasi angka tulisan tangan **0–9** (citra 8×8 *grayscale*), dirancang sebagai **Tugas Besar ACK3DAB3 — Aplikasi Sistem Digital (S1 Teknik Komputer, Telkom University)**.

Seluruh *core* ditulis dalam **pure Verilog-2001** yang **100% portabel** (tanpa primitif/IP vendor, tanpa SRAM makro, tanpa `$readmemh`) sehingga kode RTL yang sama berjalan tanpa perubahan di:
- **Simulasi**: ModelSim (`-vlog01compat`) & Icarus Verilog (`-g2001`)
- **FPGA**: Intel Quartus Prime 25.1std (Cyclone V `5CSEMA5F31A7`)
- **ASIC (RTL-to-GDSII)**: LibreLane Classic (PDK **Sky130A**, `sky130_fd_sc_hd`)

---

## 🎯 Fokus Utama Desain: Optimasi Area
1. **1× Shared MAC Unit** (`src/mac_unit.v`) — multiplier murni **signed 8×8 → INT32** yang dipakai bergantian (*time-multiplexed*) oleh layer *Convolution* (`648` op) dan *Fully Connected* (`180` op).
2. **Hardwired Constant Weight ROM** (`src/weight_rom.v`) — seluruh **210 parameter** terkuantisasi ditanam sebagai konstanta `case` (**0 flip-flop, 0 SRAM, tanpa `$readmemh`**).
3. **Streaming `fully_connected` → `argmax`** (`src/fully_connected.v`) — menghapus *score buffer* `10×32-bit` sehingga menghemat **320 flip-flop + mux 10:1 32-bit**.
4. **Aritmetika Hemat Gate** — pengalamatan *shift-add* di `convolution.v` (tanpa multiplier alamat) serta *early zero-clamp* & saturasi (`>= 60129`) di `relu.v` sehingga multiplier konstan hanya `16×23-bit`.

---

## 🏗️ Arsitektur Sistem

![Diagram Blok Sistem](docs/system_block_diagram.png)

### Alur Pipeline (210 Parameter)
```text
Input Image (8×8×1, 64 piksel INT8 [0..127])
  └─▶ Convolution 3×3 (2 filter, stride 1, valid) ──▶ 6×6×2 (72 nilai INT32)
        └─▶ ReLU + Requantization (×4553684 >> 31) ─▶ 6×6×2 (72 nilai INT8 [0..127])
              └─▶ MaxPool 2×2 (stride 2) ───────────▶ 3×3×2 (18 fitur INT8)
                    └─▶ Fully Connected (18 → 10) ──▶ 10 skor kelas (INT32, streaming)
                          └─▶ Argmax (tie-break) ───▶ Prediksi digit 0–9
```

| Layer | Perhitungan | Jumlah Parameter |
|---|---|---:|
| Convolution weights | 2 × 3 × 3 | 18 |
| Convolution bias | 2 | 2 |
| Fully Connected weights | 18 × 10 | 180 |
| Fully Connected bias | 10 | 10 |
| **Total** | | **210** |

---

## 📂 Struktur Repositori

```text
Tiny-CNN-Accelerator-for-8-8-Digit-Recognition/
├── src/                  # Core RTL portabel pure Verilog-2001 (8 modul)
│   ├── cnn_top.v
│   ├── weight_rom.v
│   ├── mac_unit.v
│   ├── convolution.v
│   ├── relu.v
│   ├── max_pool.v
│   ├── fully_connected.v
│   └── argmax.v
├── tb/                   # Pure testbench (7 unit TB + top-level TB + coverage + VCD)
│   ├── tb_weight_rom.v
│   ├── tb_mac_unit.v
│   ├── tb_convolution.v
│   ├── tb_relu.v
│   ├── tb_max_pool.v
│   ├── tb_fully_connected.v
│   ├── tb_argmax.v
│   ├── tb_cnn_top.v
│   ├── fsm_coverage_monitor.vh
│   ├── run_modelsim.do
│   ├── open_modelsim_gui.do
│   ├── test_vectors/
│   └── waveforms/
├── model/                # Notebook pipeline lengkap & artefak kuantisasi
│   ├── tiny_cnn_8x8_pipeline.ipynb
│   └── artifacts/
├── fpga/                 # Project Quartus 25.1std, wrapper DE1-SoC (5CSEMA5F31C6N), SDC, .sof
│   ├── cnn_fpga_wrapper.v
│   ├── cnn_top.qpf / .qsf / .sdc
│   ├── de1_soc_demo_wrapper.v
│   ├── de1_soc_image_rom.v
│   ├── de1_soc_demo.qpf / .qsf / .sdc
│   └── output_files/
├── librelane/            # Konfigurasi & hasil final signoff GDSII (Sky130A)
│   ├── config.json
│   ├── cnn_accelerator/sdc/
│   └── runs/cnn_v3_clean_signoff/
└── docs/                 # Spesifikasi, analisis, diagram blok, & screenshot hasil
```

---

## 🔄 Finite State Machine (FSM)
Total terdapat **5 FSM (22 state)** di seluruh desain — tiga di antaranya memiliki **≥ 4 state** sesuai aturan tugas besar:

| Modul | Jumlah State | Daftar State |
|---|---:|---|
| `cnn_top` | **5** | `IDLE`, `LOAD_IMAGE`, `START_PIPELINE`, `RUN_CNN`, `DONE` |
| `convolution` | **6** | `IDLE`, `BIAS_LOAD`, `MAC_EXEC`, `OUTPUT`, `NEXT_PIXEL`, `DONE` |
| `fully_connected` | **6** | `IDLE`, `LOAD_FEATURES`, `BIAS_LOAD`, `MAC_EXEC`, `OUTPUT_SCORE`, `DONE` |
| `argmax` | 3 | `IDLE`, `COLLECT`, `DONE` |
| `max_pool` | 2 | `COLLECT`, `POOL` |

| FSM Utama (`cnn_top` — 5 State) | FSM Convolution (6 State) |
| :---: | :---: |
| ![FSM cnn_top](docs/quartus_fsm_cnn_top.png) | ![FSM convolution](docs/quartus_fsm_convolution.png) |

| FSM Fully Connected (6 State) | FSM Argmax (3 State) |
| :---: | :---: |
| ![FSM fully_connected](docs/quartus_fsm_fully_connected.png) | ![FSM argmax](docs/quartus_fsm_argmax.png) |

---

## ✅ Verifikasi Fungsional (ModelSim 10.5b)
Seluruh **8 testbench** (`-vlog01compat`) lulus **PASS** dengan **`0 errors, 0 warnings`**:

| Testbench | Cakupan Pengujian | Status |
|---|---|---|
| `tb_weight_rom.v` | 210/210 bobot & bias vs `.mem` + *out-of-bounds* | **PASS** |
| `tb_mac_unit.v` | Reset, clear, bias load, hold, prioritas, ekstrem signed | **PASS** |
| `tb_convolution.v` | 72/72 output accumulator INT32 vs golden model | **PASS** |
| `tb_relu.v` | Clamp negatif, saturasi `60129`, backpressure, 72/72 golden | **PASS** |
| `tb_max_pool.v` | 18/18 output 2×2 max pooling vs golden model | **PASS** |
| `tb_fully_connected.v` | 10/10 skor kelas *streaming* vs golden model | **PASS** |
| `tb_argmax.v` | Tie-break indeks terendah, skor negatif, golden image 0 | **PASS** |
| `tb_cnn_top.v` | **360/360 gambar uji**, FSM **22/22 state**, audit shared MAC (`233,280` Conv + `64,800` FC, `0` overlap) | **PASS** |

![ModelSim Waveform dan Transcript PASS](docs/modelsim_tb_cnn_top_pass.png)

### Cara Menjalankan Simulasi
```powershell
# Menjalankan seluruh 8 testbench (batch mode)
vsim -c -do tb/run_modelsim.do

# Membuka ModelSim GUI dengan waveform tb_cnn_top
vsim -do tb/open_modelsim_gui.do
```

---

## ⚡ Hasil Implementasi FPGA (Quartus Prime 25.1std)
Target: **Intel Cyclone V `5CSEMA5F31A7`** (mode `Aggressive Area`, target clock `10 MHz / 100 ns`):

| Quartus Flow Summary | RTL Viewer (`cnn_top`) |
| :---: | :---: |
| ![Quartus Flow Summary](docs/quartus_flow_summary.png) | ![Quartus RTL Viewer](docs/quartus_rtl_viewer.png) |

| Chip Planner | Fmax Summary (`55.72 MHz`) |
| :---: | :---: |
| ![Quartus Chip Planner](docs/quartus_chip_planner.png) | ![Quartus Fmax Summary](docs/quartus_fmax_summary.png) |

| Setup Summary (Slack `+82.052 ns`) | Wrapper DE1-SoC (`de1_soc_demo_wrapper`) |
| :---: | :---: |
| ![Quartus Setup Summary](docs/quartus_setup_summary.png) | ![RTL Viewer Wrapper DE1-SoC](docs/quartus_rtl_viewer_wrapper.png) |

### Demo Live pada Board Terasic DE1-SoC (`5CSEMA5F31C6N`)
Pengujian langsung di perangkat keras menggunakan project `fpga/de1_soc_demo.qpf` (`50 MHz` onboard clock):
- **Resource**: `779 / 32,070` ALMs (`2%`), `1,210` register, `31 / 457` pin (`7%`), `2` DSP, `0` PLL
- **Timing**: Fmax **`74.12 MHz`** (Slow 85 °C) / **`74.98 MHz`** (Slow 0 °C), setup slack **`+6.508 ns`**, hold slack **`+0.172 ns`**
- **Hasil Uji**: **10/10 digit (`0`–`9`)** diprediksi benar (`HEX5 == HEX0`, `LEDR[0]` *done*, `LEDR[9]` *match*) dalam `1.148` siklus clock (~`23 µs` @ 50 MHz).

| Quartus Programmer (`100% Successful`) | Input Digit `3` — Tekan `KEY1` |
| :---: | :---: |
| ![Quartus Programmer DE1-SoC](docs/quartus_programmer_de1_soc_success.png) | ![DE1-SoC Input 3](docs/fpga_de1_soc_demo_input_3_start.jpg) |

| Prediksi Digit `3` — `MATCH` (`LEDR0` & `LEDR9` ON) | Prediksi Digit `9` — `MATCH` (`LEDR0` & `LEDR9` ON) |
| :---: | :---: |
| ![DE1-SoC Digit 3 Match](docs/fpga_de1_soc_demo_digit_3_match.jpg) | ![DE1-SoC Digit 9 Match](docs/fpga_de1_soc_demo_digit_9_match.jpg) |

```powershell
# Compile & upload bitstream demo DE1-SoC (5CSEMA5F31C6N)
cd fpga
quartus_sh --flow compile de1_soc_demo
quartus_pgm -m jtag -o "p;output_files\de1_soc_demo.sof@2"
```

---

## 🔬 Hasil ASIC RTL-to-GDSII (LibreLane — Sky130A)
Run final **`cnn_v3_clean_signoff`** selesai **80/80 tahap** dengan **DRC `0`, LVS `0`, Antenna `0`, dan Lint `0` warning**:

| Layout 2D OpenROAD | GDS 3D — Tampilan Atas |
| :---: | :---: |
| ![OpenROAD Layout](docs/openroad_layout.png) | ![GDS 3D Top View](docs/gds_3d_top_view.png) |

| GDS 3D — Perspektif Layer Sky130 (`substrate` – `met5`) |
| :---: |
| ![GDS 3D Perspective](docs/gds_3d_perspective.png) |

---

## 📊 Perbandingan FPGA vs. ASIC

| Parameter | FPGA — Cyclone V (`5CSEMA5F31A7`) | ASIC — Sky130A (`cnn_v3_clean_signoff`) |
|---|---|---|
| **Tool Flow** | Quartus Prime 25.1std (`Aggressive Area`) | LibreLane Classic (Yosys + OpenROAD + Magic/KLayout) |
| **Target Clock** | `10.00 MHz` (`100.0 ns`) | `10.00 MHz` (`100.0 ns`) |
| **Resource / Sel** | `744 / 32,070` ALMs (`2%`), `1,231` FF, `2` DSP, `126` RAM bit | `10,905` std cells (`104,251 µm²`), `0` SRAM macro |
| **Area Core / Die** | Chip tetap (`2%` ALM terpakai) | Core **`155,480 µm²`** / Die **`168,765 µm²`** (`67.1%` util) |
| **Jumlah Pin I/O** | `24 / 457` (`5%`) | `24` pin |
| **Wirelength** | — | `273,243 µm` |
| **Worst Setup Slack** | **`+82.052 ns`** *(Slow -40 °C)* | **`+55.478 ns`** *(Slow 100 °C, 1.60 V)* |
| **Worst Hold Slack** | **`+0.167 ns`** *(Fast -40 °C)* | **`+0.255 ns`** |
| **Fmax** | **`55.72 MHz`** *(Slow -40 °C)* | ~`22.46 MHz` *(termasuk 2×20 ns I/O delay SDC)* |
| **Total Power** | — | **`1.184 mW`** |
| **Signoff Fisik** | `0` compile errors | **DRC `0`, LVS `0`, Antenna `0`, Lint `0` warning** |

---

## 🛠️ Cara Menjalankan Ulang LibreLane (WSL)
```bash
cd /mnt/d/CNNChipDesign
./librelane-devshell-x86_64.AppImage librelane -f classic --run-tag cnn_v3_clean_signoff -j 2 librelane/config.json
```

Membuka layout GDS di KLayout (Windows dengan layer Sky130 `.lyp`):
```powershell
D:\KLayout\klayout_app.exe -l D:\tmp\sky130A.lyp D:\CNNChipDesign\librelane\runs\cnn_v3_clean_signoff\final\gds\cnn_top.gds
```

---

## 📌 Status Progres
- [x] Pipeline model & kuantisasi (`model/tiny_cnn_8x8_pipeline.ipynb`)
- [x] Core RTL pure Verilog-2001 teroptimasi area (`src/`)
- [x] 8/8 testbench self-checking PASS di ModelSim & Icarus (`tb/`)
- [x] Sintesis & timing closure Quartus Prime 25.1std (`fpga/`)
- [x] RTL-to-GDSII signoff bersih di LibreLane Sky130A (`librelane/`)
- [x] Dokumentasi visual (diagram blok, FSM, ModelSim, Quartus, OpenROAD, GDS 3D, demo FPGA DE1-SoC)
- [x] Pin mapping & demo langsung di board FPGA asli (Terasic DE1-SoC `5CSEMA5F31C6N`)
- [x] Draf laporan lengkap BAB I–VII (`docs/Laporan_Akhir_Tiny_CNN_8x8.docx`)
- [ ] Finalisasi NIM/anggota, Daftar Isi otomatis Word & presentasi W14–16

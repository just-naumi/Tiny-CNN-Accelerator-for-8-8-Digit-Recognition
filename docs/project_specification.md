# Project Specification — Version 1.0 (Locked)

## Tiny CNN Accelerator for 8×8 Digit Recognition

- **Theme**: AI Accelerator & CNN
- **Application**: Handwritten digit recognition (0–9)
- **Development Approach**: Software simulation first (portable core separated from platform wrapper)
- **Team Size**: 3 members
  - Member 1: Python model, dataset, training, quantization, weight export
  - Member 2: SystemVerilog RTL, datapath, Shared MAC, core integration
  - Member 3: Golden model, self-checking testbench, simulation, waveform verification

---

## 1. System Overview & Scope

### Included in v1.0
- Hardware accelerator digital for **CNN inference only** (training performed in Python)
- 8×8 grayscale input image (64 pixels)
- 10-class digit classification (0–9)
- Fixed-point INT8 arithmetic with Signed INT32 accumulator
- 2 convolution filters (3×3, stride 1, no padding)
- Shared MAC baseline architecture
- Weights and biases stored as RTL constants (`weight_rom.sv`)
- Software simulation verification (Icarus Verilog + GTKWave)
- Future ASIC implementation target: LibreLane (Sky130 PDK)

### Excluded from v1.0
- On-chip / hardware training
- Large-resolution images or general object classification
- Floating-point arithmetic
- Large parallel MAC arrays
- External SRAM macros or vendor-specific IP inside the core

---

## 2. Dataset & Preprocessing

- **Dataset**: Scikit-learn Digits Dataset (`sklearn.datasets.load_digits()`)
- **Input Size**: 8×8 pixels (64 values), pixel range 0–16
- **Classes**: 10 classes (0–9)
- **Split**: 80% training / 20% testing with fixed `random_state` for reproducibility
- **Quantization**: Normalized input pixels mapped to signed INT8 range `[0, 127]`

---

## 3. CNN Architecture

```
Input Image (8×8×1, 64 pixels)
  └─▶ Convolution 3×3 (2 filters, stride 1, no padding) ──▶ 6×6×2
        └─▶ ReLU (max(0, x)) + Requantization ──────────▶ 6×6×2
              └─▶ Max Pooling 2×2 (stride 2) ───────────▶ 3×3×2
                    └─▶ Flatten ────────────────────────▶ 18 features
                          └─▶ Fully Connected (18 → 10) ▶ 10 scores
                                └─▶ Argmax ─────────────▶ Class 0–9
```

### Parameter Count (Total: 210)
| Layer | Calculation | Parameters |
|---|---|---|
| Conv weights | 2 × 3 × 3 | 18 |
| Conv bias | 2 | 2 |
| FC weights | 18 × 10 | 180 |
| FC bias | 10 | 10 |
| **Total** | | **210** |

---

## 4. Arithmetic & Data Formats

| Component | Format |
|---|---|
| Input pixel | Signed INT8 (`[0, 127]`) |
| Weight | Signed INT8 |
| Bias | Signed INT32 |
| Multiplication product | Signed INT16 |
| Accumulator | Signed INT32 |
| Activation after requantization | Signed INT8 |
| FC output score | Signed INT32 |

*Note: Exact quantization scales, rounding rules, and saturation behavior will be finalized after Python model training and matched identically between the Python golden model and RTL.*

---

## 5. Hardware Microarchitecture & Core Interface

- **MAC Architecture**: Shared MAC (1 MAC unit shared across Conv and FC layers)
  - Conv workload: 2 × 6 × 6 × 9 = 648 MAC ops
  - FC workload: 10 × 18 = 180 MAC ops
  - Total arithmetic ops: 828 MAC ops (excluding control/overhead cycles)
- **Controller**: FSM (`IDLE` → `LOAD` → `CONV` → `POOL` → `FC` → `ARGMAX` → `DONE`)

### Core Interface (`tiny_cnn_core`)
| Signal | Direction | Description |
|---|---|---|
| `clk` | Input | System clock |
| `rst_n` | Input | Active-low reset |
| `start` | Input | Start inference |
| `pixel_in` | Input | Signed INT8 pixel data |
| `pixel_valid` | Input | Input pixel valid |
| `pixel_ready` | Output | Core ready to accept pixel |
| `class_out` | Output | Predicted class (0–9) |
| `done` | Output | Inference complete (`class_out` valid) |

---

## 6. Target PPA & Tooling

| Parameter | Target / Decision |
|---|---|
| Clock target | 10 MHz (100 ns period) |
| PPA priority | Area first, then timing |
| RTL language | SystemVerilog |
| Simulator | Icarus Verilog (`iverilog` / `vvp`) |
| Waveform viewer | GTKWave |
| Golden model | Python (exact integer/quantized match with RTL) |
| ASIC flow (next stage) | LibreLane |
| Initial PDK | Sky130 |

---

## 7. Planned Directory & Module Structure

```
Chip Design/
├── docs/
│   └── project_specification.md
├── model/
│   ├── train_cnn.py
│   ├── evaluate_model.py
│   ├── quantize_model.py
│   └── export_weights.py
├── src/
│   ├── tiny_cnn_core.sv
│   ├── control_fsm.sv
│   ├── input_buffer.sv
│   ├── weight_rom.sv
│   ├── mac_unit.sv
│   ├── convolution.sv
│   ├── relu.sv
│   ├── max_pool.sv
│   ├── fully_connected.sv
│   └── argmax.sv
├── tb/
│   ├── tb_tiny_cnn.sv
│   ├── golden_model.py
│   ├── test_vectors/
│   └── waveforms/
├── fpga/
│   └── (vendor wrapper, constraints, bitstream, and demo evidence)
└── librelane/
    ├── config.json
    └── runs/
```

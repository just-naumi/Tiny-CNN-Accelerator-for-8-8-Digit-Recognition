# LibreLane PPA and Signoff Archive

## Final candidate

The retained full PnR run is `cnn_rtl_patch_candidate_pnr_v1` on Sky130A with
`sky130_fd_sc_hd` and a 100 ns clock target. Its raw reports remain under
[`librelane/runs/cnn_rtl_patch_candidate_pnr_v1`](../librelane/runs/cnn_rtl_patch_candidate_pnr_v1/).

| Metric | Baseline `cnn_full_pnr_v1` | Candidate `cnn_rtl_patch_candidate_pnr_v1` | Change |
|---|---:|---:|---:|
| Core area (µm²) | 201,700 | 178,615 | −11.45% |
| Die area (µm²) | 217,314 | 193,879 | −10.78% |
| Standard-cell area (µm²) | 132,132 | 120,720 | −8.64% |
| Estimated total power (mW) | 1.358878 | 1.364657 | +0.43% |
| Worst setup slack (ns) | 54.210330 | 55.468840 | +1.258510 |
| Worst hold slack (ns) | 0.227554 | 0.240443 | +0.012889 |
| Max-slew violations | 186 | 170 | −16 |
| Max-cap violations | 18 | 16 | −2 |
| Max-fanout violations | 73 | 71 | −2 |
| Magic DRC errors | 0 | 0 | 0 |
| KLayout DRC errors | 0 | 0 | 0 |
| LVS errors / device / net differences | 0 / 0 / 0 | 0 / 0 / 0 | 0 |
| Antenna-violating nets / pins | 0 / 0 | 0 / 0 | 0 |

Area figures are in µm² (for example, candidate core area is 0.178615 mm²).
Power is converted from the `power__total` metric in watts to milliwatts.

The candidate improves area and timing slack against the baseline, while total
estimated power is slightly higher. Positive setup and hold slack and zero
DRC/LVS/antenna errors do not mean every electrical check passes: the candidate
still reports 170 max-slew, 16 max-cap, and 71 max-fanout violations. These
residual violations must be reported and explained.

## Historical-run caveat

The candidate's `resolved.json` records source files from the former
`/mnt/d/CNNChipDesign/rtl/` tree and
`/mnt/d/CNNChipDesign/build/cnn_top_before_pixel_ready_opt.sv`. The repository's
current [`librelane/config.json`](../librelane/config.json) instead points to
`src/`. Treat the retained PnR as historical evidence for the source snapshot
recorded in that run; do not claim it was generated from the current `src/`
files, and do not rerun the old configuration as-is.

## Preserved comparison evidence

The full baseline run was removed from the GitHub run tree only after copying
its final metrics and selected analysis/signoff reports into
[`docs/librelane_archive/`](./librelane_archive/):

- [`cnn_full_pnr_v1_metrics.json`](./librelane_archive/cnn_full_pnr_v1_metrics.json)
- [`cnn_full_pnr_v1_yosys_stat.rpt`](./librelane_archive/cnn_full_pnr_v1_yosys_stat.rpt)
- [`cnn_full_pnr_v1_sta_summary.rpt`](./librelane_archive/cnn_full_pnr_v1_sta_summary.rpt)
- [`cnn_full_pnr_v1_magic_drc.rpt`](./librelane_archive/cnn_full_pnr_v1_magic_drc.rpt)
- [`cnn_full_pnr_v1_klayout_drc.json`](./librelane_archive/cnn_full_pnr_v1_klayout_drc.json)
- [`cnn_full_pnr_v1_lvs.rpt`](./librelane_archive/cnn_full_pnr_v1_lvs.rpt)

The synthesis-only `cnn_rtl_patch_candidate_synth_v3` run is also reduced to
its final metrics and Yosys statistics:

- [`cnn_rtl_patch_candidate_synth_v3_metrics.json`](./librelane_archive/cnn_rtl_patch_candidate_synth_v3_metrics.json)
- [`cnn_rtl_patch_candidate_synth_v3_metrics.csv`](./librelane_archive/cnn_rtl_patch_candidate_synth_v3_metrics.csv)
- [`cnn_rtl_patch_candidate_synth_v3_yosys_stat.rpt`](./librelane_archive/cnn_rtl_patch_candidate_synth_v3_yosys_stat.rpt)

That synthesis snapshot reports 7,124 cells, 89,867.44 area units, zero
unmapped cells, zero inferred latches, and 447 lint warnings. It is a
synthesis-only result and is not directly comparable to the final PnR metrics.

## Run retention

Keep the complete `cnn_rtl_patch_candidate_pnr_v1` run. Remove the older
floorplan, precheck, experimental synthesis, and pixel-ready runs from the
published `librelane/runs/` tree. The baseline and synthesis-v3 evidence listed
above remains in `docs/librelane_archive/`; local run folders are retained.

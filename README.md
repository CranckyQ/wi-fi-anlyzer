# wifianalyzer



MATLAB project for demodulating captured 802.11 b/g/n transmissions (Gage CompuScope `WIFI_CH1_01` … `03`).



> **Scope:** PHY through SIGNAL field + native PSDU/MAC/IP parse. Lab handout: `docs/moodle_laborversuch_wifi_sdr.md`.



## Quick start



```matlab

setup_captures          % optional: copy .dat from Downloads → data/

quick_check('02')       % burst + IF preview

run_capture('02')       % full pipeline (default 50 ms)

main                    % uses cfg.capture_id in config.m

```



Captures are found in `data/` or `cfg.downloads_dir`. Edit `config.m` for capture ID, sample count, and tuning.



Large files: use `split_raw_capture` (see lab doc), set `cfg.filename` to a chunk, then `main`.



## Project layout



```

main.m  run_capture.m  run_analysis.m  makeit.m  config.m  setup_captures.m  quick_check.m

src/    — load, IF detect, baseband, burst/STS, OFDM demod, SIGNAL + payload decode

data/   — WIFI_CH1_XX.dat

results/ — overview.png, analysis_CH1_XX.mat

```



## Pipeline



`load_raw_data` → `detect_center_frequency` → `shift_to_baseband` (windowed-sinc LPF) → `segment_packets` → `demodulate_packets` → `parse_signal_field` + `decode_psdu_native` → MAC/IP summary.



## Low SNR: payload FEC + FCS



At weak captures (~−115 dBV), **SIGNAL** often decodes while **FCS fails** — the Viterbi chain needs more reliable LLRs than the header (always BPSK 6 Mbps).



**Hardware (best fix)**



- Increase front-end gain / move antenna closer.

- Re-record; aim for a clear STS peak (correlation **> 0.3** in the log).



**Software (`config.m`)**



| Parameter | Purpose |

|---|---|

| `cfg.cf_prefer_expected_if = true` | Mix at lab IF 47 MHz (avoids spur at ~41 MHz) |

| `cfg.bb_bw_hz = 10e6` | Tight 10 MHz LPF before 20 MS/s |

| `cfg.sts_peak_min = 0.25` | Allow sync on weak STF |

| `cfg.cfo_fine_span_hz = 80e3` | Fine CFO search < subcarrier spacing |

| `cfg.payload_soft_only = true` | Soft LLRs (not hard slices) |

| `cfg.payload_llr_scales = [0.5 1 2 4]` | Search noise scaling for Viterbi |

| `cfg.payload_llr_clip = 12` | Stabilize extreme LLRs |



**If FCS still fails**



1. Set ESP32 / AP to **lower MCS** (6 or 12 Mbps) — much more robust than 54 Mbps 64-QAM.

2. Install **Communications Toolbox** — uses `viterbi_decode_comm` when available.

3. Install **WLAN Toolbox** — set `cfg.try_wlan_toolbox = true` for `wlanPacketRecover`.

4. Inspect constellations: `plot_constellations(results, cfg)` after `run_capture`.



**Expectations**



- ~152 µs bursts → often `length_implausible` (ACK/control, no full DATA).

- 64-QAM payload at very low SNR may never pass FCS without better capture or WLAN Toolbox.



## Key `config.m` defaults



| Parameter | Default | Notes |

|---|---|---|

| `cfg.expected_if_hz` | `47e6` | Lab downconversion IF |

| `cfg.cf_prefer_expected_if` | `true` | Override bad auto peak |

| `cfg.bb_bw_hz` | `10e6` | Baseband LPF |

| `cfg.burst_train_gap_us` | `20` | Do not merge across SIFS |

| `cfg.num_samples` | `50e6` | 50 ms @ 1 GS/s |



## Requirements



- MATLAB R2021b+

- Optional: Signal Processing Toolbox (`firpm`), Communications Toolbox (Viterbi), WLAN Toolbox (full MAC)



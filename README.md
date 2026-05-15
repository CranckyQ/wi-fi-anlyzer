# wifianalyzer

MATLAB project for demodulating captured 802.11 b/g/n transmissions.

## Signal parameters

| Parameter | Value |
|---|---|
| ADC sample rate | 1 GS/s |
| ADC word width | int16 |
| Input range | ±2 V (configurable) |
| Downconversion | Real IF — center frequency unknown, auto-detected |
| Bandwidth | up to 500 MHz (Nyquist at 1 GS/s) |
| WiFi standard | 802.11 b/g/n (20 MHz channel, OFDM) |

## Project structure

```
wifianalyzer/
├── main.m                             ← Entry point — run this
├── config.m                           ← All tunable parameters
├── wifianalyzer.code-workspace
├── src/
│   ├── load_raw_data.m                ← Step 1: int16 → volts, DC removal
│   ├── detect_center_frequency.m     ← Step 2: FFT peak search
│   ├── shift_to_baseband.m           ← Step 3: freq shift + LPF + decimate
│   ├── segment_packets.m             ← Step 4: burst detection
│   ├── demodulate_packets.m          ← Step 5: OFDM demodulation
│   ├── parse_signal_field.m          ← Step 6: SIGNAL field Viterbi decode
│   ├── print_signal_summary.m        ← Console table of all SIGNAL results
│   ├── plot_overview.m               ← Diagnostic 4-panel figure
│   └── plot_constellations.m         ← Per-packet constellation + EVM
├── data/                              ← Put your .dat files here
└── results/                           ← Figures and MAT files saved here
```

## Quick start

1. Open `wifianalyzer.code-workspace` in VS Code.
2. Edit `config.m` — set `cfg.filename` to your `.dat` file path.
3. Run `main.m` (press **Ctrl+Shift+B** or use the MATLAB terminal).

## Processing pipeline

```
int16 binary file
      │
      ▼
load_raw_data.m
  • fread int16 → scale to volts
  • subtract DC offset
      │
      ▼
detect_center_frequency.m
  • Hann-windowed FFT (first 2 MS of data)
  • Smooth spectrum, search 10–490 MHz
  • Parabolic interpolation for sub-bin accuracy
      │  fc [Hz]
      ▼
shift_to_baseband.m
  • Multiply by e^{−j2π·fc·t}   →  complex IQ at 0 Hz
  • FIR low-pass filter (Parks-McClellan, ~60 dB stopband)
  • Decimate to 40 MS/s (configurable)
      │  complex IQ @ fs_bb
      ▼
segment_packets.m
  • Instantaneous power envelope (smoothed)
  • Adaptive threshold (noise + 35% of dynamic range)
  • Binary ON/OFF mask, gap bridging, min-duration filter
  • Returns cell array of IQ vectors, one per packet
      │  {packets}
      ▼
demodulate_packets.m
  • Coarse CFO correction (short preamble autocorrelation)
  • Channel estimation from long training sequence (LTS)
  • OFDM symbol extraction: strip CP → 64-point FFT
  • One-tap equalization per subcarrier
  • Calls parse_signal_field on symbol 0 (the SIGNAL symbol)
  • Returns constellation points [48 data subcarriers × N payload symbols]
      │  results struct array
      ▼
parse_signal_field.m  (called per packet inside demodulate_packets)
  • Reads first OFDM symbol (always BPSK R=1/2)
  • Computes soft LLRs from equalized subcarriers
  • Runs rate-1/2 K=7 Viterbi decoder (g0=133₈, g1=171₈)
  • Extracts RATE[4], RESERVED[1], LENGTH[12], PARITY[1], TAIL[6]
  • Looks up data rate (6/9/12/18/24/36/48/54 Mbps)
  • Computes expected number of payload OFDM symbols
  • Validates parity bit and tail bits
      │
      ▼
print_signal_summary   — tabular console output
plot_constellations    — scatter + EVM per packet
plot_overview          — 4-panel diagnostic figure
```

## SIGNAL field detail

The SIGNAL symbol is the first OFDM symbol after the 16 µs preamble. It is
**always transmitted at 6 Mbps (BPSK, R=1/2)** regardless of the payload rate.

```
 Bits  0– 3   RATE    (4 bits)  → encodes 6/9/12/18/24/36/48/54 Mbps
 Bit   4       RESERVED
 Bits  5–16   LENGTH  (12 bits) → PSDU byte count
 Bit  17       PARITY  (even parity, bits 0–16)
 Bits 18–23   TAIL    (6 zero bits, flushes the Viterbi trellis)
```

Rate encoding (IEEE 802.11-2020 Table 17-6):

| RATE bits | Rate | Modulation | Code rate |
|---|---|---|---|
| 1101 | 6 Mbps | BPSK | 1/2 |
| 1111 | 9 Mbps | BPSK | 3/4 |
| 0101 | 12 Mbps | QPSK | 1/2 |
| 0111 | 18 Mbps | QPSK | 3/4 |
| 1001 | 24 Mbps | 16-QAM | 1/2 |
| 1011 | 36 Mbps | 16-QAM | 3/4 |
| 0001 | 48 Mbps | 64-QAM | 2/3 |
| 0011 | 54 Mbps | 64-QAM | 3/4 |

## Configuration reference (`config.m`)

| Parameter | Default | Description |
|---|---|---|
| `cfg.filename` | `''` | Path to int16 binary file |
| `cfg.fs` | `1e9` | ADC sample rate [Hz] |
| `cfg.input_range_mv` | `2000` | ADC ±full-scale [mV] |
| `cfg.cf_detect_samples` | `2e6` | Samples for spectrum analysis |
| `cfg.cf_search_min_hz` | `10e6` | Lower search bound [Hz] |
| `cfg.cf_search_max_hz` | `490e6` | Upper search bound [Hz] |
| `cfg.bb_bw_hz` | `25e6` | Baseband LPF cutoff [Hz] |
| `cfg.bb_downsample_rate` | `40e6` | Target sample rate after decimation |
| `cfg.burst_smooth_us` | `1.0` | Envelope smoothing window [µs] |
| `cfg.burst_threshold_rel` | `0.35` | Threshold relative position (0–1) |
| `cfg.burst_min_dur_us` | `20.0` | Minimum valid burst [µs] |
| `cfg.burst_max_gap_us` | `4.0` | Gap bridging width [µs] |

## Requirements

- MATLAB R2021b or newer
- Signal Processing Toolbox (for `firpmord`, `firpm`, `hilbert`)
- [MATLAB extension for VS Code](https://marketplace.visualstudio.com/items?itemName=MathWorks.language-matlab)

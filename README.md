# wifianalyzer

MATLAB project for demodulating captured 802.11 b/g/n transmissions.

> **Scope:** Zielarchitektur bis UDP; implementiert in MATLAB bis PHY inkl. SIGNAL-Feld, teilweise PSDU/MAC und IP/UDP-Parser (nur unverschlüsselter Traffic). Details: `docs/moodle_laborversuch_wifi_sdr.md`.

> **Zwei Aufnahme-Familien — nicht verwechseln.** Das Repo verarbeitet zwei
> grundverschiedene Datensätze mit getrennten Ketten:
>
> | | `WIFI_CH1_01..03` | `13073718` / `13086500` |
> |---|---|---|
> | Abtastrate | 1 GS/s | **500 MS/s** |
> | Trägerfrequenz | 47,783 MHz | **75,048 MHz** |
> | Modulation | OFDM (802.11g) | **DSSS (802.11b)** |
> | Verschlüsselung | WPA/CCMP | **keine** |
> | Config | `config.m` | `config_dsss.m` |
> | Einstieg | `run_capture('02')` | `run_dsss_lab('13073718.dat')` |
>
> Die OFDM-Kette ist auf die DSSS-Aufnahmen **nicht** anwendbar und umgekehrt.
> Details: `docs/DSSS_802_11b.md`.

## Signal parameters

### OFDM captures (`WIFI_CH1_01..03`)

| Parameter | Value |
|---|---|
| ADC sample rate | 1 GS/s |
| ADC word width | int16 |
| Input range | ±2 V (configurable) |
| Downconversion | Real IF — center frequency unknown, auto-detected |
| Bandwidth | up to 500 MHz (Nyquist at 1 GS/s) |
| WiFi standard | 802.11 g/n (20 MHz channel, OFDM) |

### DSSS captures (`13073718`, `13086500`)

| Parameter | Value | Wie ermittelt |
|---|---|---|
| ADC sample rate | **500 MS/s** | Chipraten-Scan (siehe unten) |
| ADC word width | int16, kein Header | Hexdump |
| Input range | ±2 V (86 % ausgesteuert) | Min/Max der Samples |
| Center frequency | **75,048 MHz** | Quadrieren → Ton bei 2·fc |
| Chip rate | 11 Mchip/s (Barker-11) | Korrelations-Scan |
| WiFi standard | **802.11b (DSSS)** | OFDM-STF-Autokorrelation = 0,10 |

## Project structure

```
wifianalyzer/
├── main.m                             ← Entry point — run this
├── run_capture.m                      ← main for capture 01/02/03
├── run_dsss_lab.m                     ← main for 802.11b DSSS captures
├── config_dsss.m                      ← DSSS parameters (fs=500 MS/s, fc=75 MHz)
├── quick_check.m                      ← Wifi_04-style burst + IF preview
├── step1_identify_packets.m           ← PDF Schritt 1: Envelope, 6 Pakete
├── step2_export_packets.m             ← PDF Schritt 2: .mat pro Paket
├── step3_demod_packet.m               ← PDF Schritt 3+4: ein Paket demodulieren
├── setup_captures.m                   ← Copy .dat files from Downloads → data/
├── run_analysis.m                     ← Shared pipeline
├── config.m                           ← All tunable parameters
├── wifianalyzer.code-workspace
├── src/
│   ├── apply_capture_cfg.m            ← Resolve WIFI_CH1_XX.dat path
│   ├── quick_burst_preview.m          ← Burst + spectrum plots (quick_check)
│   ├── load_raw_data.m                ← Step 1: int16 → volts, DC removal
│   ├── split_raw_capture.m            ← Utility: split multi-GB captures into chunks
│   ├── detect_center_frequency.m     ← Step 2: FFT peak search
│   ├── shift_to_baseband.m           ← Step 3: freq shift + LPF + decimate
│   ├── segment_packets.m             ← Step 4: burst detection
│   ├── demodulate_packets.m          ← Step 5: OFDM demodulation + PSDU
│   ├── parse_signal_field.m          ← Step 6: SIGNAL field Viterbi decode
│   ├── recover_psdu_wlan.m           ← PSDU via wlanNonHTDataRecover
│   ├── parse_mac_header.m            ← 802.11 MAC header parser
│   ├── parse_ip_udp.m                ← LLC/SNAP → IPv4 → UDP/TCP (open WiFi)
│   ├── check_fcs.m                   ← CRC-32 FCS check (frame integrity)
│   ├── bit_byte_utils.m              ← Shared LSB-first bit/byte helpers
│   ├── validate_signal_burst.m       ← Reject impossible SIGNAL lengths
│   ├── print_signal_summary.m        ← Console table of all SIGNAL results
│   ├── print_psdu_summary.m          ← PSDU / MAC / IP summary
│   ├── plot_overview.m               ← Diagnostic 4-panel figure
│   ├── plot_constellations.m         ← Per-packet constellation + EVM
│   │
│   │   ── 802.11b DSSS chain (separate from the OFDM chain above) ──
│   ├── estimate_carrier_dsss.m       ← Carrier via squaring (tone at 2·fc)
│   ├── identify_bursts_dsss.m        ← Burst detection (block max, no gap bridging)
│   ├── barker_despread.m             ← Barker-11 matched filter + chip timing
│   ├── descramble_11b.m              ← Self-synchronising descrambler x^7+x^4+1
│   ├── parse_plcp_dsss.m             ← SFD search + PLCP header + CRC-16
│   └── recover_psdu_dsss.m           ← Full DSSS chain: burst → PSDU
├── data/                              ← Put your .dat files here
└── results/                           ← Figures and MAT files saved here
```

## Quick start (WIFI_CH1_01 … 03 from Gage / Wifi_04.m)

1. Open `wifianalyzer.code-workspace` in VS Code.
2. Put captures in `Downloads` or run once:

```matlab
setup_captures    % copies WIFI_CH1_01..03.dat into data/
```

3. Fast check (same idea as `Wifi_04.m` — bursts + ~47 MHz FFT):

```matlab
quick_check('02')
```

4. Full 802.11 analysis:

```matlab
run_capture('02')              % default: 50e6 samples (~50 ms)
run_capture('03', 'num_samples', 500e6)   % full 0.5 s file
main                           % uses cfg.capture_id in config.m
```

Files are found automatically in `data/` or `C:\Users\CRANCKY\Downloads\`.
Edit `config.m` for `cfg.capture_id`, `cfg.downloads_dir`, or `cfg.num_samples`.

For multi-GB recordings, split the raw file first:

```matlab
addpath('src');
manifest = split_raw_capture('data/WIFI_CH1_02.dat', 'data/chunks', ...
    'fs', 1e9, ...
    'samples_per_chunk', 50e6, ...
    'overlap_samples', 2e6, ...
    'sample_type', 'int16', ...
    'overwrite', true);
```

Then set `cfg.filename` to one of the generated chunk files and run `main.m`.
The German Moodle/lab handout is in `docs/moodle_laborversuch_wifi_sdr.md`.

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
  • STS correlation at burst guard offset (skips false early peaks)
  • Joint search: frame offset, CFO, carrier phase
  • Channel estimation from long training sequence (LTS)
  • OFDM symbol extraction: strip CP → 64-point FFT
  • One-tap equalization + pilot phase tracking
  • SIGNAL field decode + burst-duration validation
  • Optional PSDU recovery (wlanNonHTDataRecover) + MAC/IP parse
      │  results struct array
      ▼
parse_signal_field.m  (called per packet inside demodulate_packets)
  • Reads first OFDM symbol (always BPSK R=1/2)
  • vitdec when Communications Toolbox available
  • Validates parity, tail, rate, PSDU length vs burst duration
      │
      ▼
recover_psdu_wlan / parse_mac_header / parse_ip_udp
  • Full PSDU bits when sync is good (partial WLAN Toolbox functions work)
  • MAC addresses from header (reliable only on open/unencrypted captures)
  • IP/UDP fields when LLC/SNAP + IPv4 payload is present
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
| `cfg.cf_search_min_hz` | `40e6` | Lower search bound [Hz] (avoid 30 MHz edge) |
| `cfg.cf_search_max_hz` | `490e6` | Upper search bound [Hz] |
| `cfg.bb_bw_hz` | `25e6` | Baseband LPF cutoff [Hz] |
| `cfg.bb_downsample_rate` | `40e6` | Target sample rate after decimation |
| `cfg.burst_smooth_us` | `1.0` | Envelope smoothing window [µs] |
| `cfg.burst_threshold_rel` | `0.35` | Threshold relative position (0–1) |
| `cfg.burst_min_dur_us` | `50.0` | Minimum valid burst [µs] |
| `cfg.demod_min_burst_us` | `300.0` | Min burst for OFDM/SIGNAL decode |
| `cfg.demod_cfo_search_hz` | `80e3` | CFO search half-width around STS estimate |
| `cfg.decode_psdu` | `true` | Attempt PSDU + MAC decode after SIGNAL |
| `cfg.burst_guard_us` | `40.0` | Pre-burst guard in segmentation (STS sync anchor) |

## Requirements

- MATLAB R2021b or newer (tested with R2026a)
- Signal Processing Toolbox (for `firpm`, `hilbert`, `upfirdn`) — custom LPF fallback without it
- Communications Toolbox (for `vitdec` in SIGNAL decode)
- Partial WLAN Toolbox functions (`wlanNonHTDataRecover`) work without full license for PSDU decode
- [MATLAB extension for VS Code](https://marketplace.visualstudio.com/items?itemName=MathWorks.language-matlab)

## Open WiFi lab (Capture 04 — ASCII goal)

1. Flash `docs/esp32_open_udp.ino` on ESP32 (open AP `ESP_LAB_OPEN`, no password).
2. Record IF signal while ESP sends UDP → save as `data/WIFI_CH1_04.dat`.
3. Run:

```matlab
run_open_lab()
```

This runs the full pipeline and checks for the expected substring (`Hello from ESP32` in `config.m`).
Encrypted captures (02/03) will show `TXT: Verschlüsselt — ASCII nicht möglich`.

## 802.11b DSSS captures (`13073718.dat`, `13086500.dat`) — **Projektziel erreicht**

Aufnahmen von Prof. Werner (Juli 2026), ESP32-Quelltext in `docs/`
(MODE 1 = AP, MODE 2 = Sender, MODE 3 = Empfänger, `WIFI_PROTOCOL_11B`).

```matlab
run_dsss_lab('13073718.dat')
run_dsss_lab('13086500.dat')
```

### Ergebnis

Der vom ESP32 gesendete Text ist aus der **echten Funkaufnahme** lesbar.
7 von 7 langen Frames dekodiert, **alle mit FCS OK**:

| Datei | Frames | Beacon |
|---|---|---|
| `13073718.dat` | `TTTTTTTTTTTTTTTTTTTT`, `UUUUUUUUUUUUUUUUUUUU` | SSID `WIFITEST` |
| `13086500.dat` | `PPPPPPPPPPPPPPPPPPPP`, `QQQQQQQQQQQQQQQQQQQQ`, `RRRRRRRRRRRRRRRRRRRR` | SSID `WIFITEST` |

Zwei unabhängige Plausibilitätsbelege: Die Buchstaben sind **aufeinanderfolgend**
(P→Q→R, T→U) im Abstand ~40,7 ms — exakt `main.cpp` MODE 2
(`ch = (ch >= 'Z') ? 'A' : ch + 1;` mit `delay(40)`). Und der Beacon liefert
`SSID = "WIFITEST"` = `ap_ssid` im Quelltext.

### Keine Verschlüsselung

In allen Frames ist `Protected = 0`. Das `no encryption` im ESP32-Sketch
(`WiFi.softAP(ap_ssid, nullptr, CHANNEL)`) ist erfolgreich implementiert —
es muss nichts geöffnet werden.

### DSSS-Kette

```
reell @ 500 MS/s
  → Mischen mit e^{-j2π·fc·t}              estimate_carrier_dsss
  → Tiefpass 9 MHz
  → Resampling auf 44 MS/s (= 4 sps)       resample(y, 11, 125)
  → Barker-11-Matched-Filter               barker_despread
  → DBPSK differentiell                    (kein PLL nötig)
  → Descrambler x^7+x^4+1                  descramble_11b
  → SFD + PLCP-Header                      parse_plcp_dsss
  → PSDU-Bits → Bytes (LSB-first)          bit_byte_utils
  → FCS / MAC / IP / UDP / ASCII           check_fcs, parse_mac_header, ...
```

Wiederverwendet aus der OFDM-Kette: `load_raw_data`, `bit_byte_utils`,
`crc32_ieee`, `check_fcs`, `parse_mac_header`, `parse_ip_udp`,
`decode_ascii_payload`, `hann_periodic`.

**Nicht anwendbar** auf DSSS: `demodulate_packets`, `parse_signal_field`,
`recover_psdu_wlan`, `wlan_sts_template`, `find_sts_start`, `try_wlan_recovery`
— alles OFDM-spezifisch (STS/LTS, SIGNAL-Feld, 64-Punkt-FFT).

### Grenzen

* Nur **Long Preamble**. Short-Preamble-Frames (SFD `0x05CF`) werden mit
  `no_sfd` abgelehnt — betrifft die ACKs (106 µs) und STA→AP-Frames.
* Nur **1 Mbps DBPSK** für die PSDU. 2 Mbps DQPSK und 5,5/11 Mbps CCK werden
  am PLCP-Header korrekt erkannt, aber nicht demoduliert.

Fürs Projektziel unerheblich: Der AP sendet den UDP-Broadcast ohnehin mit
1 Mbps neu (Broadcast läuft immer auf der Basisrate) — genau dieses Frame
trägt den lesbaren Text.

Details und die Herleitung von `fs = 500 MS/s`: `docs/DSSS_802_11b.md`.

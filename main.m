% =========================================================================
% wifianalyzer — Main Entry Point
%
% Pipeline:
%   1. Load raw int16 binary samples (1 GS/s)
%   2. Detect center frequency from wideband spectrum
%   3. Shift spectrum to baseband (complex multiply by e^{-j2pi*fc*t})
%   4. Low-pass filter + downsample
%   5. Segment time-domain data into individual 802.11 b/g/n packets
%   6. Demodulate each packet
%   7. Parse SIGNAL field (MCS, rate, PSDU length)
%   8. Plot results
%
% Usage:
%   Edit cfg in config.m, then run this script.
% =========================================================================

clear; close all; clc;

%% Load configuration
cfg = config();

fprintf('==============================================\n');
fprintf('  WiFi Analyzer — 802.11 b/g/n\n');
fprintf('==============================================\n');
fprintf('File      : %s\n', cfg.filename);
fprintf('Sample rate: %.3g GS/s\n', cfg.fs / 1e9);
fprintf('Max samples: %d (%.1f ms)\n', cfg.num_samples, cfg.num_samples / cfg.fs * 1e3);
if cfg.num_samples > 100e6
    fprintf('Hint: lower cfg.num_samples in config.m for quicker runs while tuning (e.g. 50e6).\n');
end
fprintf('==============================================\n\n');

%% Step 1 — Load raw data
fprintf('[1/6] Loading raw int16 samples ...\n');
[data_volts, N, fs] = load_raw_data(cfg);

%% Step 2 — Center frequency detection
fprintf('[2/6] Detecting center frequency ...\n');
[fc, spectrum_info] = detect_center_frequency(data_volts, fs, cfg);
fprintf('      Detected center frequency: %.4f MHz\n', fc / 1e6);

%% Step 3 — Frequency shift to baseband + LPF + downsample
fprintf('[3/6] Shifting to baseband and downsampling ...\n');
[iq_baseband, fs_bb] = shift_to_baseband(data_volts, fs, fc, cfg);
fprintf('      Baseband sample rate: %.3g MS/s\n', fs_bb / 1e6);
fprintf('      Baseband samples: %d\n', numel(iq_baseband));

%% Step 4 — Burst / packet segmentation
fprintf('[4/6] Segmenting into individual transmissions ...\n');
[packets, burst_info] = segment_packets(iq_baseband, fs_bb, cfg);
fprintf('      Packets found: %d\n', numel(packets));

%% Step 5 — Demodulate + SIGNAL field parsing
fprintf('[5/6] Demodulating packets and parsing SIGNAL fields ...\n');
results = demodulate_packets(packets, fs_bb, cfg);

%% Step 6 — Summary and plots
fprintf('[6/6] Generating plots ...\n');

% Tabular summary of all SIGNAL fields
print_signal_summary(results);

% 4-panel overview (spectrum, time domain, burst envelope, IQ scatter)
plot_overview(data_volts, fs, iq_baseband, fs_bb, burst_info, spectrum_info, cfg);

% Per-packet constellation diagrams
plot_constellations(results, cfg);

%% Final summary
n_ok = sum(arrayfun(@(r) strcmp(r.signal_field.status, 'ok'), results));
fprintf('\n==============================================\n');
fprintf('  Analysis complete.\n');
fprintf('  Packets processed  : %d\n', numel(results));
fprintf('  SIGNAL field OK    : %d\n', n_ok);
fprintf('  Results saved to   : %s/\n', cfg.results_dir);
fprintf('==============================================\n');

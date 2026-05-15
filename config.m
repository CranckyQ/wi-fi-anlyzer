function cfg = config()
% CONFIG  Central configuration for wifianalyzer.
%
% Edit this file to point to your data and tune processing parameters.
% All other scripts read from this struct — no magic numbers elsewhere.

% -------------------------------------------------------------------------
%  Data source
% -------------------------------------------------------------------------
cfg.filename        = '';            % Full path to int16 binary file
% Memory hint: int16 file read + single volts ≈ 6 bytes/sample peak.
% 500e6 samples ≈ 3 GB; lower this while iterating (e.g. 50e6) for faster runs.
cfg.num_samples     = 500e6;         % Max samples to load (500 MS = 500 ms)
cfg.input_range_mv  = 2000;          % ADC full-scale ±voltage in mV  (±2 V)
cfg.fs              = 1e9;           % ADC sample rate [Hz]  — 1 GS/s

% -------------------------------------------------------------------------
%  Center-frequency detection
% -------------------------------------------------------------------------
cfg.cf_detect_samples   = 2e6;       % Samples used for initial spectrum (2 MS)
cfg.cf_search_min_hz    = 10e6;      % Lower bound of search window [Hz]
cfg.cf_search_max_hz    = 490e6;     % Upper bound of search window [Hz]
cfg.cf_smooth_bins      = 50;        % Spectral smoothing (bins) before peak search

% -------------------------------------------------------------------------
%  Baseband conversion
% -------------------------------------------------------------------------
cfg.bb_bw_hz            = 25e6;      % One-sided baseband bandwidth after LPF [Hz]
%                                      802.11g/n 20 MHz channel → 25 MHz gives margin
cfg.bb_downsample_rate  = 40e6;      % Target sample rate after decimation [Hz]
%                                      Must be >= 2 * bb_bw_hz
cfg.bb_mix_chunk_samples = 20e6;      % Mixing chunk length (avoid huge temps)
cfg.use_polyphase_decimate = true;   % true: upfirdn (filter+decimate, fast, less RAM)

% -------------------------------------------------------------------------
%  Burst / packet segmentation
% -------------------------------------------------------------------------
cfg.burst_smooth_us     = 1.0;       % Envelope smoothing window [µs]
cfg.burst_threshold_rel = 0.35;      % Threshold = noise + rel*(peak-noise)
cfg.burst_min_dur_us    = 20.0;      % Minimum valid burst duration [µs]
cfg.burst_max_gap_us    = 4.0;       % Gaps shorter than this are bridged [µs]
cfg.burst_guard_us      = 2.0;       % Extra samples kept before/after each burst

% -------------------------------------------------------------------------
%  Demodulation
% -------------------------------------------------------------------------
cfg.demod_preamble_us   = 16.0;      % 802.11 short+long preamble length [µs]
cfg.demod_sym_dur_us    = 4.0;       % OFDM symbol duration [µs] (incl. CP)
cfg.demod_cp_us         = 0.8;       % Cyclic prefix duration [µs]
cfg.demod_fft_size      = 64;        % OFDM FFT size (802.11g standard)
cfg.demod_n_subcarriers = 52;        % Data + pilot subcarriers

% -------------------------------------------------------------------------
%  Output / results
% -------------------------------------------------------------------------
cfg.results_dir         = 'results'; % Folder for saved plots / MAT files
cfg.verbose             = true;      % Print per-packet info
cfg.plot_max_packets    = 6;         % Max constellation figures to generate

end

function cfg = config()
% CONFIG  Central configuration for wifianalyzer.
%
% Edit this file to point to your data and tune processing parameters.
% All other scripts read from this struct — no magic numbers elsewhere.

% -------------------------------------------------------------------------
%  Data source  (Gage CompuScope WIFI_CH1_01 .. 03 captures)
% -------------------------------------------------------------------------
repo = fileparts(mfilename('fullpath'));
cfg.capture_id      = '02';          % '01'..'04' — or set cfg.filename
cfg.data_dir        = fullfile(repo, 'data');
cfg.downloads_dir   = 'C:\Users\CRANCKY\Downloads';
cfg.filename        = '';            % Auto from capture_id if empty
% Memory hint: int16 file read + single volts ≈ 6 bytes/sample peak.
% Full file = 500e6 samples (0.5 s @ 1 GS/s). Use 50e6 while tuning (~50 ms).
cfg.num_samples     = 50e6;
cfg.input_range_mv  = 2000;          % ADC full-scale ±voltage in mV  (±2 V)
cfg.fs              = 1e9;           % ADC sample rate [Hz]  — 1 GS/s
cfg.expected_if_hz  = 47.783e6;    % Refined from quick_check burst FFT (was 47 MHz lab nominal)
cfg.cf_use_expected_fallback = true; % Use expected_if if auto peak is >5 MHz off
cfg.cf_force_expected_if = true;   % Always use expected_if_hz (lab IF)

% -------------------------------------------------------------------------
%  Center-frequency detection
% -------------------------------------------------------------------------
cfg.cf_detect_samples   = 2e6;       % Samples used for initial spectrum (2 MS)
cfg.cf_search_min_hz    = 40e6;      % IF search [Hz]; avoid 30 MHz edge artifact (02/03)
cfg.cf_search_max_hz    = 80e6;
cfg.cf_smooth_bins      = 50;        % Spectral smoothing (bins) before peak search

% -------------------------------------------------------------------------
%  Baseband conversion
% -------------------------------------------------------------------------
cfg.bb_bw_hz            = 25e6;      % One-sided baseband bandwidth after LPF [Hz]
%                                      802.11g/n 20 MHz channel → 25 MHz gives margin
cfg.bb_downsample_rate  = 20e6;      % Target sample rate (802.11 OFDM = 20 MS/s)
%                                      Must be >= 2 * bb_bw_hz
cfg.bb_mix_chunk_samples = 20e6;      % Mixing chunk length (avoid huge temps)
cfg.use_polyphase_decimate = true;   % true: upfirdn (filter+decimate, fast, less RAM)

% -------------------------------------------------------------------------
%  Burst / packet segmentation
% -------------------------------------------------------------------------
cfg.burst_smooth_us     = 1.0;       % Envelope smoothing window [µs]
cfg.burst_threshold_rel = 0.60;      % Wifi_04 default; try 0.35 if too many bursts
cfg.burst_min_dur_us    = 50.0;      % Min burst [µs]; filters short spikes (e.g. capture 03)
cfg.quick_burst_threshold_rel = 0.60; % For quick_check.m / quick_burst_preview.m
cfg.burst_max_gap_us    = 4.0;       % Gaps shorter than this are bridged [µs]
cfg.burst_guard_us      = 40.0;      % Samples before burst edge (capture 16 us preamble)
cfg.demod_min_burst_us  = 300.0;     % Skip bursts shorter than this for OFDM decode

% -------------------------------------------------------------------------
%  Demodulation
% -------------------------------------------------------------------------
cfg.demod_preamble_us   = 16.0;      % 802.11 short+long preamble length [µs]
cfg.demod_sym_dur_us    = 4.0;       % OFDM symbol duration [µs] (incl. CP)
cfg.demod_cp_us         = 0.8;       % Cyclic prefix duration [µs]
cfg.demod_fs            = 20e6;      % OFDM sample rate (802.11 = 20 MS/s)
cfg.demod_fft_size      = 64;        % OFDM FFT size (802.11g standard)
cfg.demod_n_subcarriers = 52;        % Data + pilot subcarriers
cfg.demod_frame_search_samp = 320;   % Search window for preamble alignment
cfg.demod_cfo_search_hz     = 300e3; % Half-width of CFO search around STS estimate [Hz]
cfg.demod_cfo_step_hz       = 5e3;   % CFO grid step [Hz]

% -------------------------------------------------------------------------
%  Output / results
% -------------------------------------------------------------------------
cfg.results_dir         = 'results'; % Folder for saved plots / MAT files
cfg.verbose             = true;      % Print per-packet info
cfg.plot_max_packets    = 6;         % Max constellation figures to generate
cfg.try_wlan_toolbox    = true;      % Call wlanPacketRecover when WLAN Toolbox licensed
cfg.decode_psdu         = true;      % Attempt full PSDU bit decode after SIGNAL field

% -------------------------------------------------------------------------
%  Open-WiFi lab capture (no WPA) — place WIFI_CH1_04.dat in data/, then run_open_lab
% -------------------------------------------------------------------------
cfg.open_lab_capture_id    = '04';
cfg.open_lab_expected_text = 'Hello from ESP32';  % substring to match in UDP ASCII

% 802.11b-DSSS: siehe config_dsss.m und run_dsss_lab.m (eigene Kette).

end

function cfg = config()
% CONFIG  Central configuration for wifianalyzer.
%
% Edit this file to point to your data and tune processing parameters.
% All other scripts read from this struct — no magic numbers elsewhere.

% -------------------------------------------------------------------------
%  Data source  (Gage CompuScope WIFI_CH1_01 .. 03 captures)
% -------------------------------------------------------------------------
repo = fileparts(mfilename('fullpath'));
cfg.capture_id      = '02';          % '01', '02', '03' — or set cfg.filename
cfg.data_dir        = fullfile(repo, 'data');
cfg.downloads_dir   = 'C:\Users\CRANCKY\Downloads';
cfg.filename        = '';            % Auto from capture_id if empty
% Memory hint: int16 file read + single volts ≈ 6 bytes/sample peak.
% Full file = 500e6 samples (0.5 s @ 1 GS/s). Use 50e6 while tuning (~50 ms).
cfg.num_samples     = 50e6;
cfg.input_range_mv  = 2000;          % ADC full-scale ±voltage in mV  (±2 V)
cfg.fs              = 1e9;           % ADC sample rate [Hz]  — 1 GS/s
cfg.expected_if_hz  = 47e6;        % Lab downconversion IF (Wifi_04.m / Gage setup)
cfg.mix_sign        = -1;          % Mixer sideband: -1 = exp(-j2πfc t), try +1 if STS peak stays 0
cfg.cf_use_expected_fallback = true; % Legacy spur logic (see cf_prefer_expected_if)
cfg.cf_prefer_expected_if = true;  % Use expected_if when auto fc is far from lab IF
cfg.cf_max_offset_hz    = 2e6;     % Auto-detect vs expected_if tolerance [Hz]
cfg.cf_force_expected_if = false;  % true: always mix with expected_if_hz (skip auto peak)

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
cfg.bb_bw_hz            = 10e6;      % One-sided LPF cutoff [Hz] (20 MHz channel → 10 MHz)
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
cfg.burst_max_gap_us    = 4.0;       % Bridge gaps inside one burst [µs] (~SIFS)
cfg.burst_guard_us      = 48.0;      % Pre-roll before burst (capture ~16 us preamble)
cfg.burst_train_gap_us  = 20.0;      % Merge only if gap <= SIFS (~16 µs); was 400 µs
cfg.demod_min_burst_us  = 200.0;     % Skip shorter bursts for OFDM decode
cfg.sts_peak_min        = 0.25;      % Min STS correlation (lower for weak captures)
cfg.split_by_sts        = true;      % Re-cut long energy bursts at STS peaks

% Payload / low-SNR decode (FEC + FCS)
cfg.payload_soft_only   = true;      % Soft LLRs only (better than hard at low SNR)
cfg.payload_llr_clip    = 12;        % Clip |LLR| before Viterbi (stability)
cfg.payload_llr_scales  = [0.25 0.5 1 2 4 8]; % Noise-scale search for Viterbi
cfg.payload_bit_slip_max = 16;       % Bit-alignment search (0 = slip 0 only)

% -------------------------------------------------------------------------
%  Demodulation
% -------------------------------------------------------------------------
cfg.demod_preamble_us   = 20.0;      % L-STF 8 + L-LTF 8 + L-SIG 4 µs (802.11g)
cfg.demod_sym_dur_us    = 4.0;       % OFDM symbol duration [µs] (incl. CP)
cfg.demod_cp_us         = 0.8;       % Cyclic prefix duration [µs]
cfg.demod_fs            = 20e6;      % OFDM sample rate (802.11 = 20 MS/s)
cfg.demod_fft_size      = 64;        % OFDM FFT size (802.11g standard)
cfg.demod_n_subcarriers = 52;        % Data + pilot subcarriers
cfg.demod_frame_search_samp = 320;   % Search window for preamble alignment
cfg.cfo_fine_span_hz      = 60e3;    % STS fine-CFO search ±span [Hz]
cfg.cfo_fine_step_hz      = 2.5e3;   % Finer CFO grid for QAM payload

% -------------------------------------------------------------------------
%  Output / results
% -------------------------------------------------------------------------
cfg.results_dir         = 'results'; % Folder for saved plots / MAT files
cfg.verbose             = true;      % Print per-packet info
cfg.plot_max_packets    = 6;         % Max constellation figures to generate
cfg.try_wlan_toolbox    = true;      % Call wlanPacketRecover when WLAN Toolbox licensed

end

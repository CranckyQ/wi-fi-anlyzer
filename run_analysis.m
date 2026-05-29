function run_analysis(cfg)
% RUN_ANALYSIS  Core pipeline (called from main.m and run_capture.m).

if nargin < 1
    repo_root = fileparts(mfilename('fullpath'));
    addpath(fullfile(repo_root, 'src'));
    cfg = apply_capture_cfg(config());
end

fprintf('==============================================\n');
fprintf('  WiFi Analyzer — 802.11 b/g/n\n');
fprintf('==============================================\n');
fprintf('File       : %s\n', cfg.filename);
fprintf('Capture    : WIFI_CH1_%s\n', cfg.capture_id);
fprintf('Sample rate: %.3g GS/s\n', cfg.fs / 1e9);
fprintf('Max samples: %d (%.1f ms)\n', cfg.num_samples, cfg.num_samples / cfg.fs * 1e3);
if cfg.num_samples > 100e6
    fprintf('Hint: use run_capture(''02'', ''num_samples'', 50e6) for quicker runs.\n');
end
fprintf('==============================================\n\n');

fprintf('[1/6] Loading raw int16 samples ...\n');
[data_volts, ~, fs] = load_raw_data(cfg);

fprintf('[2/6] Detecting center frequency ...\n');
[fc, spectrum_info] = detect_center_frequency(data_volts, fs, cfg);
fprintf('      Detected center frequency: %.4f MHz\n', fc / 1e6);
if isfield(cfg, 'expected_if_hz') && ~isempty(cfg.expected_if_hz)
    fprintf('      Expected IF (lab)       : %.4f MHz  (delta %.3f MHz)\n', ...
        cfg.expected_if_hz / 1e6, (fc - cfg.expected_if_hz) / 1e6);
end

fprintf('[3/6] Shifting to baseband and downsampling ...\n');
[iq_baseband, fs_bb] = shift_to_baseband(data_volts, fs, fc, cfg);
fprintf('      Baseband sample rate: %.3g MS/s\n', fs_bb / 1e6);
fprintf('      Baseband samples: %d\n', numel(iq_baseband));

fprintf('[4/6] Segmenting into individual transmissions ...\n');
[packets, burst_info] = segment_packets(iq_baseband, fs_bb, cfg);
fprintf('      Packets found: %d\n', numel(packets));

fprintf('[5/6] Demodulating packets and parsing SIGNAL fields ...\n');
results = demodulate_packets(packets, fs_bb, cfg);
print_payload_summary(results);

fprintf('[6/6] Generating plots ...\n');
print_signal_summary(results);
plot_overview(data_volts, fs, iq_baseband, fs_bb, burst_info, spectrum_info, cfg);
plot_constellations(results, cfg);

n_ok = sum(arrayfun(@(r) isfield(r, 'signal_field') && ...
    (strcmp(r.signal_field.status, 'ok') || strcmp(r.signal_field.status, 'wlan_ok')), results));

if ~isfolder(cfg.results_dir)
    mkdir(cfg.results_dir);
end
out_mat = fullfile(cfg.results_dir, sprintf('analysis_CH1_%s.mat', cfg.capture_id));
save(out_mat, 'results', 'cfg', 'fc', 'spectrum_info', 'burst_info', 'packets', '-v7');
fprintf('  Saved            : %s\n', out_mat);

fprintf('\n==============================================\n');
fprintf('  Analysis complete.\n');
fprintf('  Packets processed  : %d\n', numel(results));
fprintf('  Decode OK          : %d\n', n_ok);
fprintf('  Results dir        : %s/\n', cfg.results_dir);
fprintf('==============================================\n');

end

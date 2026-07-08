function manifest = step2_export_packets(capture_id, varargin)
% STEP2_EXPORT_PACKETS  PDF Schritt 2 — Pakete ausschneiden und als .mat speichern.
%
%   step2_export_packets('02')
%
% Jedes Paket wird mit Guard-Puffer (cfg.burst_guard_us) als eigene Datei
% unter data/packets/ abgelegt — Basisband-IQ, bereit für Schritt 3/4.

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

cfg = config();
if nargin >= 1 && ~isempty(capture_id)
    cfg.capture_id = capture_id;
end
for k = 1:2:numel(varargin)
    cfg.(varargin{k}) = varargin{k + 1};
end
cfg = apply_capture_cfg(cfg);

fprintf('=== Schritt 2: Pakete ausschneiden und speichern ===\n');

[data_volts, ~, fs] = load_raw_data(cfg);
fc = detect_center_frequency(data_volts, fs, cfg);   % single output → fast path when IF forced
[iq_bb, fs_bb] = shift_to_baseband(data_volts, fs, fc, cfg);
[packets, burst_info] = segment_packets(iq_bb, fs_bb, cfg);

out_dir = fullfile(fileparts(cfg.filename), 'packets');
if ~isfolder(out_dir)
    mkdir(out_dir);
end

cap = cfg.capture_id;
n = numel(packets);
manifest = struct('capture_id', cap, 'n_packets', n);
manifest.files = cell(n, 1);

guard_samp = max(0, round(cfg.burst_guard_us * 1e-6 * fs_bb));

fprintf('\n  Speichere %d Pakete nach %s\n\n', n, out_dir);
fprintf('  %-6s  %-40s  %-10s\n', 'Paket', 'Datei', 'Samples');
fprintf('  %s\n', repmat('-', 1, 60));

for k = 1:n
  pkt = struct();
  pkt.capture_id   = cap;
  pkt.packet_idx   = k;
  pkt.iq_bb        = packets{k};
  pkt.fs_bb        = fs_bb;
  pkt.fc_hz        = fc;
  pkt.start_s      = burst_info.starts_s(k);
  pkt.end_s        = burst_info.ends_s(k);
  pkt.duration_us  = burst_info.durations_us(k);
  pkt.guard_us     = cfg.burst_guard_us;
  pkt.guard_samples = guard_samp;
  pkt.source_file  = cfg.filename;
  pkt.exported_at  = datestr(now, 31);

  fname = sprintf('WIFI_CH1_%s_pkt%02d.mat', cap, k);
  fpath = fullfile(out_dir, fname);
  save(fpath, '-struct', 'pkt', '-v7.3');
  manifest.files{k} = fpath;

  fprintf('  %-6d  %-40s  %d\n', k, fname, numel(packets{k}));
end

manifest_path = fullfile(out_dir, sprintf('WIFI_CH1_%s_manifest.mat', cap));
save(manifest_path, 'manifest', 'cfg', 'burst_info');
fprintf('\n  Manifest: %s\n', manifest_path);
fprintf('=== Schritt 2 fertig — weiter mit step3_demod_packet(''%s'', 1) ===\n', cap);

end

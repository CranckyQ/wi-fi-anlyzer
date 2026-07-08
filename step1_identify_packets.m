function burst_info = step1_identify_packets(capture_id, varargin)
% STEP1_IDENTIFY_PACKETS  PDF Schritt 1 — Pakete im Zeitbereich identifizieren.
%
%   step1_identify_packets('02')
%   step1_identify_packets('02', 'num_samples', 50e6)
%
% Plottet Amplituden-Hüllkurve der Rohdaten, markiert alle Bursts und gibt
% Start-/Endzeitpunkte in der Konsole aus.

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

fprintf('=== Schritt 1: Pakete im Zeitbereich identifizieren ===\n');
fprintf('Datei: %s\n\n', cfg.filename);

[data_volts, ~, fs] = load_raw_data(cfg);

% Envelope auf dezimiertem Rohsignal (schneller Plot bei 1 GS/s)
plot_dec = max(1, round(fs / 5e6));
sig_ds = double(data_volts(1:plot_dec:end));
fs_ds = fs / plot_dec;

[burst_info, ~] = identify_bursts_envelope(sig_ds, fs_ds, cfg);
burst_info.starts_s = (burst_info.start_sample - 1) * plot_dec / fs;
burst_info.ends_s   = (burst_info.end_sample   - 1) * plot_dec / fs;
burst_info.durations_us = (burst_info.end_sample - burst_info.start_sample + 1) ...
    * plot_dec / fs * 1e6;

cap = cfg.capture_id;
n = burst_info.n_bursts;
fprintf('  Gefundene Übertragungen: %d\n\n', n);
fprintf('  %-6s  %-14s  %-14s  %-12s  %s\n', ...
    'Paket', 'Start (ms)', 'Ende (ms)', 'Dauer (µs)', 'Start-Sample @ 1 GS/s');
fprintf('  %s\n', repmat('-', 1, 62));
for k = 1:n
    i1 = (burst_info.start_sample(k) - 1) * plot_dec + 1;
    i2 = (burst_info.end_sample(k)   - 1) * plot_dec + 1;
    fprintf('  %-6d  %-14.4f  %-14.4f  %-12.2f  %d … %d\n', ...
        k, burst_info.starts_s(k)*1e3, burst_info.ends_s(k)*1e3, ...
        burst_info.durations_us(k), i1, i2);
end
fprintf('\n');

% Plot: Rohamplitude + Hüllkurve + Schwellwert + Burst-Markierungen
figure('Name', 'Schritt 1 — Paket-Identifikation (Rohdaten)', 'Color', 'w', ...
    'Units', 'normalized', 'Position', [0.08 0.12 0.84 0.72]);

t_ms = ((0:numel(sig_ds)-1) / fs_ds) * 1e3;
env_ds = burst_info.envelope;
thr_ds = burst_info.threshold;

subplot(2, 1, 1);
plot(t_ms, sig_ds, 'Color', [0.75 0.85 1.0], 'LineWidth', 0.4); hold on;
plot(t_ms, env_ds, 'b-', 'LineWidth', 1.2);
yline(thr_ds, 'r--', 'Schwellwert', 'LineWidth', 1.3);
for k = 1:n
    x1 = burst_info.starts_s(k) * 1e3;
    x2 = burst_info.ends_s(k) * 1e3;
    patch([x1 x2 x2 x1], [min(sig_ds) min(sig_ds) max(sig_ds) max(sig_ds)], ...
        [1 0.85 0.85], 'FaceAlpha', 0.35, 'EdgeColor', 'none');
    text((x1+x2)/2, max(sig_ds)*0.9, sprintf('Pkt %d', k), ...
        'HorizontalAlignment', 'center', 'FontWeight', 'bold');
end
grid on;
xlabel('Zeit (ms)'); ylabel('Amplitude (V)');
title(sprintf('Rohdaten + Hüllkurve — Capture %s (%d Pakete)', cap, n));

subplot(2, 1, 2);
plot(t_ms, env_ds, 'b-', 'LineWidth', 1.0); hold on;
yline(thr_ds, 'r--', 'Schwellwert', 'LineWidth', 1.3);
yline(burst_info.noise_floor, 'k:', 'Rauschboden', 'LineWidth', 1.0);
for k = 1:n
    xline(burst_info.starts_s(k)*1e3, 'g-', 'LineWidth', 1.0);
    xline(burst_info.ends_s(k)*1e3, 'm-', 'LineWidth', 1.0);
end
grid on;
xlabel('Zeit (ms)'); ylabel('Hüllkurve');
title('Pegelspitzen / Burst-Grenzen (grün = Start, magenta = Ende)');

if ~isfolder(cfg.results_dir)
    mkdir(cfg.results_dir);
end
out_png = fullfile(cfg.results_dir, sprintf('step1_packets_%s.png', cfg.capture_id));
saveas(gcf, out_png);
fprintf('  Figure gespeichert: %s\n', out_png);
fprintf('=== Schritt 1 fertig — weiter mit step2_export_packets(''%s'') ===\n', cfg.capture_id);

end

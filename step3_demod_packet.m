function result = step3_demod_packet(capture_id, packet_idx, varargin)
% STEP3_DEMOD_PACKET  PDF Schritt 3+4 — Ein einzelnes Paket demodulieren.
%
%   step3_demod_packet('02', 1)   % erstes Paket (wie im PDF)
%   step3_demod_packet('02', 4)   % erstes langes OFDM-Paket
%
% Lädt die in Schritt 2 exportierte .mat-Datei, führt OFDM-Demodulation
% und SIGNAL/PSDU-Dekodierung durch und zeigt das Konstellationsdiagramm.

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

cfg = config();
if nargin < 1 || isempty(capture_id)
    capture_id = cfg.capture_id;
end
if nargin < 2 || isempty(packet_idx)
    packet_idx = 1;
end
for k = 1:2:numel(varargin)
    cfg.(varargin{k}) = varargin{k + 1};
end
cfg = apply_capture_cfg(cfg);

pkt_file = packet_mat_path(cfg, capture_id, packet_idx);
if ~isfile(pkt_file)
    error('step3: Datei nicht gefunden: %s\n  Zuerst step2_export_packets(''%s'') ausführen.', ...
        pkt_file, capture_id);
end

fprintf('=== Schritt 3+4: Demodulation Paket %d ===\n', packet_idx);
fprintf('Lade: %s\n\n', pkt_file);

pkt = load(pkt_file);
packets = {pkt.iq_bb};
fs_bb = pkt.fs_bb;

fprintf('  Dauer (RF-Burst): %.2f µs  |  Samples (mit Guard): %d  |  fs_bb = %.3g MS/s\n\n', ...
    pkt.duration_us, numel(pkt.iq_bb), fs_bb/1e6);

results = demodulate_packets(packets, fs_bb, cfg);
result = results(1);

print_signal_summary(results);
print_psdu_summary(results);

plot_single_packet_constellation(result, packet_idx, cfg);

if ~isfolder(cfg.results_dir)
    mkdir(cfg.results_dir);
end
out_png = fullfile(cfg.results_dir, ...
    sprintf('step3_constellation_%s_pkt%02d.png', capture_id, packet_idx));
saveas(gcf, out_png);
fprintf('\n  Konstellation gespeichert: %s\n', out_png);
fprintf('=== Schritt 3+4 fertig für Paket %d ===\n', packet_idx);

end


function fpath = packet_mat_path(cfg, capture_id, packet_idx)
data_dir = fileparts(cfg.filename);
fpath = fullfile(data_dir, 'packets', ...
    sprintf('WIFI_CH1_%s_pkt%02d.mat', capture_id, packet_idx));
end


function plot_single_packet_constellation(r, packet_idx, cfg)
figure('Name', sprintf('Schritt 4 — Konstellation Paket %d', packet_idx), ...
    'Color', 'w', 'Units', 'normalized', 'Position', [0.15 0.15 0.55 0.65]);

sf = r.signal_field;

if isempty(r.constellation) || r.n_symbols < 1
    iq = r.cfo_corrected;
    if isempty(iq)
        text(0.5, 0.5, 'Keine Demodulation — Burst zu kurz oder Sync fehlgeschlagen', ...
            'Units', 'normalized', 'HorizontalAlignment', 'center');
        title(sprintf('Paket %d — %s', packet_idx, r.status));
        return
    end
    scatter(real(iq), imag(iq), 2, 'filled', 'MarkerFaceAlpha', 0.3);
    title(sprintf('Paket %d — Roh-IQ (kein OFDM-Sync) — %s', packet_idx, r.status));
    xlabel('I'); ylabel('Q'); grid on; axis equal;
    return
end

pts = r.constellation(:);
pwr = mean(abs(pts).^2);
if pwr > 0
    pts = pts / sqrt(pwr);
end

scatter(real(pts), imag(pts), 8, 'filled', 'MarkerFaceAlpha', 0.45); hold on;
grid on; axis equal;
xlabel('In-Phase'); ylabel('Quadrature');

if strcmp(sf.status, 'ok')
    title(sprintf('Paket %d — %g Mbps %s  PSDU=%d B  CFO=%+.1f kHz', ...
        packet_idx, sf.rate_mbps, sf.modulation, sf.psdu_bytes, r.freq_offset_hz/1e3));
    subtitle(sprintf('SIGNAL: %s  |  %d OFDM-Datensymbole', sf.status, r.n_symbols - 1));
else
    title(sprintf('Paket %d — SIGNAL %s  CFO=%+.1f kHz', ...
        packet_idx, sf.status, r.freq_offset_hz/1e3));
end

if isfield(r, 'psdu') && strcmp(r.psdu.status, 'ok')
    legend({'Equalized Daten-Subträger'}, 'Location', 'best');
end

end

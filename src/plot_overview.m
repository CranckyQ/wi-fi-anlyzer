function plot_overview(data_volts, fs, iq_bb, fs_bb, burst_info, spectrum_info, cfg)
% PLOT_OVERVIEW  Four-panel diagnostic figure for the full analysis pipeline.
%
% Panel 1 — Wideband spectrum (center-freq detection result)
% Panel 2 — Full time-domain overview with burst markers
% Panel 3 — Baseband envelope with threshold
% Panel 4 — Constellation of first valid packet (if available)

figure('Name', 'WiFi Analyzer — Overview', 'Color', 'w', ...
       'Units', 'normalized', 'Position', [0.02 0.05 0.95 0.88]);

% ── Panel 1: Wideband spectrum ────────────────────────────────────────────
ax1 = subplot(2, 2, 1);
freq_mhz = spectrum_info.freq / 1e6;
plot(freq_mhz, spectrum_info.psd_db,     'Color', [0.7 0.7 0.9], 'LineWidth', 0.8); hold on;
plot(freq_mhz, spectrum_info.psd_smooth, 'b-', 'LineWidth', 1.4);
xline(spectrum_info.peak_freq/1e6, 'r--', ...
      sprintf('fc = %.3f MHz', spectrum_info.peak_freq/1e6), ...
      'LineWidth', 1.5, 'LabelVerticalAlignment', 'bottom');
xline(spectrum_info.search_min/1e6, 'k:', 'Search min', 'LineWidth', 1.0);
xline(spectrum_info.search_max/1e6, 'k:', 'Search max', 'LineWidth', 1.0);
grid on; xlim([0, fs/2/1e6]);
xlabel('Frequency (MHz)'); ylabel('Power (dBV)');
title('Step 2 — Center Frequency Detection');
legend({'Raw spectrum', 'Smoothed', 'Detected f_c'}, 'Location', 'best', 'FontSize', 8);

% ── Panel 2: Downsampled time-domain overview ─────────────────────────────
ax2 = subplot(2, 2, 2);
ds   = max(1, floor(numel(data_volts) / 2e5));   % plot max 200k points
idx  = 1:ds:numel(data_volts);
t_ms = (idx - 1) / fs * 1e3;
plot(t_ms, double(data_volts(idx)), 'Color', [0.4 0.6 0.9], 'LineWidth', 0.5);
hold on;

% Mark burst regions
for k = 1:numel(burst_info.starts_s)
    x_patch = [burst_info.starts_s(k), burst_info.ends_s(k), ...
                burst_info.ends_s(k),  burst_info.starts_s(k)] * 1e3;
    y_lim   = ylim;
    patch(x_patch, [y_lim(1) y_lim(1) y_lim(2) y_lim(2)], ...
          [1 0.8 0.8], 'FaceAlpha', 0.25, 'EdgeColor', 'none');
end

grid on;
xlabel('Time (ms)'); ylabel('Voltage (V)');
title(sprintf('Step 2 — Full Capture  (%d bursts marked)', numel(burst_info.starts_s)));

% ── Panel 3: Baseband envelope with threshold ────────────────────────────
ax3 = subplot(2, 2, 3);
ds_bb = max(1, floor(numel(iq_bb) / 2e5));
idx_bb = 1:ds_bb:numel(iq_bb);
t_bb_ms = (idx_bb - 1) / fs_bb * 1e3;
env_ds  = burst_info.envelope(idx_bb);

plot(t_bb_ms, env_ds, 'b-', 'LineWidth', 0.8); hold on;
yline(burst_info.threshold,  'r--', 'Threshold',   'LineWidth', 1.5);
yline(burst_info.noise_floor,'k:',  'Noise floor',  'LineWidth', 1.2);

% Mark detected bursts
for k = 1:numel(burst_info.starts_s)
    xline(burst_info.starts_s(k)*1e3, 'g-', 'LineWidth', 0.8, 'Alpha', 0.6);
end

grid on;
xlabel('Time (ms)'); ylabel('Envelope amplitude');
title(sprintf('Step 4 — Burst Segmentation  (%d packets)', numel(burst_info.starts_s)));
legend({'Envelope', 'Threshold', 'Noise floor'}, 'Location', 'best', 'FontSize', 8);

% ── Panel 4: Constellation of first demodulated packet ───────────────────
ax4 = subplot(2, 2, 4);

% This panel is populated by demodulate_packets results via a callback.
% Here we plot IQ scatter of the raw baseband of first burst as a preview.
if ~isempty(burst_info.starts_s)
    n_bb  = numel(iq_bb);
    i1_bb = max(1,   round(burst_info.starts_s(1) * fs_bb) + 1);
    i2_bb = min(n_bb, round(burst_info.ends_s(1)   * fs_bb) + 1);

    pkt_iq = iq_bb(i1_bb:i2_bb);
    scatter(real(pkt_iq), imag(pkt_iq), 1, ...
            (1:numel(pkt_iq)).', 'filled');
    colormap(ax4, jet);
    cb = colorbar; cb.Label.String = 'Sample index';
    axis equal; grid on;
    xlabel('I'); ylabel('Q');
    title('Step 5 — IQ Scatter (Packet 1, pre-demod)');
else
    text(0.5, 0.5, 'No bursts detected', 'HorizontalAlignment', 'center', ...
         'Units', 'normalized', 'FontSize', 12, 'Color', [0.5 0.5 0.5]);
    axis off;
    title('Step 5 — No Packets');
end

sgtitle('WiFi Analyzer — 802.11 b/g/n  |  1 GS/s', ...
        'FontSize', 14, 'FontWeight', 'bold');

% ── Save ──────────────────────────────────────────────────────────────────
if ~isfolder(cfg.results_dir)
    mkdir(cfg.results_dir);
end
out_file = fullfile(cfg.results_dir, 'overview.png');
exportgraphics(gcf, out_file, 'Resolution', 150);
fprintf('\n  Figure saved → %s\n', out_file);

end

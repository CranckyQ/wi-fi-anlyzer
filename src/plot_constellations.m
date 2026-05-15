function plot_constellations(results, cfg)
% PLOT_CONSTELLATIONS  Plot equalized constellation for each decoded packet.
%
% One figure per packet (up to cfg.plot_max_packets).
% Title shows the SIGNAL field info: rate, modulation, PSDU length.
%
% Inputs
%   results — struct array from demodulate_packets
%   cfg     — config struct

max_pkts = cfg.plot_max_packets;

% Reference constellations for overlay
ref = build_reference_constellations();

n_plot = 0;
for k = 1:numel(results)
    r = results(k);
    if isempty(r.constellation) || n_plot >= max_pkts
        continue
    end

    n_plot = n_plot + 1;
    sf = r.signal_field;

    % Flatten all symbols into one scatter
    pts = r.constellation(:);   % complex column

    % Normalise so reference overlay makes sense
    pwr = mean(abs(pts).^2);
    if pwr > 0
        pts_norm = pts / sqrt(pwr);
    else
        pts_norm = pts;
    end

    figure('Name', sprintf('Constellation — Packet %d', k), ...
           'Color', 'w', 'Units', 'normalized', ...
           'Position', [0.05 + mod(n_plot-1,3)*0.30, ...
                        0.55 - floor((n_plot-1)/3)*0.45, 0.28, 0.38]);

    ax = axes('Parent', gcf);

    % Plot received constellation
    scatter(ax, real(pts_norm), imag(pts_norm), 8, ...
            'filled', 'MarkerFaceColor', [0.2 0.5 0.9], ...
            'MarkerFaceAlpha', 0.4);
    hold(ax, 'on');

    % Overlay ideal reference points if modulation is known
    if isfield(ref, sf.modulation)
        ref_pts = ref.(strrep(sf.modulation, '-', '_'));
        ref_norm = ref_pts / sqrt(mean(abs(ref_pts).^2));
        scatter(ax, real(ref_norm), imag(ref_norm), 60, ...
                'r+', 'LineWidth', 1.5);
    end

    % EVM estimate (rms error vs nearest reference point)
    evm_str = '';
    if isfield(ref, sf.modulation) && ~isempty(pts_norm)
        ref_pts = ref.(strrep(sf.modulation, '-', '_'));
        ref_norm = ref_pts / sqrt(mean(abs(ref_pts).^2));
        evm_rms = compute_evm(pts_norm, ref_norm);
        evm_str = sprintf('  EVM = %.1f%%', evm_rms * 100);
    end

    axis(ax, 'equal'); grid(ax, 'on');
    xlabel(ax, 'I'); ylabel(ax, 'Q');

    % Title lines
    if strcmp(sf.status, 'ok')
        title_str = sprintf('Packet %d  |  %g Mbps  %s  R=%s\nPSDU=%d B  N_{sym}=%d%s', ...
                            k, sf.rate_mbps, sf.modulation, sf.code_rate, ...
                            sf.psdu_bytes, size(r.constellation, 2), evm_str);
    else
        title_str = sprintf('Packet %d  |  SIGNAL: %s\nSymbols=%d%s', ...
                            k, sf.status, size(r.constellation, 2), evm_str);
    end
    title(ax, title_str, 'FontSize', 9);

    % Parity / tail indicators
    if strcmp(sf.status, 'ok')
        par_col = [0 0.6 0];
        if ~sf.parity_ok; par_col = [0.8 0 0]; end
        annotation('textbox', [0.72 0.01 0.27 0.06], ...
                   'String', sprintf('Parity:%s  Tail:%s', ...
                                     yn(sf.parity_ok), yn(sf.tail_ok)), ...
                   'FontSize', 7, 'EdgeColor', 'none', 'Color', par_col);
    end

    % Save
    if ~isfolder(cfg.results_dir)
        mkdir(cfg.results_dir);
    end
    out_file = fullfile(cfg.results_dir, sprintf('constellation_pkt%03d.png', k));
    exportgraphics(gcf, out_file, 'Resolution', 120);
end

fprintf('  Constellation figures: %d saved to %s\n', n_plot, cfg.results_dir);

end


% ── Helpers ──────────────────────────────────────────────────────────────

function ref = build_reference_constellations()
% Returns ideal constellation points for each modulation scheme.

% BPSK
ref.BPSK = [-1; 1];

% QPSK (Gray coded, normalised to unit average power)
ref.QPSK = (1/sqrt(2)) * [(-1-1j); (-1+1j); (1-1j); (1+1j)];

% 16-QAM  (Gray coded, normalised)
v = [-3 -1 1 3];
[I, Q] = meshgrid(v, v);
ref.x16_QAM = (I(:) + 1j*Q(:)) / sqrt(10);

% 64-QAM  (Gray coded, normalised)
v = -7:2:7;
[I, Q] = meshgrid(v, v);
ref.x64_QAM = (I(:) + 1j*Q(:)) / sqrt(42);

end


function evm = compute_evm(rx, ref)
% EVM as fraction (0–1).  Each rx point is matched to its nearest ref point.
dist2 = zeros(numel(rx), 1);
for i = 1:numel(rx)
    d = abs(rx(i) - ref).^2;
    dist2(i) = min(d);
end
evm = sqrt(mean(dist2));
end


function s = yn(b)
if b; s = 'OK'; else; s = 'FAIL'; end
end

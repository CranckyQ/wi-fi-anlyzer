function [fc, info] = detect_center_frequency(data_volts, fs, cfg)
% DETECT_CENTER_FREQUENCY  Estimate the WiFi carrier frequency from the
% wideband power spectrum.
%
% Strategy
%   1. Take a short segment (cfg.cf_detect_samples) to keep FFT manageable.
%   2. Apply a Hann window and compute a one-sided power spectrum (dB).
%   3. Smooth with a running average to suppress fine structure.
%   4. Find the highest peak inside the configured search band.
%   5. Refine with a parabolic interpolator for sub-bin accuracy.
%
% Inputs
%   data_volts — real voltage vector (single or double)
%   fs         — sample rate [Hz]
%   cfg        — config struct
%
% Outputs
%   fc         — estimated center frequency [Hz]
%   info       — struct with spectrum data for plotting
%                  .freq  [Hz]
%                  .psd_db
%                  .peak_freq
%                  .search_min / .search_max

% ── Select analysis segment ───────────────────────────────────────────────
n_use = min(cfg.cf_detect_samples, numel(data_volts));
x = double(data_volts(1:n_use));
x = x - mean(x);

% ── Windowed FFT ─────────────────────────────────────────────────────────
N_fft   = 2^nextpow2(n_use);
if exist('hann', 'file') == 2
    win = hann(n_use, 'periodic');
else
    win = hann_periodic(n_use);
end
cg      = sum(win) / n_use;            % coherent gain correction
X       = fft(x .* win, N_fft);

% One-sided amplitude spectrum
P2   = abs(X) / (n_use * cg);
P1   = P2(1:N_fft/2 + 1);
P1(2:end-1) = 2 * P1(2:end-1);

freq = (0 : N_fft/2) * (fs / N_fft);  % frequency axis [Hz]

% Power in dB (floor at -160 dBV to avoid log(0))
psd_db = 20 * log10(max(P1, 1e-8));

% ── Smooth spectrum ───────────────────────────────────────────────────────
if cfg.cf_smooth_bins > 1
    psd_smooth = movmean(psd_db, cfg.cf_smooth_bins);
else
    psd_smooth = psd_db;
end

% ── Peak search inside configured band ───────────────────────────────────
search_mask = (freq >= cfg.cf_search_min_hz) & (freq <= cfg.cf_search_max_hz);

if ~any(search_mask)
    error('detect_center_frequency: search band [%.1f, %.1f] MHz is empty.', ...
          cfg.cf_search_min_hz/1e6, cfg.cf_search_max_hz/1e6);
end

freq_s    = freq(search_mask);
psd_s     = psd_db(search_mask);
psd_s_smooth = psd_smooth(search_mask); % for optional fallback only

% Strongest peak in search band
[~, idx_local] = max(psd_s);
idx_global     = find(search_mask, 1) + idx_local - 1;

% ── Parabolic interpolation for sub-bin refinement ───────────────────────
if idx_global > 1 && idx_global < numel(psd_smooth)
    alpha = psd_smooth(idx_global - 1);
    beta  = psd_smooth(idx_global);
    gamma = psd_smooth(idx_global + 1);
    delta = 0.5 * (alpha - gamma) / (alpha - 2*beta + gamma + eps);
    delta = max(-0.5, min(0.5, delta));   % clamp to ±0.5 bins
else
    delta = 0;
end

bin_width = fs / N_fft;
fc = freq(idx_global) + delta * bin_width;
fc_auto = fc;

% ── Lab IF: force or prefer expected downconversion frequency ─────────────
if isfield(cfg, 'expected_if_hz') && ~isempty(cfg.expected_if_hz)
    exp_if = cfg.expected_if_hz;
    in_band = (exp_if >= cfg.cf_search_min_hz) && (exp_if <= cfg.cf_search_max_hz);

    if isfield(cfg, 'cf_force_expected_if') && cfg.cf_force_expected_if && in_band
        fc = exp_if;
        fprintf('  Using expected IF %.4f MHz (cf_force_expected_if)\n', fc / 1e6);
    elseif isfield(cfg, 'cf_prefer_expected_if') && cfg.cf_prefer_expected_if && in_band
        max_off = 5e6;
        if isfield(cfg, 'cf_max_offset_hz') && ~isempty(cfg.cf_max_offset_hz)
            max_off = cfg.cf_max_offset_hz;
        end
        if abs(fc_auto - exp_if) > max_off
            near = abs(freq_s - exp_if) <= 10e6;
            if any(near)
                psd_near = psd_s(near);
                freq_near = freq_s(near);
                [p_near, ~] = max(psd_near);
                fprintf('  Auto peak %.4f MHz (%.2f MHz from expected) — using lab IF %.4f MHz', ...
                    fc_auto / 1e6, (fc_auto - exp_if) / 1e6, exp_if / 1e6);
                if p_near < psd_s(idx_local) - 6
                    fprintf(' (spur %.1f dB stronger; SNR may be low)\n', psd_s(idx_local) - p_near);
                else
                    fprintf('\n');
                end
            else
                fprintf('  Auto peak %.4f MHz — using expected IF %.4f MHz (out of band spur)\n', ...
                    fc_auto / 1e6, exp_if / 1e6);
            end
            fc = exp_if;
        end
    end
end

% Legacy fallback (weaker spur rule) when prefer/force did not apply
if isfield(cfg, 'cf_use_expected_fallback') && cfg.cf_use_expected_fallback ...
        && isfield(cfg, 'expected_if_hz') && ~isempty(cfg.expected_if_hz) ...
        && abs(fc - cfg.expected_if_hz) > 5e6
        near = abs(freq_s - cfg.expected_if_hz) <= 10e6;
        if any(near)
            psd_near = psd_s(near);
            freq_near = freq_s(near);
            [p_near, il] = max(psd_near);
            p_band = psd_s(idx_local);
            if p_near >= p_band - 3
                fc_old = fc;
                fc = freq_near(il);
                idx_near = find(freq == freq_near(il), 1, 'first');
                if idx_near > 1 && idx_near < numel(psd_smooth)
                    alpha = psd_smooth(idx_near - 1);
                    beta  = psd_smooth(idx_near);
                    gamma = psd_smooth(idx_near + 1);
                    delta = 0.5 * (alpha - gamma) / (alpha - 2*beta + gamma + eps);
                    delta = max(-0.5, min(0.5, delta));
                    fc = fc + delta * bin_width;
                end
                fprintf('  Band peak %.4f MHz — using %.4f MHz (near expected, within 3 dB)\n', ...
                    fc_old / 1e6, fc / 1e6);
            else
                fprintf('  Band peak %.4f MHz kept (%.1f dB above spur near expected)\n', ...
                    fc / 1e6, p_band - p_near);
            end
        end
end

% ── Diagnostics ──────────────────────────────────────────────────────────
fprintf('  FFT size         : %d points\n', N_fft);
fprintf('  Freq resolution  : %.2f kHz\n', bin_width / 1e3);
fprintf('  Peak bin         : %.4f MHz  (raw)\n', freq(idx_global) / 1e6);
fprintf('  Interpolated fc  : %.4f MHz\n', fc / 1e6);
fprintf('  Peak power       : %.1f dBV\n', psd_smooth(idx_global));

% ── Pack output info ─────────────────────────────────────────────────────
info.freq       = freq;
info.psd_db     = psd_db;
info.psd_smooth = psd_smooth;
info.peak_freq  = fc;
info.search_min = cfg.cf_search_min_hz;
info.search_max = cfg.cf_search_max_hz;
info.bin_width  = bin_width;

end

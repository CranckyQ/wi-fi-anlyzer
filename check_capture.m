function report = check_capture(capture_id, num_samples)
% CHECK_CAPTURE  Headless signal check (no Signal Processing Toolbox required).
if nargin < 1, capture_id = '01'; end
if nargin < 2, num_samples = 20e6; end

addpath(fullfile(fileparts(mfilename('fullpath')), 'src'));
cfg = config();
cfg.capture_id = capture_id;
cfg.num_samples = num_samples;
cfg = apply_capture_cfg(cfg);

[data, N, fs] = load_raw_data(cfg);

% --- IF peak (manual Hann window, base MATLAB fft only) ---
n_use = min(round(cfg.cf_detect_samples), N);
x = double(data(1:n_use));
x = x - mean(x);
n_fft = 2^nextpow2(n_use);
w = 0.5 - 0.5 * cos(2 * pi * (0:n_use - 1)' / (n_use - 1));
cg = sum(w) / n_use;
X = fft(x .* w, n_fft);
P = abs(X(1:n_fft/2 + 1)) / (n_use * cg);
P(2:end-1) = 2 * P(2:end-1);
freq = (0:n_fft/2) * (fs / n_fft);
mask = freq >= cfg.cf_search_min_hz & freq <= cfg.cf_search_max_hz;
[~, il] = max(P(mask));
fc = freq(mask);
fc = fc(il);

% --- Bursts (envelope = smoothed |x|, no hilbert) ---
dt = 1 / fs;
smooth_samp = max(3, round(1e-6 / dt));
env = sqrt(movmean(double(data).^2, smooth_samp));
noise = prctile(env, 10);
sig = prctile(env, 90);
thr = noise + cfg.quick_burst_threshold_rel * (sig - noise);
mask_b = env > thr;
% movmean instead of medfilt1 (no Signal Processing Toolbox required)
mask_b = conv(double(mask_b), ones(smooth_samp, 1) / smooth_samp, 'same') > 0.5;
d = diff([0; mask_b(:); 0]);
starts = find(d == 1);
ends = find(d == -1) - 1;
min_s = max(1, round(cfg.burst_min_dur_us * 1e-6 / dt));
valid = (ends - starts) >= min_s;
starts = starts(valid);
ends = ends(valid);
n_bursts = numel(starts);

fprintf('\n========== Capture WIFI_CH1_%s ==========\n', cfg.capture_id);
fprintf('File      : %s\n', cfg.filename);
fprintf('Samples   : %d (%.3f ms)\n', N, N / fs * 1e3);
fprintf('RMS       : %.4f V\n', rms(double(data)));
fprintf('IF peak   : %.4f MHz (search %.0f–%.0f MHz)\n', ...
    fc / 1e6, cfg.cf_search_min_hz / 1e6, cfg.cf_search_max_hz / 1e6);
fprintf('Expected  : %.1f MHz (delta %.3f MHz)\n', ...
    cfg.expected_if_hz / 1e6, (fc - cfg.expected_if_hz) / 1e6);
fprintf('Bursts    : %d\n', n_bursts);
if n_bursts > 0
    fprintf('First burst: start %.3f ms, dur %.1f us\n', ...
        (starts(1) - 1) / fs * 1e3, (ends(1) - starts(1)) / fs * 1e6);
end
if abs(fc - cfg.expected_if_hz) < 5e6
    fprintf('IF check  : OK (within 5 MHz)\n');
else
    fprintf('IF check  : WARN — far from expected IF\n');
end
if n_bursts > 0
    fprintf('Burst check: OK\n');
else
    fprintf('Burst check: WARN — no bursts (try lower threshold)\n');
end
fprintf('==========================================\n\n');

report = struct('capture_id', cfg.capture_id, 'filename', cfg.filename, ...
    'N', N, 'fc_hz', fc, 'n_bursts', n_bursts, 'starts', starts, 'ends', ends);

end

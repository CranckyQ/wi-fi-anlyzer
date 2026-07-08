function info = quick_burst_preview(cfg)
% QUICK_BURST_PREVIEW  Fast check like Wifi_04.m (bursts + IF spectrum).
%
% Loads a slice of the raw capture, finds bursts on the real IF signal,
% and plots envelope + FFT of the first burst. Use before running main.m.
%
% Example:
%   cfg = config();
%   cfg.capture_id = '02';
%   cfg.num_samples = 50e6;
%   cfg = apply_capture_cfg(cfg);
%   quick_burst_preview(cfg);

if nargin < 1
    cfg = config();
    cfg = apply_capture_cfg(cfg);
end

repo_root = fileparts(fileparts(mfilename('fullpath')));
addpath(fullfile(repo_root, 'src'));

[data_volts, N, fs] = load_raw_data(cfg);
dt = 1 / fs;
time = (0:N-1) * dt;

fprintf('\n=== Quick burst preview (Wifi_04-style) ===\n');

chunk_size = min(round(10e6), N);
num_chunks = ceil(N / chunk_size);
envelope = zeros(N, 1, 'single');

fprintf('Calculating envelope (%d chunks)...\n', num_chunks);
for i = 1:num_chunks
    i1 = (i - 1) * chunk_size + 1;
    i2 = min(i * chunk_size, N);
    chunk = double(data_volts(i1:i2));
    if exist('hilbert', 'file') == 2
        envelope(i1:i2) = abs(hilbert(chunk));
    else
        envelope(i1:i2) = abs(chunk);
    end
end

smooth_samp = max(3, round(1e-6 / dt));
envelope_smooth = movmean(envelope, smooth_samp);

noise_level = prctile(envelope_smooth, 10);
signal_level = prctile(envelope_smooth, 90);
rel = cfg.quick_burst_threshold_rel;
threshold = noise_level + rel * (signal_level - noise_level);
burst_mask = envelope_smooth > threshold;

min_burst_samples = max(1, round(cfg.burst_min_dur_us * 1e-6 / dt));
burst_mask = conv(double(burst_mask), ones(smooth_samp, 1) / smooth_samp, 'same') > 0.5;

d = diff([0; burst_mask(:); 0]);
burst_starts = find(d == 1);
burst_ends = find(d == -1) - 1;
valid = (burst_ends - burst_starts) >= min_burst_samples;
burst_starts = burst_starts(valid);
burst_ends = burst_ends(valid);

fprintf('Noise level : %.3e V\n', noise_level);
fprintf('Signal level: %.3e V\n', signal_level);
fprintf('Threshold   : %.3e V (rel=%.2f)\n', threshold, rel);
fprintf('Bursts found: %d\n', numel(burst_starts));

if ~isempty(burst_starts)
    fprintf('\nFirst 10 bursts:\n');
    fprintf('Burst  Start (ms)  Duration (us)  Peak (V)\n');
    for k = 1:min(10, numel(burst_starts))
        dur_us = (burst_ends(k) - burst_starts(k)) * dt * 1e6;
        peak_v = max(envelope(burst_starts(k):burst_ends(k)));
        fprintf('%4d   %12.3f   %11.2f   %7.4f\n', ...
            k, time(burst_starts(k)) * 1e3, dur_us, peak_v);
    end
end

fig1 = figure('Name', 'Quick burst preview');
downsample_factor = max(1, floor(N / 1e6));
time_ds = time(1:downsample_factor:end);
data_ds = data_volts(1:downsample_factor:end);
env_ds = envelope_smooth(1:downsample_factor:end);

subplot(2, 1, 1);
plot(time_ds * 1e3, data_ds, 'b-', 'LineWidth', 0.5);
hold on;
plot(time_ds * 1e3, env_ds, 'r-', 'LineWidth', 1);
yline(threshold, 'g--', 'Threshold');
grid on;
xlabel('Time (ms)');
ylabel('Voltage (V)');
title(sprintf('Capture %s — envelope', cfg.capture_id));
legend('Signal', 'Envelope', 'Location', 'best');

if ~isempty(burst_starts)
    b1 = burst_starts(1);
    win = round(10e-6 / dt);
    i1 = max(1, b1 - win);
    i2 = min(N, b1 + win);
    subplot(2, 1, 2);
    plot(time(i1:i2) * 1e6, data_volts(i1:i2), 'b-');
    hold on;
    plot(time(i1:i2) * 1e6, envelope_smooth(i1:i2), 'r-', 'LineWidth', 1);
    xline(time(burst_starts(1)) * 1e6, 'g--', 'Burst start');
    xline(time(burst_ends(1)) * 1e6, 'r--', 'Burst end');
    grid on;
    xlabel('Time (us)');
    ylabel('Voltage (V)');
    title('First burst (10 us window)');

    burst_data = double(data_volts(burst_starts(1):burst_ends(1)));
    N_fft = 2^nextpow2(numel(burst_data));
    if exist('hann', 'file') == 2
        win_h = hann(numel(burst_data), 'periodic');
    else
        win_h = hann_periodic(numel(burst_data));
    end
    Y = fft(burst_data .* win_h, N_fft);
    P2 = abs(Y / N_fft);
    P1 = P2(1:N_fft/2 + 1);
    P1(2:end-1) = 2 * P1(2:end-1);
    freq = fs * (0:(N_fft/2)) / N_fft;

    if_hz = cfg.expected_if_hz;
    search = (freq > 30e6) & (freq < 70e6);
    [peak_mag, idx_local] = max(P1(search));
    freq_search = freq(search);
    peak_freq = freq_search(idx_local);

    fprintf('\nFirst-burst FFT:\n');
    fprintf('  Peak frequency : %.6f MHz\n', peak_freq / 1e6);
    fprintf('  Expected IF    : %.1f MHz\n', if_hz / 1e6);
    fprintf('  Error          : %.3f MHz\n', (peak_freq - if_hz) / 1e6);

    figure('Name', 'Quick burst spectrum');
    subplot(2, 1, 1);
    plot(freq / 1e6, P1, 'b-');
    hold on;
    plot(peak_freq / 1e6, peak_mag, 'ro', 'MarkerSize', 8);
    xline(if_hz / 1e6, 'g--', sprintf('Expected %.1f MHz', if_hz / 1e6));
    grid on;
    xlabel('Frequency (MHz)');
    ylabel('Magnitude (V)');
    title(sprintf('First burst spectrum — peak %.3f MHz', peak_freq / 1e6));

    zoom = (freq > 20e6) & (freq < 80e6);
    subplot(2, 1, 2);
    plot(freq(zoom) / 1e6, P1(zoom), 'b-', 'LineWidth', 1.2);
    hold on;
    plot(peak_freq / 1e6, peak_mag, 'ro', 'MarkerSize', 8);
    xline(if_hz / 1e6, 'g--');
    grid on;
    xlabel('Frequency (MHz)');
    title('Zoom 20–80 MHz');
end

info = struct( ...
    'burst_starts', burst_starts, ...
    'burst_ends', burst_ends, ...
    'threshold', threshold, ...
    'noise_level', noise_level, ...
    'signal_level', signal_level, ...
    'N', N, ...
    'fs', fs);

end

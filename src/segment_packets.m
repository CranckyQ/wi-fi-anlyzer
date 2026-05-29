function [packets, info] = segment_packets(iq_bb, fs_bb, cfg)
% SEGMENT_PACKETS  Partition baseband IQ stream into individual 802.11 frames.
%
% Algorithm
%   1. Compute instantaneous power envelope (smoothed).
%   2. Derive an adaptive threshold (noise floor + relative offset).
%   3. Build a binary ON/OFF mask; bridge short gaps; drop short bursts.
%   4. Detect rising and falling edges → burst start/end sample indices.
%   5. Extract each burst with configurable guard samples on each side.
%
% Inputs
%   iq_bb  — complex baseband IQ vector (double)
%   fs_bb  — baseband sample rate [Hz]
%   cfg    — config struct
%
% Outputs
%   packets — cell array; each cell is a complex IQ vector for one packet
%   info    — struct with burst metadata and envelope for plotting
%               .starts_s  [s]   burst start times
%               .ends_s    [s]   burst end times
%               .durations_us    burst durations [µs]
%               .envelope        smoothed power envelope (same length as iq_bb)
%               .threshold       detection threshold value
%               .noise_floor

N     = numel(iq_bb);
t_vec = (0:N-1) / fs_bb;              % time axis [s]

% ── Convert config times to samples ──────────────────────────────────────
smooth_samp = max(3, round(cfg.burst_smooth_us * 1e-6 * fs_bb));
min_samp    = max(1, round(cfg.burst_min_dur_us * 1e-6 * fs_bb));
gap_samp    = max(1, round(cfg.burst_max_gap_us * 1e-6 * fs_bb));
guard_samp  = max(0, round(cfg.burst_guard_us * 1e-6 * fs_bb));

% ── Instantaneous power envelope ─────────────────────────────────────────
%   |IQ|^2 is proportional to instantaneous power; smooth with moving mean.
power_inst = abs(iq_bb).^2;
envelope   = sqrt(movmean(power_inst, smooth_samp));   % amplitude-like

% ── Adaptive threshold ────────────────────────────────────────────────────
%   Split signal into blocks to robustly estimate noise and signal levels.
block = max(1, floor(N / 200));
noise_est  = zeros(ceil(N/block), 1);
for k = 1:numel(noise_est)
    seg = envelope((k-1)*block+1 : min(k*block, N));
    noise_est(k) = prctile(seg, 20);
end
noise_floor = median(noise_est);
peak_level  = prctile(envelope, 99);

threshold = noise_floor + cfg.burst_threshold_rel * (peak_level - noise_floor);

fprintf('  Noise floor : %.4e\n', noise_floor);
fprintf('  Peak level  : %.4e\n', peak_level);
fprintf('  Threshold   : %.4e\n', threshold);

% ── Binary mask ──────────────────────────────────────────────────────────
mask = envelope > threshold;

% Bridge gaps shorter than gap_samp (fill 0-runs inside bursts)
if gap_samp > 0
    mask = bridge_gaps(mask, gap_samp);
end

% ── Edge detection ───────────────────────────────────────────────────────
d = diff([0; mask(:); 0]);
rising  = find(d ==  1);    % sample index of burst start
falling = find(d == -1) - 1;% sample index of burst end (inclusive)

% Ensure paired
n_pairs = min(numel(rising), numel(falling));
rising  = rising(1:n_pairs);
falling = falling(1:n_pairs);

% ── Filter by minimum duration ───────────────────────────────────────────
dur_samp  = falling - rising + 1;
valid     = dur_samp >= min_samp;
rising    = rising(valid);
falling   = falling(valid);
dur_samp  = dur_samp(valid);

n_bursts = numel(rising);
fprintf('  Bursts found (before merge): %d\n', n_bursts);

% Merge bursts in the same burst train (close gaps → one longer chunk)
train_gap_samp = max(1, round(cfg.burst_train_gap_us * 1e-6 * fs_bb));
if isfield(cfg, 'burst_train_gap_us') && n_bursts > 1
    mr = rising(1);
    mf = falling(1);
    for k = 2:n_bursts
        gap = rising(k) - mf(end) - 1;
        if gap <= train_gap_samp
            mf(end) = falling(k);
        else
            mr(end + 1) = rising(k); %#ok<AGROW>
            mf(end + 1) = falling(k); %#ok<AGROW>
        end
    end
    rising = mr;
    falling = mf;
    dur_samp = falling - rising + 1;
    n_bursts = numel(rising);
    fprintf('  Bursts after train merge (gap <= %.0f us): %d\n', ...
        cfg.burst_train_gap_us, n_bursts);
end

% ── Extract packet IQ with guard samples ─────────────────────────────────
packets = cell(n_bursts, 1);

for k = 1:n_bursts
    i1 = max(1,   rising(k)  - guard_samp);
    i2 = min(N,   falling(k) + guard_samp);
    packets{k} = iq_bb(i1:i2);
end

sts_split = [];
if isfield(cfg, 'split_by_sts') && cfg.split_by_sts
    [packets, sts_split] = split_packets_by_sts(packets, fs_bb, cfg);
end

% ── Output info struct ────────────────────────────────────────────────────
info.starts_s     = (rising  - 1) / fs_bb;
info.ends_s       = (falling - 1) / fs_bb;
info.durations_us = dur_samp / fs_bb * 1e6;
info.envelope     = envelope;
info.threshold    = threshold;
info.noise_floor  = noise_floor;
info.t_vec        = t_vec;
info.sts_split    = sts_split;

% ── Print summary ────────────────────────────────────────────────────────
if cfg.verbose && n_bursts > 0
    fprintf('\n  %-6s  %-14s  %-14s  %s\n', ...
            'Burst', 'Start (ms)', 'End (ms)', 'Duration (µs)');
    fprintf('  %s\n', repmat('-', 1, 50));
    for k = 1:min(10, n_bursts)
        fprintf('  %-6d  %-14.4f  %-14.4f  %.2f\n', ...
                k, info.starts_s(k)*1e3, info.ends_s(k)*1e3, info.durations_us(k));
    end
    if n_bursts > 10
        fprintf('  ... and %d more bursts\n', n_bursts - 10);
    end
end

end


% ── Helper: bridge short OFF gaps ────────────────────────────────────────
function mask_out = bridge_gaps(mask_in, max_gap)
% Fill runs of zeros shorter than max_gap samples that are surrounded by ones.
mask_out = mask_in;
d = diff([1; mask_in(:); 1]);
fall = find(d == -1);
rise = find(d ==  1);
for k = 1:min(numel(fall), numel(rise))
    gap = rise(k) - fall(k);
    if gap > 0 && gap <= max_gap
        mask_out(fall(k):rise(k)-1) = true;
    end
end
end

function [info, mask] = identify_bursts_envelope(signal, fs, cfg)
% IDENTIFY_BURSTS_ENVELOPE  Detect burst start/end from smoothed amplitude envelope.
%
% Works on real voltage samples (Step 1) or complex baseband IQ (Step 4).
% Uses the same threshold logic as segment_packets.m.

if isreal(signal)
    power_inst = signal(:).^2;
else
    power_inst = abs(signal(:)).^2;
end

smooth_samp = max(3, round(cfg.burst_smooth_us * 1e-6 * fs));
min_samp    = max(1, round(cfg.burst_min_dur_us * 1e-6 * fs));
gap_samp    = max(1, round(cfg.burst_max_gap_us * 1e-6 * fs));

envelope = sqrt(movmean(power_inst, smooth_samp));

block = max(1, floor(numel(envelope) / 200));
noise_est = zeros(ceil(numel(envelope) / block), 1);
for k = 1:numel(noise_est)
    seg = envelope((k-1)*block+1 : min(k*block, numel(envelope)));
    noise_est(k) = prctile(seg, 20);
end
noise_floor = median(noise_est);
peak_level  = prctile(envelope, 99);
threshold = noise_floor + cfg.burst_threshold_rel * (peak_level - noise_floor);

mask = envelope > threshold;
if gap_samp > 0
    mask = bridge_gaps(mask, gap_samp);
end

d = diff([0; mask(:); 0]);
rising  = find(d ==  1);
falling = find(d == -1) - 1;

n_pairs = min(numel(rising), numel(falling));
rising  = rising(1:n_pairs);
falling = falling(1:n_pairs);

dur_samp = falling - rising + 1;
valid = dur_samp >= min_samp;
rising  = rising(valid);
falling = falling(valid);
dur_samp = dur_samp(valid);

info = struct();
info.starts_s     = (rising  - 1) / fs;
info.ends_s       = (falling - 1) / fs;
info.durations_us = dur_samp / fs * 1e6;
info.start_sample = rising;
info.end_sample   = falling;
info.envelope     = envelope;
info.threshold    = threshold;
info.noise_floor  = noise_floor;
info.n_bursts     = numel(rising);

end


function mask_out = bridge_gaps(mask_in, max_gap)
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

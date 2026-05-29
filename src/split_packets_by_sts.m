function [packets, split_info] = split_packets_by_sts(packets, fs_bb, cfg)
% SPLIT_PACKETS_BY_STS  Re-segment long bursts at 802.11 STS correlations.
%
% Energy-based segmentation often starts mid-burst-train.  This finds each
% short-training field and extracts a window around it for demodulation.

if nargin < 3 || ~isfield(cfg, 'split_by_sts') || ~cfg.split_by_sts
    split_info = struct('num_in', numel(packets), 'num_out', numel(packets), 'sts_peaks', {});
    return
end

min_peak = 0.32;
if isfield(cfg, 'sts_peak_min')
    min_peak = cfg.sts_peak_min * 0.75;
end
min_sep_samp = max(1, round(180e-6 * fs_bb));
guard_samp = max(1, round(24e-6 * fs_bb));
max_frame_samp = max(1, round(2.5e-3 * fs_bb));

[sts_period, ~] = wlan_sts_template(fs_bb);
m = numel(sts_period);

out = {};
peak_log = cell(numel(packets), 1);

for k = 1:numel(packets)
    iq = packets{k}(:);
    peaks = find_sts_peaks(iq, sts_period, min_peak, min_sep_samp);
    peak_log{k} = peaks;

    if isempty(peaks)
        out{end + 1} = iq; %#ok<AGROW>
        continue
    end

    for p = 1:numel(peaks)
        i1 = max(1, peaks(p) - guard_samp);
        i2 = min(numel(iq), peaks(p) + max_frame_samp);
        if p < numel(peaks)
            i2 = min(i2, peaks(p + 1) - 1);
        end
        if i2 > i1 + round(200e-6 * fs_bb)
            out{end + 1} = iq(i1:i2); %#ok<AGROW>
        end
    end
end

if isempty(out)
    packets = packets(:);
else
    packets = out(:);
end

split_info = struct('num_in', numel(peak_log), 'num_out', numel(packets), 'sts_peaks', peak_log);

if cfg.verbose
    fprintf('  STS re-segment: %d energy bursts → %d STS-aligned chunks\n', ...
        split_info.num_in, split_info.num_out);
end

end


function peaks = find_sts_peaks(iq, sts_period, min_peak, min_sep)
% FIND_STS_PEAKS  Local maxima of normalised STS correlation.

n = numel(iq);
m = numel(sts_period);
if n < m + 64
    peaks = [];
    return
end

corr = zeros(n - m + 1, 1);
ref_pwr = sum(abs(sts_period).^2) + 1e-12;
for off = 1:(n - m + 1)
    seg = iq(off:off + m - 1);
    corr(off) = abs(sum(conj(sts_period) .* seg))^2 / ...
        (ref_pwr * sum(abs(seg).^2) + 1e-12);
end

% Smooth + peak pick
win = 5;
corr_s = movmax(corr, win);

peaks = [];
for off = 2:(numel(corr_s) - 1)
    if corr_s(off) >= min_peak && corr_s(off) >= corr_s(off - 1) && corr_s(off) >= corr_s(off + 1)
        if isempty(peaks) || (off - peaks(end)) >= min_sep
            peaks(end + 1) = off; %#ok<AGROW>
        elseif corr_s(off) > corr_s(peaks(end))
            peaks(end) = off;
        end
    end
end

end

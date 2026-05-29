function [start_idx, peak_val] = find_sts_start(iq, fs)
% FIND_STS_START  Cross-correlate burst with 802.11 short training period.
%
% Returns 1-based index where STF alignment is strongest.

iq = iq(:);
[sts_period, ~] = wlan_sts_template(fs);
n = numel(iq);
m = numel(sts_period);
if n < m + 64
    start_idx = 1;
    peak_val = 0;
    return
end

% Normalised sliding correlation (magnitude)
best = 0;
start_idx = 1;
ref_pwr = sum(abs(sts_period).^2) + 1e-12;
search_end = min(n - m, round(0.25e-3 * fs));  % first 250 µs only (avoid mid-train STS)
for off = 1:search_end
    seg = iq(off:off + m - 1);
    c = abs(sum(conj(sts_period) .* seg))^2 / (ref_pwr * sum(abs(seg).^2) + 1e-12);
    if c > best
        best = c;
        start_idx = off;
    end
end
peak_val = best;

end

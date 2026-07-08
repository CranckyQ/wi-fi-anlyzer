function [start_idx, peak_val] = find_sts_start(iq, fs, min_off)
% FIND_STS_START  Cross-correlate burst with 802.11 short training period.
%
% Returns 1-based index where STF alignment is strongest.
% Optional min_off skips early false correlations (e.g. burst guard region).

if nargin < 3 || isempty(min_off)
    min_off = 1;
end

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
start_idx = max(1, min_off);
ref_pwr = sum(abs(sts_period).^2) + 1e-12;
% Limit search to the start of the burst (preamble is always early)
max_off = min(n - m, max(round(120e-6 * fs), m + 64));
min_off = max(1, min(min_off, max_off));

for off = min_off:max_off
    seg = iq(off:off + m - 1);
    c = abs(sum(conj(sts_period) .* seg))^2 / (ref_pwr * sum(abs(seg).^2) + 1e-12);
    if c > best
        best = c;
        start_idx = off;
    end
end
peak_val = best;

end

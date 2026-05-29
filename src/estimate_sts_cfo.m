function [cfo_hz, n_used] = estimate_sts_cfo(iq, fs, sts_start)
% ESTIMATE_STS_CFO  Fine CFO from 802.11 STF 0.8 µs periodicity (multi-segment).
%
% Averages phase estimates over several STF segments for robustness.

iq = iq(:);
short_lag = round(0.8e-6 * fs);
cfo_hz = 0;
n_used = 0;

if short_lag < 1 || sts_start < 1 || sts_start + short_lag >= numel(iq)
    return
end

seg_len = min(round(8e-6 * fs), numel(iq) - sts_start - short_lag);
if seg_len < short_lag + 8
    return
end

seg = iq(sts_start : sts_start + seg_len + short_lag - 1);
estimates = zeros(5, 1);
weights = zeros(5, 1);
idx = 0;

% Average CFO from multiple 0.8 µs offsets inside STF
for rep = 0:4
    off = rep * short_lag;
    n = seg_len - off;
    if n < short_lag + 4
        continue
    end
    a = seg(1 + off : n);
    b = seg(short_lag + 1 + off : short_lag + n);
    r = sum(conj(a) .* b);
    if abs(r) < 1e-12
        continue
    end
    idx = idx + 1;
    phi = angle(r);
    estimates(idx) = phi / (2 * pi * short_lag / fs);
    weights(idx) = abs(r);
end

if idx < 1
    return
end

estimates = estimates(1:idx);
weights = weights(1:idx);
cfo_hz = sum(estimates .* weights) / sum(weights);
n_used = idx;

end

function [sts_period, sts_stf] = wlan_sts_template(fs)
% WLAN_STS_TEMPLATE  802.11a/g short training sequence (time domain).
%
% One period = 0.8 us (16 samples @ 20 MS/s).  STF = 10 periods (8 us).

if nargin < 1
    fs = 20e6;
end

% Frequency-domain STS (64-pt, fftshift layout) — 802.11 Table 17-7
P = [0, 0, 1+1i, 0, 0, 0, -1-1i, 0, 0, 0, 1+1i, 0, 0, 0, -1-1i, 0, 0, 0, -1-1i, ...
     0, 0, 0, 1+1i, 0, 0, 0, 0, 0, 0, -1-1i, 0, 0, 0, -1-1i, 0, 0, 0, 1+1i, 0, ...
     0, 0, 1+1i, 0, 0, 0, 0, 0, 0, 1+1i, 0, 0, 0, -1-1i, 0, 0, 0, 1+1i, 0, 0, ...
     0, -1-1i, 0, 0, 0, 1+1i, 0, 0, 0, 1+1i, 0, 0, 0];
P = sqrt(13/6) * P(:);
s = ifft(fftshift(P), 64);
s = s / sqrt(mean(abs(s).^2));

period_len = max(1, round(0.8e-6 * fs));
if period_len == 16
    sts_period = s(1:16);
else
    idx = round(linspace(1, 16, period_len));
    sts_period = s(idx);
    sts_period = sts_period / sqrt(mean(abs(sts_period).^2));
end

sts_stf = repmat(sts_period, 10, 1);

end

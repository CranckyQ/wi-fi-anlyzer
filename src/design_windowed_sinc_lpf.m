function b = design_windowed_sinc_lpf(fs, fp, fs_stop)
% DESIGN_WINDOWED_SINC_LPF  Kaiser-like Hamming-windowed sinc lowpass (no toolbox).
%
% fs       — sample rate [Hz]
% fp       — passband edge [Hz]
% fs_stop  — stopband edge [Hz]

delta_f = max(fs_stop - fp, fp * 0.1);
As = 60;
% Hamming order estimate (Harris)
M = ceil((As - 8) / (2.285 * 2 * pi * delta_f / fs));
M = max(M, 31);
M = min(M, 511);
if mod(M, 2) == 0
    M = M + 1;
end

n = (0:M - 1).';
center = (M - 1) / 2;
fc = fp / fs;
h = 2 * fc * my_sinc(2 * fc * (n - center));
w = 0.54 - 0.46 * cos(2 * pi * n / (M - 1));  % Hamming
b = (h .* w);
b = b / sum(b);

end

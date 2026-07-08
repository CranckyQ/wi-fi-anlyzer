function [iq_bb, fs_bb] = shift_to_baseband(data_volts, fs, fc, cfg)
% SHIFT_TO_BASEBAND  Heterodyne the real signal to complex baseband.
%
% Processing chain
%   real input  →  complex mix (× e^{-j2π fc t})  →  LPF  →  decimate
%
% The result is a complex IQ stream centred at 0 Hz with sample rate fs_bb.
%
% Inputs
%   data_volts — real single-precision voltage vector
%   fs         — original sample rate [Hz]  (1 GS/s)
%   fc         — detected center frequency [Hz]
%   cfg        — config struct
%                  .bb_bw_hz                 one-sided LPF cutoff [Hz]
%                  .bb_downsample_rate       target sample rate after decimation [Hz]
%                  .bb_mix_chunk_samples     optional — mix in chunks (default 20e6)
%                  .use_polyphase_decimate   optional — use upfirdn (default true)
%
% Outputs
%   iq_bb  — complex baseband signal (double)
%   fs_bb  — baseband sample rate [Hz]

% ── Decimation factor ────────────────────────────────────────────────────
%   Must be a positive integer.  Round to nearest integer and warn if
%   the requested rate is not exactly achievable.
dec_factor = round(fs / cfg.bb_downsample_rate);
if dec_factor < 1
    dec_factor = 1;
end
fs_bb = fs / dec_factor;

if abs(fs_bb - cfg.bb_downsample_rate) / cfg.bb_downsample_rate > 0.01
    fprintf('  Note: exact downsample rate %.3g MS/s not achievable.\n', ...
            cfg.bb_downsample_rate / 1e6);
end
fprintf('  Decimation factor: %d  →  fs_bb = %.4g MS/s\n', dec_factor, fs_bb/1e6);

N = numel(data_volts);

% Mixing chunk size (configurable).  Never build t=(0:N-1)/fs at full length —
% that alone is ~8 bytes × N (double) and can exceed RAM for long captures.
if isfield(cfg, 'bb_mix_chunk_samples') && ~isempty(cfg.bb_mix_chunk_samples)
    chunk_size = cfg.bb_mix_chunk_samples;
else
    chunk_size = 20e6;
end
chunk_size = max(1000, round(chunk_size));
num_chunks = ceil(N / chunk_size);

iq_shifted = complex(zeros(N, 1, 'single'));

for k = 1:num_chunks
    i1 = (k-1)*chunk_size + 1;
    i2 = min(k*chunk_size, N);
    % Column time base for this chunk only (avoids O(N) full t vector)
    tk = ((i1-1):(i2-1)).' / fs;
    iq_shifted(i1:i2) = single(double(data_volts(i1:i2)) .* exp(-1j * 2*pi * fc * tk));
end

% ── Low-pass filter ───────────────────────────────────────────────────────
%   FIR equiripple (Parks-McClellan) designed for:
%     passband edge  = bb_bw_hz           (flat within WiFi channel)
%     stopband edge  = bb_bw_hz * 1.25    (transition band = 25%)
%     passband ripple = 0.1 dB
%     stopband atten  = 60 dB
%
%   Filter order is determined automatically by firpmord.

fp = cfg.bb_bw_hz;                     % passband edge
fs_stop = fp * 1.25;                   % stopband edge
if fs_stop > fs/2
    fs_stop = fs/2 * 0.95;
end

% Normalize frequencies (0…1 where 1 = fs/2)
f_norm = [fp, fs_stop] / (fs/2);
f_norm = min(f_norm, 0.9999);

fprintf('  LPF: passband %.2f MHz  stopband %.2f MHz\n', fp/1e6, fs_stop/1e6);

has_sp = (exist('firpm', 'file') == 2) && (exist('firpmord', 'file') == 2);
use_poly = has_sp && isfield(cfg, 'use_polyphase_decimate') && cfg.use_polyphase_decimate ...
    && exist('upfirdn', 'file') == 2;

if use_poly
    [n_ord, fo, mo, w] = firpmord(f_norm, [1 0], [0.01159, 0.001]);
    n_ord = min(n_ord, 512);
    b_lpf = firpm(n_ord, fo, mo, w);
    fprintf('  LPF order: %d taps (firpm)\n', numel(b_lpf));
    % Polyphase filter + decimate: avoids computing full-rate filtered stream
    % then throwing away (dec_factor-1)/dec_factor of the samples — large CPU
    % and RAM savings vs filter() + stride.
    iq_bb = upfirdn(double(iq_shifted), b_lpf, 1, dec_factor);
    clear iq_shifted
else
    iq_bb = decimate_staged(double(iq_shifted), fs, fs_bb, fp);
    clear iq_shifted
end

fprintf('  Baseband samples : %d\n', numel(iq_bb));
fprintf('  Baseband duration: %.3f ms\n', numel(iq_bb) / fs_bb * 1e3);

end


function b = design_windowed_sinc_lpf(fs, fp, fs_stop, max_taps)
% DESIGN_WINDOWED_SINC_LPF  Hamming-windowed sinc (no Signal Processing Toolbox).

if nargin < 4
    max_taps = 255;
end

df = max(fs_stop - fp, 1e3);
N = ceil(3.3 * fs / df);
N = max(31, min(max_taps, 2 * floor(N / 2) + 1));

n = (-(N - 1) / 2 : (N - 1) / 2).';
fc = (fp + fs_stop) / 2;
h = (2 * fc / fs) * local_sinc(2 * fc / fs * n);
w = local_hamming(N);
b = h .* w;
b = b / sum(b);
fprintf('  LPF: windowed-sinc fallback, %d taps (hamming)\n', N);
end


function y = fir_decimate_poly(x, b, dec_factor)
% FIR_DECIMATE_POLY  Filter then decimate without upfirdn.

x = x(:);
b = b(:);
L = numel(b);
n_out = floor((numel(x) - L) / dec_factor) + 1;
n_out = max(0, n_out);
y = complex(zeros(n_out, 1));

for n = 1:n_out
    idx = (n - 1) * dec_factor + (1:L);
    y(n) = sum(x(idx) .* b);
end
end


function y = decimate_staged(x, fs_in, fs_out, fp)
% DECIMATE_STAGED  Two-stage FIR decimation without Signal Processing Toolbox.

ratio = round(fs_in / fs_out);
if ratio < 2
    y = x;
    return
end

f1 = round(sqrt(ratio));
while f1 > 1 && mod(ratio, f1) ~= 0
    f1 = f1 - 1;
end
if f1 < 2
    f1 = ratio;
end
f2 = ratio / f1;
fs_mid = fs_in / f1;

fp1 = min(fp * 1.5, fs_mid * 0.4);
fs1 = min(fp1 * 1.25, fs_mid * 0.45);
b1 = design_windowed_sinc_lpf(fs_in, fp1, fs1, 127);

fp2 = min(fp, fs_out * 0.4);
fs2 = min(fp2 * 1.25, fs_out * 0.45);
b2 = design_windowed_sinc_lpf(fs_mid, fp2, fs2, 127);

fprintf('  Staged decimation: %d then %d (%.3g -> %.3g MS/s)\n', ...
    f1, f2, fs_in / 1e6, fs_out / 1e6);
mid = fir_decimate_fast(x, b1, f1);
y = fir_decimate_fast(mid, b2, f2);
end


function y = fir_decimate_fast(x, b, dec_factor)
y = filter(b, 1, x);
y = y(dec_factor:dec_factor:end);
end


function y = local_sinc(x)
y = ones(size(x));
nz = x ~= 0;
y(nz) = sin(pi * x(nz)) ./ (pi * x(nz));
end


function w = local_hamming(N)
n = (0:N - 1).';
if N == 1
    w = 1;
else
    w = 0.54 - 0.46 * cos(2 * pi * n / (N - 1));
end
end

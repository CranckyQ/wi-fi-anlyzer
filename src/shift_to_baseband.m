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
    mix_sign = -1;
    if isfield(cfg, 'mix_sign') && ~isempty(cfg.mix_sign)
        mix_sign = sign(cfg.mix_sign);
        if mix_sign == 0, mix_sign = -1; end
    end
    iq_shifted(i1:i2) = single(double(data_volts(i1:i2)) .* exp(1j * mix_sign * 2*pi * fc * tk));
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
has_butter = (exist('butter', 'file') == 2) && (exist('filtfilt', 'file') == 2);
a_lpf = 1;
use_iir = false;

if has_sp
    [n_ord, fo, mo, w] = firpmord(f_norm, [1 0], [0.01159, 0.001]);
    n_ord = min(max(n_ord, 32), 512);
    b_lpf = firpm(n_ord, fo, mo, w);
    fprintf('  LPF order: %d taps (equiripple FIR)\n', numel(b_lpf));
elseif has_butter
    ord = 8;
    Wn = min(fp / (fs / 2) * 0.95, 0.99);
    [b_lpf, a_lpf] = butter(ord, Wn, 'low');
    use_iir = true;
    fprintf('  LPF: Butterworth IIR order %d, Wn=%.4f\n', ord, Wn);
else
    b_lpf = design_windowed_sinc_lpf(fs, fp, fs_stop);
    fprintf('  LPF: %d-tap windowed-sinc (Hamming), fp=%.2f MHz\n', numel(b_lpf), fp / 1e6);
end

use_poly = has_sp && ~use_iir && isfield(cfg, 'use_polyphase_decimate') ...
    && cfg.use_polyphase_decimate && exist('upfirdn', 'file') == 2;

if use_poly
    % Polyphase filter + decimate: avoids computing full-rate filtered stream
    % then throwing away (dec_factor-1)/dec_factor of the samples — large CPU
    % and RAM savings vs filter() + stride.
    iq_bb = upfirdn(double(iq_shifted), b_lpf, 1, dec_factor);
    clear iq_shifted
elseif use_iir
    iq_filtered = filtfilt(b_lpf, a_lpf, double(iq_shifted));
    clear iq_shifted
    iq_bb = iq_filtered(1 : dec_factor : end);
    clear iq_filtered
else
    iq_bb = fir_decimate(iq_shifted, b_lpf, dec_factor);
    clear iq_shifted
end

fprintf('  Baseband samples : %d\n', numel(iq_bb));
fprintf('  Baseband duration: %.3f ms\n', numel(iq_bb) / fs_bb * 1e3);

end

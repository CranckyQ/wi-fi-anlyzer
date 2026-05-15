function [data_volts, N, fs] = load_raw_data(cfg)
% LOAD_RAW_DATA  Read int16 binary samples and convert to volts.
%
% The ADC stores signed 16-bit integers.  Full-scale maps to ±input_range_mv.
%
% Inputs
%   cfg         — config struct (see config.m)
%
% Outputs
%   data_volts  — single-precision voltage vector [V]
%   N           — number of samples loaded
%   fs          — sample rate from cfg [Hz]

fs = cfg.fs;

% ── Open file ────────────────────────────────────────────────────────────
if isempty(cfg.filename) || ~isfile(cfg.filename)
    error('load_raw_data: file not found: "%s"\n  Set cfg.filename in config.m.', ...
          cfg.filename);
end

fid = fopen(cfg.filename, 'r', 'l');   % little-endian
if fid == -1
    error('load_raw_data: cannot open "%s".', cfg.filename);
end

data_raw = fread(fid, cfg.num_samples, 'int16=>int16');
fclose(fid);

N = numel(data_raw);
if N == 0
    error('load_raw_data: no samples read — check file format.');
end
if N < cfg.num_samples
    fprintf('  Warning: expected %d samples, loaded %d.\n', cfg.num_samples, N);
end

% ── Convert int16 → volts ────────────────────────────────────────────────
%   scale = (full-range [V]) / (max int16 value)
%         = (input_range_mv * 2e-3) / 65536
%   Using asymmetric int16 range: −32768 … +32767  →  divide by 32768
scale_v   = (cfg.input_range_mv * 1e-3) / 32768;
data_volts = single(data_raw) * single(scale_v);
clear data_raw

% ── Remove DC offset ─────────────────────────────────────────────────────
dc = mean(data_volts, 'double');
data_volts = data_volts - single(dc);

% ── Diagnostics ──────────────────────────────────────────────────────────
fprintf('  Samples  : %d  (%.3f ms)\n', N, N / fs * 1e3);
fprintf('  Range    : [%.4f, %.4f] V\n', min(data_volts), max(data_volts));
fprintf('  DC offset: %.6f V  (removed)\n', dc);
fprintf('  RMS      : %.6f V\n', rms(double(data_volts)));

end

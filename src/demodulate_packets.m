function results = demodulate_packets(packets, fs_bb, cfg)
% DEMODULATE_PACKETS  Demodulate each 802.11 b/g/n packet from baseband IQ.
%
% 802.11g/n uses OFDM with:
%   FFT size        = 64
%   Subcarrier spacing = 312.5 kHz  (20 MHz / 64)
%   Symbol duration = 3.2 µs  (useful) + 0.8 µs CP = 4.0 µs total
%   Preamble        = 10 × short training symbols (8 µs)
%                   + 2 × long training symbols  (8 µs)  = 16 µs total
%
% This function performs:
%   1. Coarse frequency offset correction (from short preamble auto-correlation)
%   2. Symbol extraction (remove CP, take 64-point FFT per symbol)
%   3. Channel estimation from long preamble
%   4. Equalization (one-tap per subcarrier)
%   5. SIGNAL field parsing (MCS, PSDU length, rate) — first OFDM symbol
%   6. Constellation extraction for all payload data symbols
%
% Inputs
%   packets — cell array of complex IQ vectors (one per burst)
%   fs_bb   — baseband sample rate [Hz]
%   cfg     — config struct
%
% Outputs
%   results — struct array, one element per packet:
%               .packet_idx
%               .n_symbols          — total OFDM symbols extracted
%               .constellation      — complex matrix [48 data subcarriers × n_data_symbols]
%               .freq_offset_hz
%               .cfo_corrected      — IQ after CFO correction
%               .signal_field       — struct from parse_signal_field:
%                                       .rate_mbps
%                                       .psdu_bytes
%                                       .modulation  ('BPSK'|'QPSK'|'16-QAM'|'64-QAM')
%                                       .code_rate   ('1/2'|'2/3'|'3/4')
%                                       .n_data_symbols
%                                       .parity_ok
%                                       .tail_ok
%                                       .mcs_code
%                                       .raw_bits
%                                       .status
%               .status             — 'ok' | 'too_short' | 'signal_parse_error' | 'error'

n_packets = numel(packets);

% Preallocate struct array (avoids reallocating on each results(k) = r)
sig0 = struct('status','not_parsed','rate_mbps',NaN, ...
    'psdu_bytes',0,'modulation','unknown', ...
    'code_rate','unknown','n_data_symbols',0, ...
    'parity_ok',false,'tail_ok',false, ...
    'mcs_code',0,'raw_bits',zeros(1,24));
row = struct('packet_idx',0,'n_symbols',0,'constellation',[], ...
    'freq_offset_hz',0,'cfo_corrected',[],'signal_field',sig0,'status','ok');
results = repmat(row, n_packets, 1);

% ── OFDM parameters at current sample rate ───────────────────────────────
fft_size   = cfg.demod_fft_size;                         % 64
cp_samp    = round(cfg.demod_cp_us   * 1e-6 * fs_bb);   % CP samples
sym_samp   = round(cfg.demod_sym_dur_us * 1e-6 * fs_bb);% total symbol samples
pre_samp   = round(cfg.demod_preamble_us * 1e-6 * fs_bb);% preamble samples

% Ideal samples per symbol at 20 MS/s: fft=64, cp=16 → 80 total
% At other rates, round to nearest integer
useful_samp = sym_samp - cp_samp;

fprintf('  OFDM params @ %.3g MS/s:  fft=%d  useful=%d samp  CP=%d samp  sym=%d samp\n', ...
        fs_bb/1e6, fft_size, useful_samp, cp_samp, sym_samp);

% Subcarrier indices (802.11 convention: −26…−1, +1…+26, pilots at ±7,±21)
% Zero subcarrier and guard bands are excluded.
data_subcarriers = [-26:-22, -20:-8, -6:-1, 1:6, 8:20, 22:26];   % 48 data
pilot_subcarriers = [-21, -7, 7, 21];                              % 4 pilots
active_subcarriers = sort([data_subcarriers, pilot_subcarriers]);  % 52 total

% Map to FFT bin indices (MATLAB 1-based; DC is bin 1)
% bin = mod(subcarrier, fft_size) + 1
active_bins = mod(active_subcarriers, fft_size) + 1;

for k = 1:n_packets
    r.packet_idx    = k;
    r.n_symbols     = 0;
    r.constellation = [];
    r.freq_offset_hz= 0;
    r.cfo_corrected = [];
    r.signal_field  = struct('status','not_parsed','rate_mbps',NaN, ...
                             'psdu_bytes',0,'modulation','unknown', ...
                             'code_rate','unknown','n_data_symbols',0, ...
                             'parity_ok',false,'tail_ok',false, ...
                             'mcs_code',0,'raw_bits',zeros(1,24));
    r.status        = 'ok';

    iq = packets{k}(:);   % column vector
    L  = numel(iq);

    % ── Minimum length check ─────────────────────────────────────────────
    min_len = pre_samp + sym_samp;
    if L < min_len
        r.status = 'too_short';
        if cfg.verbose
            fprintf('  Packet %d: too short (%d samp < %d min) — skip\n', k, L, min_len);
        end
        results(k) = r;
        continue
    end

    try
        % ── Coarse CFO from short preamble auto-correlation ───────────────
        %   Short preambles repeat every 16 samples at 20 MS/s (0.8 µs).
        %   Lag-16 autocorrelation gives phase ∝ freq offset.
        lag = max(1, round(0.8e-6 * fs_bb));
        n_corr = min(pre_samp, L - lag);
        x1 = iq(1        : n_corr);
        x2 = iq(lag+1    : lag + n_corr);
        phi = angle(sum(conj(x1) .* x2));
        cfo_hz = phi / (2 * pi * lag / fs_bb);

        r.freq_offset_hz = cfo_hz;

        % ── CFO correction ────────────────────────────────────────────────
        t_pkt = (0 : L-1).' / fs_bb;
        iq_corr = iq .* exp(-1j * 2*pi * cfo_hz * t_pkt);
        r.cfo_corrected = iq_corr;

        % ── Skip preamble ─────────────────────────────────────────────────
        data_start = pre_samp + 1;
        iq_data    = iq_corr(data_start:end);
        n_data     = numel(iq_data);

        % ── Long preamble for channel estimation ──────────────────────────
        %   Two identical long training symbols (LTS), each fft_size + CP long.
        %   Use samples just before data_start.
        lts_start = pre_samp - 2*sym_samp + 1;
        lts_start = max(1, lts_start);

        if lts_start + 2*sym_samp - 1 <= pre_samp
            lts1 = iq_corr(lts_start           + cp_samp : lts_start + sym_samp - 1);
            lts2 = iq_corr(lts_start + sym_samp + cp_samp : lts_start + 2*sym_samp - 1);

            if numel(lts1) == useful_samp && numel(lts2) == useful_samp
                % Resize to fft_size if necessary (interpolate or truncate)
                lts1 = resample_to_fft(lts1, fft_size);
                lts2 = resample_to_fft(lts2, fft_size);
                H_est = (fft(lts1) + fft(lts2)) / 2;
            else
                H_est = ones(fft_size, 1);   % fallback: flat channel
            end
        else
            H_est = ones(fft_size, 1);
        end

        % ── Symbol extraction ─────────────────────────────────────────────
        n_symbols = floor(n_data / sym_samp);
        r.n_symbols = n_symbols;

        if n_symbols == 0
            r.status = 'too_short';
            results(k) = r;
            continue
        end

        % ── Extract SIGNAL symbol (symbol index 1) ────────────────────────
        %   Always BPSK, always first symbol after preamble.
        sig_td = iq_data(cp_samp + 1 : sym_samp);
        sig_td = resample_to_fft(sig_td, fft_size);
        sig_fd = fft(sig_td);

        % Equalize SIGNAL symbol with channel estimate
        sig_fd_eq = sig_fd ./ (H_est + 1e-12);

        % Parse the SIGNAL field
        r.signal_field = parse_signal_field(sig_fd_eq, active_bins, fft_size);

        % Use n_data_symbols from SIGNAL field if parse succeeded,
        % else fall back to packet-length estimate
        if strcmp(r.signal_field.status, 'ok') && r.signal_field.n_data_symbols > 0
            n_payload_sym = min(r.signal_field.n_data_symbols, n_symbols - 1);
        else
            n_payload_sym = n_symbols - 1;   % exclude SIGNAL symbol
        end

        if cfg.verbose
            sf = r.signal_field;
            if strcmp(sf.status, 'ok')
                fprintf('  Packet %3d: SIGNAL OK  →  %2g Mbps  %s  R=%s  %d bytes  %d sym  CFO=%+.3f kHz\n', ...
                        k, sf.rate_mbps, sf.modulation, sf.code_rate, ...
                        sf.psdu_bytes, sf.n_data_symbols, cfo_hz/1e3);
            else
                fprintf('  Packet %3d: SIGNAL status=%-20s  CFO=%+.3f kHz\n', ...
                        k, sf.status, cfo_hz/1e3);
            end
        end

        % ── Extract constellation from payload symbols (skip symbol 1) ────
        %   Only the 48 DATA subcarriers; pilots excluded.
        data_subcarrier_idx = [-26:-22, -20:-8, -6:-1, 1:6, 8:20, 22:26];
        data_bins_only = mod(data_subcarrier_idx, fft_size) + 1;

        constellation = zeros(numel(data_bins_only), n_payload_sym);

        for s = 1:n_payload_sym
            % s=1 is the second OFDM symbol after preamble (first payload sym)
            i1 = s * sym_samp + cp_samp + 1;
            i2 = i1 + useful_samp - 1;
            if i2 > n_data; break; end

            sym_td = iq_data(i1:i2);
            sym_td = resample_to_fft(sym_td, fft_size);

            sym_fd = fft(sym_td);

            H_data = H_est(data_bins_only);
            constellation(:, s) = sym_fd(data_bins_only) ./ (H_data + 1e-12);
        end

        r.constellation = constellation;

    catch ME
        r.status = 'error';
        if cfg.verbose
            fprintf('  Packet %d: error — %s\n', k, ME.message);
        end
    end

    results(k) = r;
end

end


% ── Helper: resample a vector to exactly N points ────────────────────────
function y = resample_to_fft(x, N)
% Nearest-neighbour resample — quick approximation for mismatched rates.
if numel(x) == N
    y = x;
    return
end
idx = round(linspace(1, numel(x), N));
idx = max(1, min(numel(x), idx));
y   = x(idx);
end

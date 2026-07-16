function results = demodulate_packets(packets, fs_bb, cfg)
% DEMODULATE_PACKETS  Demodulate 802.11 packets with joint sync search.
%
% Resamples to cfg.demod_fs (20 MS/s), then searches frame offset, CFO,
% and carrier phase to decode the SIGNAL field reliably.

n_packets = numel(packets);
fs_ofdm = cfg.demod_fs;
fft_size = cfg.demod_fft_size;
cp_samp = round(cfg.demod_cp_us * 1e-6 * fs_ofdm);
sym_samp = round(cfg.demod_sym_dur_us * 1e-6 * fs_ofdm);
pre_samp = round(cfg.demod_preamble_us * 1e-6 * fs_ofdm);
useful_samp = sym_samp - cp_samp;

fprintf('  OFDM @ %.3g MS/s: fft=%d  useful=%d  CP=%d  sym=%d  preamble=%d\n', ...
    fs_ofdm/1e6, fft_size, useful_samp, cp_samp, sym_samp, pre_samp);

sig0 = struct('status','not_parsed','rate_mbps',NaN, ...
    'psdu_bytes',0,'modulation','unknown', ...
    'code_rate','unknown','n_data_symbols',0, ...
    'parity_ok',false,'tail_ok',false, ...
    'mcs_code',0,'raw_bits',zeros(1,24));
row = struct('packet_idx',0,'n_symbols',0,'constellation',[], ...
    'freq_offset_hz',0,'cfo_corrected',[],'signal_field',sig0,'psdu',struct('status','not_attempted','bytes',uint8([])),'status','ok');
results = repmat(row, n_packets, 1);

data_bins_only = mod([-26:-22, -20:-8, -6:-1, 1:6, 8:20, 22:26], fft_size) + 1;

for k = 1:n_packets
    r = row;
    r.packet_idx = k;
    iq = packets{k}(:);

    try
        dec = max(1, round(fs_bb / fs_ofdm));
        iq = iq(1:dec:end);
        fs_demod = fs_bb / dec;
        L = numel(iq);
        min_len = pre_samp + sym_samp;

        burst_us = L / fs_demod * 1e6;
        min_burst = 300;
        if isfield(cfg, 'demod_min_burst_us')
            min_burst = cfg.demod_min_burst_us;
        end
        if burst_us < min_burst
            r.status = 'burst_too_short';
            if cfg.verbose
                fprintf('  Packet %d: %.1f us < %.0f us min — skip OFDM (no full preamble)\n', ...
                    k, burst_us, min_burst);
            end
            results(k) = r;
            continue;
        end

        if L < min_len
            r.status = 'too_short';
            if cfg.verbose
                fprintf('  Packet %d: too short\n', k);
            end
            results(k) = r;
            continue;
        end

        [iq_sync, cfo_hz, frame_off, H_est, sync_info] = sync_packet_sts(iq, fs_demod, cfg, burst_us);
        r.freq_offset_hz = cfo_hz;
        r.cfo_corrected = iq_sync;

        if isfield(cfg, 'try_wlan_toolbox') && cfg.try_wlan_toolbox
            wlan = try_wlan_recovery(packets{k}, fs_bb, cfg);
            if wlan.available && strcmp(wlan.status, 'ok') && cfg.verbose
                fprintf('  Packet %3d: WLAN Toolbox recovery OK (%d bits)\n', k, numel(wlan.data));
            end
        end

        data_start = pre_samp + 1;
        iq_data = iq_sync(data_start:end);
        n_symbols = floor(numel(iq_data) / sym_samp);
        r.n_symbols = n_symbols;

        if n_symbols < 1
            r.status = 'too_short';
            results(k) = r;
            continue;
        end

        sig_td = iq_data(cp_samp + 1 : cp_samp + useful_samp);
        sig_fd = fft(sig_td, fft_size);
        sig_fd_eq = sig_fd .* exp(-1j * sync_info.phase_rot) ./ (H_est + 1e-12);
        bpsk = sig_fd_eq(data_bins_only);
        nv = mean(imag(bpsk).^2) + 1e-12;
        r.signal_field = parse_signal_field(sig_fd_eq, [], fft_size);
        v_sig = validate_signal_burst(r.signal_field, burst_us, cfg);
        if strcmp(r.signal_field.status, 'ok') && ~v_sig.ok
            r.signal_field.status = v_sig.status;
            if cfg.verbose
                fprintf('  Packet %3d: SIGNAL rejected — %s\n', k, v_sig.reason);
            end
        end

        n_payload_sym = max(0, n_symbols - 1);
        if strcmp(r.signal_field.status, 'ok') && r.signal_field.n_data_symbols > 0
            n_payload_sym = min(r.signal_field.n_data_symbols, n_payload_sym);
        end

        constellation = zeros(numel(data_bins_only), n_payload_sym);
        for s = 1:n_payload_sym
            i1 = s * sym_samp + cp_samp + 1;
            i2 = i1 + useful_samp - 1;
            if i2 > numel(iq_data)
                break
            end
            sym_fd = fft(iq_data(i1:i2), fft_size);
            sym_eq = sym_fd(data_bins_only) .* exp(-1j * sync_info.phase_rot) ...
                ./ (H_est(data_bins_only) + 1e-12);
            ph = pilot_phase_correction(sym_fd, H_est, s, fft_size);
            constellation(:, s) = sym_eq .* exp(-1j * ph);
        end
        r.constellation = constellation;

        decode_psdu_flag = true;
        if isfield(cfg, 'decode_psdu')
            decode_psdu_flag = cfg.decode_psdu;
        end
        if decode_psdu_flag && strcmp(r.signal_field.status, 'ok')
            r.psdu = recover_psdu_wlan(iq_sync, H_est, r.signal_field, cfg);
            if ~strcmp(r.psdu.status, 'ok')
                psdu_fb = decode_psdu(constellation, r.signal_field);
                if strcmp(psdu_fb.status, 'ok')
                    psdu_fb.method = 'custom';
                    r.psdu = psdu_fb;
                end
            end
        end

        if cfg.verbose
            sf = r.signal_field;
            if strcmp(sf.status, 'ok')
                fprintf('  Packet %3d: SIGNAL OK  →  %2g Mbps  %s  %d B  CFO=%+.1f kHz  off=%d\n', ...
                    k, sf.rate_mbps, sf.modulation, sf.psdu_bytes, cfo_hz/1e3, frame_off);
                if decode_psdu_flag && isfield(r, 'psdu') && strcmp(r.psdu.status, 'ok')
                    fprintf('             PSDU OK  →  %d bytes  (%s)  [%s...]\n', ...
                        numel(r.psdu.bytes), r.psdu.method, strtrim(r.psdu.hex_preview));
                    if isfield(r.psdu, 'fcs') && ~isempty(r.psdu.fcs.summary)
                        fprintf('             %s\n', r.psdu.fcs.summary);
                    end
                    if isfield(r.psdu, 'mac') && isfield(r.psdu.mac, 'summary') && ~isempty(r.psdu.mac.summary)
                        fprintf('             MAC  %s\n', r.psdu.mac.summary);
                    end
                    if isfield(r.psdu, 'ip') && isfield(r.psdu.ip, 'summary') && ~isempty(r.psdu.ip.summary)
                        fprintf('             IP   %s\n', r.psdu.ip.summary);
                    end
                    if isfield(r.psdu, 'ascii') && isfield(r.psdu.ascii, 'summary') && ~isempty(r.psdu.ascii.summary)
                        fprintf('             TXT  %s\n', r.psdu.ascii.summary);
                    end
                elseif decode_psdu_flag && isfield(r, 'psdu') && ~strcmp(r.psdu.status, 'not_attempted')
                    fprintf('             PSDU %-12s\n', r.psdu.status);
                end
            else
                fprintf('  Packet %3d: SIGNAL %-16s  mcs=0x%X  CFO=%+.1f kHz  off=%d  sts=%.2f  score=%.0f\n', ...
                    k, sf.status, sf.mcs_code, cfo_hz/1e3, frame_off, sync_info.sts_peak, sync_info.score);
            end
        end

    catch ME
        r.status = 'error';
        if cfg.verbose
            fprintf('  Packet %d: error — %s\n', k, ME.message);
        end
    end

    results(k) = r;
end

end


function [iq_out, cfo_hz, frame_off, H_est, info] = sync_packet_sts(iq, fs, cfg, burst_us)
% SYNC_PACKET_STS  Frame sync via 802.11 STS correlation + CFO/phase refine.

if nargin < 4 || isempty(burst_us)
    burst_us = numel(iq) / fs * 1e6;
end

fs_ofdm = cfg.demod_fs;
fft_size = cfg.demod_fft_size;
cp_samp = round(cfg.demod_cp_us * 1e-6 * fs_ofdm);
sym_samp = round(cfg.demod_sym_dur_us * 1e-6 * fs_ofdm);
pre_samp = round(cfg.demod_preamble_us * 1e-6 * fs_ofdm);
useful_samp = sym_samp - cp_samp;
lts_gi = round(1.6e-6 * fs_ofdm);
short_lag = round(0.8e-6 * fs_ofdm);
stf_samp = 10 * short_lag;
phase_grid = (0:7) * (pi/4);
cfo_half = 200e3;
cfo_step = 5e3;
if isfield(cfg, 'demod_cfo_search_hz') && ~isempty(cfg.demod_cfo_search_hz)
    cfo_half = cfg.demod_cfo_search_hz;
end
if isfield(cfg, 'demod_cfo_step_hz') && ~isempty(cfg.demod_cfo_step_hz)
    cfo_step = cfg.demod_cfo_step_hz;
end

L = numel(iq);
best_score = -inf;
best = struct('off', 0, 'cfo', 0, 'phase', 0, 'H', ones(fft_size, 1), ...
    'sf', struct('status', 'sync_fail'), 'iq', iq, 'sts_peak', 0);

% Every (offset, CFO, phase) candidate below only ever looks at the first
% pre_samp+sym_samp samples after the offset (the LTS for channel/CFO
% estimation, then the first OFDM symbol for the SIGNAL field). The code
% used to CFO-mix the *entire* remaining burst for every single candidate
% just to look at that first symbol -- for a long data packet this meant
% re-mixing thousands of unused samples tens of thousands of times. Cap the
% per-candidate mixing window to what's actually read; the offset-validity
% check below (off + pre_samp + sym_samp > L) already guarantees this many
% samples exist for every candidate we don't skip, so this is a pure
% speed fix with no change to which candidate wins or what gets decoded.
search_len = pre_samp + sym_samp;

for iq_try = 1:2
    if iq_try == 2
        iq_in = conj(iq);
    else
        iq_in = iq;
    end

    guard_us = 40;
    if isfield(cfg, 'burst_guard_us')
        guard_us = cfg.burst_guard_us;
    end
    guard_frame = max(1, round(guard_us * 1e-6 * fs) + 1);
    sts_min = max(1, guard_frame - round(24e-6 * fs));

    [sts_idx, sts_peak] = find_sts_start(iq_in, fs, sts_min);
    ac_off = find_frame_start(iq_in, short_lag, min(L, round(120e-6 * fs))) + 1;
    off_candidates = unique([guard_frame + (-24:2:24), max(1, sts_idx + (-16:2:16)), ac_off]);
    cfo_sts = estimate_cfo_sts(iq_in, sts_idx, fs, short_lag);
    cfo_grid = cfo_sts + (-cfo_half:cfo_step:cfo_half);

    for off = off_candidates
        if off + pre_samp + sym_samp > L
            continue
        end
        chunk = iq_in(off : off + search_len - 1);
        t_ch = (0:search_len-1).' / fs;

        for cfo_try = cfo_grid
            iq_c = chunk .* exp(-1j * 2 * pi * cfo_try * t_ch);

            lts_start = stf_samp + 1;
            if lts_start + lts_gi + 2 * useful_samp <= numel(iq_c)
                lts1 = iq_c(lts_start + lts_gi : lts_start + lts_gi + useful_samp - 1);
                lts2 = iq_c(lts_start + lts_gi + useful_samp : lts_start + lts_gi + 2 * useful_samp - 1);
                H = (fft(lts1, fft_size) + fft(lts2, fft_size)) / 2;
                fd1 = fft(lts1, fft_size);
                fd2 = fft(lts2, fft_size);
                cfo_fine = angle(sum(conj(fd1(:)) .* fd2(:))) / (2 * pi * sym_samp / fs);
                iq_c = iq_c .* exp(-1j * 2 * pi * cfo_fine * t_ch);
                cfo_total = cfo_try + cfo_fine;
            else
                H = ones(fft_size, 1);
                cfo_total = cfo_try;
            end

            iq_data = iq_c(pre_samp + 1:end);
            if numel(iq_data) < sym_samp
                continue
            end
            sig_td = iq_data(cp_samp + 1 : cp_samp + useful_samp);
            sig_fd = fft(sig_td, fft_size);

            for ph = phase_grid
                sig_eq = sig_fd .* exp(-1j * ph) ./ (H + 1e-12);
                sf = parse_signal_field(sig_eq, [], fft_size);
                sc = score_signal(sf, burst_us, cfg);
                if sc > best_score
                    best_score = sc;
                    best.off1 = off;
                    best.cfo = cfo_total;
                    best.phase = ph;
                    best.H = H;
                    best.sf = sf;
                    best.sts_peak = sts_peak;
                    best.conj = (iq_try == 2);
                end
            end
        end
    end
end

% ── Fein-Nachsuche für schwierige Pakete (z. B. große CFO in 4/5) ─────────
% Läuft nur, wenn das SIGNAL-Feld noch nicht sauber dekodiert ist. Sucht mit
% feinerem Offset (±12, Schritt 1) und feinerer CFO (±2·step, step/5) rund um
% den bisher besten Kandidaten.
if best_score < 10000 && isfield(best, 'off1')
    iq_ref = iq;
    if isfield(best, 'conj') && best.conj
        iq_ref = conj(iq);
    end
    off_fine = unique(max(1, best.off1 + (-12:12)));
    cfo_fine_grid = best.cfo + (-2*cfo_step:cfo_step/5:2*cfo_step);
    for off = off_fine
        if off + pre_samp + sym_samp > L
            continue
        end
        chunk = iq_ref(off : off + search_len - 1);
        t_ch = (0:search_len-1).' / fs;
        for cfo_try = cfo_fine_grid
            iq_c = chunk .* exp(-1j * 2 * pi * cfo_try * t_ch);
            lts_start = stf_samp + 1;
            if lts_start + lts_gi + 2 * useful_samp <= numel(iq_c)
                lts1 = iq_c(lts_start + lts_gi : lts_start + lts_gi + useful_samp - 1);
                lts2 = iq_c(lts_start + lts_gi + useful_samp : lts_start + lts_gi + 2 * useful_samp - 1);
                H = (fft(lts1, fft_size) + fft(lts2, fft_size)) / 2;
                fd1 = fft(lts1, fft_size);
                fd2 = fft(lts2, fft_size);
                cfo_fine = angle(sum(conj(fd1(:)) .* fd2(:))) / (2 * pi * sym_samp / fs);
                iq_c = iq_c .* exp(-1j * 2 * pi * cfo_fine * t_ch);
                cfo_total = cfo_try + cfo_fine;
            else
                H = ones(fft_size, 1);
                cfo_total = cfo_try;
            end
            iq_data = iq_c(pre_samp + 1:end);
            if numel(iq_data) < sym_samp
                continue
            end
            sig_td = iq_data(cp_samp + 1 : cp_samp + useful_samp);
            sig_fd = fft(sig_td, fft_size);
            for ph = phase_grid
                sig_eq = sig_fd .* exp(-1j * ph) ./ (H + 1e-12);
                sf = parse_signal_field(sig_eq, [], fft_size);
                sc = score_signal(sf, burst_us, cfg);
                if sc > best_score
                    best_score = sc;
                    best.off1 = off;
                    best.cfo = cfo_total;
                    best.phase = ph;
                    best.H = H;
                    best.sf = sf;
                end
            end
        end
    end
end

% The search above only ever mixed/scored the first search_len samples of
% each candidate. Now that the winning (offset, CFO) pair is known, build
% the CFO-corrected IQ over the *full* remaining burst once -- this is what
% downstream payload demodulation actually needs. Applying the combined
% CFO correction in one pass here is mathematically identical to the two
% sequential per-candidate corrections used during search
% (exp(-j*a)*exp(-j*b) == exp(-j*(a+b))), so this does not change the
% result, only when the full-length mixing work happens (once, not per
% candidate). Skipped when the autocorr-only fallback below takes over --
% that path already builds its own full-length best.iq.
if best_score >= 0 && isfield(best, 'off1')
    iq_ref = iq;
    if isfield(best, 'conj') && best.conj
        iq_ref = conj(iq);
    end
    chunk_full = iq_ref(best.off1:end);
    t_full_ch = (0:numel(chunk_full)-1).' / fs;
    best.iq = chunk_full .* exp(-1j * 2 * pi * best.cfo * t_full_ch);
end

% Fallback: autocorr only
if best_score < 0
    short_lag = round(0.8e-6 * fs);
    off0 = find_frame_start(iq, short_lag, min(L, round(50e-6 * fs)));
    chunk = iq(off0 + 1:end);
    n_corr = min(pre_samp, numel(chunk) - short_lag);
    phi = angle(sum(conj(chunk(1:n_corr)) .* chunk(short_lag + 1:short_lag + n_corr)));
    cfo0 = phi / (2 * pi * short_lag / fs);
    best.off1 = off0 + 1;
    best.cfo = cfo0;
    t_al = (0:numel(chunk)-1).' / fs;
    best.iq = chunk .* exp(-1j * 2 * pi * cfo0 * t_al);
    best.H = ones(fft_size, 1);
    best.sf = struct('status', 'sync_fallback');
    best.phase = 0;
end

iq_out = best.iq;
cfo_hz = best.cfo;
frame_off = best.off1 - 1;
H_est = best.H;
info = struct('phase_rot', best.phase, 'score', best_score, ...
    'signal_field', best.sf, 'sts_peak', best.sts_peak, 'sync_method', 'sts');

end


function sc = score_signal(sf, burst_us, cfg)
sc = -1000;
if isfield(sf, 'raw_bits') && all(sf.raw_bits == 0)
    return
end
burst_penalty = 0;
if nargin >= 3 && ~isempty(burst_us) && strcmp(sf.status, 'ok')
    v = validate_signal_burst(sf, burst_us, cfg);
    if ~v.ok
        burst_penalty = 9000;
    end
end
if strcmp(sf.status, 'ok')
    sc = 10000 - burst_penalty;
    return
end
known = [13, 15, 5, 7, 9, 11, 1, 3];
if isfield(sf, 'parity_ok') && isfield(sf, 'tail_ok') && sf.parity_ok && sf.tail_ok ...
        && isfield(sf, 'mcs_code') && any(sf.mcs_code == known)
    sc = 5000;
    return
end
if isfield(sf, 'parity_ok') && isfield(sf, 'tail_ok') && sf.parity_ok && sf.tail_ok
    sc = 800;
end
if isfield(sf, 'mcs_code') && any(sf.mcs_code == known)
    sc = max(sc, 500);
end
end


function off = find_frame_start(iq, lag, search_len)
best = 0;
best_score = -inf;
lim = min(search_len, numel(iq) - lag - 64);
for off = 0:lim
    n = min(320, numel(iq) - off - lag);
    if n < lag + 10
        continue
    end
    score = abs(sum(conj(iq(off + 1:off + n)) .* iq(off + lag + 1:off + lag + n)));
    if score > best_score
        best_score = score;
        best = off;
    end
end
off = best;
end


function cfo_hz = estimate_cfo_sts(iq, sts_idx, fs, short_lag)
% ESTIMATE_CFO_STS  Coarse CFO from 802.11 short-training periodicity (0.8 us).

iq = iq(:);
n_stf = 10 * short_lag;
i1 = max(1, sts_idx);
i2 = min(numel(iq), i1 + n_stf - 1);
seg = iq(i1:i2);
n_corr = numel(seg) - short_lag;
if n_corr < short_lag
    cfo_hz = 0;
    return
end
phi = angle(sum(conj(seg(1:n_corr)) .* seg(short_lag + 1:short_lag + n_corr)));
cfo_hz = phi / (2 * pi * short_lag / fs);
end


function ph = pilot_phase_correction(sym_fd, H_est, sym_idx, fft_size)
% PILOT_PHASE_CORRECTION  Per-symbol phase from 802.11 pilot subcarriers.

pilots = [-21, -7, 7, 21];
bins = mod(pilots, fft_size) + 1;
ref = [1, 1, 1, -1];
if mod(sym_idx - 1, 2) == 1
    ref = -ref;
end
Y = sym_fd(bins) ./ (H_est(bins) + 1e-12);
ph = angle(sum(conj(ref(:)) .* Y(:)));
end

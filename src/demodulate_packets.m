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
wlan0 = struct('available', false, 'status', 'not_tried', 'data', [], ...
    'rate_mbps', NaN, 'psdu_bytes', 0, 'message', '');
row = struct('packet_idx',0,'n_symbols',0,'constellation',[], ...
    'freq_offset_hz',0,'cfo_corrected',[],'signal_field',sig0, ...
    'wlan', wlan0, 'decode_source', 'none', 'status','ok', ...
    'payload', struct('psdu', struct(), 'mac', struct(), 'ip', struct()));
% repmat shares nested structs — preallocate so each packet has its own payload
results(n_packets) = row;
for init_k = 1:n_packets
    results(init_k).packet_idx = init_k;
    results(init_k).payload = struct('psdu', struct(), 'mac', struct(), 'ip', struct());
end

data_bins_only = mod([-26:-22, -20:-8, -6:-1, 1:6, 8:20, 22:26], fft_size) + 1;

for k = 1:n_packets
    r = row;
    r.packet_idx = k;
    r.payload = struct('psdu', struct(), 'mac', struct(), 'ip', struct());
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
                fprintf('  Packet %d: %.0f us — control/ACK (skip OFDM)\n', k, burst_us);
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

        % Coarse STS CFO on full burst before sync (0.8 µs STF periodicity)
        sts_min = 0.45;
        if isfield(cfg, 'sts_peak_min'), sts_min = cfg.sts_peak_min; end
        cfo_sts_coarse = 0;
        [sts0, pk0] = find_sts_start(iq, fs_demod);
        if pk0 >= sts_min
            [cfo_sts_coarse, ~] = estimate_sts_cfo(iq, fs_demod, sts0);
            t_pkt = (0:L-1).' / fs_demod;
            iq = iq .* exp(-1j * 2 * pi * cfo_sts_coarse * t_pkt);
        end

        r.wlan = wlan0;
        if isfield(cfg, 'try_wlan_toolbox') && cfg.try_wlan_toolbox
            r.wlan = try_wlan_recovery(packets{k}, fs_bb, cfg);
            if r.wlan.available && strcmp(r.wlan.status, 'ok')
                r.signal_field = signal_from_wlan(r.wlan);
                r.decode_source = 'wlan_toolbox';
                r.status = 'ok';
                r.freq_offset_hz = 0;
                r.cfo_corrected = iq;
                r.payload = payload_from_wlan_bits(r.wlan.data, r.signal_field);
                if cfg.verbose
                    fprintf('  Packet %3d: WLAN OK  →  %g Mbps  %s  %d B  (%d bits)\n', ...
                        k, r.signal_field.rate_mbps, r.signal_field.modulation, ...
                        r.signal_field.psdu_bytes, numel(r.wlan.data));
                    print_packet_payload_verbose(k, r.payload);
                end
                results(k) = r;
                continue;
            end
        end

        [iq_sync, cfo_hz, frame_off, H_est, sync_info] = sync_packet_sts(iq, fs_demod, cfg);
        r.freq_offset_hz = cfo_sts_coarse + cfo_hz;
        r.cfo_corrected = iq_sync;
        r.decode_source = 'native';

        data_start = pre_samp + 1;
        iq_data = iq_sync(data_start:end);
        iq_data = track_symbol_cfo(iq_data, fs_demod, sym_samp, cp_samp, useful_samp, H_est);
        n_symbols = floor(numel(iq_data) / sym_samp);
        r.n_symbols = n_symbols;

        if n_symbols < 1
            r.status = 'too_short';
            results(k) = r;
            continue;
        end

        if isfield(sync_info, 'signal_field') && sync_info.score > 100
            r.signal_field = sync_info.signal_field;
        else
            sig_td = iq_data(cp_samp + 1 : cp_samp + useful_samp);
            sig_fd = fft(sig_td, fft_size);
            sig_fd_eq = sig_fd .* exp(-1j * sync_info.phase_rot);
            r.signal_field = parse_signal_field(sig_fd_eq, [], fft_size, H_est);
        end

        n_payload_sym = max(0, n_symbols - 1);
        if strcmp(r.signal_field.status, 'ok') && r.signal_field.n_data_symbols > 0
            n_payload_sym = min(r.signal_field.n_data_symbols, n_payload_sym);
        end

        [plausible, pl_reason] = signal_payload_plausible(r.signal_field, burst_us, n_payload_sym, cfg);
        if ~plausible && strcmp(r.signal_field.status, 'ok')
            r.signal_field.status = 'length_implausible';
        end

        constellation = zeros(numel(data_bins_only), n_payload_sym);
        for s = 1:n_payload_sym
            i1 = s * sym_samp + cp_samp + 1;
            i2 = i1 + useful_samp - 1;
            if i2 > numel(iq_data)
                break
            end
            sym_fd = fft(iq_data(i1:i2), fft_size);
            bins = data_bins_only(:);
            eq = sym_fd(bins) .* exp(-1j * sync_info.phase_rot) ./ (H_est(bins) + 1e-12);
            constellation(:, s) = eq(:);
        end
        r.constellation = constellation;
        r.payload = struct('psdu', struct(), 'mac', struct(), 'ip', struct());

        if cfg.verbose
            sf = r.signal_field;
            if strcmp(sf.status, 'ok')
                fprintf('  Packet %3d: SIGNAL OK  →  %2g Mbps  %s  %d B  CFO=%+.1f kHz  off=%d\n', ...
                    k, sf.rate_mbps, sf.modulation, sf.psdu_bytes, cfo_hz/1e3, frame_off);
            else
                fprintf('  Packet %3d: SIGNAL %-16s  mcs=0x%X  CFO=%+.1f kHz  off=%d  sts=%.2f  score=%.0f\n', ...
                    k, sf.status, sf.mcs_code, cfo_hz/1e3, frame_off, sync_info.sts_peak, sync_info.score);
            end
        end

        if plausible && strcmp(r.signal_field.status, 'ok') && n_payload_sym >= 1
            r.payload = decode_packet_payload(r.constellation, r.signal_field, cfg);
            if cfg.verbose
                print_packet_payload_verbose(k, r.payload);
            end
        elseif cfg.verbose && ~strcmp(r.signal_field.status, 'ok')
            fprintf('           PSDU skipped (%s)\n', r.signal_field.status);
        elseif cfg.verbose && ~plausible
            fprintf('           PSDU skipped (%s, %.0f us burst)\n', pl_reason, burst_us);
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


function [iq_out, cfo_hz, frame_off, H_est, info] = sync_packet_sts(iq, fs, cfg)
% SYNC_PACKET_STS  Frame sync via 802.11 STS correlation + CFO/phase refine.

fs_ofdm = cfg.demod_fs;
fft_size = cfg.demod_fft_size;
cp_samp = round(cfg.demod_cp_us * 1e-6 * fs_ofdm);
sym_samp = round(cfg.demod_sym_dur_us * 1e-6 * fs_ofdm);
pre_samp = round(cfg.demod_preamble_us * 1e-6 * fs_ofdm);
useful_samp = sym_samp - cp_samp;
short_lag = round(0.8e-6 * fs_ofdm);
phase_grid = [0, pi/2, pi, 3*pi/2];
cfo_span = 80e3;
cfo_step = 5e3;
if isfield(cfg, 'cfo_fine_span_hz'), cfo_span = cfg.cfo_fine_span_hz; end
if isfield(cfg, 'cfo_fine_step_hz'), cfo_step = cfg.cfo_fine_step_hz; end
cfo_grid = -cfo_span : cfo_step : cfo_span;

L = numel(iq);
t_full = (0:L-1).' / fs;
best_score = -inf;
best = struct('off1', 1, 'cfo', 0, 'phase', 0, 'H', ones(fft_size, 1), ...
    'sf', struct('status', 'sync_fail'), 'iq', iq, 'sts_peak', 0);

for iq_try = 1:2
    if iq_try == 2
        iq_in = conj(iq);
    else
        iq_in = iq;
    end

    [sts_idx, sts_peak] = find_sts_start(iq_in, fs);
    if sts_peak > best.sts_peak
        best.sts_peak = sts_peak;
    end
    sts_min = 0.45;
    if isfield(cfg, 'sts_peak_min')
        sts_min = cfg.sts_peak_min;
    end

    % STS 0.8 µs periodicity → narrow fine-CFO search (<< subcarrier spacing 312.5 kHz)
    cfo_try_grid = cfo_grid;
    if sts_peak >= sts_min
        cfo_sts = estimate_sts_cfo(iq_in, fs, sts_idx);
        if numel(cfo_sts) > 1, cfo_sts = cfo_sts(1); end
        cfo_try_grid = cfo_sts + cfo_grid;
    end

    if sts_peak < sts_min
        off_candidates = 1:8:min(80, L - pre_samp - sym_samp);
    else
        off_candidates = unique([1, max(1, sts_idx + (-24:4:24))]);
    end

    for off = off_candidates
        if off + pre_samp + sym_samp > L
            continue
        end
        chunk = iq_in(off:end);
        t_ch = (0:numel(chunk)-1).' / fs;

        for cfo_try = cfo_try_grid
            iq_c = chunk .* exp(-1j * 2 * pi * cfo_try * t_ch);

            lts_start = pre_samp - 2 * sym_samp + 1;
            if lts_start + 2 * sym_samp <= numel(iq_c)
                lts1 = iq_c(lts_start + cp_samp : lts_start + cp_samp + useful_samp - 1);
                lts2 = iq_c(lts_start + sym_samp + cp_samp : lts_start + sym_samp + cp_samp + useful_samp - 1);
                H = (fft(lts1, fft_size) + fft(lts2, fft_size)) / 2;
                fd1 = fft(lts1, fft_size);
                fd2 = fft(lts2, fft_size);
                cfo_fine = angle(sum(conj(fd1(2:end)) .* fd2(2:end))) / (2 * pi * useful_samp / fs);
                iq_c = iq_c .* exp(-1j * 2 * pi * cfo_fine * t_ch);
                cfo_total = cfo_try + cfo_fine;
                t_ch = (0:numel(iq_c)-1).' / fs;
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
                sf = parse_signal_field(sig_eq, [], fft_size, H);
                sc = score_signal(sf) - 0.01 * off;
                if sc > best_score && sc > -1e5
                    best_score = sc;
                    best.off1 = off;
                    best.cfo = cfo_total;
                    best.phase = ph;
                    best.H = H;
                    best.sf = sf;
                    best.sts_peak = sts_peak;
                    best.iq = iq_c;
                end
            end
        end
    end
end

% Fallback: STS at offset 1, then short-lag autocorr
% STS-aligned CFO refine when Viterbi score did not lock
if ~isfinite(best_score) || best_score <= -1e5
    [sts1, pk1] = find_sts_start(iq, fs);
    if pk1 >= 0.25 && sts1 + pre_samp + sym_samp <= L
        chunk = iq(sts1:end);
        t_ch = (0:numel(chunk)-1).' / fs;
        for cfo_try = [-200e3, -100e3, 0, 100e3, 200e3]
            iq_c = chunk .* exp(-1j * 2 * pi * cfo_try * t_ch);
            lts_start = pre_samp - 2 * sym_samp + 1;
            if lts_start + 2 * sym_samp <= numel(iq_c)
                lts1 = iq_c(lts_start + cp_samp : lts_start + cp_samp + useful_samp - 1);
                lts2 = iq_c(lts_start + sym_samp + cp_samp : lts_start + sym_samp + cp_samp + useful_samp - 1);
                H = (fft(lts1, fft_size) + fft(lts2, fft_size)) / 2;
            else
                H = ones(fft_size, 1);
            end
            iq_data = iq_c(pre_samp + 1:end);
            if numel(iq_data) < sym_samp, continue; end
            sig_td = iq_data(cp_samp + 1 : cp_samp + useful_samp);
            sig_fd = fft(sig_td, fft_size);
            for ph = phase_grid
                sig_eq = sig_fd .* exp(-1j * ph) ./ (H + 1e-12);
                sf = parse_signal_field(sig_eq, [], fft_size, H);
                sc = score_signal(sf);
                if sc > best_score
                    best_score = sc;
                    best.off1 = sts1;
                    best.cfo = cfo_try;
                    best.phase = ph;
                    best.H = H;
                    best.sf = sf;
                    best.sts_peak = pk1;
                    best.iq = iq_c;
                end
            end
        end
    end
end

if ~isfinite(best_score) || best_score <= -1e5
    [sts1, pk1] = find_sts_start(iq, fs);
    if pk1 >= 0.25 && sts1 + pre_samp + sym_samp <= L
        chunk = iq(sts1:end);
        short_lag = round(0.8e-6 * fs);
        n_corr = min(round(8e-6 * fs), numel(chunk) - short_lag);
        phi = angle(sum(conj(chunk(1:n_corr)) .* chunk(short_lag + 1:short_lag + n_corr)));
        cfo0 = phi / (2 * pi * short_lag / fs);
        t_ch = (0:numel(chunk)-1).' / fs;
        best.off1 = sts1;
        best.cfo = cfo0;
        best.iq = chunk .* exp(-1j * 2 * pi * cfo0 * t_ch);
        best.sts_peak = pk1;
        best.sf = struct('status', 'sync_sts_only');
        best.phase = 0;
        lts_start = pre_samp - 2 * sym_samp + 1;
        if lts_start + 2 * sym_samp <= numel(best.iq)
            lts1 = best.iq(lts_start + cp_samp : lts_start + cp_samp + useful_samp - 1);
            lts2 = best.iq(lts_start + sym_samp + cp_samp : lts_start + sym_samp + cp_samp + useful_samp - 1);
            best.H = (fft(lts1, fft_size) + fft(lts2, fft_size)) / 2;
        end
    end
end

if (~isfinite(best_score) || best_score <= -1e5) && best.sts_peak < 0.25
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


function sc = score_signal(sf)
sc = -1e6;
if isfield(sf, 'mcs_code') && sf.mcs_code == 0
    return
end
if strcmp(sf.status, 'ok')
    sc = 10000;
    return
end
known = [13, 15, 5, 7, 9, 11, 1, 3];
if isfield(sf, 'mcs_code') && any(sf.mcs_code == known)
    sc = 500;
end
if isfield(sf, 'parity_ok') && sf.parity_ok
    sc = sc + 200;
end
if isfield(sf, 'tail_ok') && sf.tail_ok
    sc = sc + 50;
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


function sf = signal_from_wlan(wlan)
% Build signal_field struct from WLAN Toolbox recovery result.

sf = struct('status', 'wlan_ok', 'rate_mbps', wlan.rate_mbps, ...
    'psdu_bytes', wlan.psdu_bytes, 'modulation', wlan.modulation, ...
    'code_rate', wlan.code_rate, 'n_data_symbols', 0, ...
    'parity_ok', true, 'tail_ok', true, 'mcs_code', 0, ...
    'raw_bits', zeros(1, 24), 'llr', zeros(1, 48));

if ~isnan(wlan.rate_mbps)
    sf.status = 'ok';
end

end

function psdu = decode_psdu_native(constellation, signal_field, cfg)
% DECODE_PSDU_NATIVE  Decode 802.11 DATA field (SERVICE + PSDU) from equalized symbols.

if nargin < 3
    cfg = struct();
end

psdu = struct('status', 'not_attempted', 'octets', uint8([]), ...
    'service_bits', [], 'fcs_ok', false, 'n_bits', 0, 'message', '');

if ~strcmp(signal_field.status, 'ok')
    psdu.status = 'signal_not_ok';
    psdu.message = signal_field.status;
    return
end

if isempty(constellation)
    psdu.status = 'no_constellation';
    return
end

mcs = get_mcs_params(signal_field.mcs_code);
if ~mcs.valid
    psdu.status = 'unknown_mcs';
    return
end

n_sym_avail = size(constellation, 2);
n_sym_need = signal_field.n_data_symbols;
if n_sym_need < 1 || n_sym_avail < n_sym_need
    psdu.status = 'not_enough_symbols';
    psdu.message = sprintf('have %d OFDM sym, need %d', n_sym_avail, n_sym_need);
    return
end

n_sym = min(n_sym_need, n_sym_avail);

constellation = constellation(:, 1:n_sym);
expected_bits = 16 + 8 * signal_field.psdu_bytes + 6;

llr_clip = 12;
llr_scales = [0.25, 0.5, 1, 2, 4, 8];
bit_slip_max = 32;
if isfield(cfg, 'payload_llr_clip'), llr_clip = cfg.payload_llr_clip; end
if isfield(cfg, 'payload_llr_scales'), llr_scales = cfg.payload_llr_scales; end
if isfield(cfg, 'payload_bit_slip_max'), bit_slip_max = cfg.payload_bit_slip_max; end

best = psdu;
best_score = -inf;
done = false;

for ph = [0, pi/2, pi, 3*pi/2]
    if done, break; end
    coded_llr = [];
    for s = 1:n_sym
        syms = constellation(:, s) .* exp(-1j * ph);
        nv = estimate_eq_noise(syms, mcs.modulation);
        llr_freq = soft_demap_80211(syms, mcs.modulation, nv);
        coded_llr = [coded_llr, deinterleave_bcc_llr(llr_freq, mcs.N_BPSC)]; %#ok<AGROW>
    end

    for llr_sign = [1, -1]
        if done, break; end
        for nv_scale = llr_scales
            if done, break; end
            try
                llr_coded = clip_llr(llr_sign * nv_scale * coded_llr, llr_clip);
                try
                    dec_full = viterbi_decode_comm(llr_coded, mcs.code_rate);
                catch
                    llr_dec = depuncture_80211_llr(llr_coded, mcs.code_rate);
                    dec_full = viterbi_decode_80211_r12(llr_dec);
                end
                if numel(dec_full) < expected_bits
                    continue
                end

                max_slip = min(bit_slip_max, numel(dec_full) - expected_bits);
                for slip = 0:max_slip
                    [cand, score, fcs_ok] = decode_candidate(dec_full, slip, expected_bits, signal_field, nv_scale);
                    if isempty(cand)
                        continue
                    end
                    if score > best_score
                        best_score = score;
                        best = cand;
                    end
                    if fcs_ok
                        done = true;
                        break
                    end
                end
            catch
            end
        end
    end
end

if best_score <= -inf
    psdu.status = 'decode_failed';
    psdu.message = 'Viterbi/descramble produced no valid candidate';
    return
end

psdu = best;

end


function [cand, score, fcs_ok] = decode_candidate(dec_full, slip, expected_bits, signal_field, nv_scale)
cand = [];
score = -inf;
fcs_ok = false;
if slip + expected_bits > numel(dec_full)
    return
end
d = dec_full(1 + slip : slip + expected_bits);
service_bits = d(1:16);
psdu_bits = d(17:end - 6);
psdu_scrambled = wlan_descramble_80211(psdu_bits, service_bits);
octets = bits_to_octets_msb(psdu_scrambled);
fcs_ok = wlan_fcs_ok(octets);
if ~fcs_ok
    octets_lsb = bits_to_octets_lsb(psdu_scrambled);
    if wlan_fcs_ok(octets_lsb)
        octets = octets_lsb;
        fcs_ok = true;
    end
end
if numel(octets) ~= signal_field.psdu_bytes
    return
end
if fcs_ok
    score = 10000 + 100 * nv_scale - slip;
    status = 'ok';
else
    score = 500 - slip;
    status = 'fcs_fail';
end
cand = struct('status', status, 'octets', octets, 'service_bits', service_bits, ...
    'fcs_ok', fcs_ok, 'n_bits', numel(d), 'message', '');

end


function nv = estimate_eq_noise(syms, modulation)
syms = syms(:);
switch modulation
    case 'BPSK'
        ref = sign(real(syms));
        ref(ref == 0) = 1;
        err = real(syms) - ref;
    case 'QPSK'
        ref = (sign(real(syms)) + 1j * sign(imag(syms))) / sqrt(2);
        err = [real(syms - ref); imag(syms - ref)];
    otherwise
        err = imag(syms);
end
nv = max(median(abs(err).^2) + 1e-6, 1e-4);
end


function llr = clip_llr(llr, lim)
llr = max(min(llr, lim), -lim);
end


function octets = bits_to_octets_msb(bits)
bits = bits(:).';
n_oct = floor(numel(bits) / 8);
bits = bits(1:n_oct * 8);
octets = zeros(1, n_oct, 'uint8');
for k = 1:n_oct
    chunk = bits((k - 1) * 8 + 1 : k * 8);
    val = 0;
    for b = 1:8
        val = val * 2 + chunk(b);
    end
    octets(k) = uint8(val);
end
end


function octets = bits_to_octets_lsb(bits)
bits = bits(:).';
n_oct = floor(numel(bits) / 8);
bits = bits(1:n_oct * 8);
octets = zeros(1, n_oct, 'uint8');
for k = 1:n_oct
    chunk = bits((k - 1) * 8 + 1 : k * 8);
    val = 0;
    for b = 1:8
        val = val + chunk(b) * 2^(b - 1);
    end
    octets(k) = uint8(val);
end
end

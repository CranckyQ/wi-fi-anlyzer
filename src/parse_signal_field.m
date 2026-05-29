function sig = parse_signal_field(sym_fd_equalized, active_bins, fft_size, H_fft)
% PARSE_SIGNAL_FIELD  Decode the 802.11g SIGNAL field (first OFDM symbol).
%
% IEEE 802.11-2020 §17.3.4 — BPSK, rate 1/2, BCC K=7, 48 coded bits → 24 bits.
%
% Optional H_fft: channel estimate (fft_size×1) from L-LTF; used for per-bin EQ.

sig = struct('status', 'decode_error', 'rate_mbps', NaN, 'psdu_bytes', 0, ...
    'mcs_code', 0, 'modulation', 'unknown', 'code_rate', 'unknown', ...
    'n_data_symbols', 0, 'parity_ok', false, 'tail_ok', false, ...
    'reserved_ok', false, 'raw_bits', zeros(1, 24), 'llr', zeros(1, 48));

if nargin < 3 || isempty(fft_size)
    fft_size = numel(sym_fd_equalized);
end

try
    data_subcarrier_idx = [-26:-22, -20:-8, -6:-1, 1:6, 8:20, 22:26];
    data_bins = mod(data_subcarrier_idx, fft_size) + 1;

    H_bins = ones(numel(data_bins), 1);
    if nargin >= 4 && ~isempty(H_fft)
        H_fft = H_fft(:);
        H_bins = H_fft(data_bins);
    end

    syms = sym_fd_equalized(data_bins);
    best_sig = sig;
    best_sc = -1e9;

    phase_grid = [0, pi/2, pi, 3*pi/2];
    for ph = phase_grid
        z = (syms .* exp(-1j * ph)) ./ (H_bins + 1e-12);
        noise_var = median(abs(imag(z)).^2) + 1e-12;
        llr_freq = 2 * real(z) / noise_var;

        candidates = {
            deinterleave_bcc_llr(llr_freq, 1), ...
            llr_freq, ...
            deinterleave_bcc_llr(-llr_freq, 1), ...
            -llr_freq
        };

        for c = 1:numel(candidates)
            trial = decode_signal_from_llr(candidates{c}, sig);
            sc = score_signal_field(trial);
            if sc > best_sc
                best_sc = sc;
                best_sig = trial;
            end
        end
    end

    sig = best_sig;

catch ME
    sig.status = sprintf('decode_error: %s', ME.message);
end

end


function sig = decode_signal_from_llr(llr, sig)
% DECODE_SIGNAL_FROM_LLR  Viterbi + field parsing for 48 LLRs (decoder order).

    decoded_bits = viterbi_decode_80211_r12(llr);
    sig.raw_bits = decoded_bits(:).';
    sig.llr = llr(:).';

    rate_bits = decoded_bits(1:4);
    reserved_bit = decoded_bits(5);
    length_bits = decoded_bits(6:17);
    parity_bit = decoded_bits(18);
    tail_bits = decoded_bits(19:24);

    sig.reserved_ok = (reserved_bit == 0);
    mcs_code = uint8(rate_bits(1) * 1 + rate_bits(2) * 2 + rate_bits(3) * 4 + rate_bits(4) * 8);
    sig.mcs_code = mcs_code;

    length_vec = 2.^(0:11);
    psdu_bytes = uint32(sum(double(length_bits(:).') .* length_vec));
    sig.psdu_bytes = double(psdu_bytes);

    check_bits = decoded_bits(1:17);
    calc_parity = mod(sum(check_bits), 2);
    sig.parity_ok = (calc_parity == double(parity_bit));
    sig.tail_ok = all(tail_bits == 0);

    [rate_mbps, modulation, code_rate] = lookup_rate(mcs_code);
    sig.rate_mbps = rate_mbps;
    sig.modulation = modulation;
    sig.code_rate = code_rate;

    n_dbps = get_n_dbps(mcs_code);
    if n_dbps > 0
        sig.n_data_symbols = ceil((16 + 8 * double(psdu_bytes) + 6) / n_dbps);
    end

    if ~sig.reserved_ok
        sig.status = 'reserved_error';
    elseif ~sig.parity_ok
        sig.status = 'parity_error';
    elseif ~sig.tail_ok
        sig.status = 'tail_error';
    elseif isnan(rate_mbps)
        sig.status = 'unknown_rate';
    elseif sig.psdu_bytes > 2304
        sig.status = 'length_error';
    else
        sig.status = 'ok';
    end

end


function sc = score_signal_field(sig)
sc = -1e6;
if strcmp(sig.status, 'ok')
    sc = 10000;
    return
end
if sig.mcs_code == 0
    return
end
known = [13, 15, 5, 7, 9, 11, 1, 3];
if any(sig.mcs_code == known)
    sc = 500;
end
if sig.parity_ok, sc = sc + 200; end
if sig.tail_ok, sc = sc + 50; end
if isfield(sig, 'reserved_ok') && sig.reserved_ok, sc = sc + 80; end
end


function [rate_mbps, modulation, code_rate] = lookup_rate(mcs_code)
table = {
    bin2dec('1101'),  6,  'BPSK',   '1/2';
    bin2dec('1111'),  9,  'BPSK',   '3/4';
    bin2dec('0101'), 12,  'QPSK',   '1/2';
    bin2dec('0111'), 18,  'QPSK',   '3/4';
    bin2dec('1001'), 24,  '16-QAM', '1/2';
    bin2dec('1011'), 36,  '16-QAM', '3/4';
    bin2dec('0001'), 48,  '64-QAM', '2/3';
    bin2dec('0011'), 54,  '64-QAM', '3/4';
};
idx = find(cell2mat(table(:, 1)) == double(mcs_code), 1);
if isempty(idx)
    rate_mbps = NaN;
    modulation = 'unknown';
    code_rate = 'unknown';
else
    rate_mbps = table{idx, 2};
    modulation = table{idx, 3};
    code_rate = table{idx, 4};
end
end


function n_dbps = get_n_dbps(mcs_code)
table = {
    bin2dec('1101'),  24;
    bin2dec('1111'),  36;
    bin2dec('0101'),  48;
    bin2dec('0111'),  72;
    bin2dec('1001'),  96;
    bin2dec('1011'), 144;
    bin2dec('0001'), 192;
    bin2dec('0011'), 216;
};
idx = find(cell2mat(table(:, 1)) == double(mcs_code), 1);
if isempty(idx)
    n_dbps = 0;
else
    n_dbps = table{idx, 2};
end
end

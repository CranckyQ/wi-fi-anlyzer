function sig = parse_signal_field(sym_fd_equalized, active_bins, fft_size)
% PARSE_SIGNAL_FIELD  Decode the 802.11g SIGNAL field (first OFDM symbol).
%
% The SIGNAL symbol immediately follows the preamble.  It is always
% transmitted with BPSK modulation at rate 1/2 code rate, regardless of the
% data rate negotiated for the payload.
%
% IEEE 802.11-2020  §17.3.4 (SIGNAL field format)
%
%  Bit layout inside the 24 decoded bits  (after Viterbi, tail stripped):
%
%   Bits  0– 3   RATE       (4 bits)
%   Bit   4      RESERVED   (must be 0, ignored here)
%   Bits  5–16   LENGTH     (12 bits, unsigned, PSDU octets)
%   Bit  17      PARITY     (even parity over bits 0–16)
%   Bits 18–23   TAIL       (6 zero bits, flush convolutional encoder)
%
% RATE encoding (802.11g, OFDM):
%   1101 →  6 Mbps  (BPSK,   R=1/2)
%   1111 →  9 Mbps  (BPSK,   R=3/4)
%   0101 → 12 Mbps  (QPSK,   R=1/2)
%   0111 → 18 Mbps  (QPSK,   R=3/4)
%   1001 → 24 Mbps  (16-QAM, R=1/2)
%   1011 → 36 Mbps  (16-QAM, R=3/4)
%   0001 → 48 Mbps  (64-QAM, R=2/3)
%   0011 → 54 Mbps  (64-QAM, R=3/4)
%
% Inputs
%   sym_fd_equalized — complex vector [fft_size × 1], equalized frequency
%                      domain samples of the SIGNAL symbol (full FFT output,
%                      not just active bins)
%   active_bins      — 1×52 index vector mapping subcarrier → FFT bin
%   fft_size         — FFT size (64)
%
% Output
%   sig  — struct with fields:
%            .rate_mbps      data rate  [Mbit/s]  (NaN if unrecognised)
%            .psdu_bytes     PSDU length [bytes]
%            .mcs_code       raw 4-bit RATE field (uint8)
%            .modulation     string: 'BPSK' | 'QPSK' | '16-QAM' | '64-QAM'
%            .code_rate      string: '1/2' | '2/3' | '3/4'
%            .n_data_symbols number of OFDM data symbols in payload
%            .parity_ok      logical — parity bit check passed
%            .tail_ok        logical — tail bits are all zero
%            .raw_bits       1×24 double (0/1) — decoded bits before FEC
%            .llr            1×48 double — soft log-likelihood ratios
%            .status         'ok' | 'parity_error' | 'unknown_rate' | 'decode_error'

% ── Initialise output ────────────────────────────────────────────────────
sig.rate_mbps      = NaN;
sig.psdu_bytes     = 0;
sig.mcs_code       = 0;
sig.modulation     = 'unknown';
sig.code_rate      = 'unknown';
sig.n_data_symbols = 0;
sig.parity_ok      = false;
sig.tail_ok        = false;
sig.raw_bits       = zeros(1, 24);
sig.llr            = zeros(1, 48);
sig.status         = 'decode_error';

try
    % ── Step 1: extract the 48 coded BPSK bits ───────────────────────────
    %   SIGNAL uses only the 48 DATA subcarriers (pilots excluded).
    %   Subcarrier indices: −26…−22,−20…−8,−6…−1,+1…+6,+8…+20,+22…+26
    %   Pilot subcarrier indices: ±7, ±21  (these carry pilots, not data)

    data_subcarrier_idx = [-26:-22, -20:-8, -6:-1, 1:6, 8:20, 22:26];  % 48
    data_bins = mod(data_subcarrier_idx, fft_size) + 1;

    bpsk_syms = sym_fd_equalized(data_bins);   % 48 BPSK symbols

    % Soft LLR for BPSK: LLR = 2*real(y)/sigma^2
    % Without noise estimate use hard real part as LLR proxy
    noise_var = mean(imag(bpsk_syms).^2) + 1e-12;  % imag ≈ noise at BPSK
    llr = 2 * real(bpsk_syms) / noise_var;
    sig.llr = llr(:).';

    % ── Step 2: descrambler seed is unknown before full decode ────────────
    %   The SIGNAL field is NOT scrambled (IEEE 802.11-2020 §17.3.5.4).
    %   The scrambler is applied only to the DATA symbols.
    %   So we go straight to Viterbi decoding.

    % ── Step 3: convolutional Viterbi decode  (rate 1/2, K=7) ────────────
    %   Generator polynomials: g0=133 (octal), g1=171 (octal)
    %   Puncturing: none (rate 1/2 for SIGNAL)
    %   Output: 24 decoded bits (18 info + 6 tail)

    sig1 = decode_signal_from_llr(llr, sig);
    sig2 = decode_signal_from_llr(-llr, sig);
    if score_signal_field(sig1) >= score_signal_field(sig2)
        sig = sig1;
    else
        sig = sig2;
    end

catch ME
    sig.status = sprintf('decode_error: %s', ME.message);
end

end


function sig = decode_signal_from_llr(llr, sig)
% DECODE_SIGNAL_FROM_LLR  Viterbi + field parsing for 48 LLRs.

    decoded_bits = viterbi_decode_r12(llr);   % 24 bits
    sig.raw_bits = decoded_bits(:).';
    sig.llr = llr(:).';

    % ── Step 4: extract sub-fields ───────────────────────────────────────
    rate_bits   = decoded_bits(1:4);          % MSB first per 802.11 spec
    % Bit 4 = reserved, skip
    length_bits = decoded_bits(6:17);         % 12 bits, LSB first
    parity_bit  = decoded_bits(18);
    tail_bits   = decoded_bits(19:24);

    % RATE field: try LSB-first and MSB-first (air bit order ambiguity)
    mcs_lsb = uint8(rate_bits(1)*1 + rate_bits(2)*2 + rate_bits(3)*4 + rate_bits(4)*8);
    mcs_msb = uint8(rate_bits(4)*1 + rate_bits(3)*2 + rate_bits(2)*4 + rate_bits(1)*8);
    if ~isnan(lookup_rate_scalar(mcs_lsb))
        mcs_code = mcs_lsb;
    else
        mcs_code = mcs_msb;
    end
    sig.mcs_code = mcs_code;

    % Convert LENGTH bits (LSB first)
    length_vec  = 2.^(0:11);
    psdu_bytes  = uint32(sum(double(length_bits(:).') .* length_vec));
    sig.psdu_bytes = double(psdu_bytes);

    % ── Step 5: parity check ─────────────────────────────────────────────
    %   Even parity over bits 0–16 (rate + reserved + length)
    check_bits   = decoded_bits(1:17);
    calc_parity  = mod(sum(check_bits), 2);
    sig.parity_ok = (calc_parity == double(parity_bit));

    % ── Step 6: tail bits ────────────────────────────────────────────────
    sig.tail_ok = all(tail_bits == 0);

    % ── Step 7: look up rate ─────────────────────────────────────────────
    [rate_mbps, modulation, code_rate] = lookup_rate(mcs_code);
    sig.rate_mbps   = rate_mbps;
    sig.modulation  = modulation;
    sig.code_rate   = code_rate;

    % ── Step 8: compute expected number of OFDM data symbols ─────────────
    %   N_sym = ceil( (16 + 8*PSDU + 6) / N_dbps )
    %   where N_dbps = data bits per symbol (depends on MCS)
    n_dbps = get_n_dbps(mcs_code);
    if n_dbps > 0
        sig.n_data_symbols = ceil((16 + 8*double(psdu_bytes) + 6) / n_dbps);
    end

    % ── Step 9: status ───────────────────────────────────────────────────
    if ~sig.parity_ok
        sig.status = 'parity_error';
    elseif isnan(rate_mbps)
        sig.status = 'unknown_rate';
    else
        sig.status = 'ok';
    end

end


function sc = score_signal_field(sig)
sc = -1000;
if isfield(sig, 'raw_bits') && all(sig.raw_bits == 0)
    return
end
if strcmp(sig.status, 'ok')
    sc = 10000;
    return
end
known = [13, 15, 5, 7, 9, 11, 1, 3];
if sig.parity_ok && sig.tail_ok && any(sig.mcs_code == known)
    sc = 5000;
    return
end
if sig.parity_ok && sig.tail_ok
    sc = 800;
end
if any(sig.mcs_code == known)
    sc = max(sc, 500);
end
end


% =========================================================================
%  Sub-functions
% =========================================================================

function decoded = viterbi_decode_r12(llr)
% VITERBI_DECODE_R12  Decode 802.11 rate-1/2, K=7 SIGNAL field (24 bits).

if exist('vitdec', 'file') == 2 && exist('poly2trellis', 'file') == 2
    persistent trellis
    if isempty(trellis)
        trellis = poly2trellis(7, [133 171]);
    end
    coded = double(llr(:).' < 0);
    decoded = vitdec(coded, trellis, 24, 'trunc', 'hard');
    return
end

K        = 7;
n_states = 2^(K-1);   % 64
n_out    = numel(llr) / 2;   % number of output bits = 24

% Generator polynomials in binary (MSB = earliest shift reg tap)
g0 = [1 0 1 1 0 1 1];   % 133 octal
g1 = [1 1 1 1 0 0 1];   % 171 octal

% Pre-compute output bits for each (state, input) pair
% State: bits in shift register positions [s1 s2 s3 s4 s5 s6] (6 bits)
out_bits = zeros(n_states, 2, 2);   % (state, input, output_bit_0or1)
next_state = zeros(n_states, 2, 'uint8');

for s = 0:n_states-1
    bits_s = dec2bits_msb(s, K - 1);   % [s1..s6], MSB first
    for inp = 0:1
        reg = [inp, bits_s];               % full K-bit shift register
        b0 = mod(sum(reg .* g0), 2);
        b1 = mod(sum(reg .* g1), 2);
        out_bits(s+1, inp+1, :) = [b0, b1];
        next_state(s+1, inp+1) = uint8(bits2dec_msb([inp, bits_s(1:end-1)]));
    end
end

% BPSK mapping: 0 → +1, 1 → −1
% LLR > 0 → bit = 0 is more likely

% Branch metric: use squared Euclidean on soft bits
% coded_soft(i) = llr(i)  (positive = likely 0)

INF = 1e9;
path_metric = INF * ones(n_states, 1);
path_metric(1) = 0;   % start in state 0

traceback = zeros(n_states, n_out, 'uint8');

llr_r = reshape(llr, 2, []).';   % n_out × 2

for t = 1:n_out
    new_metric = INF * ones(n_states, 1);
    l0 = llr_r(t, 1);   % LLR for first coded bit of this pair
    l1 = llr_r(t, 2);   % LLR for second coded bit

    for s = 0:n_states-1
        if path_metric(s+1) >= INF; continue; end
        for inp = 0:1
            % Branch metric: sum of log-likelihoods
            b0 = out_bits(s+1, inp+1, 1);
            b1 = out_bits(s+1, inp+1, 2);
            % Soft branch metric: penalise disagreement with LLR
            bm = path_metric(s+1) ...
                 - (1 - 2*b0) * l0 ...
                 - (1 - 2*b1) * l1;

            ns = double(next_state(s+1, inp+1));
            if bm < new_metric(ns+1)
                new_metric(ns+1) = bm;
                traceback(ns+1, t) = uint8(inp);
            end
        end
    end

    path_metric = new_metric;
end

% Traceback from state 0 (tail bits flush the 802.11 convolutional encoder)
state = 0;
decoded = zeros(1, n_out);
for t = n_out:-1:1
    inp = double(traceback(state + 1, t));
    decoded(t) = inp;
    for s = 0:n_states - 1
        if double(next_state(s + 1, inp + 1)) == state
            state = s;
            break
        end
    end
end

end


function bits = dec2bits_msb(value, n_bits)
bits = zeros(1, n_bits);
for k = 1:n_bits
    bits(k) = mod(floor(value / 2^(n_bits - k)), 2);
end
end


function value = bits2dec_msb(bits)
value = 0;
for k = 1:numel(bits)
    value = value * 2 + bits(k);
end
end


function rate = lookup_rate_scalar(mcs_code)
[rate, ~, ~] = lookup_rate(mcs_code);
end


function [rate_mbps, modulation, code_rate] = lookup_rate(mcs_code)
% LOOKUP_RATE  Map the 4-bit RATE field to data rate, modulation, code rate.
% Table from IEEE 802.11-2020 Table 17-6.

table = {
    % mcs  rate   mod       cr
    bin2dec('1101'),  6,  'BPSK',   '1/2';
    bin2dec('1111'),  9,  'BPSK',   '3/4';
    bin2dec('0101'), 12,  'QPSK',   '1/2';
    bin2dec('0111'), 18,  'QPSK',   '3/4';
    bin2dec('1001'), 24,  '16-QAM', '1/2';
    bin2dec('1011'), 36,  '16-QAM', '3/4';
    bin2dec('0001'), 48,  '64-QAM', '2/3';
    bin2dec('0011'), 54,  '64-QAM', '3/4';
};

idx = find(cell2mat(table(:,1)) == double(mcs_code), 1);
if isempty(idx)
    rate_mbps  = NaN;
    modulation = 'unknown';
    code_rate  = 'unknown';
else
    rate_mbps  = table{idx, 2};
    modulation = table{idx, 3};
    code_rate  = table{idx, 4};
end

end


function n_dbps = get_n_dbps(mcs_code)
% GET_N_DBPS  Return data bits per OFDM symbol (N_DBPS) for each MCS.
% IEEE 802.11-2020 Table 17-6.

table = {
    bin2dec('1101'),  24;   %  6 Mbps: BPSK   1/2  → 48*1*1/2
    bin2dec('1111'),  36;   %  9 Mbps: BPSK   3/4
    bin2dec('0101'),  48;   % 12 Mbps: QPSK   1/2
    bin2dec('0111'),  72;   % 18 Mbps: QPSK   3/4
    bin2dec('1001'),  96;   % 24 Mbps: 16-QAM 1/2
    bin2dec('1011'), 144;   % 36 Mbps: 16-QAM 3/4
    bin2dec('0001'), 192;   % 48 Mbps: 64-QAM 2/3
    bin2dec('0011'), 216;   % 54 Mbps: 64-QAM 3/4
};

idx = find(cell2mat(table(:,1)) == double(mcs_code), 1);
if isempty(idx)
    n_dbps = 0;
else
    n_dbps = table{idx, 2};
end

end

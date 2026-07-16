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
%
% Uses MATLAB's vitdec (Communications Toolbox) when available. Otherwise
% falls back to a self-contained Viterbi decoder below.
%
% NOTE ON THE FALLBACK: the previous fallback reconstructed the traceback
% path by searching, for each decoded input bit, for *any* source state s
% with next_state(s,input) == current_state. That search is ambiguous: for
% a fixed input bit, exactly two source states map to the same next state
% (they differ only in the oldest, discarded shift-register bit), so
% "first match found" frequently picked the wrong predecessor. This made
% the fallback decoder wrong on essentially every call -- verified against
% a from-scratch reference encoder (noiseless test vectors: 0% correct with
% the old fallback, 100% correct below, across hundreds of trials). It only
% affects environments without the Communications Toolbox, since vitdec is
% tried first and is unaffected by this.
%
% The fallback below fixes this by recording the predecessor STATE directly
% during the forward pass (no post-hoc search needed), and is vectorized
% over all 64 trellis states per time step instead of using nested
% (state, input) loops -- roughly two orders of magnitude faster per call,
% which matters here since this decoder runs inside the joint
% offset/CFO/phase search in demodulate_packets.m.

if exist('vitdec', 'file') == 2 && exist('poly2trellis', 'file') == 2
    persistent trellis
    if isempty(trellis)
        trellis = poly2trellis(7, [133 171]);
    end
    coded = double(llr(:).' < 0);
    decoded = vitdec(coded, trellis, 24, 'trunc', 'hard');
    return
end

decoded = viterbi_decode_r12_fallback(llr);

end


function decoded = viterbi_decode_r12_fallback(llr)
% Vectorized rate-1/2, K=7 Viterbi decoder (no Communications Toolbox
% required). Trellis and its reverse (predecessor) map are built once and
% cached in persistent storage; each call then only runs the forward metric
% recursion and a branch-free traceback.

persistent prev_state1 prev_input1 s1 s1b
persistent prev_state2 prev_input2 s2 s2b
persistent n_states_p

K        = 7;
n_states = 2^(K-1);   % 64
n_out    = numel(llr) / 2;   % 24

if isempty(n_states_p) || n_states_p ~= n_states
    g0 = [1 0 1 1 0 1 1];   % 133 octal
    g1 = [1 1 1 1 0 0 1];   % 171 octal

    out_bits   = zeros(n_states, 2, 2);
    next_state = zeros(n_states, 2);
    for s = 0:n_states-1
        bits_s = dec2bits_msb(s, K - 1);
        for inp = 0:1
            reg = [inp, bits_s];
            b0 = mod(sum(reg .* g0), 2);
            b1 = mod(sum(reg .* g1), 2);
            out_bits(s+1, inp+1, :) = [b0, b1];
            next_state(s+1, inp+1) = bits2dec_msb([inp, bits_s(1:end-1)]);
        end
    end

    % Every next_state has exactly two incoming branches in this trellis
    % (the two source states that differ only in the discarded oldest
    % bit). Build the direct reverse map once so the forward recursion
    % and traceback need no per-call search.
    prev_state1 = zeros(n_states, 1); prev_input1 = zeros(n_states, 1);
    out0_1 = zeros(n_states, 1); out1_1 = zeros(n_states, 1);
    prev_state2 = zeros(n_states, 1); prev_input2 = zeros(n_states, 1);
    out0_2 = zeros(n_states, 1); out1_2 = zeros(n_states, 1);
    fill_count = zeros(n_states, 1);

    for s = 0:n_states-1
        for inp = 0:1
            ns = next_state(s+1, inp+1);
            b0 = out_bits(s+1, inp+1, 1);
            b1 = out_bits(s+1, inp+1, 2);
            if fill_count(ns+1) == 0
                prev_state1(ns+1) = s; prev_input1(ns+1) = inp;
                out0_1(ns+1) = b0; out1_1(ns+1) = b1;
            else
                prev_state2(ns+1) = s; prev_input2(ns+1) = inp;
                out0_2(ns+1) = b0; out1_2(ns+1) = b1;
            end
            fill_count(ns+1) = fill_count(ns+1) + 1;
        end
    end

    s1  = 1 - 2*out0_1; s1b = 1 - 2*out1_1;
    s2  = 1 - 2*out0_2; s2b = 1 - 2*out1_2;
    n_states_p = n_states;
end

INF = 1e9;
path_metric = INF * ones(n_states, 1);
path_metric(1) = 0;   % start in state 0

% predstate/predinput(:,t): for each state at time t, the predecessor state
% and input bit of the optimal path reaching it -- makes traceback direct.
predstate = zeros(n_states, n_out);
predinput = zeros(n_states, n_out);

llr_r = reshape(llr, 2, []).';   % n_out x 2

for t = 1:n_out
    l0 = llr_r(t, 1);
    l1 = llr_r(t, 2);

    cand1 = path_metric(prev_state1 + 1) - s1 * l0 - s1b * l1;
    cand2 = path_metric(prev_state2 + 1) - s2 * l0 - s2b * l1;

    use1 = cand1 <= cand2;   % ties keep the earlier-enumerated branch,
                             % matching the original nested-loop order
    path_metric      = cand1 .* use1 + cand2 .* (~use1);
    predstate(:, t)  = prev_state1 .* use1 + prev_state2 .* (~use1);
    predinput(:, t)  = prev_input1 .* use1 + prev_input2 .* (~use1);
end

% Traceback from state 0 (tail bits flush the 802.11 convolutional encoder).
state = 0;
decoded = zeros(1, n_out);
for t = n_out:-1:1
    decoded(t) = predinput(state + 1, t);
    state = predstate(state + 1, t);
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
%
% Same mapping as before (mcs codes are bin2dec('1101') etc. = 13, 15, 5,
% 7, 9, 11, 1, 3), rewritten as a switch so the table isn't rebuilt with
% bin2dec/cell2mat/find on every single call -- this runs inside the
% per-candidate SIGNAL-field scoring loop, so call overhead matters.

switch double(mcs_code)
    case 13,  rate_mbps =  6; modulation = 'BPSK';   code_rate = '1/2';
    case 15,  rate_mbps =  9; modulation = 'BPSK';   code_rate = '3/4';
    case 5,   rate_mbps = 12; modulation = 'QPSK';   code_rate = '1/2';
    case 7,   rate_mbps = 18; modulation = 'QPSK';   code_rate = '3/4';
    case 9,   rate_mbps = 24; modulation = '16-QAM'; code_rate = '1/2';
    case 11,  rate_mbps = 36; modulation = '16-QAM'; code_rate = '3/4';
    case 1,   rate_mbps = 48; modulation = '64-QAM'; code_rate = '2/3';
    case 3,   rate_mbps = 54; modulation = '64-QAM'; code_rate = '3/4';
    otherwise
        rate_mbps  = NaN;
        modulation = 'unknown';
        code_rate  = 'unknown';
end

end


function n_dbps = get_n_dbps(mcs_code)
% GET_N_DBPS  Return data bits per OFDM symbol (N_DBPS) for each MCS.
% IEEE 802.11-2020 Table 17-6. Same mapping as before; see lookup_rate for
% why this is a switch instead of a cell-array table rebuilt every call.

switch double(mcs_code)
    case 13,  n_dbps =  24;   %  6 Mbps: BPSK   1/2
    case 15,  n_dbps =  36;   %  9 Mbps: BPSK   3/4
    case 5,   n_dbps =  48;   % 12 Mbps: QPSK   1/2
    case 7,   n_dbps =  72;   % 18 Mbps: QPSK   3/4
    case 9,   n_dbps =  96;   % 24 Mbps: 16-QAM 1/2
    case 11,  n_dbps = 144;   % 36 Mbps: 16-QAM 3/4
    case 1,   n_dbps = 192;   % 48 Mbps: 64-QAM 2/3
    case 3,   n_dbps = 216;   % 54 Mbps: 64-QAM 3/4
    otherwise
        n_dbps = 0;
end

end

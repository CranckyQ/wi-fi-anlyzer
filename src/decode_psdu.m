function out = decode_psdu(constellation, signal_field)
% DECODE_PSDU  Decode 802.11a/g OFDM payload bits from equalized DATA symbols.
%
% Chain: demap -> deinterleave -> depuncture -> Viterbi -> descramble -> PSDU

out = struct('status', 'not_attempted', 'bytes', uint8([]), ...
    'n_bits', 0, 'service_ok', false, 'seed', 0, 'hex_preview', '');

if ~strcmp(signal_field.status, 'ok')
    out.status = 'signal_not_ok';
    return
end
if isempty(constellation) || size(constellation, 2) < 1
    out.status = 'no_data_symbols';
    return
end

try
    params = mcs_params(signal_field.mcs_code);
    if isempty(params)
        out.status = 'unknown_mcs';
        return
    end

    n_sym = min(size(constellation, 2), signal_field.n_data_symbols);
    if n_sym < 1
        out.status = 'no_data_symbols';
        return
    end

    coded = [];
    for s = 1:n_sym
        sym_bits = demap_symbol_bits(constellation(:, s), params.nbpsc);
        coded = [coded, deinterleave_bits(sym_bits, params.nbpsc)]; %#ok<AGROW>
    end

    r12 = depuncture_bits(coded, params.code_rate);
    decoded = viterbi_decode_data(r12.bits, r12.erasures);
    if numel(decoded) < 16
        out.status = 'decode_too_short';
        return
    end

    [psdu, seed, service_ok] = descramble_psdu(decoded, signal_field.psdu_bytes);
    out.seed = seed;
    out.service_ok = service_ok;
    out.bytes = psdu;
    out.n_bits = numel(decoded);

    if service_ok && numel(psdu) == signal_field.psdu_bytes
        out.status = 'ok';
    elseif service_ok
        out.status = 'length_mismatch';
    else
        out.status = 'service_error';
    end

    n_show = min(16, numel(psdu));
    if n_show > 0
        out.hex_preview = sprintf('%02X ', psdu(1:n_show));
    end
    if strcmp(out.status, 'ok') || strcmp(out.status, 'length_mismatch')
        out.mac = parse_mac_header(psdu);
    end

catch ME
    out.status = sprintf('error: %s', ME.message);
end

end


function p = mcs_params(mcs_code)
p = [];
table = {
    13, 1, '1/2';
    15, 1, '3/4';
     5, 2, '1/2';
     7, 2, '3/4';
     9, 4, '1/2';
    11, 4, '3/4';
     1, 6, '2/3';
     3, 6, '3/4';
};
idx = find(cell2mat(table(:,1)) == double(mcs_code), 1);
if isempty(idx)
    return
end
p = struct('nbpsc', table{idx,2}, 'code_rate', table{idx,3});
end


function bits = demap_symbol_bits(syms, nbpsc)
syms = syms(:);
bits = zeros(1, 48 * nbpsc);
for k = 1:48
    bits((k-1)*nbpsc + (1:nbpsc)) = demap_point(syms(k), nbpsc);
end
end


function b = demap_point(y, nbpsc)
switch nbpsc
    case 1
        b = real(y) < 0;
    case 2
        b = [real(y) < 0, imag(y) < 0];
    case 4
        re = real(y); im = imag(y);
        b = [re < 0, abs(re) < 1.1547, im < 0, abs(im) < 1.1547];
    case 6
        re = real(y); im = imag(y);
        b = qam64_demod(re, im);
    otherwise
        b = false(1, nbpsc);
end
b = double(b(:).');
end


function b = qam64_demod(re, im)
% 802.11 64-QAM Gray demapping (hard decision).
lev = [-3.5 -2.5 -1.5 -0.5 0.5 1.5 2.5 3.5];
b = zeros(1, 6);
b(1) = re < 0;
b(2) = abs(re) < 2;
b(3) = abs(abs(re) - 2) < 1;
b(4) = im < 0;
b(5) = abs(im) < 2;
b(6) = abs(abs(im) - 2) < 1;
end


function deint = deinterleave_bits(bits, nbpsc)
N_CBPS = numel(bits);
s = max(nbpsc / 2, 1);
deint = zeros(size(bits));
for k = 0:N_CBPS-1
    i = N_CBPS / 16 * mod(k, 16) + floor(k / 16);
    j = s * floor(i / s) + mod(i + N_CBPS - floor(16 * i / N_CBPS), s);
    deint(k + 1) = bits(j + 1);
end
end


function r12 = depuncture_bits(coded, code_rate)
switch code_rate
    case '1/2'
        r12.bits = double(coded(:).');
        r12.erasures = zeros(size(r12.bits));
    case '2/3'
        r12 = expand_puncture(coded, [1 1 1 0]);
    case '3/4'
        r12 = expand_puncture(coded, [1 1 1 0 0 1]);
    otherwise
        error('unsupported code rate %s', code_rate);
end
end


function out = expand_puncture(coded, pat)
coded = double(coded(:).');
bits = [];
eras = [];
src = 1;
while src <= numel(coded)
    for k = 1:numel(pat)
        if pat(k)
            bits(end + 1) = coded(src); %#ok<AGROW>
            eras(end + 1) = 0; %#ok<AGROW>
            src = src + 1;
        else
            bits(end + 1) = 0; %#ok<AGROW>
            eras(end + 1) = 1; %#ok<AGROW>
        end
    end
end
out.bits = bits;
out.erasures = eras;
end


function decoded = viterbi_decode_data(coded, erasures)
if exist('vitdec', 'file') ~= 2
    error('vitdec not available');
end
persistent trellis
if isempty(trellis)
    trellis = poly2trellis(7, [133 171]);
end
tblen = min(96, max(32, floor(numel(coded) / 6)));
if nargin < 2 || isempty(erasures) || ~any(erasures)
    decoded = vitdec(coded, trellis, tblen, 'trunc', 'hard');
else
    decoded = vitdec(coded, trellis, tblen, 'trunc', 'hard', double(erasures(:).'));
end
end


function [psdu, best_seed, service_ok] = descramble_psdu(decoded, psdu_bytes)
best_seed = 0;
service_ok = false;
psdu = uint8([]);

for seed = 1:127
    desc = wlan_descramble_bits(decoded, seed);
    if numel(desc) < 16
        continue
    end
    if any(desc(1:16) ~= 0)
        continue
    end
    n_need = 16 + 8 * psdu_bytes + 6;
    if numel(desc) < n_need
        continue
    end
    payload_bits = desc(17:n_need);
    psdu = bits_to_bytes(payload_bits);
    best_seed = seed;
    service_ok = true;
    return
end
end


function bits = wlan_descramble_bits(bits, seed)
reg = zeros(1, 7);
for k = 1:7
    reg(k) = bitget(seed, k);
end
out = zeros(size(bits));
for n = 1:numel(bits)
    out(n) = xor(bits(n), reg(7));
    fb = xor(reg(7), reg(4));
    reg = [fb, reg(1:6)];
end
bits = out;
end


function bytes = bits_to_bytes(bits)
n = floor(numel(bits) / 8);
bytes = zeros(1, n, 'uint8');
for k = 1:n
    b = bits((k-1)*8 + (1:8));
    bytes(k) = uint8(sum(b(:).' .* (2.^(0:7))));
end
end

function decoded = viterbi_decode_80211_r12(llr)
% VITERBI_DECODE_80211_R12  Rate-1/2 K=7 Viterbi (802.11 polynomials 133, 171).
%
% llr     — 1×48 soft values (positive ⇒ bit 0 more likely)
% decoded — 1×24 bits; traceback flushed to encoder state 0 (6 tail bits)

K = 7;
n_states = 2^(K - 1);
n_out = numel(llr) / 2;

[g0, g1] = wlan_conv_polys();
out_bits = zeros(n_states, 2, 2);
next_state = zeros(n_states, 2, 'uint8');

for s = 0:n_states - 1
    bits_s = dec2bits_msb(s, K - 1);
    for inp = 0:1
        reg = [inp, bits_s];
        b0 = mod(sum(reg .* g0), 2);
        b1 = mod(sum(reg .* g1), 2);
        out_bits(s + 1, inp + 1, :) = [b0, b1];
        next_state(s + 1, inp + 1) = uint8(bits2dec_msb([inp, bits_s(1:end - 1)]));
    end
end

INF = 1e9;
path_metric = INF * ones(n_states, 1);
path_metric(1) = 0;

prev_state = zeros(n_states, n_out, 'uint8');
tb_input = zeros(n_states, n_out, 'uint8');

llr_r = reshape(llr(:), 2, []).';

for t = 1:n_out
    new_metric = INF * ones(n_states, 1);
    l0 = llr_r(t, 1);
    l1 = llr_r(t, 2);

    for s = 0:n_states - 1
        if path_metric(s + 1) >= INF
            continue
        end
        for inp = 0:1
            b0 = out_bits(s + 1, inp + 1, 1);
            b1 = out_bits(s + 1, inp + 1, 2);
            bm = path_metric(s + 1) - (1 - 2 * b0) * l0 - (1 - 2 * b1) * l1;
            ns = double(next_state(s + 1, inp + 1)) + 1;
            if bm < new_metric(ns)
                new_metric(ns) = bm;
                prev_state(ns, t) = uint8(s);
                tb_input(ns, t) = uint8(inp);
            end
        end
    end
    path_metric = new_metric;
end

% Tail forces return to state 0 — prefer state 0, else best metric
if path_metric(1) < INF
    state = 0;
else
    [~, state] = min(path_metric);
    state = state - 1;
end

decoded = zeros(1, n_out);
for t = n_out:-1:1
    decoded(t) = double(tb_input(state + 1, t));
    state = double(prev_state(state + 1, t));
end

end


function [g0, g1] = wlan_conv_polys()
% Generator taps MSB = current input (802.11 Figure 17-7).
g0 = [1 0 1 1 0 1 1];   % 133 octal
g1 = [1 1 1 1 0 0 1];   % 171 octal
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

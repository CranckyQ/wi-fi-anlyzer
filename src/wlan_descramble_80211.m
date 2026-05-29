function bits_out = wlan_descramble_80211(bits_in, service_bits)
% WLAN_DESCRAMBLE_80211  Descramble 802.11 DATA field after SERVICE (§17.3.5.5).
%
% bits_in      — column vector of scrambled bits (PSDU + MAC FCS, no SERVICE/tail)
% service_bits — 16-bit SERVICE field (MSB first in bits 1..16)

bits_in = bits_in(:);
service_bits = service_bits(:).';

if numel(service_bits) < 7
    error('wlan_descramble_80211: need at least 7 SERVICE bits');
end

state = service_bits(1:7);
bits_out = zeros(size(bits_in));

for k = 1:numel(bits_in)
    out_bit = state(7);
    bits_out(k) = xor(bits_in(k), out_bit);
    feedback = xor(state(7), state(4));
    state = [feedback, state(1:6)];
end

end

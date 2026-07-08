function varargout = bit_byte_utils(varargin)
% BIT_BYTE_UTILS  Handle-Sammlung für LSB-first Bit/Byte-Konvertierung.
%
%   u = bit_byte_utils();
%   bits  = u.bytes_to_bits(bytes);   % uint8 -> column of 0/1 (LSB first)
%   bytes = u.bits_to_bytes(bits);    % 0/1 -> uint8 row (LSB first)
%
% 802.11 überträgt jedes Oktett LSB-first; beide Funktionen sind zueinander
% invers und werden von recover_psdu_wlan, selftest und evaluate genutzt.

u.bytes_to_bits = @bytes_to_bits;
u.bits_to_bytes = @bits_to_bytes;
varargout{1} = u;

end


function bits = bytes_to_bits(bytes)
bytes = double(bytes(:));
bits = zeros(numel(bytes) * 8, 1);
for k = 1:numel(bytes)
    bits((k-1)*8 + (1:8)) = bitget(bytes(k), 1:8).';
end
end


function bytes = bits_to_bytes(bits)
bits = double(bits(:));
n = floor(numel(bits) / 8);
bytes = zeros(1, n, 'uint8');
for k = 1:n
    b = bits((k-1)*8 + (1:8));
    bytes(k) = uint8(sum(b(:).' .* (2.^(0:7))));
end
end

function crc = crc32_ieee(bytes)
% CRC32_IEEE  Standard IEEE 802.3/802.11 CRC-32 (reflected, poly 0xEDB88320).
%
%   crc = crc32_ieee(bytes)   % bytes: uint8/numeric vector, crc: uint32
%
% Shared by check_fcs (verify FCS) and build_test_psdu (append FCS).

persistent table
if isempty(table)
    table = zeros(256, 1, 'uint32');
    poly = uint32(3988292384);   % 0xEDB88320
    for i = 0:255
        c = uint32(i);
        for j = 1:8
            if bitand(c, 1)
                c = bitxor(bitshift(c, -1), poly);
            else
                c = bitshift(c, -1);
            end
        end
        table(i+1) = c;
    end
end

crc = uint32(4294967295);   % 0xFFFFFFFF
bytes = uint8(bytes(:));
for k = 1:numel(bytes)
    idx = bitand(bitxor(crc, uint32(bytes(k))), 255);
    crc = bitxor(bitshift(crc, -8), table(idx+1));
end
crc = bitxor(crc, uint32(4294967295));
end

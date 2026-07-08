function res = check_fcs(psdu_bytes)
% CHECK_FCS  Verify the 802.11 Frame Check Sequence (CRC-32) of a PSDU.
%
%   res = check_fcs(psdu_bytes)
%
% The last 4 bytes of an 802.11 MAC frame are a CRC-32 (FCS) over all
% preceding bytes. A matching FCS proves the PSDU was decoded correctly.
%
% Output struct:
%   .ok        logical — FCS matches
%   .status    'ok' | 'fail' | 'too_short'
%   .computed  uint32 CRC over frame body
%   .received  uint32 FCS from last 4 bytes
%   .summary   human-readable string

res = struct('ok', false, 'status', 'too_short', ...
    'computed', uint32(0), 'received', uint32(0), 'summary', '');

b = uint8(psdu_bytes(:).');
if numel(b) < 8
    res.summary = 'PSDU zu kurz für FCS';
    return
end

body = b(1:end-4);
fcs = b(end-3:end);

res.received = uint32(double(fcs(1)) + 256*double(fcs(2)) + ...
    65536*double(fcs(3)) + 16777216*double(fcs(4)));
res.computed = crc32_ieee(body);

if res.computed == res.received
    res.ok = true;
    res.status = 'ok';
    res.summary = sprintf('FCS OK (CRC=%08X)', res.received);
else
    res.status = 'fail';
    res.summary = sprintf('FCS FAIL (rx=%08X, calc=%08X)', res.received, res.computed);
end

end


function crc = crc32_ieee(bytes)
% CRC32_IEEE  Standard IEEE 802.3/802.11 CRC-32 (reflected, poly 0xEDB88320).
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

function ok = wlan_fcs_ok(octets)
% WLAN_FCS_OK  Verify 802.11 MAC frame FCS (CRC-32, reflected poly 0xEDB88320).

if numel(octets) < 5
    ok = false;
    return
end

payload = octets(1:end - 4);
rx_fcs = typecast(uint8(octets(end - 3:end)), 'uint32');
calc = crc32_80211(payload);
ok = (calc == rx_fcs);

end


function crc = crc32_80211(data)
% CRC-32 as used by 802.11 (same as Ethernet FCS, initial/final XOR 0xFFFFFFFF).

crc = uint32(2^32 - 1);
poly = uint32(hex2dec('EDB88320'));

for k = 1:numel(data)
    crc = bitxor(crc, uint32(data(k)));
    for b = 1:8
        if bitand(crc, 1)
            crc = bitxor(bitshift(crc, -1), poly);
        else
            crc = bitshift(crc, -1);
        end
    end
end

crc = bitxor(crc, uint32(2^32 - 1));

end

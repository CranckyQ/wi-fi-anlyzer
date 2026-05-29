function mac = parse_mac_frame(octets)
% PARSE_MAC_FRAME  Parse 802.11 MAC header and LLC/SNAP payload envelope.

mac = struct('status', 'empty', 'frame_type', '', 'frame_subtype', '', ...
    'type_desc', '', 'addr1', '', 'addr2', '', 'addr3', '', ...
    'seq', NaN, 'payload_offset', 0, 'llc', struct(), 'payload', uint8([]));

if isempty(octets)
    return
end

if numel(octets) < 24
    mac.status = 'too_short';
    return
end

fc = uint16(octets(1)) + bitshift(uint16(octets(2)), 8);
frame_type = bitand(bitshift(fc, -2), 3);
frame_subtype = bitand(bitshift(fc, -4), 15);
mac.frame_type = frame_type;
mac.frame_subtype = frame_subtype;
mac.type_desc = frame_type_name(frame_type, frame_subtype);

mac.addr1 = addr_to_string(octets(5:10));
mac.addr2 = addr_to_string(octets(11:16));
mac.addr3 = addr_to_string(octets(17:22));
seq_ctl = uint16(octets(23)) + bitshift(uint16(octets(24)), 8);
mac.seq = bitshift(seq_ctl, -4);

offset = 25;
if frame_type == 2 && numel(octets) >= offset + 7
  % Data frame — expect LLC/SNAP
    llc = struct('dsap', octets(offset), 'ssap', octets(offset + 1), ...
        'control', octets(offset + 2), 'oui', octets(offset + 3:offset + 5), ...
        'ethertype', uint16(octets(offset + 6)) + bitshift(uint16(octets(offset + 7)), 8));
    mac.llc = llc;
    if llc.dsap == hex2dec('AA') && llc.ssap == hex2dec('AA') && llc.control == 3
        mac.payload_offset = offset + 8;
        if numel(octets) >= mac.payload_offset
            mac.payload = octets(mac.payload_offset:end - 4);
            mac.status = 'ok';
        else
            mac.status = 'no_payload';
        end
    else
        mac.payload_offset = offset;
        mac.payload = octets(offset:end - 4);
        mac.status = 'raw_llc';
    end
else
    mac.payload_offset = offset;
    if numel(octets) > offset + 4
        mac.payload = octets(offset:end - 4);
    end
    mac.status = 'header_only';
end

end


function s = addr_to_string(bytes)
s = sprintf('%02X:', bytes);
s = s(1:end - 1);
end


function name = frame_type_name(t, st)
switch t
    case 0
        base = 'Management';
    case 1
        base = 'Control';
    case 2
        base = 'Data';
    otherwise
        base = 'Reserved';
end
name = sprintf('%s (%d/%d)', base, t, st);
end

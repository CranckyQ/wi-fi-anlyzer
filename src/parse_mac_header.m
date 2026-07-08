function mac = parse_mac_header(psdu_bytes)
% PARSE_MAC_HEADER  Parse 802.11 MAC header fields from a PSDU byte vector.
%
% Supports common Management / Control / Data frames (non-QoS, 24-byte header).

mac = struct('status', 'too_short', 'frame_type', 'unknown', ...
    'frame_subtype', 'unknown', 'to_ds', false, 'from_ds', false, ...
    'protected', false, 'fc_hex', '', ...
    'addr1', '', 'addr2', '', 'addr3', '', ...
    'dest', '', 'source', '', 'bssid', '', 'seq_num', NaN, 'summary', '');

if numel(psdu_bytes) < 24
    return
end

b = double(psdu_bytes(:).');

fc = b(1) + 256 * b(2);
version = bitand(fc, 3);
type_bits = bitand(bitshift(fc, -2), 3);
subtype = bitand(bitshift(fc, -4), 15);
to_ds = bitand(bitshift(fc, -8), 1) > 0;
from_ds = bitand(bitshift(fc, -9), 1) > 0;
protected = bitand(bitshift(fc, -14), 1) > 0;

mac.to_ds = logical(to_ds);
mac.from_ds = logical(from_ds);
mac.protected = logical(protected);
mac.fc_hex = sprintf('%02X %02X', uint8(b(1)), uint8(b(2)));
mac.frame_type = frame_type_name(type_bits);
mac.frame_subtype = frame_subtype_name(type_bits, subtype);

mac.addr1 = format_mac(b(5:10));
mac.addr2 = format_mac(b(11:16));
mac.addr3 = format_mac(b(17:22));

seq_raw = b(23) + 256 * b(24);
mac.seq_num = bitand(bitshift(seq_raw, -4), 4095);

[mac.dest, mac.source, mac.bssid] = resolve_addresses( ...
    mac.addr1, mac.addr2, mac.addr3, mac.to_ds, mac.from_ds);

if version ~= 0
    mac.status = 'fc_unusual';
else
    mac.status = 'ok';
end

enc_note = '';
if protected
    enc_note = '  [WEP/CCMP encrypted payload]';
end
mac.summary = sprintf('%s/%s  FC=%s  SA=%s  DA=%s  BSSID=%s  Seq=%d%s', ...
    mac.frame_type, mac.frame_subtype, mac.fc_hex, mac.source, mac.dest, mac.bssid, ...
    mac.seq_num, enc_note);

end


function name = frame_type_name(type_bits)
types = {'Management', 'Control', 'Data', 'Extension'};
if type_bits <= 3
    name = types{type_bits + 1};
else
    name = 'Unknown';
end
end


function name = frame_subtype_name(type_bits, subtype)
if type_bits == 0
    mgmt = {'Association Request', 'Association Response', 'Reassociation Request', ...
        'Reassociation Response', 'Probe Request', 'Probe Response', ...
        'Timing Advertisement', 'Reserved', 'Beacon', 'ATIM', 'Disassociation', ...
        'Authentication', 'Deauthentication', 'Action', 'Action No Ack', 'Reserved'};
    idx = subtype + 1;
    if idx >= 1 && idx <= numel(mgmt)
        name = mgmt{idx};
    else
        name = sprintf('Subtype %d', subtype);
    end
elseif type_bits == 1
    ctrl = {'Reserved', 'Reserved', 'Reserved', 'Reserved', ...
        'Beamforming Report Poll', 'NDP Announcement', 'Control Frame Extension', ...
        'Control Wrapper', 'Block Ack Request', 'Block Ack', 'PS Poll', 'RTS', ...
        'CTS', 'Ack', 'CF End', 'CF End + CF Ack'};
    idx = subtype + 1;
    if idx >= 1 && idx <= numel(ctrl)
        name = ctrl{idx};
    else
        name = sprintf('Subtype %d', subtype);
    end
elseif type_bits == 2
    data = {'Data', 'Data + CF Ack', 'Data + CF Poll', 'Data + CF Ack + CF Poll', ...
        'Null', 'CF Ack', 'CF Poll', 'CF Ack + CF Poll', ...
        'QoS Data', 'QoS Data + CF Ack', 'QoS Data + CF Poll', ...
        'QoS Data + CF Ack + CF Poll', 'QoS Null', 'Reserved', ...
        'QoS CF Poll', 'QoS CF Ack + CF Poll'};
    idx = subtype + 1;
    if idx >= 1 && idx <= numel(data)
        name = data{idx};
    else
        name = sprintf('Subtype %d', subtype);
    end
else
    name = sprintf('Subtype %d', subtype);
end
end


function [dest, source, bssid] = resolve_addresses(a1, a2, a3, to_ds, from_ds)
if ~to_ds && ~from_ds
    dest = a1; source = a2; bssid = a3;
elseif ~to_ds && from_ds
    dest = a1; source = a3; bssid = a2;
elseif to_ds && ~from_ds
    dest = a3; source = a2; bssid = a1;
else
    dest = a3; source = a2; bssid = a1;
end
end


function s = format_mac(bytes)
bytes = double(bytes(:));
if numel(bytes) ~= 6
    s = '';
    return
end
s = sprintf('%02X:%02X:%02X:%02X:%02X:%02X', bytes(1), bytes(2), bytes(3), bytes(4), bytes(5), bytes(6));
end

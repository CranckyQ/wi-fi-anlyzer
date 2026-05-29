function ip = parse_ip_packet(payload)
% PARSE_IP_PACKET  Parse IPv4 and UDP/TCP headers from LLC/SNAP payload.

ip = struct('status', 'empty', 'version', 0, 'protocol', '', ...
    'protocol_num', 0, 'src', '', 'dst', '', 'total_length', 0, ...
    'transport', struct());

if isempty(payload) || numel(payload) < 20
    ip.status = 'too_short';
    return
end

ver = bitshift(payload(1), -4);
ip.version = ver;
if ver ~= 4
    ip.status = 'not_ipv4';
    return
end

ihl = bitand(payload(1), 15) * 4;
if numel(payload) < ihl
    ip.status = 'bad_ihl';
    return
end

ip.total_length = payload(3) * 256 + payload(4);
proto = payload(10);
ip.protocol_num = proto;
ip.src = sprintf('%d.%d.%d.%d', payload(13:16));
ip.dst = sprintf('%d.%d.%d.%d', payload(17:20));

switch proto
    case 6
        ip.protocol = 'TCP';
    case 17
        ip.protocol = 'UDP';
    case 1
        ip.protocol = 'ICMP';
    otherwise
        ip.protocol = sprintf('IP proto %d', proto);
end

ip.status = 'ok';
trans_offset = ihl + 1;

if proto == 17 && numel(payload) >= trans_offset + 7
    udp = struct();
    udp.src_port = payload(trans_offset) * 256 + payload(trans_offset + 1);
    udp.dst_port = payload(trans_offset + 2) * 256 + payload(trans_offset + 3);
    udp.length = payload(trans_offset + 4) * 256 + payload(trans_offset + 5);
    hdr_len = 8;
    data_start = trans_offset + hdr_len;
    data_end = min(numel(payload), trans_offset + udp.length - 1);
    if data_end >= data_start
        udp.data = payload(data_start:data_end);
        udp.data_ascii = ascii_preview(udp.data);
    else
        udp.data = uint8([]);
        udp.data_ascii = '';
    end
    ip.transport = udp;

elseif proto == 6 && numel(payload) >= trans_offset + 19
    tcp = struct();
    tcp.src_port = payload(trans_offset) * 256 + payload(trans_offset + 1);
    tcp.dst_port = payload(trans_offset + 2) * 256 + payload(trans_offset + 3);
    seq = uint32(payload(trans_offset + 4)) * 16777216 + ...
          uint32(payload(trans_offset + 5)) * 65536 + ...
          uint32(payload(trans_offset + 6)) * 256 + ...
          uint32(payload(trans_offset + 7));
    tcp.seq = double(seq);
    data_offset = bitand(payload(trans_offset + 12), 240) / 4;
    data_start = trans_offset + data_offset;
    if data_start <= numel(payload)
        tcp.data = payload(data_start:end);
        tcp.data_ascii = ascii_preview(tcp.data);
    else
        tcp.data = uint8([]);
        tcp.data_ascii = '';
    end
    ip.transport = tcp;
end

end


function s = ascii_preview(data)
if isempty(data)
    s = '';
    return
end
n = min(numel(data), 64);
chars = char(data(1:n));
chars(chars < 32 | chars > 126) = '.';
s = chars;
end

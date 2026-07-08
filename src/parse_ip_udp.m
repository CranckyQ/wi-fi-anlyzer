function net = parse_ip_udp(payload_bytes)
% PARSE_IP_UDP  Parse LLC/SNAP → IPv4 → UDP from an 802.11 MAC payload.
%
% Works only on unencrypted data frames (no CCMP/WEP). Encrypted payloads
% should be rejected before calling this function.

net = struct('status', 'too_short', 'summary', '', ...
    'ethertype', 0, 'protocol', '', ...
    'src_ip', '', 'dst_ip', '', ...
    'src_port', NaN, 'dst_port', NaN, 'udp_length', NaN, ...
    'udp_payload', uint8([]), 'app_payload', uint8([]));

b = double(payload_bytes(:).');
if numel(b) < 8
    return
end

if ~(b(1) == 170 && b(2) == 170 && b(3) == 3)
    net.status = 'no_llc_snap';
    return
end

net.ethertype = b(7) * 256 + b(8);
if net.ethertype ~= 2048
    net.status = 'not_ipv4';
    net.summary = sprintf('Ethertype 0x%04X (not IP)', net.ethertype);
    return
end

ip_start = 9;   % LLC/SNAP is 8 bytes (b(1..8)); IPv4 header begins at b(9)
if numel(b) < ip_start + 20 - 1
    net.status = 'ip_truncated';
    return
end

ver_ihl = b(ip_start);
version = bitshift(ver_ihl, -4);
ihl = bitand(ver_ihl, 15);
ip_hdr_len = ihl * 4;
if version ~= 4 || ip_hdr_len < 20 || numel(b) < ip_start + ip_hdr_len
    net.status = 'ip_invalid';
    return
end

total_len = b(ip_start + 2) * 256 + b(ip_start + 3);
proto = b(ip_start + 9);
src = b(ip_start + 12 : ip_start + 15);
dst = b(ip_start + 16 : ip_start + 19);
net.src_ip = format_ip(src);
net.dst_ip = format_ip(dst);

if proto == 17
    net.protocol = 'UDP';
elseif proto == 6
    net.protocol = 'TCP';
else
    net.protocol = sprintf('IP proto %d', proto);
end

payload_off = ip_start + ip_hdr_len;
if strcmp(net.protocol, 'UDP')
    if numel(b) < payload_off + 8
        net.status = 'udp_truncated';
        return
    end
    net.src_port = b(payload_off) * 256 + b(payload_off + 1);
    net.dst_port = b(payload_off + 2) * 256 + b(payload_off + 3);
    net.udp_length = b(payload_off + 4) * 256 + b(payload_off + 5);
    udp_data_len = net.udp_length - 8;
    udp_pay_off = payload_off + 8;
    if udp_data_len > 0 && numel(b) >= udp_pay_off + udp_data_len - 1
        net.udp_payload = uint8(b(udp_pay_off : udp_pay_off + udp_data_len - 1));
        net.app_payload = net.udp_payload;
    end
    net.status = 'ok';
    net.summary = sprintf('UDP %s:%d → %s:%d  len=%d B  payload=%d B', ...
        net.src_ip, net.src_port, net.dst_ip, net.dst_port, net.udp_length, ...
        numel(net.udp_payload));
elseif proto == 6
    if numel(b) < payload_off + 20
        net.status = 'tcp_truncated';
        return
    end
    net.src_port = b(payload_off) * 256 + b(payload_off + 1);
    net.dst_port = b(payload_off + 2) * 256 + b(payload_off + 3);
    net.status = 'ok';
    net.summary = sprintf('TCP %s:%d → %s:%d', ...
        net.src_ip, net.src_port, net.dst_ip, net.dst_port);
else
    net.status = 'ok';
    net.summary = sprintf('%s %s → %s  total=%d B', ...
        net.protocol, net.src_ip, net.dst_ip, total_len);
end

end


function s = format_ip(octets)
s = sprintf('%d.%d.%d.%d', octets(1), octets(2), octets(3), octets(4));
end

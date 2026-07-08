function out = decode_ascii_payload(payload_or_net)
% DECODE_ASCII_PAYLOAD  Interpret UDP/application bytes as printable ASCII.
%
%   out = decode_ascii_payload(psdu.ip)          % after parse_ip_udp
%   out = decode_ascii_payload(uint8([72 101 108 ...]))
%
% Output fields: .status ('ok'|'partial'|'binary'|'encrypted'|'empty'),
%                .text, .printable_ratio, .summary, .n_bytes

out = struct('status', 'empty', 'text', '', 'printable_ratio', 0, ...
    'summary', '', 'n_bytes', 0);

if isempty(payload_or_net)
    return
end

if isstruct(payload_or_net)
    net = payload_or_net;
    if isfield(net, 'status') && strcmp(net.status, 'encrypted')
        out.status = 'encrypted';
        out.summary = 'Verschlüsselt (CCMP/WEP) — ASCII nicht möglich ohne Schlüssel';
        return
    end
    if isfield(net, 'udp_payload') && ~isempty(net.udp_payload)
        bytes = net.udp_payload;
    elseif isfield(net, 'app_payload') && ~isempty(net.app_payload)
        bytes = net.app_payload;
    else
        out.status = 'no_payload';
        out.summary = 'Kein UDP/IP-Nutzdaten-Payload';
        return
    end
else
    bytes = uint8(payload_or_net(:));
end

if isempty(bytes)
    return
end

b = double(bytes(:));
out.n_bytes = numel(b);

printable = (b >= 32 & b <= 126) | b == 9 | b == 10 | b == 13;
out.printable_ratio = sum(printable) / numel(b);

if out.printable_ratio >= 0.85
    out.status = 'ok';
elseif out.printable_ratio >= 0.40
    out.status = 'partial';
else
    out.status = 'binary';
end

chars = char(b);
mask = ~printable;
if any(mask)
    chars(mask) = '.';
end
out.text = char(chars(:).');

if strcmp(out.status, 'ok')
    show = out.text;
    if numel(show) > 120
        show = [show(1:120), '...'];
    end
    out.summary = sprintf('ASCII: "%s"', show);
elseif strcmp(out.status, 'partial')
    show = out.text;
    if numel(show) > 80
        show = [show(1:80), '...'];
    end
    out.summary = sprintf('ASCII (teilweise): "%s"', show);
else
    out.summary = 'Kein lesbarer ASCII-Text (binär oder verschlüsselt)';
end

end

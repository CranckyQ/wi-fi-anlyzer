function [psdu, meta] = build_test_psdu(text, opts)
% BUILD_TEST_PSDU  Assemble an unencrypted 802.11 data-frame PSDU carrying
% MAC header + LLC/SNAP + IPv4 + UDP + ASCII text.
%
%   [psdu, meta] = build_test_psdu('Hello from ESP32')
%
% Returns uint8 PSDU (row vector) and a meta struct with expected fields.

if nargin < 1 || isempty(text)
    text = 'Hello from ESP32';
end
if nargin < 2
    opts = struct();
end

def = struct('src_mac', [36 107 105 1 2 3], 'dst_mac', [36 107 105 4 5 6], ...
    'bssid', [36 107 105 7 8 9], 'seq', 42, ...
    'src_ip', [192 168 4 1], 'dst_ip', [192 168 4 255], ...
    'src_port', 4210, 'dst_port', 5000);
fn = fieldnames(def);
for i = 1:numel(fn)
    if ~isfield(opts, fn{i}) || isempty(opts.(fn{i}))
        opts.(fn{i}) = def.(fn{i});
    end
end

payload = uint8(double(text));

% ── MAC header (24 B, Data frame, ToDS=1, not protected) ──────────────────
fc = [8, 1];                      % type=Data, subtype=0, ToDS=1
dur = [0, 0];
seqctrl = [bitshift(bitand(opts.seq, 15), 4), bitshift(opts.seq, -4)];
mac = [fc, dur, opts.bssid, opts.src_mac, opts.dst_mac, seqctrl];

% ── LLC/SNAP (8 B) → EtherType IPv4 (0x0800) ──────────────────────────────
llc = [170, 170, 3, 0, 0, 0, 8, 0];

% ── UDP (8 B) ─────────────────────────────────────────────────────────────
udp_len = 8 + numel(payload);
udp = [hi_lo(opts.src_port), hi_lo(opts.dst_port), hi_lo(udp_len), 0, 0];

% ── IPv4 header (20 B) ────────────────────────────────────────────────────
total_len = 20 + udp_len;
ip = zeros(1, 20);
ip(1) = 69;                       % version 4, IHL 5
ip(2) = 0;
ip(3:4) = hi_lo(total_len);
ip(5:6) = hi_lo(1);               % identification
ip(7:8) = [64, 0];                % flags: don't fragment
ip(9) = 64;                       % TTL
ip(10) = 17;                      % protocol UDP
ip(11:12) = [0, 0];               % checksum (ignored by parser)
ip(13:16) = opts.src_ip;
ip(17:20) = opts.dst_ip;
ip(11:12) = hi_lo(ip_checksum(ip));

frame = uint8([mac, llc, ip, udp, double(payload)]);
fcs = fcs_bytes(frame);
psdu = uint8([frame, fcs]);

meta = struct();
meta.text = text;
meta.psdu_len = numel(psdu);
meta.src_ip = sprintf('%d.%d.%d.%d', opts.src_ip);
meta.dst_ip = sprintf('%d.%d.%d.%d', opts.dst_ip);
meta.src_port = opts.src_port;
meta.dst_port = opts.dst_port;

end


function v = hi_lo(x)
v = [bitshift(x, -8), bitand(x, 255)];
end


function cs = ip_checksum(hdr)
words = double(hdr(1:2:end)) * 256 + double(hdr(2:2:end));
s = sum(words);
s = bitand(s, 65535) + bitshift(s, -16);
s = bitand(s, 65535) + bitshift(s, -16);
cs = bitand(bitcmp(uint16(s)), 65535);
end


function fb = fcs_bytes(frame)
% FCS_BYTES  Compute the 4-byte CRC-32 FCS for a frame body (little-endian).
crc = crc32_ieee(frame);
fb = [bitand(crc, 255), ...
      bitand(bitshift(crc, -8), 255), ...
      bitand(bitshift(crc, -16), 255), ...
      bitand(bitshift(crc, -24), 255)];
end


function crc = crc32_ieee(bytes)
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
crc = uint32(4294967295);
bytes = uint8(bytes(:));
for k = 1:numel(bytes)
    idx = bitand(bitxor(crc, uint32(bytes(k))), 255);
    crc = bitxor(bitshift(crc, -8), table(idx+1));
end
crc = bitxor(crc, uint32(4294967295));
end

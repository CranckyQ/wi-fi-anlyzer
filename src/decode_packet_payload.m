function payload = decode_packet_payload(constellation, signal_field, cfg)
% DECODE_PACKET_PAYLOAD  PHY PSDU decode + MAC/IP parse from equalized symbols.

if nargin < 3
    cfg = struct();
end

payload = struct('psdu', struct(), 'mac', struct(), 'ip', struct());

psdu = decode_psdu_native(constellation, signal_field, cfg);
payload.psdu = psdu;

if ~strcmp(psdu.status, 'ok') && ~strcmp(psdu.status, 'fcs_fail')
    return
end

if isempty(psdu.octets)
    return
end

payload.mac = parse_mac_frame(psdu.octets);
if strcmp(payload.mac.status, 'ok') && ~isempty(payload.mac.payload)
    payload.ip = parse_ip_packet(payload.mac.payload);
end

end

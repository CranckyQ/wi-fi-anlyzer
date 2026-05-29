function payload = payload_from_wlan_bits(bits, signal_field)
% PAYLOAD_FROM_WLAN_BITS  Build payload struct from WLAN Toolbox bit vector.

payload = struct('psdu', struct(), 'mac', struct(), 'ip', struct());

bits = bits(:).';
n_oct = signal_field.psdu_bytes;
if n_oct <= 0
    n_oct = floor(numel(bits) / 8);
end

octets = bits_to_octets_msb(bits(1:min(numel(bits), n_oct * 8)));

psdu = struct('status', 'ok', 'octets', octets, 'service_bits', [], ...
    'fcs_ok', wlan_fcs_ok(octets), 'n_bits', numel(bits), 'message', '');
if ~psdu.fcs_ok
    psdu.status = 'fcs_fail';
end
payload.psdu = psdu;

payload.mac = parse_mac_frame(octets);
if strcmp(payload.mac.status, 'ok') && ~isempty(payload.mac.payload)
    payload.ip = parse_ip_packet(payload.mac.payload);
end

end


function octets = bits_to_octets_msb(bits)
bits = bits(:).';
n_oct = floor(numel(bits) / 8);
bits = bits(1:n_oct * 8);
octets = zeros(1, n_oct, 'uint8');
for k = 1:n_oct
    chunk = bits((k - 1) * 8 + 1 : k * 8);
    val = 0;
    for b = 1:8
        val = val * 2 + chunk(b);
    end
    octets(k) = uint8(val);
end
end

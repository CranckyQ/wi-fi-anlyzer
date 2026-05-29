function print_payload_summary(results)
% PRINT_PAYLOAD_SUMMARY  Show decoded PSDU / MAC / IP / UDP / TCP per packet.

fprintf('\n');
fprintf('================================================================================\n');
fprintf('  Payload Summary (PSDU → MAC → IP → UDP/TCP)\n');
fprintf('================================================================================\n');

n_payload = 0;
for k = 1:numel(results)
    r = results(k);
    if ~isfield(r, 'payload') || isempty(r.payload)
        continue
    end
    pl = r.payload;
    if ~isfield(pl, 'psdu') || isempty(fieldnames(pl.psdu)) || ~isfield(pl.psdu, 'status')
        continue
    end
    if ~strcmp(pl.psdu.status, 'ok')
        if isfield(pl, 'psdu') && strcmp(pl.psdu.status, 'fcs_fail')
            fprintf('\nPacket %d: PSDU decoded but FCS failed (%d B)\n', k, numel(pl.psdu.octets));
            continue
        end
        continue
    end

    n_payload = n_payload + 1;
    fprintf('\n--- Packet %d ---\n', k);
    fprintf('  PSDU     : %d bytes  FCS=%s\n', numel(pl.psdu.octets), string(pl.psdu.fcs_ok));

    if isfield(pl, 'mac') && strcmp(pl.mac.status, 'ok')
        mac = pl.mac;
        fprintf('  MAC      : %s\n', mac.type_desc);
        fprintf('             DA %s  SA %s  BSSID %s  seq=%d\n', ...
            mac.addr1, mac.addr2, mac.addr3, mac.seq);
        if isfield(mac, 'llc') && isfield(mac.llc, 'ethertype')
            fprintf('             Ethertype 0x%04X\n', mac.llc.ethertype);
        end
    end

    if isfield(pl, 'ip') && strcmp(pl.ip.status, 'ok')
        ip = pl.ip;
        fprintf('  IP       : %s  %s → %s  len=%d\n', ...
            ip.protocol, ip.src, ip.dst, ip.total_length);
        if isfield(ip, 'transport') && ~isempty(fieldnames(ip.transport))
            tr = ip.transport;
            if strcmp(ip.protocol, 'UDP')
                fprintf('  UDP      : %d → %d  payload=%d B\n', ...
                    tr.src_port, tr.dst_port, numel(tr.data));
                if ~isempty(tr.data_ascii)
                    fprintf('             data: "%s"\n', tr.data_ascii);
                end
            elseif strcmp(ip.protocol, 'TCP')
                fprintf('  TCP      : %d → %d  seq=%.0f  payload=%d B\n', ...
                    tr.src_port, tr.dst_port, tr.seq, numel(tr.data));
                if ~isempty(tr.data_ascii)
                    fprintf('             data: "%s"\n', tr.data_ascii);
                end
            end
        end
    elseif isfield(pl, 'ip') && ~strcmp(pl.ip.status, 'empty')
        fprintf('  IP       : %s\n', pl.ip.status);
    end
end

if n_payload == 0
    fprintf('  (no packets with valid PSDU payload)\n');
end
fprintf('\n');

end

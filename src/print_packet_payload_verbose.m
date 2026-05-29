function print_packet_payload_verbose(~, payload)
% PRINT_PACKET_PAYLOAD_VERBOSE  One-line payload hint after SIGNAL decode.

if ~isfield(payload, 'psdu') || isempty(fieldnames(payload.psdu))
    return
end
psdu = payload.psdu;
switch psdu.status
    case 'ok'
        if isfield(payload, 'ip') && strcmp(payload.ip.status, 'ok')
            ip = payload.ip;
            if isfield(ip, 'transport') && isfield(ip.transport, 'src_port')
                tr = ip.transport;
                fprintf('           PSDU OK  FCS=1  %s %d→%d  "%s"\n', ...
                    ip.protocol, tr.src_port, tr.dst_port, tr.data_ascii);
            else
                fprintf('           PSDU OK  FCS=1  %s %s→%s\n', ip.protocol, ip.src, ip.dst);
            end
        else
            fprintf('           PSDU OK  FCS=1  (%d B, no IP parse)\n', numel(psdu.octets));
        end
    case 'fcs_fail'
        fprintf('           PSDU decode  FCS=0  (%d B)\n', numel(psdu.octets));
    otherwise
        if ~strcmp(psdu.status, 'not_attempted')
            fprintf('           Payload: %s\n', psdu.status);
        end
end
end

function print_psdu_summary(results)
% PRINT_PSDU_SUMMARY  Show PSDU decode results for packets with SIGNAL OK.

has_psdu = arrayfun(@(r) isfield(r, 'psdu') && isstruct(r.psdu) ...
    && ~strcmp(r.psdu.status, 'not_attempted'), results);
if ~any(has_psdu)
    return
end

fprintf('  PSDU decode summary:\n');
fprintf('  %-4s  %-14s  %-6s  %s\n', 'Pkt', 'Status', 'Bytes', 'Hex preview (first 16 B)');
fprintf('  %s\n', repmat('-', 1, 60));

for k = 1:numel(results)
    if ~has_psdu(k)
        continue
    end
    p = results(k).psdu;
    n = numel(p.bytes);
    preview = p.hex_preview;
    if isempty(preview)
        preview = '—';
    end
    fprintf('  %-4d  %-14s  %-6d  %s\n', k, p.status, n, strtrim(preview));
    if strcmp(p.status, 'ok') && isfield(p, 'fcs') && ~isempty(p.fcs.summary)
        fprintf('        FCS: %s\n', p.fcs.summary);
    end
    if strcmp(p.status, 'ok') && isfield(p, 'mac') && isfield(p.mac, 'summary') && ~isempty(p.mac.summary)
        fprintf('        MAC: %s\n', p.mac.summary);
    end
    if strcmp(p.status, 'ok') && isfield(p, 'ip') && isfield(p.ip, 'summary') && ~isempty(p.ip.summary)
        fprintf('        IP:  %s\n', p.ip.summary);
    end
    if strcmp(p.status, 'ok') && isfield(p, 'ascii') && isfield(p.ascii, 'summary') && ~isempty(p.ascii.summary)
        fprintf('        TXT: %s\n', p.ascii.summary);
    end
end
fprintf('\n');

end

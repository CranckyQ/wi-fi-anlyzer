function print_signal_summary(results)
% PRINT_SIGNAL_SUMMARY  Print a formatted table of SIGNAL field results.
%
% One row per packet.  Columns:
%   Pkt  Status  Rate(Mbps)  Modulation  CodeRate  PSDU(B)  N_sym  Parity  CFO(kHz)

fprintf('\n');
fprintf('╔═══════════════════════════════════════════════════════════════════════════════╗\n');
fprintf('║  SIGNAL Field Summary                                                         ║\n');
fprintf('╠═══╤═══════════════════╤═══════╤═════════╤══════╤════════╤══════╤══════╤══════╣\n');
fprintf('║Pkt│ Status            │Rate   │Modulate │CR    │PSDU(B) │N_sym │Prty  │CFO   ║\n');
fprintf('╠═══╪═══════════════════╪═══════╪═════════╪══════╪════════╪══════╪══════╪══════╣\n');

n_ok    = 0;
n_perr  = 0;
n_other = 0;

for k = 1:numel(results)
    r  = results(k);
    sf = r.signal_field;

    cfo_str  = sprintf('%+.2f', r.freq_offset_hz / 1e3);
    nsym_str = sprintf('%d',    size(r.constellation, 2));

    switch sf.status
        case 'ok'
            n_ok = n_ok + 1;
            rate_str = sprintf('%.0f',  sf.rate_mbps);
            psdu_str = sprintf('%d',    sf.psdu_bytes);
            par_str  = ternary(sf.parity_ok, 'OK  ', 'FAIL');
            fprintf('║%3d│ %-17s │%6s │%-9s│%-5s │%7s │%5s │%5s │%5s ║\n', ...
                    k, sf.status, rate_str, sf.modulation, sf.code_rate, ...
                    psdu_str, nsym_str, par_str, cfo_str);

        case 'parity_error'
            n_perr = n_perr + 1;
            rate_str = sprintf('%.0f', sf.rate_mbps);
            fprintf('║%3d│ %-17s │%6s │%-9s│%-5s │%7d │%5s │ FAIL │%5s ║\n', ...
                    k, sf.status, rate_str, sf.modulation, sf.code_rate, ...
                    sf.psdu_bytes, nsym_str, cfo_str);

        case 'too_short'
            n_other = n_other + 1;
            fprintf('║%3d│ %-17s │  —    │  —      │  —   │    —   │  —   │  —   │%5s ║\n', ...
                    k, r.status, cfo_str);

        otherwise
            n_other = n_other + 1;
            fprintf('║%3d│ %-17s │  —    │  —      │  —   │    —   │  —   │  —   │%5s ║\n', ...
                    k, sf.status, cfo_str);
    end
end

fprintf('╠═══╧═══════════════════╧═══════╧═════════╧══════╧════════╧══════╧══════╧══════╣\n');
fprintf('║  Packets OK: %-4d    Parity errors: %-4d    Other: %-4d                       ║\n', ...
        n_ok, n_perr, n_other);
fprintf('╚═══════════════════════════════════════════════════════════════════════════════╝\n\n');

% Rate histogram
ok_idx = arrayfun(@(r) strcmp(r.signal_field.status,'ok'), results);
if any(ok_idx)
    rates = arrayfun(@(r) r.signal_field.rate_mbps, results(ok_idx));
    unique_rates = unique(rates);
    fprintf('  Rate histogram:\n');
    for i = 1:numel(unique_rates)
        cnt = sum(rates == unique_rates(i));
        bar_str = repmat('█', 1, min(cnt, 40));
        fprintf('  %2g Mbps : %s (%d)\n', unique_rates(i), bar_str, cnt);
    end
    fprintf('\n');
end

end


function s = ternary(cond, a, b)
if cond; s = a; else; s = b; end
end

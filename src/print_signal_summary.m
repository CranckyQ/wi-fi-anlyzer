function print_signal_summary(results)
% PRINT_SIGNAL_SUMMARY  Tabular decode results (native SIGNAL + WLAN Toolbox).

fprintf('\n');
fprintf('================================================================================\n');
fprintf('  Decode Summary\n');
fprintf('================================================================================\n');
fprintf('%-4s %-12s %-18s %-6s %-9s %-5s %-7s %-8s\n', ...
    'Pkt', 'Source', 'Status', 'Mbps', 'Mod', 'CR', 'PSDU(B)', 'CFO(kHz)');
fprintf('%s\n', repmat('-', 1, 78));

n_ok = 0;
n_wlan = 0;
n_other = 0;

for k = 1:numel(results)
    r = results(k);
    sf = r.signal_field;
    src = '—';
    if isfield(r, 'decode_source') && ~isempty(r.decode_source)
        src = r.decode_source;
    end
    if strcmp(src, 'wlan_toolbox')
        n_wlan = n_wlan + 1;
    end

    cfo_str = sprintf('%+.1f', r.freq_offset_hz / 1e3);

    switch r.status
        case 'burst_too_short'
            n_other = n_other + 1;
            fprintf('%-4d %-12s %-18s  (%.0f us burst — OFDM skipped)\n', ...
                k, '—', r.status, burst_us_estimate(r));

        case 'too_short'
            n_other = n_other + 1;
            fprintf('%-4d %-12s %-18s\n', k, src, r.status);

        otherwise
            if strcmp(sf.status, 'ok') || strcmp(sf.status, 'wlan_ok')
                n_ok = n_ok + 1;
                fprintf('%-4d %-12s %-18s %-6.0f %-9s %-5s %-7d %-8s\n', ...
                    k, src, sf.status, sf.rate_mbps, sf.modulation, sf.code_rate, ...
                    sf.psdu_bytes, cfo_str);
            else
                n_other = n_other + 1;
                fprintf('%-4d %-12s %-18s %-6s %-9s %-5s %-7s %-8s\n', ...
                    k, src, sf.status, '—', '—', '—', '—', cfo_str);
                if isfield(r, 'wlan') && r.wlan.available && ~strcmp(r.wlan.status, 'ok')
                    fprintf('       wlan: %s\n', r.wlan.status);
                end
            end
    end
end

fprintf('%s\n', repmat('-', 1, 78));
fprintf('  OK (native/wlan): %d   WLAN toolbox: %d   Other/skipped: %d\n\n', ...
    n_ok, n_wlan, n_other);

ok_idx = arrayfun(@(r) isfield(r, 'signal_field') && ...
    (strcmp(r.signal_field.status, 'ok') || strcmp(r.signal_field.status, 'wlan_ok')), results);
if any(ok_idx)
    rates = arrayfun(@(r) r.signal_field.rate_mbps, results(ok_idx));
    unique_rates = unique(rates(~isnan(rates)));
    fprintf('  Rate histogram:\n');
    for i = 1:numel(unique_rates)
        cnt = sum(rates == unique_rates(i));
        bar_str = repmat('|', 1, min(cnt, 40));
        fprintf('  %2g Mbps : %s (%d)\n', unique_rates(i), bar_str, cnt);
    end
    fprintf('\n');
end

end


function us = burst_us_estimate(r)
us = NaN;
if isfield(r, 'cfo_corrected') && ~isempty(r.cfo_corrected)
    us = numel(r.cfo_corrected) / 20e6 * 1e6;
end
end

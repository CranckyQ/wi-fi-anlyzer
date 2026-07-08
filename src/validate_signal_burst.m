function v = validate_signal_burst(sf, burst_us, cfg)
% VALIDATE_SIGNAL_BURST  Check SIGNAL PSDU length against burst duration.
%
% Rejects impossible decodes (PSDU > 2304 B or more OFDM symbols than fit).

v = struct('ok', true, 'status', sf.status, 'reason', '', ...
    'max_data_symbols', 0, 'symbols_needed', 0);

if ~strcmp(sf.status, 'ok')
    v.ok = false;
    return
end

pre_us = cfg.demod_preamble_us;
sym_us = cfg.demod_sym_dur_us;
max_data_sym = max(0, floor((burst_us - pre_us) / sym_us) - 1);
v.max_data_symbols = max_data_sym;

if sf.psdu_bytes > 2304
    v.ok = false;
    v.status = 'length_exceeds_max';
    v.reason = sprintf('PSDU %d B > 2304 B max', sf.psdu_bytes);
    return
end

n_dbps = signal_n_dbps(sf);
if n_dbps > 0
    n_sym = ceil((16 + 8 * double(sf.psdu_bytes) + 6) / n_dbps);
    v.symbols_needed = n_sym;
    if n_sym > max_data_sym
        v.ok = false;
        v.status = 'length_exceeds_burst';
        v.reason = sprintf('need %d data sym, burst allows %d', n_sym, max_data_sym);
        return
    end
end

if isfield(sf, 'n_data_symbols') && sf.n_data_symbols > max_data_sym
    v.ok = false;
    v.status = 'length_exceeds_burst';
    v.reason = sprintf('SIGNAL claims %d sym, burst allows %d', ...
        sf.n_data_symbols, max_data_sym);
end

end


function n = signal_n_dbps(sf)
n = 0;
if ~isfield(sf, 'rate_mbps') || isnan(sf.rate_mbps)
    return
end
switch sf.rate_mbps
    case 6,  n = 24;
    case 9,  n = 36;
    case 12, n = 48;
    case 18, n = 72;
    case 24, n = 96;
    case 36, n = 144;
    case 48, n = 192;
    case 54, n = 216;
end
end

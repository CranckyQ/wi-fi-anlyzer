function [ok, reason] = signal_payload_plausible(signal_field, burst_us, n_payload_sym, cfg)
% SIGNAL_PAYLOAD_PLAUSIBLE  Can this burst hold the declared PSDU?
%
% ok     — true only when STATUS is ok and time/symbols fit
% reason — short tag for logging

ok = false;
reason = 'not_checked';

if ~strcmp(signal_field.status, 'ok')
    reason = signal_field.status;
    return
end

if signal_field.psdu_bytes <= 0 || signal_field.psdu_bytes > 2304
    reason = 'bad_psdu_length';
    return
end

if signal_field.n_data_symbols <= 0
    reason = 'no_data_symbols';
    return
end

max_sym = max(0, floor((burst_us - cfg.demod_preamble_us) / cfg.demod_sym_dur_us) - 1);
if signal_field.n_data_symbols > max_sym
    reason = sprintf('need_%d_sym_have_%d', signal_field.n_data_symbols, max_sym);
    return
end

if n_payload_sym < 1
    reason = 'no_payload_symbols';
    return
end

if signal_field.n_data_symbols > n_payload_sym
    reason = sprintf('declared_%d_sym_captured_%d', signal_field.n_data_symbols, n_payload_sym);
    return
end

ok = true;
reason = 'ok';

end

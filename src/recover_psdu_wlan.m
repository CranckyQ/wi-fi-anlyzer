function out = recover_psdu_wlan(iq_sync, H_est, signal_field, cfg)
% RECOVER_PSDU_WLAN  Decode PSDU using wlanNonHTDataRecover (WLAN Toolbox).

out = struct('status', 'not_attempted', 'bytes', uint8([]), ...
    'n_bits', 0, 'scram_init', 0, 'hex_preview', '', 'method', 'wlan');

if exist('wlanNonHTDataRecover', 'file') ~= 2
    out.status = 'wlan_unavailable';
    return
end
if ~strcmp(signal_field.status, 'ok')
    out.status = 'signal_not_ok';
    return
end

try
    fs_ofdm = cfg.demod_fs;
    pre_samp = round(cfg.demod_preamble_us * 1e-6 * fs_ofdm);
    sym_samp = round(cfg.demod_sym_dur_us * 1e-6 * fs_ofdm);

    data_start = pre_samp + sym_samp + 1;
    if numel(iq_sync) < data_start + sym_samp
        out.status = 'too_short';
        return
    end

    dataRx = iq_sync(data_start:end);
    v_sig = validate_signal_burst(signal_field, numel(iq_sync) / fs_ofdm * 1e6, cfg);
    if ~v_sig.ok
        out.status = v_sig.status;
        return
    end
    if signal_field.psdu_bytes > 2304
        out.status = 'psdu_length_suspect';
        return
    end
    sc_list = wlanNonHTOFDMInfo('L-LTF').ActiveFrequencyIndices;
    bins = mod(sc_list, cfg.demod_fft_size) + 1;
    chanEst = H_est(bins);

    mcs = rate_to_mcs_index(signal_field.mcs_code);
    if isnan(mcs)
        out.status = 'unknown_mcs';
        return
    end

    cfgW = wlanNonHTConfig('MCS', mcs);
    cfgW.PSDULength = signal_field.psdu_bytes;

    nv = 0.01;
    if isfield(cfg, 'wlan_noise_var') && ~isempty(cfg.wlan_noise_var)
        nv = cfg.wlan_noise_var;
    end

    [bits, ~, ~, scramInit] = wlanNonHTDataRecover(dataRx, chanEst, nv, cfgW, ...
        'EqualizationMethod', 'ZF', 'PilotPhaseTracking', 'PreEQ');

    out.n_bits = numel(bits);
    out.scram_init = scramInit;
    u = bit_byte_utils();
    out.bytes = u.bits_to_bytes(bits);
    out.status = 'ok';
    out.fcs = check_fcs(out.bytes);
    n_show = min(16, numel(out.bytes));
    if n_show > 0
        out.hex_preview = sprintf('%02X ', out.bytes(1:n_show));
    end
    out.mac = struct('status', 'not_parsed', 'summary', '');
    out.ip = struct('status', 'not_parsed', 'summary', '');
    out.ascii = struct('status', 'not_parsed', 'summary', '');
    try
        out.mac = parse_mac_header(out.bytes);
        if strcmp(out.mac.status, 'ok') && ~out.mac.protected && numel(out.bytes) > 24
            out.ip = parse_ip_udp(out.bytes(25:end));
            out.ascii = decode_ascii_payload(out.ip);
        elseif out.mac.protected
            out.ip.status = 'encrypted';
            out.ip.summary = 'Payload encrypted (CCMP/WEP)';
            out.ascii = decode_ascii_payload(out.ip);
        end
    catch ME
        out.mac.status = 'parse_error';
        out.mac.summary = ME.message;
    end

catch ME
    out.status = sprintf('error: %s', ME.message);
end

end


function mcs = rate_to_mcs_index(mcs_code)
map = containers.Map({13, 15, 5, 7, 9, 11, 1, 3}, {0, 1, 2, 3, 4, 5, 6, 7});
if isKey(map, double(mcs_code))
    mcs = map(double(mcs_code));
else
    mcs = NaN;
end
end



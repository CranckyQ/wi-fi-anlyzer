function result = try_wlan_recovery(iq_bb, fs_bb, cfg)
% TRY_WLAN_RECOVERY  Decode burst with WLAN Toolbox when licensed.
%
% Tries wlanFormatDetect + wlanPacketRecover (Non-HT / 802.11a/g).

result = struct('available', false, 'status', 'no_toolbox', ...
    'data', [], 'cfgFormat', [], 'message', '', ...
    'rate_mbps', NaN, 'psdu_bytes', 0, 'modulation', '', 'code_rate', '');

if ~license('test', 'WLAN_Toolbox')
    result.message = 'WLAN Toolbox not licensed';
    return
end

result.available = true;
rx = iq_bb(:);
fs = fs_bb;

if isfield(cfg, 'demod_fs') && fs_bb > cfg.demod_fs * 1.5
    dec = max(1, round(fs_bb / cfg.demod_fs));
    rx = rx(1:dec:end);
    fs = fs_bb / dec;
end

try
    cfgFormat = [];
    if exist('wlanFormatDetect', 'file') == 2
        try
            cfgFormat = wlanFormatDetect(rx, fs);
        catch
            cfgFormat = [];
        end
    end

    if isempty(cfgFormat) && exist('wlanPacketDetect', 'file') == 2
        try
            pktOffset = wlanPacketDetect(rx, fs);
            if ~isempty(pktOffset) && pktOffset > 0
                rx = rx(pktOffset:end);
            end
        catch
        end
    end

    if isempty(cfgFormat)
        [bits, ~, info] = wlanPacketRecover(rx, fs, 'NonHT');
    else
        [bits, ~, info] = wlanPacketRecover(rx, fs, cfgFormat);
        cfgFormat = info.cfgFormat;
    end

    result.status = 'ok';
    result.data = bits;
    result.cfgFormat = cfgFormat;

    if ~isempty(cfgFormat)
        result = fill_result_from_cfg(result, cfgFormat);
    end

catch ME
    result.status = 'error';
    result.message = ME.message;
end

end


function result = fill_result_from_cfg(result, cfgFormat)
% Map wlan config object fields to summary fields (Non-HT / HT where available).

if isprop(cfgFormat, 'MCS')
    mcs = cfgFormat.MCS;
    [result.rate_mbps, result.modulation, result.code_rate] = mcs_to_rate(mcs);
end
if isprop(cfgFormat, 'PSDULength')
    result.psdu_bytes = cfgFormat.PSDULength;
elseif isprop(cfgFormat, 'APEPLength')
    result.psdu_bytes = cfgFormat.APEPLength;
end

end


function [rate, mod, cr] = mcs_to_rate(mcs)
% WLAN Toolbox MCS index for Non-HT (0..7) → rate table 802.11g
rates = [6, 9, 12, 18, 24, 36, 48, 54];
mods = {'BPSK', 'BPSK', 'QPSK', 'QPSK', '16-QAM', '16-QAM', '64-QAM', '64-QAM'};
crs = {'1/2', '3/4', '1/2', '3/4', '1/2', '3/4', '2/3', '3/4'};
idx = double(mcs) + 1;
if idx >= 1 && idx <= 8
    rate = rates(idx);
    mod = mods{idx};
    cr = crs{idx};
else
    rate = NaN;
    mod = 'unknown';
    cr = 'unknown';
end
end

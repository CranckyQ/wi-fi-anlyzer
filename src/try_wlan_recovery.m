function result = try_wlan_recovery(iq_bb, fs_bb, cfg)
% TRY_WLAN_RECOVERY  Optional decode via WLAN Toolbox (if licensed).
%
% Returns struct with .available, .status, .data, .cfgFormat

result = struct('available', false, 'status', 'no_toolbox', ...
    'data', [], 'cfgFormat', [], 'message', '');

if ~license('test', 'WLAN_Toolbox')
    result.message = 'WLAN Toolbox not licensed';
    return
end

if exist('wlanPacketRecover', 'file') ~= 2
    result.message = 'wlanPacketRecover not found';
    return
end

result.available = true;

try
    % Non-HT (802.11a/g) recovery — format auto from preamble
    rx = iq_bb(:);
    fs = fs_bb;
    if isfield(cfg, 'demod_fs') && fs_bb > cfg.demod_fs * 1.5
        dec = max(1, round(fs_bb / cfg.demod_fs));
        rx = rx(1:dec:end);
        fs = fs_bb / dec;
    end

    % wlanPacketRecover expects column vector, sample rate, and format
    [bits, ~, info] = wlanPacketRecover(rx, fs, 'NonHT');
    result.status = 'ok';
    result.data = bits;
    if isfield(info, 'cfgFormat')
        result.cfgFormat = info.cfgFormat;
    end
catch ME
    result.status = 'error';
    result.message = ME.message;
end

end

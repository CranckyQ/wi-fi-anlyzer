% MAKEIT  Run full WiFi analysis on all lab captures (01/02/03).
%
%   makeit           % all captures, config.m settings
%   makeit('02')     % single capture

function makeit(capture_id)
clc;
repo = fileparts(mfilename('fullpath'));
addpath(fullfile(repo, 'src'));

if nargin < 1 || isempty(capture_id)
    ids = {'01', '02', '03'};
else
    ids = {char(string(capture_id))};
end

for k = 1:numel(ids)
    fprintf('\n======== CAPTURE %s ========\n', ids{k});
    cfg = config();
    cfg.capture_id = ids{k};
    cfg.plot_max_packets = 0;
    cfg = apply_capture_cfg(cfg);
    run_analysis(cfg);
end

fprintf('\nDone. See results/ and console Payload Summary.\n');

end

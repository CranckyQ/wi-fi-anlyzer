function quick_check(capture_id, varargin)
% QUICK_CHECK  Wifi_04-style burst + spectrum preview for one capture.
%
%   quick_check('02')
%   quick_check(3, 'num_samples', 20e6)

cfg = config();
if nargin >= 1 && ~isempty(capture_id)
    cfg.capture_id = capture_id;
end

for k = 1:2:numel(varargin)
    cfg.(varargin{k}) = varargin{k + 1};
end

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

cfg = apply_capture_cfg(cfg);
quick_burst_preview(cfg);

end

function run_capture(capture_id, varargin)
% RUN_CAPTURE  Run the full wifianalyzer pipeline on WIFI_CH1_XX.dat.
%
%   run_capture('02')     % uses data/ or Downloads/WIFI_CH1_02.dat
%   run_capture(2)
%   run_capture('02', 'num_samples', 50e6)
%
% For a fast burst/FFT check first (Wifi_04-style):
%   quick_check('02')

if nargin < 1
    capture_id = '';
end

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

cfg = config();
if ~isempty(capture_id)
    cfg.capture_id = capture_id;
end

for k = 1:2:numel(varargin)
    cfg.(varargin{k}) = varargin{k + 1};
end

cfg = apply_capture_cfg(cfg);
run_analysis(cfg);

end

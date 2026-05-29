function cfg = apply_capture_cfg(cfg)
% APPLY_CAPTURE_CFG  Resolve cfg.filename from capture_id and search paths.
%
% Search order:
%   1. cfg.filename if already set and the file exists
%   2. <data_dir>/WIFI_CH1_<id>.dat
%   3. <downloads_dir>/WIFI_CH1_<id>.dat
%
% Set cfg.capture_id to '01', '02', or '03' (or 1/2/3). Leave empty to
% require cfg.filename manually.

if ~isempty(cfg.filename) && isfile(cfg.filename)
    cfg.filename = char(cfg.filename);
    return;
end

id = normalize_capture_id(cfg.capture_id);
if isempty(id)
    error(['apply_capture_cfg: set cfg.capture_id (''01''..''03'') or cfg.filename.\n' ...
           '  Example: run_capture(''02'')  or  cfg.filename in config.m']);
end

name = sprintf('WIFI_CH1_%s.dat', id);
candidates = { ...
    fullfile(cfg.data_dir, name), ...
    fullfile(cfg.downloads_dir, name)};

for k = 1:numel(candidates)
    if isfile(candidates{k})
        cfg.filename = candidates{k};
        cfg.capture_id = id;
        fprintf('Using capture WIFI_CH1_%s: %s\n', id, cfg.filename);
        return;
    end
end

msg = sprintf('apply_capture_cfg: could not find %s. Tried:\n', name);
for k = 1:numel(candidates)
    msg = [msg, sprintf('  %s\n', candidates{k})]; %#ok<AGROW>
end
msg = [msg, 'Run setup_captures.m or set cfg.filename in config.m.'];
error('%s', msg);

end


function id = normalize_capture_id(capture_id)
if isempty(capture_id)
    id = '';
    return;
end
if isnumeric(capture_id)
    n = capture_id;
else
    n = str2double(char(capture_id));
end
if isnan(n) || n < 1 || n > 99
    error('apply_capture_cfg: invalid capture_id "%s". Use 1, 2, 3 or ''01'', ''02'', ''03''.', ...
          char(capture_id));
end
id = sprintf('%02d', round(n));
end

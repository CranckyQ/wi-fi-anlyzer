% SETUP_CAPTURES  Copy WIFI_CH1_01..03.dat from Downloads into data/.
%
% Run once after cloning the repo. Large files stay gitignored in data/.

clear; clc;

repo_root = fileparts(mfilename('fullpath'));
dest_dir = fullfile(repo_root, 'data');
downloads = 'C:\Users\CRANCKY\Downloads';

if ~isfolder(dest_dir)
    mkdir(dest_dir);
end

ids = {'01', '02', '03', '04'};
fprintf('Copying captures to %s\n\n', dest_dir);

for k = 1:numel(ids)
    name = sprintf('WIFI_CH1_%s.dat', ids{k});
    src = fullfile(downloads, name);
    dst = fullfile(dest_dir, name);

    if ~isfile(src)
        fprintf('  SKIP %s — not in Downloads\n', name);
        continue;
    end

    if isfile(dst)
        fprintf('  OK   %s — already in data/\n', name);
        continue;
    end

    fprintf('  COPY %s ...\n', name);
    copyfile(src, dst);
end

fprintf('\nDone. Next steps:\n');
fprintf('  quick_check(''02'')     %% fast burst + 47 MHz check\n');
fprintf('  run_capture(''02'')      %% full OFDM / SIGNAL pipeline\n');
fprintf('  run_open_lab()          %% capture 04 — open WiFi + ASCII check\n');

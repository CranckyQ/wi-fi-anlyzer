% RUN_DSSS_VERIFY  Schnelltest: beide Professor-Aufnahmen dekodieren.
%
% In MATLAB (GUI) aus dem Repo-Root ausführen:
%   run_dsss_verify
%
% Erfolg: Ausgabe enthält „Projektziel erreicht“ und Texte wie TTTT… / PPPP…

repo = fileparts(mfilename('fullpath'));
cd(repo);
addpath(fullfile(repo, 'src'));

files = {'13073718.dat', '13086500.dat'};
all_ok = true;

for i = 1:numel(files)
    fn = files{i};
    fprintf('\n########## %s ##########\n', fn);
    try
        r = run_dsss_lab(fn, 'plot_constellation', true);
        n = numel(r);
        fprintf('--> %s: %d Frame(s) mit FCS OK\n', fn, n);
        if n < 1
            all_ok = false;
        end
    catch e
        all_ok = false;
        fprintf(2, '--> FEHLER bei %s:\n%s\n', fn, getReport(e, 'basic'));
    end
end

fprintf('\n========================================\n');
if all_ok
    fprintf('  VERIFY OK — DSSS-Kette funktionsfaehig\n');
else
    fprintf('  VERIFY FAIL — siehe Ausgabe oben\n');
end
fprintf('========================================\n');

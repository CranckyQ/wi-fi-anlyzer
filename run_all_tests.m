function summary = run_all_tests()
% RUN_ALL_TESTS  Führt alle Projekt-Tests nacheinander aus (Batch-fähig).
%
%   run_all_tests()
%
% Reihenfolge:
%   1  ASCII-Loopback (QPSK)
%   2  SNR-Sweep BPSK (MCS0)
%   3  SNR-Sweep 64-QAM (MCS6)
%   4  evaluate_project('02')
%   5  main (volle Pipeline + Plots)
%   6  step1 / step2 / step3 (PDF-Schritte)
%   7  run_demo('02', true)
%   8  run_open_lab (optional, wenn WIFI_CH1_04.dat vorhanden)

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

summary = struct('name', {}, 'ok', {}, 'detail', {});
t_all = tic;

fprintf('\n');
fprintf('##############################################################\n');
fprintf('#  WiFi Analyzer — ALLE TESTS                               #\n');
fprintf('##############################################################\n\n');

% ── 1–3: Loopback ─────────────────────────────────────────────────────────
summary(end+1) = run_one('1 Loopback QPSK @ 25 dB', @() ...
    selftest_ascii_loopback('Hallo Prof', 25, 'MCS', 2));

summary(end+1) = run_one('2 SNR-Sweep BPSK (MCS0)', @() ...
    selftest_ascii_loopback('', 'sweep', 'MCS', 0));

summary(end+1) = run_one('3 SNR-Sweep 64-QAM (MCS6)', @() ...
    selftest_ascii_loopback('', 'sweep', 'MCS', 6));

% ── 4–5: Gesamtcheck + Pipeline ───────────────────────────────────────────
summary(end+1) = run_one('4 evaluate_project(''02'')', @() ...
    evaluate_score_ok(evaluate_project('02')));

summary(end+1) = run_one('5 main (volle Pipeline)', @() ...
    main_ok());

% ── 6: PDF-Schritte ───────────────────────────────────────────────────────
summary(end+1) = run_one('6a step1_identify_packets(''02'')', @() ...
    step1_ok(step1_identify_packets('02')));

summary(end+1) = run_one('6b step2_export_packets(''02'')', @() ...
    step2_ok(step2_export_packets('02')));

summary(end+1) = run_one('6c step3_demod_packet(''02'', 4)', @() ...
    step3_ok(step3_demod_packet('02', 4)));

% ── 7: Demo ───────────────────────────────────────────────────────────────
summary(end+1) = run_one('7 run_demo(''02'', true)', @() ...
    demo_ok());

% ── 8: Open lab (optional) ────────────────────────────────────────────────
if open_lab_file_exists(config())
    summary(end+1) = run_one('8 run_open_lab', @() run_open_lab());
else
    fprintf('\n--- Test 8 run_open_lab: ÜBERSPRUNGEN (WIFI_CH1_04.dat fehlt) ---\n');
    summary(end+1) = struct('name', '8 run_open_lab', 'ok', NaN, ...
        'detail', 'skipped — no capture 04');
end

% ── Abschluss ─────────────────────────────────────────────────────────────
elapsed = toc(t_all);
n_ok = sum([summary.ok] == true);
n_fail = sum([summary.ok] == false);
n_skip = sum(isnan([summary.ok]));

fprintf('\n');
fprintf('##############################################################\n');
fprintf('#  TEST-ZUSAMMENFASSUNG  (%.1f min)                          \n', elapsed/60);
fprintf('##############################################################\n');
fprintf('  %-42s  %s\n', 'Test', 'Status');
fprintf('  %s\n', repmat('-', 1, 56));
for k = 1:numel(summary)
    if isnan(summary(k).ok)
        st = 'SKIP';
    elseif summary(k).ok
        st = 'OK';
    else
        st = 'FAIL';
    end
    fprintf('  %-42s  %s  %s\n', summary(k).name, st, summary(k).detail);
end
fprintf('  %s\n', repmat('-', 1, 56));
fprintf('  OK: %d   FAIL: %d   SKIP: %d\n', n_ok, n_fail, n_skip);
fprintf('##############################################################\n\n');

end


function s = run_one(label, fn)
fprintf('\n');
fprintf('==============================================================\n');
fprintf('  TEST: %s\n', label);
fprintf('==============================================================\n');
t = tic;
ok = false;
detail = '';
try
    ok = logical(fn());
    if ok
        detail = 'passed';
    else
        detail = 'returned false';
    end
catch ME
    detail = ME.message;
end
fprintf('  → %s (%.1f s)\n', detail, toc(t));
s = struct('name', label, 'ok', ok, 'detail', detail);
end


function ok = evaluate_score_ok(r)
ok = isfield(r, 'score') && r.score >= 90;
end


function ok = main_ok()
main;
ok = isfile(fullfile('results', 'overview.png'));
end


function ok = step1_ok(info)
ok = isstruct(info) && isfield(info, 'start_sample') ...
    && numel(info.start_sample) >= 6;
end


function ok = step2_ok(manifest)
ok = isstruct(manifest) && isfield(manifest, 'files') ...
    && numel(manifest.files) >= 6;
end


function ok = step3_ok(result)
ok = isstruct(result) && isfield(result, 'signal_field') ...
    && strcmp(result.signal_field.status, 'ok');
end


function ok = demo_ok()
run_demo('02', true);
ok = true;
end


function tf = open_lab_file_exists(cfg)
tf = false;
try
    oc = cfg;
    oc.capture_id = cfg.open_lab_capture_id;
    oc = apply_capture_cfg(oc);
    tf = isfile(oc.filename);
catch
end
end

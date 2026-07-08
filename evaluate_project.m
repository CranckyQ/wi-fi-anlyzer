function report = evaluate_project(capture_id)
% EVALUATE_PROJECT  Automatischer Selbstcheck der Projektarbeit.
%
%   evaluate_project           % Capture 02
%   evaluate_project('03')
%
% Prüft die PDF-Checkliste (Schritte 1-8) automatisch und gibt einen
% Bewertungsreport mit Punktzahl aus. Führt echte Läufe aus, wo möglich.

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

if nargin < 1 || isempty(capture_id)
    capture_id = '02';
end

banner('Projekt-Selbstcheck — WiFi Analyzer');

checks = {};   % {name, weight, status(0..1), detail}

% ── 1. Toolboxen / Kernfunktionen vorhanden ───────────────────────────────
needed = {'vitdec', 'wlanNonHTDataRecover', 'wlanWaveformGenerator', 'firpm'};
have = cellfun(@(f) exist(f, 'file') > 0, needed);
checks(end+1, :) = {'1 Toolboxen/Funktionen', 5, mean(have), ...
    sprintf('%d/%d verfügbar', sum(have), numel(have))};

% ── 2. Pipeline-Quelldateien vorhanden ────────────────────────────────────
srcs = {'src/load_raw_data.m', 'src/detect_center_frequency.m', ...
    'src/shift_to_baseband.m', 'src/segment_packets.m', ...
    'src/demodulate_packets.m', 'src/parse_signal_field.m', ...
    'src/recover_psdu_wlan.m', 'src/parse_mac_header.m', ...
    'src/parse_ip_udp.m', 'src/decode_ascii_payload.m', ...
    'src/check_fcs.m', 'src/bit_byte_utils.m', 'src/crc32_ieee.m'};
have_src = cellfun(@(f) isfile(fullfile(repo_root, f)), srcs);
checks(end+1, :) = {'  Pipeline-Module', 5, mean(have_src), ...
    sprintf('%d/%d Dateien', sum(have_src), numel(have_src))};

% ── 3-5. Live-Lauf der Pipeline auf realer Aufnahme ───────────────────────
n_bursts = 0; n_signal_ok = 0; n_psdu_ok = 0; ran = false;
try
    cfg = config();
    cfg.capture_id = capture_id;
    cfg.verbose = false;
    cfg = apply_capture_cfg(cfg);
    [dv, ~, fs] = load_raw_data(cfg);
    fc = detect_center_frequency(dv, fs, cfg);   % single output → fast path when IF forced
    [iq, fsb] = shift_to_baseband(dv, fs, fc, cfg);
    [pk, ~] = segment_packets(iq, fsb, cfg);
    n_bursts = numel(pk);
    res = demodulate_packets(pk, fsb, cfg);
    n_signal_ok = sum(arrayfun(@(r) strcmp(r.signal_field.status, 'ok'), res));
    n_psdu_ok = sum(arrayfun(@(r) isfield(r,'psdu') && strcmp(r.psdu.status,'ok'), res));
    ran = true;
catch ME
    fprintf('  [!] Pipeline-Lauf fehlgeschlagen: %s\n', ME.message);
end

checks(end+1, :) = {'3 Pakete erkannt (>=6)', 10, ...
    tern(n_bursts >= 6, 1, n_bursts/6), sprintf('%d Bursts', n_bursts)};
checks(end+1, :) = {'6 SIGNAL/Konstellation', 15, ...
    tern(n_signal_ok >= 1, min(1, n_signal_ok/3), 0), ...
    sprintf('%d SIGNAL OK', n_signal_ok)};
checks(end+1, :) = {'  PSDU dekodiert', 10, ...
    tern(n_psdu_ok >= 1, min(1, n_psdu_ok/3), 0), ...
    sprintf('%d PSDU OK', n_psdu_ok)};

% ── 4. Paket-Export (.mat) vorhanden ──────────────────────────────────────
pkt_dir = fullfile(fileparts(config_filename(repo_root, capture_id)), 'packets');
mats = dir(fullfile(pkt_dir, sprintf('WIFI_CH1_%s_pkt*.mat', capture_id)));
checks(end+1, :) = {'4 .mat-Export', 10, tern(numel(mats) >= 6, 1, numel(mats)/6), ...
    sprintf('%d Dateien', numel(mats))};

% ── 7-8. ASCII-Loopback (End-to-End-Nachweis) ─────────────────────────────
ascii_ok = false;
try
    ascii_ok = run_silent_loopback('Hello from ESP32 - Packet 1', 30, repo_root);
catch ME
    fprintf('  [!] Loopback fehlgeschlagen: %s\n', ME.message);
end
checks(end+1, :) = {'7+8 ASCII-Loopback', 30, tern(ascii_ok, 1, 0), ...
    tern(ascii_ok, 'Text exakt zurück', 'FEHLGESCHLAGEN')};

% ── 9. Demo/Doku-Artefakte vorhanden ──────────────────────────────────────
arts = {'run_demo.m', 'docs/ergebnisse.md', 'results/step1_packets_02.png', ...
    'results/loopback_constellation_30dB.png', 'results/loopback_snr_sweep.png'};
have_art = cellfun(@(f) isfile(fullfile(repo_root, f)), arts);
checks(end+1, :) = {'9 Demo/Doku', 5, mean(have_art), ...
    sprintf('%d/%d Artefakte', sum(have_art), numel(have_art))};

% ── Report ─────────────────────────────────────────────────────────────────
fprintf('\n  %-26s  %-7s  %-8s  %s\n', 'Kriterium', 'Gewicht', 'Erfüllt', 'Detail');
fprintf('  %s\n', repmat('-', 1, 72));
total = 0; earned = 0;
for i = 1:size(checks, 1)
    name = checks{i,1}; w = checks{i,2}; s = checks{i,3}; d = checks{i,4};
    total = total + w;
    earned = earned + w * s;
    mark = mark_symbol(s);
    fprintf('  %-26s  %5d %%  %-4s %3.0f%%  %s\n', name, w, mark, s*100, d);
end
score = 100 * earned / total;

fprintf('  %s\n', repmat('-', 1, 72));
fprintf('  GESAMT: %.0f / 100 Punkte\n', score);
fprintf('  Note (Richtwert): %s\n', grade(score));
fprintf('\n');

% Offene Punkte für Bestnote
fprintf('  Für Bestnote noch offen:\n');
if ~ascii_ok
    fprintf('   - ASCII-Loopback reparieren\n');
end
open_capture = isfile(config_filename(repo_root, '04'));
if ~open_capture
    fprintf('   - Offene Aufnahme WIFI_CH1_04.dat (echter ESP-Text)\n');
end
fprintf('   - Wireshark-Vergleich bei offener Aufnahme\n');
fprintf('   - Gehaltene Live-Demo (run_demo)\n');

banner('Selbstcheck abgeschlossen');

report = struct('score', score, 'grade', grade(score), ...
    'n_bursts', n_bursts, 'n_signal_ok', n_signal_ok, ...
    'n_psdu_ok', n_psdu_ok, 'ascii_ok', ascii_ok, 'ran', ran);

end


% ── Helpers ────────────────────────────────────────────────────────────────
function ok = run_silent_loopback(text, snr_db, repo_root)
addpath(fullfile(repo_root, 'src'));
u = bit_byte_utils();
[psdu, meta] = build_test_psdu(text);
cfgW = wlanNonHTConfig('MCS', 6, 'PSDULength', meta.psdu_len);
wave = wlanWaveformGenerator(u.bytes_to_bits(psdu), cfgW, 'IdleTime', 0);
rx = awgn(wave(:), snr_db, 'measured');
nvar = 10^(-snr_db/10);
ind = wlanFieldIndices(cfgW);
cE = wlanLLTFChannelEstimate(wlanLLTFDemodulate(rx(ind.LLTF(1):ind.LLTF(2),:), cfgW), cfgW);
b = wlanNonHTDataRecover(rx(ind.NonHTData(1):ind.NonHTData(2),:), cE, nvar, cfgW, ...
    'EqualizationMethod', 'ZF');
by = u.bits_to_bytes(b);
ok = false;
mac = parse_mac_header(by);
if strcmp(mac.status,'ok') && ~mac.protected && numel(by) > 24
    asc = decode_ascii_payload(parse_ip_udp(by(25:end)));
    fcs = check_fcs(by);
    ok = strcmp(asc.status,'ok') && contains(asc.text, text) && fcs.ok;
end
end

function f = config_filename(repo_root, id)
cfg = config();
name = sprintf('WIFI_CH1_%s.dat', id);
f = fullfile(cfg.data_dir, name);
if ~isfile(f)
    f = fullfile(cfg.downloads_dir, name);
end
end

function y = tern(cond, a, b)
if cond, y = a; else, y = b; end
end

function m = mark_symbol(s)
if s >= 0.99, m = 'OK'; elseif s >= 0.5, m = '~'; else, m = 'X'; end
end

function g = grade(score)
if score >= 90, g = 'sehr gut (1)';
elseif score >= 75, g = 'gut (2)';
elseif score >= 60, g = 'befriedigend (3)';
elseif score >= 45, g = 'ausreichend (4)';
else, g = 'nicht ausreichend';
end
end

function banner(txt)
line = repmat('=', 1, 60);
fprintf('\n%s\n  %s\n%s\n', line, txt, line);
end

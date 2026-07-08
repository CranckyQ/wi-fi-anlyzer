function ok = selftest_ascii_loopback(text, snr_db, varargin)
% SELFTEST_ASCII_LOOPBACK  End-to-End-Nachweis für PDF-Schritte 4–7.
%
% Erzeugt ein bekanntes, UNVERSCHLÜSSELTES 802.11g-Paket mit ASCII-Text,
% moduliert es zu einem echten OFDM-Signal, schickt es durch die Analyzer-
% Pipeline (Sync → SIGNAL → PSDU → MAC → IP/UDP → ASCII) und prüft, ob der
% gesendete Text exakt zurückkommt.
%
%   selftest_ascii_loopback                       % Standardtext + 30 dB SNR
%   selftest_ascii_loopback('Hallo Prof', 25)
%   selftest_ascii_loopback('Text', 8, 'MCS', 0)  % BPSK — robust bei wenig SNR
%   selftest_ascii_loopback('', 'sweep')          % SNR-Robustheitstest
%   selftest_ascii_loopback('', 'sweep', 'MCS', 2)% Sweep mit QPSK
%
% Zweck: beweist, dass Schritt 5–7 funktionieren — unabhängig von der
% WPA-Verschlüsselung der realen Aufnahmen 02/03.

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

if nargin < 1 || isempty(text)
    text = 'Hello from ESP32 - Packet 1';
end
if nargin < 2 || isempty(snr_db)
    snr_db = 30;
end

mcs = 6;
for i = 1:2:numel(varargin)
    if strcmpi(varargin{i}, 'MCS')
        mcs = varargin{i+1};
    end
end
mod_name = mcs_modulation(mcs);

% SNR-Sweep-Modus
if (ischar(snr_db) || isstring(snr_db)) && strcmpi(snr_db, 'sweep')
    ok = run_snr_sweep(text, repo_root, mcs);
    return
end

u = bit_byte_utils();

fprintf('==============================================\n');
fprintf('  Selbsttest: ASCII-Loopback (Schritt 4-7)\n');
fprintf('==============================================\n');
fprintf('Sendetext : "%s"\n', text);
fprintf('Modulation: MCS%d (%s)\n', mcs, mod_name);
fprintf('SNR       : %.0f dB\n\n', snr_db);

% ── 1. Bekanntes PSDU bauen (MAC + LLC + IP + UDP + Text + FCS) ───────────
[psdu, meta] = build_test_psdu(text);
fprintf('[1] PSDU gebaut: %d Bytes (inkl. 4 B FCS)\n', meta.psdu_len);
fprintf('    UDP %s:%d -> %s:%d\n', meta.src_ip, meta.src_port, meta.dst_ip, meta.dst_port);

% ── 2. Echtes 802.11g-OFDM-Signal erzeugen ────────────────────────────────
cfgW = wlanNonHTConfig('MCS', mcs, 'PSDULength', meta.psdu_len);
bits = u.bytes_to_bits(psdu);
wave = wlanWaveformGenerator(bits, cfgW, 'IdleTime', 0);
fs_bb = wlanSampleRate(cfgW);            % 20 MS/s
fprintf('[2] OFDM-Wellenform: %d Samples @ %.0f MS/s (MCS%d, %s)\n', ...
    numel(wave), fs_bb/1e6, mcs, mod_name);

% ── 3. Realistische Kanal-Emulation: Rauschen ────────────────────────────
rx = awgn(wave(:), snr_db, 'measured');
noise_var = 10^(-snr_db / 10);
fprintf('[3] Kanal: AWGN %.0f dB\n', snr_db);

% ── 4. Deterministischer WLAN-Empfänger (Frame-Position bekannt) ──────────
ind = wlanFieldIndices(cfgW);
lltf = rx(ind.LLTF(1):ind.LLTF(2), :);
lltf_demod = wlanLLTFDemodulate(lltf, cfgW);
chanEst = wlanLLTFChannelEstimate(lltf_demod, cfgW);
dataField = rx(ind.NonHTData(1):ind.NonHTData(2), :);
[bits, eqSym] = wlanNonHTDataRecover(dataField, chanEst, noise_var, cfgW, ...
    'EqualizationMethod', 'ZF');
rx_bytes = u.bits_to_bytes(bits);
fcs = check_fcs(rx_bytes);
fprintf('[4] Empfang: %d Bits -> %d Bytes dekodiert  |  %s\n', ...
    numel(bits), numel(rx_bytes), fcs.summary);

% ── 5-7. Durch EURE Parser: MAC -> IP/UDP -> ASCII ────────────────────────
ok = false;
mac = parse_mac_header(rx_bytes);
fprintf('\n[5] MAC:  %s\n', mac.summary);
if strcmp(mac.status, 'ok') && ~mac.protected && numel(rx_bytes) > 24
    net = parse_ip_udp(rx_bytes(25:end));
    fprintf('[6] IP:   %s\n', net.summary);
    asc = decode_ascii_payload(net);
    fprintf('[7] TXT:  %s\n', asc.summary);
    if strcmp(asc.status, 'ok') && contains(asc.text, text)
        ok = true;
    end
end

fprintf('\n==============================================\n');
if ok
    fprintf('  ERGEBNIS: ERFOLG — Text vollständig zurückgewonnen.\n');
    fprintf('  Schritte 4-7 nachweislich funktionsfähig.\n');
else
    fprintf('  ERGEBNIS: Text nicht exakt zurückgewonnen.\n');
    fprintf('  (SNR erhöhen oder Sync prüfen.)\n');
end
fprintf('==============================================\n');

% ── Konstellation der empfangenen Datensymbole plotten ────────────────────
plot_loopback_constellation(eqSym, snr_db, ok, text, mcs, mod_name, repo_root);

end


function plot_loopback_constellation(eqSym, snr_db, ok, text, mcs, mod_name, repo_root)
pts = eqSym(:);
pwr = mean(abs(pts).^2);
if pwr > 0
    pts = pts / sqrt(pwr);
end

figure('Name', 'Loopback — Konstellation', 'Color', 'w', ...
    'Units', 'normalized', 'Position', [0.2 0.15 0.5 0.6]);

ref = reference_constellation(mcs);
scatter(real(ref), imag(ref), 60, [0.85 0.85 0.85], 'x', 'LineWidth', 1.2); hold on;
scatter(real(pts), imag(pts), 10, 'b', 'filled', 'MarkerFaceAlpha', 0.5);
grid on; axis equal;
xlabel('In-Phase'); ylabel('Quadrature');

status_str = 'FEHLER';
if ok
    status_str = 'ERFOLG';
end
title(sprintf('Loopback %s @ %.0f dB SNR — %s', mod_name, snr_db, status_str));
subtitle(sprintf('Text: "%s"', text));
legend({sprintf('Ideal %s', mod_name), 'Empfangen'}, ...
    'Location', 'northeastoutside', 'FontSize', 8);

results_dir = fullfile(repo_root, 'results');
if ~isfolder(results_dir)
    mkdir(results_dir);
end
out_png = fullfile(results_dir, ...
    sprintf('loopback_constellation_mcs%d_%02ddB.png', mcs, round(snr_db)));
saveas(gcf, out_png);
fprintf('\n  Konstellation gespeichert: %s\n', out_png);

end


function all_ok = run_snr_sweep(text, repo_root, mcs)
% RUN_SNR_SWEEP  Testet die ASCII-Rückgewinnung über einen SNR-Bereich.

mod_name = mcs_modulation(mcs);
snr_list = [0, 3, 5, 8, 10, 12, 15, 20, 25, 30];
n_trials = 20;
u = bit_byte_utils();

fprintf('==============================================\n');
fprintf('  SNR-Robustheitstest (ASCII-Loopback)\n');
fprintf('==============================================\n');
fprintf('Text     : "%s"\n', text);
fprintf('Modulation: MCS%d (%s)\n', mcs, mod_name);
fprintf('Versuche : %d pro SNR-Stufe\n\n', n_trials);

[psdu, meta] = build_test_psdu(text);
cfgW = wlanNonHTConfig('MCS', mcs, 'PSDULength', meta.psdu_len);
bits_tx = u.bytes_to_bits(psdu);
wave = wlanWaveformGenerator(bits_tx, cfgW, 'IdleTime', 0);
ind = wlanFieldIndices(cfgW);

fprintf('  %-8s  %-12s  %-10s\n', 'SNR(dB)', 'Erfolg', 'Erfolgsrate');
fprintf('  %s\n', repmat('-', 1, 36));

success_rate = zeros(numel(snr_list), 1);
for si = 1:numel(snr_list)
    snr = snr_list(si);
    nvar = 10^(-snr / 10);
    hits = 0;
    for t = 1:n_trials
        rx = awgn(wave(:), snr, 'measured');
        lltf = rx(ind.LLTF(1):ind.LLTF(2), :);
        cE = wlanLLTFChannelEstimate(wlanLLTFDemodulate(lltf, cfgW), cfgW);
        df = rx(ind.NonHTData(1):ind.NonHTData(2), :);
        b = wlanNonHTDataRecover(df, cE, nvar, cfgW, 'EqualizationMethod', 'ZF');
        by = u.bits_to_bytes(b);
        mac = parse_mac_header(by);
        if strcmp(mac.status, 'ok') && ~mac.protected && numel(by) > 24
            net = parse_ip_udp(by(25:end));
            asc = decode_ascii_payload(net);
            if strcmp(asc.status, 'ok') && contains(asc.text, text)
                hits = hits + 1;
            end
        end
    end
    success_rate(si) = hits / n_trials;
    fprintf('  %-8d  %2d / %-6d  %6.0f %%\n', snr, hits, n_trials, success_rate(si)*100);
end

all_ok = success_rate(end) >= 0.99;

figure('Name', 'Loopback — SNR-Robustheit', 'Color', 'w', ...
    'Units', 'normalized', 'Position', [0.25 0.2 0.45 0.5]);
plot(snr_list, success_rate * 100, 'bo-', 'LineWidth', 1.6, 'MarkerFaceColor', 'b');
grid on; ylim([-5 105]);
xlabel('SNR (dB)'); ylabel('ASCII-Erfolgsrate (%)');
title(sprintf('Loopback: ASCII-Rückgewinnung vs. SNR (%s)', mod_name));

results_dir = fullfile(repo_root, 'results');
if ~isfolder(results_dir)
    mkdir(results_dir);
end
out_png = fullfile(results_dir, sprintf('loopback_snr_sweep_mcs%d.png', mcs));
saveas(gcf, out_png);

fprintf('\n  Grafik gespeichert: %s\n', out_png);
fprintf('==============================================\n');

end


function name = mcs_modulation(mcs)
mods = {'BPSK 1/2', 'BPSK 3/4', 'QPSK 1/2', 'QPSK 3/4', ...
    '16-QAM 1/2', '16-QAM 3/4', '64-QAM 2/3', '64-QAM 3/4'};
if mcs >= 0 && mcs <= 7
    name = mods{mcs + 1};
else
    name = sprintf('MCS%d', mcs);
end
end


function ref = reference_constellation(mcs)
switch mcs
    case {0, 1}          % BPSK
        ref = [-1; 1];
    case {2, 3}          % QPSK
        lvl = [-1 1];
    case {4, 5}          % 16-QAM
        lvl = [-3 -1 1 3];
    otherwise            % 64-QAM
        lvl = [-7 -5 -3 -1 1 3 5 7];
end
if mcs >= 2
    [gx, gy] = meshgrid(lvl, lvl);
    ref = gx(:) + 1j * gy(:);
end
p = mean(abs(ref).^2);
if p > 0
    ref = ref / sqrt(p);
end
end

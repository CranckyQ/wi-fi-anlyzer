function run_demo(capture_id, auto)
% RUN_DEMO  Geführte Live-Demo der kompletten WiFi-Analyzer-Pipeline.
%
%   run_demo               % Capture 02, mit Pausen (Enter zum Weiter)
%   run_demo('02')
%   run_demo('02', true)   % ohne Pausen (automatisch durchlaufen)
%
% Spielt die PDF-Schritte 1-7 nacheinander ab:
%   Teil 1  Zeitbereich + 6 Pakete            (step1 + step2)
%   Teil 2  Ein Paket demodulieren            (step3, Konstellation)
%   Teil 3  Volle Pipeline + SIGNAL-Tabelle   (run_capture)
%   Teil 4  ASCII-Nachweis (Loopback + SNR)   (selftest_ascii_loopback)

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

if nargin < 1 || isempty(capture_id)
    capture_id = '02';
end
if nargin < 2 || isempty(auto)
    auto = false;
end

banner('WiFi Analyzer — Live-Demo (802.11 b/g/n)');
fprintf('Capture: %s\n', capture_id);
fprintf('Ablauf:  1) Pakete finden  2) Demodulation  3) SIGNAL/PSDU  4) ASCII-Nachweis\n');
pause_step(auto);

% ── Teil 1: Zeitbereich + Paket-Export ────────────────────────────────────
banner('Teil 1 — Schritt 1+2: Pakete im Zeitbereich');
fprintf('Wir plotten die Huellkurve der Rohdaten und erkennen die 6 Bursts.\n');
fprintf('Kurze Bursts (~150 us) = Steuerframes (ACK), lange = Datenframes.\n\n');
step1_identify_packets(capture_id);
pause_step(auto);

fprintf('\nJetzt schneiden wir jedes Paket aus und speichern es als eigene .mat-Datei.\n\n');
step2_export_packets(capture_id);
pause_step(auto);

% ── Teil 2: Einzelpaket demodulieren ──────────────────────────────────────
banner('Teil 2 — Schritt 3+4: Ein Paket demodulieren');
fprintf('Wir greifen ein einzelnes langes Datenpaket (Paket 4) heraus.\n');
fprintf('Ziel: sinnvolle Konstellation mit klaren Punktehaeufungen (kein Kreis).\n\n');
step3_demod_packet(capture_id, 4);
pause_step(auto);

% ── Teil 3: Volle Pipeline + Tabellen ─────────────────────────────────────
banner('Teil 3 — Schritt 5: Volle Pipeline + SIGNAL/PSDU-Tabelle');
fprintf('Komplette Analyse aller Pakete: Rate, Modulation, PSDU-Laenge, MAC.\n');
fprintf('Hinweis: Payload ist WPA/CCMP-verschluesselt -> kein Klartext (erwartbar).\n\n');
run_capture(capture_id);
pause_step(auto);

% ── Teil 4: ASCII-Nachweis (Loopback) ─────────────────────────────────────
banner('Teil 4 — Schritt 6+7: ASCII-Nachweis (Loopback)');
fprintf('Bekanntes Paket "Hello from ESP32" -> echtes OFDM-Signal -> Rauschen\n');
fprintf('-> dieselbe Empfangskette -> Text zurueckgewinnen.\n');
fprintf('Beweist Schritt 5-7 unabhaengig von der WPA-Verschluesselung.\n\n');
selftest_ascii_loopback('Hello from ESP32 - Packet 1', 30);
pause_step(auto);

fprintf('\nRobustheit ueber SNR (64-QAM, 54 Mbps):\n\n');
selftest_ascii_loopback('', 'sweep');

% ── Abschluss ──────────────────────────────────────────────────────────────
banner('Demo abgeschlossen');
fprintf('Zusammenfassung:\n');
fprintf('  - 6 Pakete erkannt, einzeln gespeichert\n');
fprintf('  - OFDM demoduliert, 64-QAM-Konstellation, SIGNAL-Feld dekodiert\n');
fprintf('  - PSDU/MAC geparst; Payload bei 02/03 verschluesselt (WPA/CCMP)\n');
fprintf('  - ASCII-Kette per Loopback verifiziert: Text fehlerfrei zurueck\n');
fprintf('  - Offen: unverschluesselte Aufnahme (run_open_lab) fuer echten ESP-Text\n');
fprintf('\nGrafiken in: %s\n', fullfile(repo_root, 'results'));

end


function banner(txt)
line = repmat('=', 1, 60);
fprintf('\n%s\n  %s\n%s\n', line, txt, line);
end


function pause_step(auto)
if auto
    return
end
fprintf('\n[Enter] fuer den naechsten Schritt ...');
try
    pause;
catch
    % kein interaktives Terminal (z. B. -batch) -> einfach weiter
end
fprintf('\n');
end

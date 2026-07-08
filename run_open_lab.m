function ok = run_open_lab(varargin)
% RUN_OPEN_LAB  Volle Pipeline für offene Lab-Aufnahme (WIFI_CH1_04.dat).
%
%   run_open_lab()
%   run_open_lab('num_samples', 50e6)
%
% Voraussetzung: ESP32 sendet UDP-Klartext ohne WPA → WIFI_CH1_04.dat in data/

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

cfg = config();
cfg.capture_id = cfg.open_lab_capture_id;

for k = 1:2:numel(varargin)
    cfg.(varargin{k}) = varargin{k + 1};
end

cfg = apply_capture_cfg(cfg);

fprintf('\n*** Open-WiFi Lab — Capture %s ***\n', cfg.capture_id);
fprintf('Erwarteter Text (Substring): "%s"\n\n', cfg.open_lab_expected_text);

results = run_analysis(cfg);
ok = check_open_lab_ascii(cfg, results);

if ok
    fprintf('\n*** Projektziel erreicht: lesbarer ASCII-Text gefunden. ***\n');
else
    fprintf('\n*** Hinweis: Kein Klartext gefunden.\n');
    fprintf('    → Aufnahme mit OFFENEM WLAN (kein WPA): docs/esp32_open_udp.ino\n');
    fprintf('    → Datei: data/WIFI_CH1_%s.dat\n\n', cfg.capture_id);
end

end


function ok = check_open_lab_ascii(cfg, results)
ok = false;
needle = cfg.open_lab_expected_text;

for k = 1:numel(results)
    if ~isfield(results(k), 'psdu') || ~strcmp(results(k).psdu.status, 'ok')
        continue
    end
    if ~isfield(results(k).psdu, 'ascii')
        continue
    end
    asc = results(k).psdu.ascii;
    if strcmp(asc.status, 'ok') && contains(asc.text, needle)
        fprintf('  Paket %d: Treffer — %s\n', k, asc.summary);
        ok = true;
    elseif strcmp(asc.status, 'ok')
        fprintf('  Paket %d: ASCII OK, anderer Text — %s\n', k, asc.summary);
    elseif strcmp(asc.status, 'encrypted')
        fprintf('  Paket %d: verschlüsselt (WPA/CCMP)\n', k);
    end
end

end

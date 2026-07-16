function cfg = config_dsss(filename)
% CONFIG_DSSS  Konfiguration für die 802.11b-DSSS-Aufnahmen (Werner, Juli 2026).
%
%   cfg = config_dsss()                  % nutzt cfg.filename aus data/
%   cfg = config_dsss('13073718.dat')    % expliziter Dateiname
%
% WARUM EINE EIGENE CONFIG?
% -------------------------
% Die Aufnahmen 13073718/13086500 unterscheiden sich in ZWEI Punkten
% grundlegend von WIFI_CH1_01..03 — beide wurden aus den Daten gemessen,
% nicht angenommen:
%
%   1) fs = 500 MS/s  (nicht 1 GS/s)
%      Nachweis: Die Chiprate misst sich zu 22,0 MHz, wenn man fs = 1 GS/s
%      annimmt (Korrelationskontrast 5,4 gegenüber 1,1 für alle anderen
%      Kandidaten). 802.11b ist per Definition 11 Mchip/s -> Faktor 2.
%      Bestätigt durch: Spektrum-Nullstellen ±11,5 MHz, ACK-Dauer 106,2 µs
%      (= Short Preamble 96 µs + 14 B @ 11 Mbps), Datenframe 864 µs
%      (= Long Preamble 192 µs + 84 B @ 1 Mbps).
%
%   2) fc = 75,05 MHz  (nicht 47,783 MHz)
%      Gemessen durch Quadrieren des Bursts -> Ton bei 2*fc = 150,096 MHz.
%
% Und der wichtigste Unterschied: Die Modulation ist 802.11b DSSS, NICHT
% OFDM. Der ESP32-Quelltext setzt WIFI_PROTOCOL_11B. Verifiziert durch
% OFDM-STF-Autokorrelation = 0,10 (bei OFDM wäre sie > 0,8).
% Deshalb ist die OFDM-Kette (demodulate_packets, parse_signal_field,
% recover_psdu_wlan) auf diese Daten NICHT anwendbar.

if nargin < 1
    filename = '';
end

repo = fileparts(mfilename('fullpath'));

% ── Datenquelle ──────────────────────────────────────────────────────────
cfg.data_dir       = fullfile(repo, 'data');
cfg.downloads_dir  = 'C:\Users\CRANCKY\Downloads';
cfg.filename       = filename;

% 50e6 Samples @ 500 MS/s = 100 ms = die komplette Aufnahme
% (Datei hat 50.000.064 Samples; die letzten 64 sind irrelevant)
cfg.num_samples    = 50e6;
cfg.input_range_mv = 2000;        % ±2 V ADC-Vollausschlag
cfg.fs             = 500e6;       % <<< GEMESSEN, nicht angenommen
cfg.expected_fc_hz = 75.05e6;     % <<< GEMESSEN (2*fc = 150,096 MHz)

% ── Trägerschätzung (Quadrier-Methode) ───────────────────────────────────
cfg.fc_est_samples   = 2^19;      % FFT-Länge auf einem Burst
cfg.fc_search_min_hz = 60e6;      % Suchbereich für fc
cfg.fc_search_max_hz = 90e6;
cfg.fc_tolerance_hz  = 3e6;       % Abweichung von expected_fc -> Warnung

% ── Burst-Erkennung ──────────────────────────────────────────────────────
cfg.burst_block_us     = 0.5;     % Zeitauflösung der Hüllkurve [µs]
cfg.burst_threshold_rel = 0.15;   % Schwelle: noise + rel*(max-noise)
cfg.burst_min_dur_us   = 20.0;    % kürzere Bursts verwerfen
cfg.burst_guard_us     = 3.0;     % Puffer vor/nach dem Burst [µs]

% Nur diese Bursts zur Dekodierung geben. 1-Mbps-Long-Preamble-Frames sind
% >= 192 µs (Preamble allein). Kürzeres ist Short Preamble / CCK -> wird
% von recover_psdu_dsss ohnehin abgelehnt.
cfg.decode_min_dur_us  = 250.0;

% ── DSSS-Demodulation ────────────────────────────────────────────────────
cfg.chip_rate_hz  = 11e6;         % 802.11b Barker-Chiprate
cfg.sps           = 4;            % Samples pro Chip nach Resampling
cfg.bb_lpf_hz     = 9e6;          % Tiefpass vor dem Resampling [Hz]
cfg.bb_lpf_order  = 200;          % FIR-Ordnung
% Resampling 500 MS/s -> 44 MS/s  =  11/125
cfg.resample_p    = 11;
cfg.resample_q    = 125;

% ── Ausgabe ──────────────────────────────────────────────────────────────
cfg.results_dir      = 'results';
cfg.verbose          = true;
cfg.plot_constellation = true;
cfg.plot_max_packets = 4;

% Erwarteter Klartext zur automatischen Erfolgsprüfung.
% main.cpp MODE 2 sendet 20 gleiche Buchstaben A..Z, zyklisch, alle 40 ms.
cfg.expected_ssid = 'WIFITEST';

end

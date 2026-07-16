function results = run_dsss_lab(filename, varargin)
% RUN_DSSS_LAB  Komplette Auswertung der 802.11b-DSSS-Aufnahmen.
%
%   run_dsss_lab                          % nimmt data/13073718.dat
%   run_dsss_lab('13086500.dat')
%   run_dsss_lab('13073718.dat', 'plot_constellation', false)
%
% Läuft die Schritte 1..7 des Projektziels auf einer 802.11b-Aufnahme:
%   1) Hüllkurve, Bursts identifizieren      -> identify_bursts_dsss
%   2) Bursts ausschneiden (Puffer)          -> hier, im Speicher
%   3) Einzelnes Paket herausgreifen         -> Schleife über Bursts
%   4) Demodulation + Konstellation          -> recover_psdu_dsss
%   5) 802.11-Struktur (MAC / IP / UDP)      -> parse_mac_header, parse_ip_udp
%   6) Bits -> Bytes -> ASCII                -> bit_byte_utils, decode_ascii_payload
%   7) Erfolgskriterium: lesbarer Text
%
% Rückgabe: struct array je dekodiertem Frame mit .psdu .mac .net .ascii

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

cfg = config_dsss(filename);
for k = 1:2:numel(varargin)
    cfg.(varargin{k}) = varargin{k+1};
end

if isempty(cfg.filename)
    cfg.filename = '13073718.dat';
end
cfg.filename = resolve_file(cfg);

fprintf('\n================================================================\n');
fprintf(' 802.11b-DSSS-Auswertung  —  %s\n', cfg.filename);
fprintf('================================================================\n');
fprintf('  fs = %.1f MS/s   fc(erwartet) = %.3f MHz   Modulation = DSSS\n', ...
    cfg.fs/1e6, cfg.expected_fc_hz/1e6);

% ── Schritt 1: laden + Bursts ────────────────────────────────────────────
fprintf('\n[1] Rohdaten laden und Bursts identifizieren\n');
[data_volts, N, fs] = load_raw_data(cfg);
bursts = identify_bursts_dsss(data_volts, fs, cfg);

if isempty(bursts)
    fprintf('  Keine Bursts gefunden. cfg.burst_threshold_rel senken.\n');
    results = struct([]);
    return
end

fprintf('\n   #   t [ms]    Dauer [us]   Peak [V]   Luecke davor [us]\n');
for k = 1:numel(bursts)
    b = bursts(k);
    if isnan(b.gap_us)
        gs = '      -';
    else
        gs = sprintf('%7.1f', b.gap_us);
    end
    fprintf('  %2d  %8.3f   %8.1f    %7.4f   %s\n', ...
        k, b.start_us/1e3, b.dur_us, b.peak_v, gs);
end
fprintf(['\n  Hinweis: ~17 us Luecken sind SIFS (Frame -> ACK).\n' ...
         '           ~106 us Bursts sind ACKs (Short Preamble, 11 Mbps).\n' ...
         '           ~865 us Bursts sind die 1-Mbps-Broadcasts mit dem Text.\n']);

% ── Schritt 2/3: Träger schätzen am längsten Burst ───────────────────────
fprintf('\n[2] Traegerfrequenz messen (Quadrier-Methode)\n');
[~, longest] = max([bursts.dur_us]);
seg = data_volts(bursts(longest).start_sample : bursts(longest).end_sample);
[fc, fcinfo] = estimate_carrier_dsss(seg, fs, cfg);
fprintf('  %s\n', fcinfo.summary);

% ── Schritt 4..6: je Burst demodulieren ──────────────────────────────────
fprintf('\n[3-6] Demodulation, MAC/IP/UDP, ASCII\n');
results = struct('index', {}, 'start_us', {}, 'dur_us', {}, ...
    'psdu', {}, 'plcp', {}, 'mac', {}, 'net', {}, 'ascii', {});

n_plot = 0;
found_text = {};
found_ssid = '';

for k = 1:numel(bursts)
    b = bursts(k);
    if b.dur_us < cfg.decode_min_dur_us
        if cfg.verbose
            fprintf('  #%2d  %6.1f us  -> uebersprungen (< %.0f us, Short Preamble/CCK)\n', ...
                k, b.dur_us, cfg.decode_min_dur_us);
        end
        continue
    end

    seg = data_volts(b.start_sample : b.end_sample);
    res = recover_psdu_dsss(seg, fs, fc, cfg);

    if ~strcmp(res.status, 'ok')
        fprintf('  #%2d  %6.1f us  -> %s\n', k, b.dur_us, res.summary);
        continue
    end

    fcs = check_fcs(res.psdu);
    mac = parse_mac_header(res.psdu);

    fprintf('  #%2d  %6.1f us  -> %s | %s\n', k, b.dur_us, res.summary, fcs.summary);
    fprintf('        MAC: %s/%s  ToDS=%d FromDS=%d Protected=%d\n', ...
        mac.frame_type, mac.frame_subtype, mac.to_ds, mac.from_ds, mac.protected);
    fprintf('        %s -> %s  (BSSID %s)\n', mac.source, mac.dest, mac.bssid);

    if ~fcs.ok
        fprintf('        FCS falsch -> Inhalt nicht vertrauenswuerdig, uebersprungen\n');
        continue
    end

    entry = struct('index', k, 'start_us', b.start_us, 'dur_us', b.dur_us, ...
        'psdu', res.psdu, 'plcp', res.plcp, 'mac', mac, ...
        'net', struct(), 'ascii', struct());

    % Beacon? -> SSID zeigen
    if strcmpi(mac.frame_type, 'management') && ~isempty(strfind(lower(mac.frame_subtype), 'beacon'))
        ssid = extract_ssid(res.psdu);
        if ~isempty(ssid)
            found_ssid = ssid;
            fprintf('        BEACON  SSID = "%s"\n', ssid);
        end
    end

    % Datenframe -> IP/UDP/ASCII
    if strcmpi(mac.frame_type, 'data') && numel(res.psdu) > 24
        if mac.protected
            fprintf('        Protected=1 -> verschluesselt, ASCII nicht moeglich\n');
        else
            net = parse_ip_udp(res.psdu(25:end));
            entry.net = net;
            if strcmp(net.status, 'ok')
                fprintf('        IP : %s -> %s   UDP %d -> %d\n', ...
                    net.src_ip, net.dst_ip, net.src_port, net.dst_port);
                asc = decode_ascii_payload(net);
                entry.ascii = asc;
                fprintf('        >>> ASCII: "%s"\n', asc.text);
                if asc.printable_ratio > 0.9 && asc.n_bytes > 0
                    found_text{end+1} = asc.text; %#ok<AGROW>
                end
            else
                fprintf('        IP/UDP: %s\n', net.status);
            end
        end
    end

    results(end+1) = entry; %#ok<AGROW>

    % Konstellation
    if cfg.plot_constellation && n_plot < cfg.plot_max_packets
        n_plot = n_plot + 1;
        plot_dsss_constellation(res, k, cfg);
    end
end

% ── Schritt 7: Erfolgskriterium ──────────────────────────────────────────
fprintf('\n================================================================\n');
if ~isempty(found_ssid)
    fprintf('  Beacon-SSID gefunden : "%s"', found_ssid);
    if strcmp(found_ssid, cfg.expected_ssid)
        fprintf('   (= erwartet)\n');
    else
        fprintf('   (erwartet: "%s")\n', cfg.expected_ssid);
    end
end
if isempty(found_text)
    fprintf('  Kein lesbarer ASCII-Text gefunden.\n');
    fprintf('  Pruefen: fc (siehe [2]), cfg.decode_min_dur_us, cfg.burst_threshold_rel\n');
else
    fprintf('  Lesbarer Text aus %d Frame(s):\n', numel(found_text));
    for k = 1:numel(found_text)
        fprintf('     "%s"\n', found_text{k});
    end
    fprintf('\n  *** Projektziel erreicht: Der vom ESP gesendete Text ist lesbar. ***\n');
end
fprintf('================================================================\n\n');

end


% ═════════════════════════════════════════════════════════════════════════
function fn = resolve_file(cfg)
if isfile(cfg.filename)
    fn = cfg.filename;
    return
end
cands = {fullfile(cfg.data_dir, cfg.filename), ...
         fullfile(cfg.downloads_dir, cfg.filename)};
for k = 1:numel(cands)
    if isfile(cands{k})
        fn = cands{k};
        return
    end
end
error('run_dsss_lab:notfound', ...
    'Datei "%s" nicht gefunden. Gesucht in:\n  %s\n  %s', ...
    cfg.filename, cands{1}, cands{2});
end


function ssid = extract_ssid(psdu)
% Beacon: 24 B MAC + 12 B fixed params, dann Information Elements.
% IE 0 = SSID.
ssid = '';
b = double(psdu(:).');
p = 25 + 12;
while p + 1 <= numel(b)
    id = b(p);
    len = b(p+1);
    if p + 1 + len > numel(b)
        return
    end
    if id == 0
        ssid = char(b(p+2 : p+1+len));
        return
    end
    p = p + 2 + len;
end
end


function plot_dsss_constellation(res, k, cfg)
% Konstellation der entspreizten DBPSK-Symbole (Schritt 4).
%
% Gezeigt wird die DIFFERENZ aufeinanderfolgender Symbole. Dort liegen die
% Punkte bei 0 und 180 Grad -- also zwei klare Haeufungen auf der I-Achse.
% Die Rohsymbole selbst rotieren mit dem Restfrequenzoffset und ergaeben
% genau den Kreis, den das Projektziel ausdruecklich vermeiden will.
%
% Geplottet wird nur der Bereich SFD..Ende PSDU. Der Guard-Bereich vor und
% nach dem Burst enthaelt nur Rauschen und wuerde eine Punktwolke im
% Ursprung erzeugen, die das Bild unbrauchbar macht.
sym = res.sym;
if numel(sym) < 50
    return
end
d = sym(2:end) .* conj(sym(1:end-1));

lo = 1;
hi = numel(d);
if isstruct(res.plcp) && isfield(res.plcp, 'sfd_bit') && ~isnan(res.plcp.sfd_bit)
    lo = max(1, res.plcp.sfd_bit + 1);
    hi = min(numel(d), res.plcp.data_bit + res.plcp.psdu_bytes * 8);
end
d = d(lo:hi);
d = d / mean(abs(d));

f = figure('Name', sprintf('DSSS Paket %02d', k), 'Visible', 'off');
plot(real(d), imag(d), '.', 'MarkerSize', 6);
grid on; axis equal;
xlabel('I'); ylabel('Q');
title(sprintf('Paket %02d - DBPSK nach Barker-Entspreizung (Kontrast %.2f)', ...
    k, res.contrast));

if ~isfolder(cfg.results_dir)
    mkdir(cfg.results_dir);
end
out = fullfile(cfg.results_dir, sprintf('dsss_constellation_pkt%02d.png', k));
saveas(f, out);
close(f);
fprintf('        Konstellation -> %s\n', out);
end

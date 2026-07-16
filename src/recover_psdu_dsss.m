function res = recover_psdu_dsss(burst_volts, fs, fc, cfg)
% RECOVER_PSDU_DSSS  802.11b-DSSS-Burst -> PSDU-Bytes.
%
%   res = recover_psdu_dsss(burst_volts, fs, fc, cfg)
%
% Das DSSS-Gegenstück zu recover_psdu_wlan.m. Die OFDM-Kette ist auf diese
% Aufnahmen NICHT anwendbar (kein STS/LTS, kein SIGNAL-Feld, keine FFT).
%
% KETTE
%   reell @ fs
%     -> Mischen mit e^{-j2π·fc·t}          (komplexes Basisband)
%     -> Tiefpass cfg.bb_lpf_hz
%     -> Resampling auf 4 sps · 11 Mchip/s = 44 MS/s
%     -> Barker-11-Matched-Filter           (barker_despread)
%     -> DBPSK, differentiell               (kein Phasenregler nötig)
%     -> Descrambler x^7+x^4+1              (descramble_11b)
%     -> SFD + PLCP-Header                  (parse_plcp_dsss)
%     -> PSDU-Bits -> Bytes (LSB-first)     (bit_byte_utils)
%
% Ausgabe (struct)
%   .status     'ok' | 'no_signal' | 'no_sfd' | 'rate_unsupported'
%               | 'psdu_truncated'
%   .psdu       uint8-Zeile mit den PSDU-Bytes (inkl. FCS)
%   .plcp       struct von parse_plcp_dsss
%   .sym        komplexe Symbole nach Entspreizung (für Konstellationsplot)
%   .bits       descrambelte Bits
%   .contrast   Barker-Rastergüte (>1.3 = DSSS erkannt)
%   .summary    Klartext
%
% GRENZEN — bewusst und explizit
% ------------------------------
%   * Nur LONG PREAMBLE. Short-Preamble-Frames (SFD 0x05CF, z.B. die ACKs
%     mit 106 µs) werden mit 'no_sfd' abgelehnt.
%   * Nur 1 Mbps DBPSK für die PSDU. 2 Mbps DQPSK und 5.5/11 Mbps CCK
%     werden am PLCP-Header korrekt ERKANNT, aber nicht demoduliert.
%     Das ist keine Einschränkung für dieses Projekt: Der AP sendet den
%     UDP-Broadcast ohnehin mit 1 Mbps neu (Broadcast läuft immer auf der
%     Basisrate), und genau dieses Frame trägt den lesbaren Text.

res = struct('status', 'no_signal', 'psdu', uint8([]), 'plcp', struct(), ...
    'sym', complex([]), 'bits', uint8([]), 'contrast', 0, 'summary', '');

x = double(burst_volts(:));
x = x - mean(x);

if numel(x) < round(200e-6 * fs)
    res.summary = 'Burst kürzer als 200 µs — Long Preamble passt nicht hinein';
    return
end

% ── 1) Mischen auf Basisband ─────────────────────────────────────────────
t = (0:numel(x)-1).' / fs;
y = x .* exp(-1j * 2 * pi * fc * t);

% ── 2) Tiefpass ──────────────────────────────────────────────────────────
h = fir1(cfg.bb_lpf_order, cfg.bb_lpf_hz / (fs/2));
y = filter(h, 1, y);

% ── 3) Resampling auf 4 sps @ 11 Mchip/s ─────────────────────────────────
% 500 MS/s * 11/125 = 44 MS/s. Bei anderem fs müssen p/q angepasst werden.
fs_target = cfg.sps * cfg.chip_rate_hz;
if abs(fs * cfg.resample_p / cfg.resample_q - fs_target) > 1
    error('recover_psdu_dsss:resample', ...
        ['cfg.resample_p/q (%d/%d) passen nicht zu fs=%.1f MS/s und Ziel %.1f MS/s.\n' ...
         '  Erwartet: fs * p/q = %.1f MS/s'], ...
        cfg.resample_p, cfg.resample_q, fs/1e6, fs_target/1e6, fs_target/1e6);
end
bb = resample(y, cfg.resample_p, cfg.resample_q);

% ── 4) Barker-Entspreizung ───────────────────────────────────────────────
[sym, binfo] = barker_despread(bb, cfg);
res.sym = sym;
res.contrast = binfo.contrast;

if numel(sym) < 200
    res.summary = 'Zu wenige Symbole nach Entspreizung';
    return
end
if binfo.contrast < 1.3
    res.summary = sprintf(['Kein Barker-Raster (Kontrast %.2f, erwartet > 1.3). ' ...
        'Prüfe fc und cfg.chip_rate_hz — oder der Burst ist kein DSSS.'], binfo.contrast);
    return
end

% ── 5) DBPSK: differentielle Detektion ───────────────────────────────────
% Bit 1 = Phasensprung um 180°, Bit 0 = kein Sprung.
% Der Trick: die Phasendifferenz aufeinanderfolgender Symbole ist gegen
% einen konstanten Phasenversatz immun — es braucht also weder Träger-
% rückgewinnung noch einen PLL. Ein Restfrequenzoffset von wenigen kHz
% dreht das Symbol pro µs nur um Bruchteile eines Grad.
d = sym(2:end) .* conj(sym(1:end-1));
bits = uint8(real(d) < 0);

% ── 6) Descrambler ───────────────────────────────────────────────────────
ds = descramble_11b(bits);
res.bits = ds;

% ── 7) SFD + PLCP-Header ─────────────────────────────────────────────────
plcp = parse_plcp_dsss(ds);
res.plcp = plcp;

if ~strcmp(plcp.status, 'ok')
    res.status = plcp.status;
    res.summary = plcp.summary;
    return
end

if plcp.rate_bps ~= 1e6
    res.status = 'rate_unsupported';
    res.summary = sprintf(['PLCP meldet %s — diese Kette demoduliert nur ' ...
        '1 Mbps DBPSK. Frame erkannt, aber nicht dekodiert.'], plcp.rate_name);
    return
end

% ── 8) PSDU-Bits -> Bytes ────────────────────────────────────────────────
n_bits = plcp.psdu_bytes * 8;
first = plcp.data_bit + 1;
if numel(ds) < first + n_bits - 1
    res.status = 'psdu_truncated';
    res.summary = sprintf(['PSDU unvollständig: %d Bits nötig, %d vorhanden. ' ...
        'cfg.burst_guard_us erhöhen.'], n_bits, numel(ds) - first + 1);
    return
end

u = bit_byte_utils();
res.psdu = u.bits_to_bytes(ds(first : first + n_bits - 1));

res.status = 'ok';
res.summary = sprintf('%s, PSDU %d B, Barker-Kontrast %.2f', ...
    plcp.rate_name, numel(res.psdu), binfo.contrast);

end

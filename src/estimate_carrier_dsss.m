function [fc, info] = estimate_carrier_dsss(burst_volts, fs, cfg)
% ESTIMATE_CARRIER_DSSS  Trägerfrequenz eines BPSK/DSSS-Bursts bestimmen.
%
%   [fc, info] = estimate_carrier_dsss(burst_volts, fs, cfg)
%
% METHODE
% -------
% Bei BPSK trägt das Signal die Form  s(t) = ±a(t)·cos(2π·fc·t + φ).
% Quadrieren beseitigt das ±1 der Modulation vollständig und erzeugt einen
% diskreten Ton bei 2·fc. Der lässt sich mit einer FFT sauber finden —
% ganz ohne Kenntnis der Daten.
%
% Das ist zuverlässiger als den Spektrum-Peak des Bursts zu suchen: Ein
% DSSS-Spektrum ist breit und flach (sinc²), sein Maximum wandert mit dem
% Rauschen. Der 2·fc-Ton dagegen ist scharf.
%
% Eingaben
%   burst_volts — reelle Samples eines Bursts (Ausschnitt genügt)
%   fs          — Abtastrate [Hz]
%   cfg         — config_dsss struct
%
% Ausgaben
%   fc   — geschätzte Trägerfrequenz [Hz]
%   info — struct mit .tone_hz, .snr_db, .used_expected (logical), .summary

info = struct('tone_hz', NaN, 'snr_db', NaN, 'used_expected', false, 'summary', '');

x = double(burst_volts(:));
x = x - mean(x);

N = min(cfg.fc_est_samples, numel(x));
N = 2^floor(log2(N));
if N < 4096
    fc = cfg.expected_fc_hz;
    info.used_expected = true;
    info.summary = 'Burst zu kurz für Trägerschätzung — expected_fc_hz benutzt';
    return
end
x = x(1:N);

% ── Quadrieren -> Ton bei 2*fc ───────────────────────────────────────────
sq = x.^2;
sq = sq - mean(sq);

X = abs(fft(sq .* hann_periodic(N)));
X = X(1:floor(N/2)+1);
f = (0:floor(N/2)).' * (fs / N);

% Suchbereich um 2*fc
lo = 2 * cfg.fc_search_min_hz;
hi = 2 * cfg.fc_search_max_hz;
band = f >= lo & f <= hi;
if ~any(band)
    fc = cfg.expected_fc_hz;
    info.used_expected = true;
    info.summary = 'Suchbereich leer — expected_fc_hz benutzt';
    return
end

Xb = X; Xb(~band) = 0;
[~, k] = max(Xb);

% ── Parabel-Interpolation für Sub-Bin-Genauigkeit ────────────────────────
if k > 1 && k < numel(X)
    a = log(X(k-1) + eps); b = log(X(k) + eps); c = log(X(k+1) + eps);
    delta = 0.5 * (a - c) / (a - 2*b + c);
    if ~isfinite(delta) || abs(delta) > 1
        delta = 0;
    end
else
    delta = 0;
end
tone = f(k) + delta * (fs / N);

info.tone_hz = tone;
fc = tone / 2;

% ── Güte: Ton gegen Median im Suchband ───────────────────────────────────
noise = median(X(band));
info.snr_db = 20 * log10((X(k) + eps) / (noise + eps));

% ── Plausibilität gegen den Laborwert ────────────────────────────────────
dev = abs(fc - cfg.expected_fc_hz);
if dev > cfg.fc_tolerance_hz
    warning('estimate_carrier_dsss:deviation', ...
        ['Geschätztes fc = %.4f MHz weicht %.2f MHz von expected_fc_hz = %.4f MHz ab.\n' ...
         '  Falls die Schätzung plausibel ist: cfg.expected_fc_hz anpassen.\n' ...
         '  Falls nicht: cfg.fc_search_min_hz/max_hz prüfen.'], ...
        fc/1e6, dev/1e6, cfg.expected_fc_hz/1e6);
end

info.summary = sprintf('fc = %.4f MHz  (Ton bei %.4f MHz, %.1f dB über Median)', ...
    fc/1e6, tone/1e6, info.snr_db);

end

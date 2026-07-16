function [sym, info] = barker_despread(iq_bb, cfg)
% BARKER_DESPREAD  DSSS-Entspreizung mit der 11-Chip-Barker-Folge.
%
%   [sym, info] = barker_despread(iq_bb, cfg)
%
% Eingabe
%   iq_bb — komplexes Basisband, abgetastet mit cfg.sps * cfg.chip_rate_hz
%           (also 44 MS/s bei 4 sps und 11 Mchip/s)
%   cfg   — config_dsss struct
%
% Ausgabe
%   sym   — komplexe Symbole mit 1 MSym/s (ein Symbol je Barker-Wort)
%   info  — .phase (bestes Chip-Timing 0..L-1), .contrast (Güte)
%
% HINTERGRUND
% -----------
% 802.11b spreizt jedes Symbol mit der Barker-11-Folge
%   +1 -1 +1 +1 -1 +1 +1 +1 -1 -1 -1
% bei 11 Mchip/s. Ein Matched Filter darauf liefert bei korrektem Timing
% einen scharfen Korrelationspeak je Symbol, dazwischen kleine Nebenwerte
% (Barker-Folgen haben Nebenmaxima von höchstens 1/11).
%
% Das Chip-Timing ist unbekannt, deshalb werden alle L = 11*sps möglichen
% Phasen durchprobiert und die mit der größten mittleren Peak-Energie
% gewählt. .contrast meldet, wie deutlich der Gewinner war — Werte um 1
% bedeuten "kein Raster gefunden" (falsche Chiprate, falsches fc oder
% schlicht kein DSSS).

BARKER = [+1 -1 +1 +1 -1 +1 +1 +1 -1 -1 -1].';

sps = cfg.sps;
L   = 11 * sps;                       % Samples je Symbol

% Matched Filter: Barker, jeder Chip sps-fach wiederholt, zeitgespiegelt
tpl = repelem(BARKER, sps);
c = conv(iq_bb(:), flipud(tpl), 'same');

if numel(c) < 3 * L
    sym = complex([]);
    info = struct('phase', 0, 'contrast', 0);
    return
end

% ── Bestes Chip-Timing suchen ────────────────────────────────────────────
% Bewertet werden die ersten Symbole (Preamble) — dort ist das Signal
% garantiert vorhanden und maximal gleichförmig.
n_eval = min(150, floor(numel(c) / L) - 1);
score = zeros(L, 1);
for p = 1:L
    idx = p : L : (p + (n_eval - 1) * L);
    idx = idx(idx <= numel(c));
    score(p) = sum(abs(c(idx)));
end
[best_score, phase] = max(score);

sym = c(phase : L : end);

info = struct();
info.phase = phase - 1;
info.contrast = (best_score / n_eval) / (mean(abs(c)) + eps);

end

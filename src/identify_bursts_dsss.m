function info = identify_bursts_dsss(data_volts, fs, cfg)
% IDENTIFY_BURSTS_DSSS  Bursts über eine Block-Maximum-Hüllkurve finden.
%
%   info = identify_bursts_dsss(data_volts, fs, cfg)
%
% Bewusst eigenständig statt identify_bursts_envelope: Die 802.11b-Bursts
% sind mit 106..865 µs viel länger als die OFDM-Frames, liegen aber nur
% ~17 µs auseinander (SIFS). Eine gleitende Mittelung mit movmean würde
% benachbarte Frames verschmelzen — deshalb hier Block-Maximum mit
% cfg.burst_block_us Auflösung und ohne Gap-Bridging.
%
% Ausgabe: struct array mit Feldern
%   .index, .start_sample, .end_sample, .start_us, .dur_us, .peak_v, .gap_us
%
% Die Grenzen enthalten bereits cfg.burst_guard_us Puffer auf beiden Seiten.

x = double(data_volts(:));

B = max(1, round(cfg.burst_block_us * 1e-6 * fs));
n = floor(numel(x) / B) * B;
env = max(abs(reshape(x(1:n), B, [])), [], 1).';

noise = median(env);
peak  = max(env);
thr   = noise + cfg.burst_threshold_rel * (peak - noise);

act = env > thr;
d = diff([false; act; false]);
starts = find(d == 1);
ends   = find(d == -1) - 1;

dur_blocks = ends - starts + 1;
keep = dur_blocks * cfg.burst_block_us >= cfg.burst_min_dur_us;
starts = starts(keep);
ends   = ends(keep);

guard = round(cfg.burst_guard_us * 1e-6 * fs);

info = struct('index', {}, 'start_sample', {}, 'end_sample', {}, ...
    'start_us', {}, 'dur_us', {}, 'peak_v', {}, 'gap_us', {});

prev_end_us = NaN;
for k = 1:numel(starts)
    s0 = (starts(k) - 1) * B + 1;
    e0 = ends(k) * B;

    info(k).index = k; %#ok<AGROW>
    info(k).start_sample = max(1, s0 - guard);
    info(k).end_sample   = min(numel(x), e0 + guard);
    info(k).start_us = (s0 - 1) / fs * 1e6;
    info(k).dur_us   = (e0 - s0 + 1) / fs * 1e6;
    info(k).peak_v   = max(env(starts(k):ends(k)));
    if isnan(prev_end_us)
        info(k).gap_us = NaN;
    else
        info(k).gap_us = info(k).start_us - prev_end_us;
    end
    prev_end_us = info(k).start_us + info(k).dur_us;
end

if cfg.verbose
    fprintf('  Schwelle : %.4f  (Rauschen %.4f, Peak %.4f)\n', thr, noise, peak);
    fprintf('  Bursts   : %d\n', numel(info));
end

end

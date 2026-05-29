function w = hann_periodic(n)
% HANN_PERIODIC  Periodic Hann window (base MATLAB, no toolbox).
if n < 2
    w = ones(n, 1);
    return;
end
w = 0.5 - 0.5 * cos(2 * pi * (0:n - 1)' / (n - 1));
end

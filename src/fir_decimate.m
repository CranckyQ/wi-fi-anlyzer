function y = fir_decimate(x, b, dec_factor)
% FIR_DECIMATE  FIR filter then decimate (no Signal Processing Toolbox).

x = double(x(:));
b = b(:);
dec_factor = max(1, round(dec_factor));
y = filter(b, 1, x);
y = y(1:dec_factor:end);

end

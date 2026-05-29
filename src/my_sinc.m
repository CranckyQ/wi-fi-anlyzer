function y = my_sinc(x)
% MY_SINC  Normalized sinc, sinc(0) = 1.
x = x(:).';
y = ones(size(x));
nz = x ~= 0;
y(nz) = sin(pi * x(nz)) ./ (pi * x(nz));
end

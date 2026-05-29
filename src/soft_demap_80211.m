function llr = soft_demap_80211(symbols, modulation, noise_var)
% SOFT_DEMAP_80211  Gray-mapped soft LLRs for 802.11 OFDM constellations.

if nargin < 3 || noise_var <= 0
    noise_var = 1;
end

symbols = symbols(:);
scale = 2 / noise_var;

switch modulation
    case 'BPSK'
        llr = scale * real(symbols);

    case 'QPSK'
        llr_i = scale * real(symbols);
        llr_q = scale * imag(symbols);
        llr = zeros(2 * numel(symbols), 1);
        llr(1:2:end) = llr_i;
        llr(2:2:end) = llr_q;

    case '16-QAM'
        syms = symbols * sqrt(10);
        llr = [demap_axis_llr(real(syms), [-3 -1 1 3], scale); ...
               demap_axis_llr(imag(syms), [-3 -1 1 3], scale)];

    case '64-QAM'
        syms = symbols * sqrt(42);
        lv = [-7 -5 -3 -1 1 3 5 7];
        llr = [demap_axis_llr(real(syms), lv, scale); ...
               demap_axis_llr(imag(syms), lv, scale)];

    otherwise
        error('soft_demap_80211: unknown modulation "%s"', modulation);
end

llr = llr(:).';

end


function llr = demap_axis_llr(x, levels, scale)
% DEMAP_AXIS_LLR  Max-log approximate LLRs for Gray-coded square QAM axis.

n_sym = numel(x);
n_bits = log2(numel(levels));
llr = zeros(n_sym * n_bits, 1);

for k = 1:n_sym
    v = x(k);
    for b = 1:n_bits
        idx = (k - 1) * n_bits + b;
        if b == 1
            llr(idx) = scale * v;
        else
            thresh = levels(min(1 + 2^(n_bits - b), numel(levels)));
            llr(idx) = scale * (abs(v) - abs(thresh));
        end
    end
end

end

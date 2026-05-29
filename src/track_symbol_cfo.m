function iq_out = track_symbol_cfo(iq_data, fs, sym_samp, cp_samp, useful_samp, H_fft)
% TRACK_SYMBOL_CFO  Pilot-based residual phase/CFO tracking across data symbols.

iq_out = iq_data(:);
n_sym = floor(numel(iq_out) / sym_samp);
if n_sym < 2
    return
end

fft_size = numel(H_fft);
pilot_bins = [44, 58, 8, 22];
H_fft = H_fft(:);
phase_acc = 0;

for s = 0:n_sym - 1
    i0 = s * sym_samp + 1;
    i1 = i0 + sym_samp - 1;
    if i1 > numel(iq_out)
        break
    end
    iq_out(i0:i1) = iq_out(i0:i1) .* exp(-1j * phase_acc);

    td = iq_out(i0 + cp_samp : i0 + cp_samp + useful_samp - 1);
    if numel(td) < useful_samp
        break
    end
    fd = fft(td, fft_size);
    pilots_rx = fd(pilot_bins);
    pp = pilot_polarity(s);
    pilots_ref = pp(:) .* (H_fft(pilot_bins) + 1e-12);
    dphi = angle(sum(pilots_rx .* conj(pilots_ref)));
    phase_acc = phase_acc + dphi;
end

end


function p = pilot_polarity(sym_index)
table = [
     1,  1,  1, -1;
     1,  1, -1, -1;
     1, -1, -1, -1;
    -1, -1, -1, -1;
    -1, -1, -1,  1;
    -1, -1,  1,  1;
    -1,  1,  1,  1;
     1,  1,  1,  1;
];
row = mod(sym_index, size(table, 1)) + 1;
p = table(row, :);
end

function llr_out = deinterleave_bcc_llr(llr_in, N_BPSC)
% DEINTERLEAVE_BCC_LLR  802.11a/g BCC block deinterleaver (OpenOFDM / §18.3.5.6).
%
% llr_in  — 1×N_CBPS LLRs in OFDM subcarrier (frequency) order after demap
% llr_out — 1×N_CBPS LLRs in convolutional-decoder order

if nargin < 2
    N_BPSC = 1;
end

N_CBPS = numel(llr_in);
N_COL = 16;
N_ROW = 3 * N_BPSC;
s = max(N_BPSC / 2, 1);

llr_out = zeros(size(llr_in));
for k = 0:N_CBPS - 1
    i = N_ROW * mod(k, N_COL) + floor(k / N_COL);
    j = s * floor(i / s) + mod(i + N_CBPS - floor(N_COL * i / N_CBPS), s);
    llr_out(k + 1) = llr_in(j + 1);
end

end

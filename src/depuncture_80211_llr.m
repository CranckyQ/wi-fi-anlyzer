function llr_out = depuncture_80211_llr(llr_in, code_rate)
% DEPUNCTURE_80211_LLR  Expand punctured LLRs to rate-1/2 decoder input.
%
% Patterns per IEEE 802.11-2020 Figure 17-8 (interleaved coded bit stream).
% Deleted positions receive zero LLR (erasure).

llr_in = llr_in(:).';

switch code_rate
    case '1/2'
        llr_out = llr_in;
        return
    case '3/4'
        pat = [1, 1, 0];
    case '2/3'
        pat = [1, 1, 1, 0, 0, 1];
    otherwise
        error('depuncture_80211_llr: unsupported code rate "%s"', code_rate);
end

pat_len = numel(pat);
n_keep = sum(pat);
if mod(numel(llr_in), n_keep) ~= 0
    error('depuncture_80211_llr: LLR length %d not divisible by %d', numel(llr_in), n_keep);
end

n_periods = numel(llr_in) / n_keep;
llr_out = zeros(1, n_periods * pat_len);
j = 1;
for p = 1:n_periods
    base = (p - 1) * pat_len;
    for k = 1:pat_len
        if pat(k)
            llr_out(base + k) = llr_in(j);
            j = j + 1;
        end
    end
end

end

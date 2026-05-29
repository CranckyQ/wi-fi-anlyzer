function params = get_mcs_params(mcs_code)
% GET_MCS_PARAMS  802.11a/g Non-HT MCS parameters (Table 17-6).

table = {
    bin2dec('1101'),  6,  'BPSK',   '1/2', 1,  48,  24;
    bin2dec('1111'),  9,  'BPSK',   '3/4', 1,  48,  36;
    bin2dec('0101'), 12,  'QPSK',   '1/2', 2,  96,  48;
    bin2dec('0111'), 18,  'QPSK',   '3/4', 2,  96,  72;
    bin2dec('1001'), 24,  '16-QAM', '1/2', 4, 192,  96;
    bin2dec('1011'), 36,  '16-QAM', '3/4', 4, 192, 144;
    bin2dec('0001'), 48,  '64-QAM', '2/3', 6, 288, 192;
    bin2dec('0011'), 54,  '64-QAM', '3/4', 6, 288, 216;
};

params = struct('valid', false, 'rate_mbps', NaN, 'modulation', '', ...
    'code_rate', '', 'N_BPSC', 0, 'N_CBPS', 0, 'N_DBPS', 0);

idx = find(cell2mat(table(:, 1)) == double(mcs_code), 1);
if isempty(idx)
    return
end

params.valid = true;
params.rate_mbps = table{idx, 2};
params.modulation = table{idx, 3};
params.code_rate = table{idx, 4};
params.N_BPSC = table{idx, 5};
params.N_CBPS = table{idx, 6};
params.N_DBPS = table{idx, 7};

end

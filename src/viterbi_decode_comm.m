function decoded = viterbi_decode_comm(llr, code_rate)
% VITERBI_DECODE_COMM  802.11 BCC decode via Communications Toolbox.

trellis = poly2trellis(7, [133 171]);

switch code_rate
    case '1/2'
        punc = [1 1];
    case '3/4'
        punc = [1 1 0];
    case '2/3'
        punc = [1 1 1 0 0 1];
    otherwise
        error('viterbi_decode_comm: unsupported rate %s', code_rate);
end

vit = comm.ViterbiDecoder( ...
    'TrellisStructure', trellis, ...
    'InputFormat', 'Unquantized', ...
    'PuncturePatternSource', 'Property', ...
    'PuncturePattern', punc, ...
    'TerminationMethod', 'Terminated', ...
    'SoftInput', true);

decoded = vit(llr(:));
decoded = double(decoded(:).');

end

function out = descramble_11b(bits)
% DESCRAMBLE_11B  802.11b-Descrambler (selbstsynchronisierend).
%
%   out = descramble_11b(bits)
%
% Der 802.11b-Scrambler nutzt G(z) = 1 + z^-4 + z^-7 in MULTIPLIKATIVER
% (selbstsynchronisierender) Form — anders als der additive Scrambler von
% 802.11a/g. Das hat eine praktische Folge:
%
%   Es wird KEIN Startwert benötigt.
%
% Der Descrambler rastet nach 7 Eingangsbits von selbst ein. Deshalb sind
% die ersten ~7 Bits am Burst-Anfang immer Müll — das ist normal und kein
% Fehler. Genau deswegen beginnt die SYNC-Folge des Long Preamble im
% descrambelten Strom auch erst bei Bit ~8 mit ihren 128 Einsen.
%
%   Scrambler   : out[n] = in[n] XOR out[n-4] XOR out[n-7]
%   Descrambler : out[n] = in[n] XOR  in[n-4] XOR  in[n-7]   <- hier
%
% Eingabe : bits — Vektor aus 0/1
% Ausgabe : out  — Spaltenvektor uint8 aus 0/1, gleiche Länge

b = uint8(bits(:) ~= 0);
n = numel(b);
out = zeros(n, 1, 'uint8');

% Schieberegister der letzten 7 EINGANGSbits: reg(1) = in[n-1] ... reg(7) = in[n-7]
reg = zeros(1, 7, 'uint8');

for k = 1:n
    fb = bitxor(reg(7), reg(4));      % in[n-7] XOR in[n-4]
    out(k) = bitxor(b(k), fb);
    reg = [b(k), reg(1:6)];
end

end

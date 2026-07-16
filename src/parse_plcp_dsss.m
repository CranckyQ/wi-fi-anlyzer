function plcp = parse_plcp_dsss(ds_bits)
% PARSE_PLCP_DSSS  SFD suchen und den 802.11b-PLCP-Header dekodieren.
%
%   plcp = parse_plcp_dsss(ds_bits)
%
% Eingabe
%   ds_bits — descrambelter Bitstrom (0/1) eines Bursts, ab Burst-Anfang
%
% Ausgabe (struct)
%   .status      'ok' | 'no_sfd' | 'header_truncated' | 'rate_unsupported'
%   .preamble    'long' | ''
%   .sfd_bit     Bitindex des SFD-Beginns (0-basiert)
%   .data_bit    Bitindex, an dem die PSDU beginnt (0-basiert)
%   .signal      SIGNAL-Feld (uint8)
%   .rate_name   z.B. '1 Mbps DBPSK'
%   .rate_bps    Datenrate [bit/s]
%   .service     SERVICE-Feld (uint8)
%   .length_us   LENGTH-Feld [µs]
%   .psdu_bytes  erwartete PSDU-Länge [Byte]
%   .crc_rx      CRC-16 aus dem Frame
%   .crc_calc    selbst berechnete CRC-16
%   .crc_ok      logical
%   .summary     Klartext
%
% AUFBAU DES LONG PREAMBLE (alles 1 Mbps DBPSK)
% ---------------------------------------------
%   SYNC    128 Bit  gescrambelte Einsen
%   SFD      16 Bit  0xF3A0, LSB-first auf der Luft = 0000010111001111
%   SIGNAL    8 Bit  Rate in 100-kbps-Schritten  (0x0A = 1 Mbps)
%   SERVICE   8 Bit
%   LENGTH   16 Bit  Dauer der PSDU in µs
%   CRC      16 Bit  CCITT über SIGNAL+SERVICE+LENGTH
%
% Alle Felder außer der CRC werden LSB-first übertragen; die CRC MSB-first.
% Diese Asymmetrie ist eine bekannte Stolperfalle — sie ist hier gegen die
% echte Aufnahme verifiziert (CRC 0x3FF3, Treffer nur MSB-first).

plcp = struct('status', 'no_sfd', 'preamble', '', 'sfd_bit', NaN, ...
    'data_bit', NaN, 'signal', uint8(0), 'rate_name', '', 'rate_bps', NaN, ...
    'service', uint8(0), 'length_us', NaN, 'psdu_bytes', NaN, ...
    'crc_rx', uint16(0), 'crc_calc', uint16(0), 'crc_ok', false, 'summary', '');

b = uint8(ds_bits(:) ~= 0);

% ── SFD suchen (Long Preamble) ───────────────────────────────────────────
SFD_LONG = uint8([0 0 0 0 0 1 0 1 1 1 0 0 1 1 1 1]).';   % 0xF3A0 LSB-first
pos = find_pattern(b, SFD_LONG);

if isempty(pos)
    plcp.summary = ['Kein Long-Preamble-SFD gefunden. Mögliche Ursachen: ' ...
        'Short Preamble (SFD 0x05CF), falsches fc, oder kein DSSS-Burst.'];
    return
end

plcp.preamble = 'long';
plcp.sfd_bit = pos(1) - 1;
h0 = pos(1) + 16;                 % erstes Header-Bit (1-basiert)

if numel(b) < h0 + 48 - 1
    plcp.status = 'header_truncated';
    plcp.summary = 'PLCP-Header unvollständig (Burst zu kurz ausgeschnitten)';
    return
end

hdr = b(h0 : h0 + 47);

% ── Felder ───────────────────────────────────────────────────────────────
plcp.signal    = uint8(lsb_first_to_int(hdr(1:8)));
plcp.service   = uint8(lsb_first_to_int(hdr(9:16)));
plcp.length_us = lsb_first_to_int(hdr(17:32));
plcp.crc_rx    = uint16(msb_first_to_int(hdr(33:48)));
plcp.crc_calc  = uint16(plcp_crc16(hdr(1:32)));
plcp.crc_ok    = (plcp.crc_rx == plcp.crc_calc);

% ── Rate ─────────────────────────────────────────────────────────────────
switch plcp.signal
    case 10                       % 0x0A
        plcp.rate_name = '1 Mbps DBPSK';   plcp.rate_bps = 1e6;
    case 20                       % 0x14
        plcp.rate_name = '2 Mbps DQPSK';   plcp.rate_bps = 2e6;
    case 55                       % 0x37
        plcp.rate_name = '5.5 Mbps CCK';   plcp.rate_bps = 5.5e6;
    case 110                      % 0x6E
        plcp.rate_name = '11 Mbps CCK';    plcp.rate_bps = 11e6;
    otherwise
        plcp.status = 'rate_unsupported';
        plcp.rate_name = sprintf('unbekannt (SIGNAL=0x%02X)', plcp.signal);
        plcp.summary = sprintf('SIGNAL 0x%02X ist keine gültige 802.11b-Rate', plcp.signal);
        return
end

plcp.psdu_bytes = floor(plcp.length_us * 1e-6 * plcp.rate_bps / 8);
plcp.data_bit = h0 + 48 - 1;
plcp.status = 'ok';

plcp.summary = sprintf('%s, LENGTH=%d us -> PSDU=%d B, PLCP-CRC %s', ...
    plcp.rate_name, plcp.length_us, plcp.psdu_bytes, ...
    ternary(plcp.crc_ok, 'OK', 'FAIL'));

end


% ═════════════════════════════════════════════════════════════════════════
function pos = find_pattern(b, pat)
% Alle Startpositionen von pat in b (1-basiert).
n = numel(pat);
if numel(b) < n
    pos = [];
    return
end
% strfind auf char ist deutlich schneller als eine Schleife
pos = strfind(char(b(:).' + '0'), char(pat(:).' + '0'));
end


function v = lsb_first_to_int(bits)
% 802.11 überträgt Oktette LSB-first: erstes Bit hat Wertigkeit 2^0.
v = sum(double(bits(:)) .* (2 .^ (0:numel(bits)-1)).');
end


function v = msb_first_to_int(bits)
v = sum(double(bits(:)) .* (2 .^ (numel(bits)-1:-1:0)).');
end


function crc = plcp_crc16(bits)
% CRC-16-CCITT über die 32 Header-Bits.
%   Polynom  x^16 + x^12 + x^5 + 1  (0x1021)
%   Init     0xFFFF
%   Ausgabe  invertiert, MSB-first übertragen
% Gegen die reale Aufnahme verifiziert.
reg = uint32(65535);
for k = 1:numel(bits)
    inp = bitxor(uint32(bits(k)), bitand(bitshift(reg, -15), 1));
    reg = bitand(bitshift(reg, 1), 65535);
    if inp
        reg = bitxor(reg, uint32(4129));   % 0x1021
    end
end
crc = double(bitxor(reg, uint32(65535)));   % finale Invertierung
end


function out = ternary(cond, a, b)
if cond, out = a; else, out = b; end
end

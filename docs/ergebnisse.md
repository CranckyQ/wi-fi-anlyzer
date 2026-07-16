# Ergebnisse — WiFi Analyzer (Laborbericht)

> Analyse von 802.11 b/g/n Aussendungen mit ADC-Aufnahme (1 GS/s) und MATLAB.
> Zielarchitektur bis UDP; PHY vollständig, PSDU/MAC/IP-Kette implementiert und
> per Loopback verifiziert.

---

## 1. Messaufbau und Daten

| Parameter | Wert |
|---|---|
| Abtastrate | 1 GS/s (int16, ±2 V) |
| Zwischenfrequenz | ~47,78 MHz (aus Burst-FFT kalibriert) |
| Standard | 802.11 g/n, 20-MHz-OFDM |
| Aufnahmen (OFDM) | `WIFI_CH1_01…03.dat` |
| Aufnahmen (DSSS) | `13073718.dat`, `13086500.dat` — 500 MS/s, 75,048 MHz, 802.11b |
| MATLAB | R2026a (Signal Processing, Communications, partielle WLAN-Funktionen) |

---

## 2. Signalverarbeitungskette

```
int16 .dat → Volt + DC → IF-Erkennung → Basisband (Mix + LPF + Dezimation, 20 MS/s)
→ Burst-Segmentierung → OFDM-Sync (STS/LTS, CFO) → SIGNAL-Feld (Viterbi)
→ PSDU (wlanNonHTDataRecover) → MAC-Header → LLC/SNAP → IPv4 → UDP → ASCII
```

---

## 3. Schritt 1 — Pakete im Zeitbereich

`step1_identify_packets('02')` erkennt **6 Übertragungen** über die
Amplituden-Hüllkurve mit adaptivem Schwellwert.

![Paket-Identifikation Capture 02](../results/step1_packets_02.png)

| Paket | Dauer | Typ (Interpretation) |
|-------|-------|----------------------|
| 1–3 | ~152 µs | kurze Steuerframes (ACK/CTS) |
| 4 | 864 µs | Datenframe |
| 5–6 | ~304 µs | Datenframes |

---

## 4. Schritte 2–4 — Ausschneiden, Demodulation, Konstellation

- `step2_export_packets('02')` speichert jedes Paket als eigene `.mat`-Datei
  (`data/packets/WIFI_CH1_02_pktNN.mat`) mit Guard-Puffer.
- `step3_demod_packet('02', 4)` demoduliert ein einzelnes Paket.

**Ergebnis Paket 4:** SIGNAL OK → 48 Mbps, 64-QAM, PSDU 172 B.
Die Konstellation zeigt klare Punktehäufungen (kein durchlaufender Kreis mehr).

![Konstellation Capture 02, Paket 4](../results/step3_constellation_02_pkt04.png)

---

## 5. SIGNAL-Feld-Auswertung (Capture 02)

| Pkt | Status | Rate | Modulation | Code | PSDU (B) | CFO |
|-----|--------|------|------------|------|----------|-----|
| 4 | ok | 48 Mbps | 64-QAM | 2/3 | 172 | −296,9 kHz |
| 5 | ok | 54 Mbps | 64-QAM | 3/4 | 1026 | −661,3 kHz |
| 6 | ok | 48 Mbps | 64-QAM | 2/3 | 1904 | −76,1 kHz |

Die Modulation wurde **aus dem dekodierten SIGNAL-Feld bestimmt**, nicht
angenommen. Unplausible PSDU-Längen (> 2304 B) werden über
`validate_signal_burst` verworfen.

---

## 6. Schritte 5–7 — MAC / IP / ASCII

### 6.1 Reale Aufnahmen (verschlüsselt)

Bei Capture 02/03 ist das Protected-Bit gesetzt (WPA/CCMP). MAC-Header werden
teilweise geparst, die Payload ist jedoch verschlüsselt:

```
MAC  Data  SA=… DA=… BSSID=… Seq=…
IP   Payload encrypted (CCMP/WEP)
TXT  Verschlüsselt (CCMP/WEP) — ASCII nicht möglich ohne Schlüssel
```

Das ist eine **kryptografische Grenze der passiven Analyse**, kein Fehler der
Signalverarbeitung.

### 6.2 Loopback-Nachweis (unverschlüsselt)

`selftest_ascii_loopback` erzeugt ein bekanntes 802.11g-Paket
(MAC + LLC/SNAP + IPv4 + UDP + Text), moduliert es zu einem echten
OFDM-Signal, fügt Rauschen hinzu und dekodiert über dieselbe Parser-Kette.

**Ergebnis @ 30 dB SNR:**

```
[4] Empfang: 696 Bits -> 87 Bytes dekodiert
[5] MAC:  Data/Data  FC=08 01  SA=24:6B:69:01:02:03  DA=24:6B:69:04:05:06  BSSID=24:6B:69:07:08:09  Seq=42
[6] IP:   UDP 192.168.4.1:4210 → 192.168.4.255:5000  len=35 B  payload=27 B
[7] TXT:  ASCII: "Hello from ESP32 - Packet 1"
→ ERFOLG: Text vollständig zurückgewonnen.
```

![Loopback-Konstellation 64-QAM @ 30 dB](../results/loopback_constellation_30dB.png)

Damit sind **Schritte 5–7 vollständig verifiziert**: die Kette
Demodulation → PSDU → MAC → IP/UDP → ASCII arbeitet fehlerfrei.

---

## 7. Robustheit (SNR-Sweep)

`selftest_ascii_loopback('', 'sweep')` misst die ASCII-Erfolgsrate über den
SNR-Bereich (64-QAM, 54 Mbps, 20 Versuche je Stufe).

![ASCII-Erfolgsrate vs. SNR](../results/loopback_snr_sweep.png)

| SNR (dB) | Erfolgsrate |
|----------|-------------|
| ≤ 12 | 0 % |
| 15 | 50 % |
| ≥ 20 | 100 % |

**Interpretation:** 64-QAM ist die höchste Modulationsstufe und benötigt
ca. 20 dB SNR für zuverlässige Dekodierung. Niedrigere Raten (BPSK/QPSK)
wären deutlich robuster — klassischer Trade-off Datenrate vs. Störfestigkeit.

---

## 8. Bewertung der PDF-Checkliste

| # | Aufgabe | Status |
|---|---------|--------|
| 1 | Toolboxen prüfen | erledigt |
| 2 | Modulation klären (nicht annehmen) | erledigt (aus SIGNAL) |
| 3 | 6 Pakete identifizieren | erledigt |
| 4 | Pakete als `.mat` speichern | erledigt |
| 5 | Erstes Paket demodulieren | erledigt |
| 6 | Sinnvolle Konstellation | erledigt |
| 7 | 802.11-Struktur (Header/IP) | implementiert + Loopback-verifiziert |
| 8 | Bits → Bytes → ASCII | verifiziert (Loopback), real: WPA-blockiert |
| 9 | Demo vorbereiten | Grafiken + Skripte vorhanden |

---

## 9. Erfolgskriterium erreicht — 802.11b-DSSS-Aufnahmen

> **Schritt 7 ist erfüllt.** Der von einem ESP32 gesendete Text ist aus einer
> echten Funkaufnahme lesbar.

Prof. Werner hat im Juli 2026 zwei neue Aufnahmen bereitgestellt
(`13073718.dat`, `13086500.dat`) samt ESP32-Quelltext: ein AP, ein Sender,
ein Empfänger, `WIFI_PROTOCOL_11B`, offenes Netz.

### 9.1 Drei Befunde vorweg

Alle drei wurden **aus den Daten gemessen**, nicht angenommen.

| Größe | `WIFI_CH1_01…03` | `13073718` / `13086500` |
|---|---|---|
| Abtastrate | 1 GS/s | **500 MS/s** |
| Trägerfrequenz | 47,783 MHz | **75,048 MHz** |
| Modulation | OFDM | **DSSS (802.11b)** |
| Verschlüsselung | WPA/CCMP | **keine** (`Protected = 0`) |

**Woher `fs = 500 MS/s`?** Ein Chipraten-Scan: Nimmt man `fs = 1 GS/s` an,
misst sich die Chiprate zu 22,0 MHz (Korrelationskontrast 5,4 gegenüber ~1,1
für alle anderen Kandidaten). 802.11b ist per Definition 11 Mchip/s → Faktor 2.
Bestätigt durch drei unabhängige Größen:

- Spektrum-Nullstellen bei ±11,5 MHz (Barker-sinc)
- ACK-Dauer **106,5 µs** = Short Preamble (96 µs) + 14 B @ 11 Mbps (10,2 µs)
- Datenframe **864,5 µs** = Long Preamble (192 µs) + 84 B @ 1 Mbps (672 µs)
- Lücken von **~17 µs** ≈ SIFS

**Woher `fc = 75,048 MHz`?** Quadrieren des Bursts beseitigt bei BPSK die
±1-Modulation und erzeugt einen scharfen Ton bei 2·fc (150,096 MHz, 70 dB über
dem Median). Robuster als der Spektrum-Peak: Ein DSSS-Spektrum ist breit und
flach, sein Maximum wandert mit dem Rauschen.

**Woher „DSSS, nicht OFDM"?** OFDM-STF-Autokorrelation über alle Bursts: 0,10
(bei echtem OFDM > 0,8). Zusätzlich können 802.11b-Frames nicht kürzer als
~106 µs sein.

### 9.2 Ergebnis

7 von 7 langen Frames dekodiert, **alle mit FCS OK**:

| Datei | t [ms] | PSDU | Inhalt |
|---|---|---|---|
| `13073718` | 37,4 | 84 B | `TTTTTTTTTTTTTTTTTTTT` |
| `13073718` | 44,7 | 75 B | Beacon, SSID `WIFITEST` |
| `13073718` | 79,1 | 84 B | `UUUUUUUUUUUUUUUUUUUU` |
| `13086500` | 13,4 | 84 B | `PPPPPPPPPPPPPPPPPPPP` |
| `13086500` | 54,1 | 84 B | `QQQQQQQQQQQQQQQQQQQQ` |
| `13086500` | 55,3 | 75 B | Beacon, SSID `WIFITEST` |
| `13086500` | 96,1 | 84 B | `RRRRRRRRRRRRRRRRRRRR` |

Beispiel-Frame (37,4 ms, `13073718.dat`):

```
0000  08 02 00 00 FF FF FF FF FF FF 08 A6 F7 66 2F 21  |.............f/!|
0010  08 A6 F7 65 ED 78 30 A9 AA AA 03 00 00 00 08 00  |...e.x0.........|
0020  45 00 00 30 59 BB 00 00 40 11 96 B0 C0 A8 04 02  |E..0Y...@.......|
0030  C0 A8 04 FF D2 5E 30 39 00 1C 27 81 54 54 54 54  |.....^09..'.TTTT|
0040  54 54 54 54 54 54 54 54 54 54 54 54 54 54 54 54  |TTTTTTTTTTTTTTTT|
0050  36 D1 68 F7                                      |6.h.|
```

| Feld | Wert | Gegenprobe im Quelltext |
|---|---|---|
| Frame Control | `0x0208` — Data, FromDS=1, **Protected=0** | `softAP(ssid, nullptr, …)` |
| Addr1 (DA) | `FF:FF:FF:FF:FF:FF` | `UDP_TARGET = 192.168.4.255` |
| Quell-IP | `192.168.4.2` | `IP_TX(192,168,4,2)` |
| Ziel-IP | `192.168.4.255` | `UDP_TARGET` |
| Ziel-Port | `12345` | `UDP_PORT = 12345` |
| Payload | 20 × `'T'` | `memset(payload, ch, 20)` |
| FCS | `0xF768D136` — **OK** | — |

### 9.3 Warum das kein Zufallstreffer ist

Zwei unabhängige Belege:

1. Die Buchstaben sind **aufeinanderfolgend** (P→Q→R, T→U) im Abstand
   ~40,7 ms. Das entspricht exakt `ch = (ch >= 'Z') ? 'A' : ch + 1;` mit
   `delay(40)` in MODE 2.
2. Der Beacon liefert `SSID = "WIFITEST"` — identisch mit `ap_ssid`.

Dazu die FCS: Ein CRC-32 über 80 Byte trifft bei fehlerhafter Dekodierung mit
Wahrscheinlichkeit 2⁻³² zufällig zu. Siebenmal hintereinander praktisch nie.

### 9.4 Was die Aufnahme sonst noch zeigt

| Dauer | Pegel | Deutung |
|---|---|---|
| ~158 µs | 0,88 V | STA → AP, 84 B @ 11 Mbps CCK, Short Preamble |
| ~106 µs | 1,69 V | ACK des AP (14 B @ 11 Mbps) |
| ~865 µs | 1,69 V | AP-Broadcast, 84 B @ 1 Mbps — **trägt den Text** |
| ~17 µs | — | SIFS zwischen Frame und ACK |

Die zwei Pegelklassen (0,88 V / 1,69 V) sind die beiden Geräte in
unterschiedlicher Entfernung zur Antenne. Aussteuerung 86 % des ADC-Bereichs —
deutlich besser als die 6 % bei Capture 02.

---

## 9a. Verbleibende Grenzen

- **WPA/CCMP** verhindert Klartext aus 02/03 weiterhin. Das ist eine
  kryptografische Grenze der passiven Analyse, kein Fehler der Verarbeitung.
  Für das Erfolgskriterium ist das seit den DSSS-Aufnahmen gegenstandslos.
- DSSS-Kette: nur **Long Preamble** und nur **1 Mbps DBPSK**. Short-Preamble-
  Frames (ACKs) und CCK (5,5/11 Mbps) werden am PLCP-Header erkannt, aber
  nicht demoduliert. Fürs Ziel unerheblich — der AP-Broadcast mit 1 Mbps
  trägt denselben Text.
- CCK ergänzen: Barker durch einen Korrelator über 64 bzw. 256 komplexe
  Walsh-Hadamard-Codewörter ersetzen; der Rest der Kette bleibt.
- `run_open_lab()` + `docs/esp32_open_udp.ino` (offener AP, OFDM-Klartext)
  bleiben als Alternativweg für eine **OFDM**-Aufnahme bestehen.

---

## 10. Reproduktion

```matlab
cd wifianalyzer
step1_identify_packets('02')       % Schritt 1: Bursts
step2_export_packets('02')         % Schritt 2: .mat pro Paket
step3_demod_packet('02', 4)        % Schritt 3+4: ein Paket
run_capture('02')                  % volle Pipeline + SIGNAL/PSDU-Tabellen
selftest_ascii_loopback            % Schritt 5-7: ASCII-Nachweis
selftest_ascii_loopback('', 'sweep')   % SNR-Robustheit
run_open_lab                       % offene Aufnahme (wenn WIFI_CH1_04.dat vorhanden)

% 802.11b-DSSS-Aufnahmen — Projektziel erreicht:
run_dsss_lab('13073718.dat')       % -> "TTTT...", "UUUU...", Beacon WIFITEST
run_dsss_lab('13086500.dat')       % -> "PPPP...", "QQQQ...", "RRRR..."
```

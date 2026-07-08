# Laborversuch: Analyse von 802.11 b/g/n Aussendungen mit SDR und MATLAB

## Ziel

Studierende zeichnen WiFi-Aussendungen eines ESP32-Moduls mit einem SDR oder
einer schnellen ADC-Karte auf. Die weitere Bearbeitung erfolgt nur noch in
MATLAB: Einlesen der Rohdaten, Zerlegen grosser Dateien, Burst-Erkennung,
Frequenzumsetzung ins Basisband, OFDM-Analyse und Dekodierung des 802.11
SIGNAL-Feldes. Optional kann mit MATLAB WLAN Toolbox auch die PSDU/MAC-Ebene
weiter dekodiert werden.

## Architektur und Implementierungsumfang

Zielkette eines vollstaendigen WiFi-Empfaengers:

```
RF-Signal → Downconversion → IQ → Filterung → OFDM-Sync → Demodulation
    → Decoding → Paketextraktion → DATA (IP/TCP/UDP)
```

**Formulierung fuer Bericht/Abgabe:**

> Zielarchitektur bis UDP; implementiert in MATLAB bis PHY inkl. SIGNAL-Feld-Dekodierung, teilweise PSDU/MAC und IP/UDP-Parser (nur unverschlüsselter Traffic).

| Stufe | Ziel | In `wifianalyzer` |
|---|---|---|
| RF / IF-Aufnahme | 2,4 GHz → IF (z. B. 47 MHz) | Hardware + `.dat`; Analyse ab IF |
| Downconversion / IQ | Basisband, komplex | `detect_center_frequency`, `shift_to_baseband` |
| Filterung | Kanalbandbreite | LPF + Decimation |
| OFDM-Sync | Timing, CFO, Kanal | STS + Guard-Offset, LTS-Kanalabschaetzung |
| Demodulation | OFDM-Symbole, Konstellation | `demodulate_packets` |
| Decoding | FEC, Bits | SIGNAL (Viterbi); PSDU via `wlanNonHTDataRecover` |
| Paketextraktion | MAC-Frame | Burst-Segmentierung + `parse_mac_header` |
| IP/TCP/UDP | Anwendungsdaten | `parse_ip_udp` (nur offenes WLAN / unverschlüsselt) |

### Sync / Dekodierung (Stand Software)

- **STS-Korrelation** mit Mindest-Offset am Burst-Guard (`burst_guard_us`) — vermeidet falsche Frueh-Peaks
- **CFO + Phase-Suche** in `sync_packet_sts`; SIGNAL wird gegen Burst-Dauer validiert (`validate_signal_burst`)
- **PSDU/MAC** ueber `recover_psdu_wlan` + `parse_mac_header` (teilweise ohne volle WLAN-Toolbox-Lizenz)
- **IP/UDP** ueber `parse_ip_udp` wenn LLC/SNAP + IPv4 im Klartext vorliegt
- Kurze Bursts (~150 µs) werden fuer OFDM **uebersprungen** (kein vollstaendiges Preamble)
- **Verschluesselte Aufnahmen** (WPA/CCMP): MAC-Adressen im Header oft lesbar, IP/UDP nicht — fuer Labor: **offenes Test-WLAN** aufnehmen

## Voraussetzungen

- ESP32 mit Testprogramm fuer TCP/IP- und UDP-Aussendungen.
- SDR/ADC-Aufzeichnung als binaere `int16`-Datei.
- Bekannte Abtastrate, z. B. `fs = 1e9`.
- Bekannter Eingangsbereich, z. B. `+/-2 V`.
- MATLAB R2021b oder neuer.
- Signal Processing Toolbox.
- Optional fuer vollstaendige WLAN-PHY/MAC-Dekodierung: WLAN Toolbox.

## Messaufbau

1. ESP32 als Sender konfigurieren.
2. UDP-Test: feste Paketgroesse und feste Senderate verwenden.
3. TCP-Test: Verbindung zu einem lokalen Server aufbauen und Datenstrom senden.
4. WiFi-Signal mit SDR/ADC aufzeichnen.
5. Wenn das Signal nicht direkt als IQ vorliegt, das 2.4-GHz-Signal auf eine
   Zwischenfrequenz innerhalb der ADC-Bandbreite mischen, z. B. 47 MHz.
6. Rohdaten als binaere Datei speichern, z. B. `WIFI_CH1_02.dat`.

## MATLAB-Workflow

### 0. Aufnahmen im Repo nutzen (WIFI_CH1_01 … 03)

Die Gage-Rohdateien und das alte Skript `Wifi_04.m` sind im Projekt eingebunden:

```matlab
setup_captures          % optional: Kopie nach data/
quick_check('02')       % schneller Burst- und 47-MHz-Check (wie Wifi_04.m)
run_capture('02')       % volle Pipeline (OFDM, SIGNAL-Feld)
```

Dateien werden in `data/` oder unter `Downloads` gesucht (`config.m`: `cfg.capture_id`).

### 1. Grosse Aufnahmen in Chunks zerlegen

Bei mehreren GB Rohdaten sollte nicht die ganze Datei gleichzeitig geladen
werden. Stattdessen wird die Datei in ueberlappende Stuecke zerlegt:

```matlab
addpath('src');

manifest = split_raw_capture('data/WIFI_CH1_02.dat', 'data/chunks', ...
    'fs', 1e9, ...
    'samples_per_chunk', 50e6, ...
    'overlap_samples', 2e6, ...
    'sample_type', 'int16', ...
    'byte_order', 'l', ...
    'overwrite', true);
```

Empfehlung:

- `samples_per_chunk = 50e6` entspricht bei 1 GS/s etwa 50 ms.
- `overlap_samples = 2e6` entspricht bei 1 GS/s etwa 2 ms.
- Die Ueberlappung verhindert, dass ein WiFi-Frame an einer Chunk-Grenze
  abgeschnitten wird.

### 2. Analyse eines Chunks

In `config.m` wird ein Chunk als Eingang gesetzt:

```matlab
cfg.filename = 'data/chunks/WIFI_CH1_02_chunk_0001.dat';
cfg.num_samples = 50e6;
cfg.fs = 1e9;
cfg.input_range_mv = 2000;
```

Danach:

```matlab
main
```

Die Pipeline fuehrt diese Schritte aus:

1. `load_raw_data`: binaere `int16`-Samples einlesen, nach Volt skalieren,
   DC-Anteil entfernen.
2. `detect_center_frequency`: Zwischenfrequenz des WiFi-Signals suchen.
3. `shift_to_baseband`: Signal nach komplexem Basisband mischen, tiefpassfiltern
   und dezimieren.
4. `segment_packets`: WiFi-Bursts erkennen und einzelne Pakete ausschneiden.
5. `demodulate_packets`: OFDM-Symbole extrahieren, CFO grob korrigieren,
   SIGNAL-Feld dekodieren.
6. `print_signal_summary` und Plots: Ergebnisse dokumentieren.

### 3. Interpretation

Das SIGNAL-Feld liefert fuer jedes erkannte OFDM-Paket:

- Datenrate, z. B. 6, 12, 24 oder 54 Mbit/s.
- Modulation, z. B. BPSK, QPSK, 16-QAM oder 64-QAM.
- Code-Rate.
- PSDU-Laenge in Byte.
- Anzahl erwarteter OFDM-Datensymbole.
- Paritaetsstatus.
- grobe Frequenzabweichung.

Wenn viele Pakete `parity_error` oder `decode_error` zeigen, sind typische
Ursachen:

- zu kleiner Signalpegel oder Uebersteuerung,
- falsche Abtastrate in `config.m`,
- falsche Zwischenfrequenz bzw. schlechter Peak bei der Frequenzsuche,
- zu starke Frequenzabweichung,
- zu geringe Bandbreite nach dem Tiefpass,
- abgeschnittene Frames,
- 802.11b DSSS-Pakete statt 802.11g/n OFDM-Pakete.

## Hinweis zu 802.11b/g/n

Der vorhandene MATLAB-Code ist auf OFDM-Pakete nach 802.11g/n im 20-MHz-Kanal
ausgelegt. Das passt fuer viele ESP32-Uebertragungen, wenn OFDM-Raten benutzt
werden.

802.11b nutzt DSSS/CCK und braucht eine andere Demodulation. Fuer einen
Studierendenversuch sollte daher der ESP32 moeglichst auf 802.11g/n-Raten
gebracht werden oder 802.11b explizit als Zusatzaufgabe behandelt werden.

## Vollstaendige UDP/TCP-Dekodierung

Die PHY-Analyse allein zeigt noch nicht automatisch den UDP- oder TCP-Inhalt.
Dafuer muessen nach der OFDM-Demodulation zusaetzlich diese Schritte folgen:

1. Deinterleaving.
2. Depuncturing passend zur Rate.
3. Viterbi-Decoding der DATA-Symbole.
4. Descrambling.
5. Entfernen von SERVICE, TAIL und PAD.
6. MAC-Frame-Pruefung mit FCS.
7. LLC/SNAP, IP, UDP oder TCP parsen.

Praktischer Laborweg:

- Pflichtteil: Burst-Erkennung, Spektrum, Basisband, SIGNAL-Feld, Rate,
  Paketdauer und PSDU-Laenge bestimmen.
- Zusatzteil mit WLAN Toolbox: PSDU/MAC-Frames dekodieren und IP/UDP/TCP-Felder
  extrahieren.
- Zusatzteil ohne WLAN Toolbox: DATA-Dekoder schrittweise als Projektarbeit
  implementieren.

## Moodle-Struktur

### Abschnitt 1: Vorbereitung

Material:

- Kurzskript zu 802.11 OFDM.
- Blockdiagramm: SDR/ADC -> MATLAB -> Basisband -> OFDM -> SIGNAL -> PSDU.
- MATLAB-Projekt `wifianalyzer`.
- Beispielaufnahme oder ein kleiner Chunk.

Aufgaben:

1. Erklaeren Sie den Unterschied zwischen Real-IF und komplexem IQ.
2. Berechnen Sie die Nyquist-Frequenz bei 1 GS/s.
3. Begruenden Sie, warum ein 20-MHz-WiFi-Kanal nach dem Mischen mit etwa
   40 MS/s weiterverarbeitet werden kann.

### Abschnitt 2: Messung

Aufgaben:

1. ESP32 UDP-Test starten.
2. ESP32 TCP-Test starten.
3. Jeweils eine Aufnahme speichern.
4. Dateiname, Abtastrate, Eingangsbereich und ungefaehre Dauer protokollieren.

Abgabe:

- Messprotokoll als PDF.
- Screenshot oder Foto des Messaufbaus.
- Dateiliste mit Groessenangaben.

### Abschnitt 3: MATLAB-Analyse

Aufgaben:

1. Rohdatei mit `split_raw_capture` in Chunks zerlegen.
2. Einen UDP-Chunk und einen TCP-Chunk mit `main.m` analysieren.
3. Uebersichtsplot speichern.
4. SIGNAL-Tabelle interpretieren.
5. UDP und TCP anhand Paketfolge, Burst-Laengen und Datenraten vergleichen.

Abgabe:

- `overview.png`.
- Konsolenausgabe der SIGNAL-Tabelle.
- Kurze Interpretation: erkannte Rate, PSDU-Laenge, Anzahl Bursts,
  Unterschiede zwischen TCP und UDP.

### Abschnitt 4: Auswertung

Leitfragen:

1. Warum ist die erkannte Zwischenfrequenz nicht exakt der erwartete Wert?
2. Woran erkennt man Uebersteuerung in Zeit- und Frequenzdarstellung?
3. Warum braucht TCP oft andere Paketmuster als UDP?
4. Warum ist die Dekodierung von TCP/IP ohne vollstaendige PHY- und MAC-Kette
   nicht moeglich?
5. Welche Rolle spielt das SIGNAL-Feld fuer die weitere Decodierung?

### Bewertungsvorschlag

- 20 Prozent: Messaufbau und Protokoll.
- 25 Prozent: korrektes Einlesen und Chunking.
- 25 Prozent: Spektrum, Burst-Erkennung und Basisbandanalyse.
- 20 Prozent: Interpretation der SIGNAL-Felder.
- 10 Prozent: Reflexion zu Fehlerquellen und Grenzen.

## Musterloesung in Kurzform

1. Datei in Chunks zerlegen.
2. Chunk mit `main.m` analysieren.
3. Erwartete Ergebnisse:
   - deutlicher Peak bei der Zwischenfrequenz,
   - mehrere Burst-Regionen im Zeitbereich,
   - Basisband-IQ nach Tiefpass und Dezimation,
   - SIGNAL-Felder mit plausiblen OFDM-Raten,
   - UDP haeufig gleichmaessigere Paketfolge als TCP.
4. Wenn Payload-Daten benoetigt werden, offenes WLAN aufnehmen oder MATLAB WLAN Toolbox
   bzw. den eingebauten DATA-Dekoder (`recover_psdu_wlan`) nutzen.

## Kurzfassung fuer Laborbericht (Muster)

**Aufgabe:** WiFi-Aussendungen (ESP32, 802.11g/n) mit ADC @ 1 GS/s aufzeichnen und in
MATLAB bis zur Paketebene analysieren.

**Messaufbau:** Real-IF-Aufnahme (~47,8 MHz), ±2 V, Dateien `WIFI_CH1_01`–`03`.

**Signalverarbeitung:**
1. IF-Peak → Basisband (Mixing, 25 MHz LPF, Dezimation auf 20 MS/s).
2. Burst-Erkennung (Hüllkurve, adaptiver Schwellwert, 40 µs Guard).
3. OFDM-Sync (STS am Guard-Offset, LTS-Kanal, CFO/Phasensuche).
4. SIGNAL-Feld (BPSK, Viterbi) → Rate, Modulation, PSDU-Länge.
5. Optional: PSDU/MAC/IP bei gutem Sync und unverschlüsseltem Traffic.

**Ergebnisse (Capture 02, 50 ms):** Mehrere Bursts; kurze (~150 µs) als Steuerframes
übersprungen; bei langen Bursts teils SIGNAL OK (z. B. 48 Mbps, 37 B PSDU). Große
angebliche PSDU-Längen (>2304 B) werden als Sync-Fehler verworfen (`length_exceeds_burst`).
Verschlüsselte Frames: MAC-Header teilweise lesbar, kein UDP-Inhalt ohne Schlüssel.

**Fehlerquellen:** Falsche IF, CFO, zu kurze Bursts, WPA-Verschlüsselung, 802.11b (DSSS).

**Ausblick:** Offene Test-Aufnahme für MAC/IP/UDP; vollständige FCS-Prüfung optional.

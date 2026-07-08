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
| Aufnahmen | `WIFI_CH1_01…03.dat` |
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

## 9. Grenzen und Ausblick

- **WPA/CCMP** verhindert Klartext aus 02/03 — für das Erfolgskriterium
  „lesbarer ESP-Text" ist eine **offene Aufnahme** (`WIFI_CH1_04.dat`) nötig.
- Vorbereitet: `run_open_lab()` + ESP-Beispiel `docs/esp32_open_udp.ino`
  (offener AP, UDP-Klartext).
- Optional: FCS/CRC-Prüfung des MAC-Frames.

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
```

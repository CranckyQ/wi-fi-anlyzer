# Messaufbau — WiFi Analyzer (1 Seite)

**Projekt:** 802.11 b/g/n Aufnahme → MATLAB-Dekodierung bis UDP-Klartext  
**Datum / Ort:** _________________  **Aufgenommen von:** _________________

---

## Signalweg

```
ESP32 (2,4 GHz) → Antenne → Downconverter → IF ~47 MHz → ADC 1 GS/s → .dat (int16) → MATLAB
```

| Stufe | Einstellung | Prüfen |
|-------|-------------|--------|
| WLAN-Kanal | **1** (2,412 GHz) | ☐ |
| Verschlüsselung | **keine** (offenes AP) | ☐ |
| ADC Sample-Rate | **1 GS/s** | ☐ |
| ADC Format | **int16**, ±2 V | ☐ |
| IF im Spektrum | **40–80 MHz** (Lab: ~47,8 MHz) | ☐ |
| SDR/ADC-Zentrum | **2,412 GHz + IF** (nicht nur IF-Peak!) | ☐ |
| Dateiname | `WIFI_CH1_04.dat` (OFDM) oder `13073718.dat` / `13086500.dat` (11b) | ☐ |

---

## Variante A — OFDM + Klartext (Labor-Referenz)

| Komponente | Konfiguration |
|------------|---------------|
| ESP32 | 1×, Firmware `docs/esp32_open_udp.ino` |
| SSID | `ESP_LAB_OPEN`, **kein Passwort** |
| Protokoll | 802.11g (20 MHz) |
| UDP | Broadcast `192.168.4.255:5000`, Text `"Hello from ESP32 - Packet N"` |
| Erfolg in MATLAB | `run_open_lab()` findet Substring `Hello from ESP32` |

**Vor Aufnahme:** Serieller Monitor → AP-IP sichtbar, UDP läuft.

---

## Variante B — 802.11b DSSS (Professor-Pfad)

| Gerät | MODE | Rolle | Firmware |
|-------|------|-------|----------|
| ESP32 #1 | 1 | Access Point `WIFITEST` | `docs/esp32_80211b_main.cpp` (`env:ap`) |
| ESP32 #2 | 2 | UDP-Sender (Hauptsignal für ADC) | `env:tx` |
| ESP32 #3 | 3 | UDP-Empfänger (optional, Kontrolle) | `env:rx` |

| Parameter | Wert |
|-----------|------|
| Protokoll | **`WIFI_PROTOCOL_11B` only** (kein 11g/n!) |
| Kanal | **1** → 2,412 GHz |
| SSID | `WIFITEST`, offen |
| IPs (fest) | AP `192.168.4.1`, TX `192.168.4.2`, RX `192.168.4.3` |
| UDP | Broadcast `192.168.4.255:12345`, Payload **A–Z × 20**, alle **40 ms** |
| Sample-Rate SDR | ≥ **40 MS/s** (Kanal ~22 MHz) |

**Erfolg in MATLAB:**

```matlab
run_dsss_lab('13073718.dat')   % -> ASCII z.B. "TTTT...", FCS OK
run_dsss_verify                % beide Professor-Aufnahmen prüfen
```

---

## Aufnahme-Checkliste (vor dem Speichern)

1. ☐ ESP32 sendet (Serial Monitor: „Connected“, UDP-TX sichtbar)  
2. ☐ Nur **ein** aktives WLAN im Nahbereich (Fremd-APs minimieren)  
3. ☐ **Kein WPA/WPA2** — sonst bleibt Payload in MATLAB verschlüsselt  
4. ☐ Aufnahmedauer ≥ **50 ms** (mind. 50 M Samples @ 1 GS/s)  
5. ☐ IF-Peak in FFT bei erwarteter Frequenz (~47 MHz oder dokumentierter Wert)  
6. ☐ Datei als **little-endian int16** speichern, Pfad notieren  

---

## Typische Fehler (vermeiden)

| Fehler | Folge |
|--------|-------|
| ESP32 auf 11g/n, Decoder erwartet 11b | Preamble-Peak ≈ 0,07, kein PLCP |
| Nur IF-Peak statt 2,412 GHz + IF | Falsches Basisband, kein Klartext |
| WPA aktiv | MAC lesbar, UDP/ASCII verschlüsselt |
| Zu wenig SNR / zu weit weg | Bursts da, aber kein dekodierbares SIGNAL/PLCP |

---

## Mitliefern an Studierende

- [ ] `.dat`-Datei(en) mit obiger Benennung  
- [ ] Kanal, IF-Frequenz, Sample-Rate, ADC-Bereich  
- [ ] ESP32-Modus (11b-only **oder** offenes 11g)  
- [ ] Erwarteter Klartext (`Hello from ESP32` **oder** `A–Z`)  

**Kontakt / Repo:** `wifianalyzer` — Skripte `run_dsss_lab`, `run_dsss_verify`, `run_open_lab`

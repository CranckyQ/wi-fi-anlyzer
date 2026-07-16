# Abgabe — WiFi Analyzer

**Status:** Projektziel erreicht (Schritt 7).  
Der vom ESP32 gesendete Text ist aus der echten Funkaufnahme lesbar.

---

## Für den Professor (Live-Demo, ~2 Minuten)

In MATLAB:

```matlab
cd('…\wifianalyzer')   % bzw. Abgabe_WiFi_Analyzer
run_dsss_verify
```

Erwartete Ausgabe:

```text
*** Projektziel erreicht: Der vom ESP gesendete Text ist lesbar. ***
VERIFY OK — DSSS-Kette funktionsfaehig
```

Gezeigte Klartexte (Auszug):

| Datei | Inhalt |
|---|---|
| `13073718.dat` | `TTTT…`, `UUUU…`, Beacon SSID `WIFITEST` |
| `13086500.dat` | `PPPP…`, `QQQQ…`, `RRRR…`, Beacon `WIFITEST` |

Alle langen Frames: **FCS OK**, `Protected = 0`.

---

## Was abgeben / zeigen

| Datei / Ordner | Rolle |
|---|---|
| `docs/ergebnisse.md` | Laborbericht — **Abschnitt 9** = Erfolgskriterium |
| `docs/DSSS_802_11b.md` | Technische Herleitung DSSS |
| `docs/messaufbau.md` | Messaufbau |
| `run_dsss_lab.m` + `config_dsss.m` + `src/*dsss*` | DSSS-Kette |
| `results/dsss_constellation_*.png` | Konstellationen |
| `data/13073718.dat`, `data/13086500.dat` | Professor-Aufnahmen |

Optional (OFDM-Teil der PDF-Schritte 1–6):

```matlab
run_demo('02', true)
selftest_ascii_loopback
```

---

## Kurzfazit (1 Satz)

Aus den 802.11b-Aufnahmen (`500 MS/s`, `fc ≈ 75 MHz`) wird der unverschlüsselte ESP-UDP-Text inkl. korrekter FCS gelesen — Schritt 7 ist erfüllt.

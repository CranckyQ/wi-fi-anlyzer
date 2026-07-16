/* ==========================================================================
 *  esp32_open_udp.ino  —  Open-WiFi Lab Sender für wifianalyzer (Capture 04)
 * ==========================================================================
 *
 *  ZWECK
 *  -----
 *  Erzeugt UNVERSCHLÜSSELTEN 802.11g-OFDM-Verkehr mit lesbarem ASCII-Text,
 *  damit die MATLAB-Kette (Demod -> PSDU -> MAC -> IP/UDP -> ASCII) den Text
 *  aus einer echten Funkaufnahme zurückgewinnen kann.
 *
 *  Gegenstück in MATLAB:  run_open_lab()   ->  data/WIFI_CH1_04.dat
 *  Erwarteter Substring:  "Hello from ESP32"   (siehe config.m)
 *
 *  ROLLEN
 *  ------
 *  ROLE_AP_SENDER  : macht einen OFFENEN AP auf und sendet UDP-Broadcast.
 *                    Funktioniert allein — kein zweiter ESP nötig.
 *  ROLE_STA_RECEIVER : optional, zweiter ESP. Verbindet sich und gibt den
 *                    empfangenen Text auf der seriellen Konsole aus.
 *                    -> belegt "ein ESP schickt an den anderen".
 *
 *  WARUM DIE EINSTELLUNGEN SO SIND
 *  -------------------------------
 *  1) OFFENER AP (kein Passwort) -> kein WPA/CCMP -> Payload im Klartext.
 *     Genau das, was bei Capture 02/03 fehlte.
 *  2) PROTOKOLL 11G/11N (kein 11B) -> OFDM statt DSSS/CCK.
 *     Der MATLAB-Code kann nur OFDM demodulieren.
 *  3) FESTE RATE 6 Mbps (BPSK 1/2) -> zwei Vorteile:
 *       - robusteste Modulation, geringster SNR-Bedarf
 *       - langer Burst (~500 us) -> über cfg.demod_min_burst_us = 300
 *  4) PAYLOAD ~300 Bytes -> Burst-Dauer sicher über der 300-us-Schwelle.
 *  5) SENDEINTERVALL 3 ms -> im 50-ms-Aufnahmefenster (cfg.num_samples =
 *     50e6 @ 1 GS/s) landen ~15 Pakete. Reichlich Auswahl.
 *  6) KANAL 1 -> passt zum Dateinamen WIFI_CH1_*.dat und zur IF-Einstellung.
 *
 *  HARDWARE / BUILD
 *  ----------------
 *  Board: ESP32 Dev Module (Arduino-ESP32 Core 2.x oder 3.x)
 *  Serial Monitor: 115200 Baud
 *
 *  RECHTLICHER HINWEIS
 *  -------------------
 *  Nur im eigenen Laboraufbau mit eigenen Geräten verwenden. Das Mitschneiden
 *  fremder WLANs ist unzulässig.
 * ========================================================================== */

#include <WiFi.h>
#include <WiFiUdp.h>
#include <esp_wifi.h>

/* --------------------------------------------------------------------------
 *  ROLLE WÄHLEN — genau eine Zeile aktiv lassen
 * -------------------------------------------------------------------------- */
#define ROLE_AP_SENDER
// #define ROLE_STA_RECEIVER

/* --------------------------------------------------------------------------
 *  Gemeinsame Parameter
 * -------------------------------------------------------------------------- */
static const char *SSID_OPEN   = "ESP_LAB_OPEN";   // KEIN Passwort -> offen
static const uint8_t WIFI_CHAN = 1;                // Kanal 1 (WIFI_CH1_*.dat)
static const uint16_t UDP_PORT = 5000;             // Zielport (wie im Loopback)
static const uint16_t SRC_PORT = 4210;             // Quellport (wie im Loopback)

/* Muss den Substring aus config.m enthalten: cfg.open_lab_expected_text */
static const char *MAGIC_TEXT  = "Hello from ESP32";

/* Payload-Größe: ~300 B -> Burst ~500 us bei 6 Mbps -> über 300-us-Schwelle */
static const size_t PAYLOAD_LEN = 300;

/* Sendeintervall in Millisekunden */
static const uint32_t TX_INTERVAL_MS = 3;

WiFiUDP udp;

/* ==========================================================================
 *  PHY-Einstellungen: OFDM erzwingen, DSSS/802.11b abschalten
 * ========================================================================== */
static void forceOfdmPhy(wifi_interface_t iface)
{
  /* 11B deaktivieren -> niedrigste Basisrate wird 6 Mbps OFDM statt 1 Mbps DSSS.
     Ohne das schickt der AP Broadcasts gerne mit 1 Mbps DSSS raus, und der
     MATLAB-OFDM-Demodulator sieht davon nichts Brauchbares. */
  esp_err_t e1 = esp_wifi_set_protocol(iface, WIFI_PROTOCOL_11G | WIFI_PROTOCOL_11N);
  Serial.printf("  set_protocol(11G|11N) : %s\n", esp_err_to_name(e1));

  /* Feste Rate 6 Mbps (BPSK, R=1/2).
     ACHTUNG: esp_wifi_internal_set_fix_rate ist eine interne API. Je nach
     Core-Version heißt sie anders oder fehlt. Wenn der Build hier scheitert:
     diesen Block auskommentieren — set_protocol oben reicht meist schon,
     dann wählt der Ratenalgorithmus selbst eine OFDM-Rate (6..54 Mbps). */
#if __has_include(<esp_private/wifi.h>) || 1
  extern esp_err_t esp_wifi_internal_set_fix_rate(wifi_interface_t ifx,
                                                  bool en,
                                                  wifi_phy_rate_t rate);
  esp_err_t e2 = esp_wifi_internal_set_fix_rate(iface, true, WIFI_PHY_RATE_6M);
  Serial.printf("  fix_rate(6 Mbps BPSK) : %s\n", esp_err_to_name(e2));
  if (e2 != ESP_OK) {
    Serial.println("  -> Rate nicht fixiert. Nicht schlimm: Rate kommt ohnehin");
    Serial.println("     aus dem SIGNAL-Feld. Aber Burst wird evtl. kuerzer.");
  }
#endif
}

/* ==========================================================================
 *  Payload bauen: Magic-Text vorn, Zaehler, dann Fuellmuster
 * ========================================================================== */
static size_t buildPayload(char *buf, size_t buflen, uint32_t counter)
{
  /* Kopf: enthaelt den Substring, auf den run_open_lab() prueft */
  int n = snprintf(buf, buflen, "%s - Packet %lu - ",
                   MAGIC_TEXT, (unsigned long)counter);
  if (n < 0) return 0;
  size_t pos = (size_t)n;

  /* Fuellung: druckbares, wiedererkennbares ASCII-Muster.
     Kein zufaelliger Binaermuell — im MATLAB-Hexdump soll man sofort sehen,
     dass der Klartext angekommen ist. */
  const char *filler = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ";
  size_t flen = strlen(filler);
  while (pos < buflen - 1) {
    buf[pos] = filler[(pos) % flen];
    pos++;
  }
  buf[pos] = '\0';
  return pos;
}

/* ==========================================================================
 *  ROLLE 1 — Offener AP + UDP-Broadcast-Sender
 * ========================================================================== */
#ifdef ROLE_AP_SENDER

static uint32_t tx_counter = 0;
static char payload[PAYLOAD_LEN + 1];
static IPAddress bcastIp;

void setup()
{
  Serial.begin(115200);
  delay(500);
  Serial.println();
  Serial.println("=== ESP32 Open-WiFi Lab — AP / UDP-Sender ===");

  /* Offener AP: softAP(ssid) OHNE Passwort-Argument.
     Sobald hier ein Passwort steht, ist WPA aktiv und die Payload
     verschluesselt -> genau das Problem von Capture 02/03. */
  WiFi.mode(WIFI_AP);
  bool ok = WiFi.softAP(SSID_OPEN, NULL, WIFI_CHAN, 0 /*nicht versteckt*/, 4);
  Serial.printf("  softAP(\"%s\") offen : %s\n", SSID_OPEN, ok ? "OK" : "FEHLER");
  Serial.printf("  Kanal                : %u\n", WIFI_CHAN);

  forceOfdmPhy(WIFI_IF_AP);

  IPAddress ip = WiFi.softAPIP();               // typ. 192.168.4.1
  bcastIp = IPAddress(ip[0], ip[1], ip[2], 255); // typ. 192.168.4.255
  Serial.printf("  AP-IP                : %s\n", ip.toString().c_str());
  Serial.printf("  Broadcast-Ziel       : %s:%u\n",
                bcastIp.toString().c_str(), UDP_PORT);

  udp.begin(SRC_PORT);

  size_t len = buildPayload(payload, sizeof(payload), 0);
  Serial.printf("  Payload-Laenge       : %u B\n", (unsigned)len);
  Serial.printf("  Sendeintervall       : %lu ms\n", (unsigned long)TX_INTERVAL_MS);
  Serial.println();
  Serial.println("  Sende jetzt. Aufnahme starten -> data/WIFI_CH1_04.dat");
  Serial.println("  Danach in MATLAB:  quick_check('04')  dann  run_open_lab()");
  Serial.println();
}

void loop()
{
  size_t len = buildPayload(payload, sizeof(payload), tx_counter);

  udp.beginPacket(bcastIp, UDP_PORT);
  udp.write((const uint8_t *)payload, len);
  udp.endPacket();

  tx_counter++;

  /* Alle 200 Pakete ein Lebenszeichen — nicht oefter, sonst bremst
     die serielle Ausgabe den Sendetakt aus. */
  if ((tx_counter % 200) == 0) {
    Serial.printf("  TX %lu Pakete gesendet\n", (unsigned long)tx_counter);
  }

  delay(TX_INTERVAL_MS);
}

#endif /* ROLE_AP_SENDER */

/* ==========================================================================
 *  ROLLE 2 — Zweiter ESP: verbindet sich und liest den Text mit
 *  (optional, belegt die ESP-zu-ESP-Kommunikation)
 * ========================================================================== */
#ifdef ROLE_STA_RECEIVER

static char rxbuf[600];

void setup()
{
  Serial.begin(115200);
  delay(500);
  Serial.println();
  Serial.println("=== ESP32 Open-WiFi Lab — STA / UDP-Empfaenger ===");

  WiFi.mode(WIFI_STA);
  WiFi.begin(SSID_OPEN);   // offener AP -> kein Passwort

  Serial.printf("  Verbinde mit \"%s\" ", SSID_OPEN);
  while (WiFi.status() != WL_CONNECTED) {
    delay(250);
    Serial.print(".");
  }
  Serial.println(" verbunden.");
  Serial.printf("  Eigene IP            : %s\n", WiFi.localIP().toString().c_str());

  forceOfdmPhy(WIFI_IF_STA);

  udp.begin(UDP_PORT);
  Serial.printf("  Lausche auf UDP-Port : %u\n\n", UDP_PORT);
}

void loop()
{
  int sz = udp.parsePacket();
  if (sz > 0) {
    int n = udp.read(rxbuf, sizeof(rxbuf) - 1);
    if (n > 0) {
      rxbuf[n] = '\0';
      /* Nur die ersten 48 Zeichen — der Rest ist Fuellmuster */
      Serial.printf("  RX %d B von %s : \"%.48s...\"\n",
                    n, udp.remoteIP().toString().c_str(), rxbuf);
    }
  }
}

#endif /* ROLE_STA_RECEIVER */

/*
 * esp32_open_udp.ino — Lab-Sender für wifianalyzer (OFFENES WLAN, kein WPA)
 *
 * Ziel: UDP-Klartext "Hello from ESP32 - Packet N" → in MATLAB als ASCII lesbar
 *
 * Setup:
 *   1. ESP32 flashen (Arduino IDE, Board ESP32)
 *   2. Serieller Monitor: IP notieren
 *   3. ADC/SDR während UDP-Sendung aufzeichnen → WIFI_CH1_04.dat
 *   4. MATLAB: run_open_lab()
 *
 * WICHTIG: Kein WPA — sonst bleibt Payload verschlüsselt (CCMP).
 */

#include <WiFi.h>
#include <WiFiUdp.h>

// --- Access Point (offen, kein Passwort) ---
const char* AP_SSID     = "ESP_LAB_OPEN";
const char* AP_PASSWORD = "";          // leer = offen

// --- UDP Ziel (Broadcast im AP-Netz) ---
const char* UDP_TARGET  = "192.168.4.255";
const uint16_t UDP_PORT = 5000;

WiFiUDP udp;
uint32_t counter = 0;

void setup() {
  Serial.begin(115200);
  delay(500);

  // Nur 802.11g/n (kein 802.11b) — im Arduino-ESP32 ggf. über sdkconfig;
  // alternativ am Router/AP erzwingen. Für Lab oft ausreichend.

  Serial.println("Starting open AP...");
  WiFi.mode(WIFI_AP);
  WiFi.softAP(AP_SSID, AP_PASSWORD);   // leeres PW = offenes Netz

  IPAddress ip = WiFi.softAPIP();
  Serial.print("AP IP: ");
  Serial.println(ip);
  Serial.println("SSID: ESP_LAB_OPEN (OPEN — no encryption)");
  Serial.println("Sending UDP every 100 ms...");
}

void loop() {
  char msg[80];
  snprintf(msg, sizeof(msg), "Hello from ESP32 - Packet %lu", (unsigned long)counter);

  udp.beginPacket(UDP_TARGET, UDP_PORT);
  udp.write((uint8_t*)msg, strlen(msg));
  udp.endPacket();

  Serial.println(msg);
  counter++;
  delay(100);   // 10 Pakete/s — gut sichtbar in Envelope
}

/*
 * Alternative: Station-Mode zu offenem Router
 * -------------------------------------------
 * const char* STA_SSID = "YourOpenRouter";
 * const char* STA_PASS = "";
 * WiFi.mode(WIFI_STA);
 * WiFi.begin(STA_SSID, STA_PASS);
 * while (WiFi.status() != WL_CONNECTED) { delay(200); Serial.print('.'); }
 */

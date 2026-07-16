// MODE 1: Access Point  — one ESP32 acts as 802.11 infrastructure AP
// MODE 2: STA TX        — connects to AP and sends UDP bursts (primary signal for SDR capture)
// MODE 3: STA RX        — connects to AP and prints received UDP (logging / debug)
//
// Three-device setup: flash env:ap → env:tx → env:rx from PlatformIO.
// All three COM ports are configured in platformio.ini.
// The SDR captures passively alongside the hardware RX.
//
// SDR capture parameters (802.11b):
//   Center freq : channel 1 = 2.412 GHz | channel 6 = 2.437 GHz | channel 11 = 2.462 GHz
//   Sample rate : >= 40 Msps  (802.11b occupies ~22 MHz)
//   Format      : IQ complex (float32 or int16)

// MODE is injected by platformio.ini build_flags (-DMODE=N).
// The fallback below is only used if you compile outside PlatformIO.
#ifndef MODE
#define MODE 1
#endif

#include <WiFi.h>
#include <WiFiUdp.h>
#include "esp_wifi.h"

// ====== CONFIGURABLE PARAMETERS ======

const char *ap_ssid = "WIFITEST"; // Open network, no WPA/WEP
const int CHANNEL = 1;            // 1 = 2.412 GHz  (use 1, 6, or 11)
const int UDP_PORT = 12345;

// Protocol mask for SDR capture:
//   WIFI_PROTOCOL_11B              -> 802.11b only (DSSS, DBPSK/DQPSK/CCK) — simplest, start here
//   WIFI_PROTOCOL_11B|11G          -> 802.11b+g   (adds OFDM)
//   WIFI_PROTOCOL_11B|11G|11N      -> 802.11b+g+n
const uint8_t WIFI_PROTO = WIFI_PROTOCOL_11B;

// Fixed IPs — avoids DHCP exchange frames in the SDR capture
// AP always occupies 192.168.4.1 on ESP32 SoftAP
IPAddress IP_AP(192, 168, 4, 1);
IPAddress IP_TX(192, 168, 4, 2); // MODE 2 device
IPAddress IP_RX(192, 168, 4, 3); // MODE 3 device
IPAddress SUBNET(255, 255, 255, 0);

// Broadcast to the whole AP subnet so both a hardware RX and the SDR see the frames
const char *UDP_TARGET = "192.168.4.255";

WiFiUDP udp;

// ── helpers ──────────────────────────────────────────────────────────────────

static void printProto(uint8_t p)
{
    if (p == WIFI_PROTOCOL_11B)
        Serial.println("802.11b only (DSSS)");
    else if (p == (WIFI_PROTOCOL_11B | WIFI_PROTOCOL_11G))
        Serial.println("802.11b+g");
    else if (p == (WIFI_PROTOCOL_11B | WIFI_PROTOCOL_11G | WIFI_PROTOCOL_11N))
        Serial.println("802.11b+g+n");
    else
        Serial.printf("protocol mask 0x%02X\n", p);
}

// ── setup ─────────────────────────────────────────────────────────────────────

void setup()
{
    Serial.begin(115200);
    delay(1000);
    Serial.println("\n=== ESP32 SDR WiFi Capture Helper ===");

#if MODE == 1
    // ----- ACCESS POINT -----
    WiFi.mode(WIFI_AP);
    // Must set protocol after WiFi.mode() and before softAP()
    esp_wifi_set_protocol(WIFI_IF_AP, WIFI_PROTO);
    // Disable power-save: keeps AP response timing deterministic in the capture
    esp_wifi_set_ps(WIFI_PS_NONE);
    // nullptr password = open network (no encryption)
    WiFi.softAP(ap_ssid, nullptr, CHANNEL);

    Serial.printf("SSID      : %s\n", ap_ssid);
    Serial.printf("AP IP     : %s\n", WiFi.softAPIP().toString().c_str());
    Serial.printf("Channel   : %d  (%.3f GHz)\n", CHANNEL, 2.407 + 0.005 * CHANNEL);
    Serial.print("Protocol  : ");
    printProto(WIFI_PROTO);
    Serial.println("Encryption: none (open)");
    Serial.println("Waiting for stations...");

#elif MODE == 2
    // ----- STA TRANSMITTER -----
    WiFi.mode(WIFI_STA);
    esp_wifi_set_protocol(WIFI_IF_STA, WIFI_PROTO);
    esp_wifi_set_ps(WIFI_PS_NONE); // No power-save: prevents irregular TX gaps
    // Fix IP before begin() to skip DHCP — fewer management frames in capture
    WiFi.config(IP_TX, IP_AP, SUBNET);
    // Pass only SSID for open network (empty-string password causes issues on some core versions)
    WiFi.begin(ap_ssid);

    Serial.printf("Connecting to '%s'", ap_ssid);
    while (WiFi.status() != WL_CONNECTED)
    {
        delay(500);
        Serial.print(".");
    }
    Serial.println("\nConnected.");
    Serial.printf("Local IP  : %s\n", WiFi.localIP().toString().c_str());
    Serial.print("Protocol  : ");
    printProto(WIFI_PROTO);
    Serial.printf("TX target : %s:%d  every 40 ms\n", UDP_TARGET, UDP_PORT);

#elif MODE == 3
    // ----- STA RECEIVER (verification; SDR replaces this role) -----
    WiFi.mode(WIFI_STA);
    esp_wifi_set_protocol(WIFI_IF_STA, WIFI_PROTO);
    esp_wifi_set_ps(WIFI_PS_NONE);
    WiFi.config(IP_RX, IP_AP, SUBNET);
    WiFi.begin(ap_ssid);

    Serial.printf("Connecting to '%s'", ap_ssid);
    while (WiFi.status() != WL_CONNECTED)
    {
        delay(500);
        Serial.print(".");
    }
    Serial.println("\nConnected.");
    Serial.printf("Local IP  : %s\n", WiFi.localIP().toString().c_str());
    Serial.print("Protocol  : ");
    printProto(WIFI_PROTO);
    udp.begin(UDP_PORT);
    Serial.printf("Listening on UDP port %d\n", UDP_PORT);

#endif
}

// ── loop ──────────────────────────────────────────────────────────────────────

void loop()
{

#if MODE == 1
    // Print connected station count every 2 seconds
    // (tcpip_adapter per-station IP lookup is deprecated since core 2.0; count is sufficient)
    static unsigned long lastPrint = 0;
    if (millis() - lastPrint >= 2000)
    {
        lastPrint = millis();
        Serial.printf("Stations connected: %u\n", WiFi.softAPgetStationNum());
    }

#elif MODE == 2
    // Transmit a 20-byte UDP payload filled with a single repeating ASCII character (A–Z).
    // The cycling character makes each packet visually distinct in Wireshark / MATLAB hex dumps
    // while keeping the modulation pattern simple for the demodulator.
    static uint8_t ch = 'A';
    uint8_t payload[20];
    memset(payload, ch, sizeof(payload));

    udp.beginPacket(UDP_TARGET, UDP_PORT);
    udp.write(payload, sizeof(payload));
    udp.endPacket();

    Serial.printf("TX: '%c' x20\n", ch);
    ch = (ch >= 'Z') ? 'A' : ch + 1;
    delay(40); // ~25 packets/sec

#elif MODE == 3
    int pktSize = udp.parsePacket();
    if (pktSize > 0)
    {
        char buf[257] = {};
        int len = udp.read(buf, sizeof(buf) - 1);
        Serial.printf("RX %d bytes from %s: [%.*s]\n",
                      len, udp.remoteIP().toString().c_str(), len, buf);
    }
    delay(5);

#endif
}

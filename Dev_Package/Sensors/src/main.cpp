/*
 * Medical Eye Scanner - RAW STREAMING VERSION with AS7341
 * Streams raw IR/RED samples at high frequency for FFT processing
 * NOW WITH AS7341 SPECTRAL SENSOR SUPPORT!
 * DUAL CONNECTIVITY: BLE + WiFi WebSocket
 * 
 * Sensors:
 * - MAX30102: Hemoglobin, SpO2, Heart Rate (50Hz streaming)
 * - AS7341: 8-channel spectral color sensor (10Hz)
 * 
 * Connectivity:
 * - BLE: Primary connection (low power)
 * - WiFi: Fallback via WebSocket (when BLE fails)
 * 
 * Packet formats:
 * - MAX: [IR (4B)][RED (4B)][timestamp (4B)] = 12 bytes @ 50Hz
 * - Spectral: [F1-F8 (8x2B)][Clear (2B)][NIR (2B)] = 20 bytes @ 10Hz
 */

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <Wire.h>
#include "MAX30105.h"
#include <Adafruit_AS7341.h>

// WiFi includes
#include <WiFi.h>
#include <WebSocketsServer.h>
#include <ESPmDNS.h>

// BLE Configuration
#define SERVICE_UUID        "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define MAX_CHAR_UUID       "beb5483e-36e1-4688-b7f5-ea07361b26a8"
#define SPECTRAL_CHAR_UUID  "beb5483e-36e1-4688-b7f5-ea07361b26a9"
#define CONTROL_CHAR_UUID   "beb5483e-36e1-4688-b7f5-ea07361b26aa"

// WiFi Configuration - Access Point Mode
// WiFi credentials live in secrets.h (git-ignored). Copy secrets.example.h -> secrets.h
#include "secrets.h"
#define WEBSOCKET_PORT 81
#define MDNS_NAME "medicaleye"

// Hardware
#define I2C_SDA 21
#define I2C_SCL 22
#define LED_PIN 2

// Sampling rates
#define MAX_SAMPLE_RATE_MS 20       // 50 Hz for MAX30102
#define SPECTRAL_SAMPLE_RATE_MS 100 // 10 Hz for AS7341

// Objects
MAX30105 maxSensor;
Adafruit_AS7341 as7341;
BLEServer* pServer = nullptr;
BLECharacteristic* pMaxCharacteristic = nullptr;
BLECharacteristic* pSpectralCharacteristic = nullptr;
BLECharacteristic* pControlCharacteristic = nullptr;

// WiFi WebSocket
WebSocketsServer webSocket = WebSocketsServer(WEBSOCKET_PORT);

// State
volatile bool bleConnected = false;
volatile bool wifiClientConnected = false;
bool maxSensorAvailable = false;
bool spectralSensorAvailable = false;
unsigned long lastMaxSampleTime = 0;
unsigned long lastSpectralSampleTime = 0;
unsigned long sampleCount = 0;

// ═══════════════════════════════════════════════════════════════════════════
// WebSocket Event Handler
// ═══════════════════════════════════════════════════════════════════════════
void webSocketEvent(uint8_t num, WStype_t type, uint8_t * payload, size_t length) {
  switch(type) {
    case WStype_DISCONNECTED:
      Serial.printf("[WS] Client %u disconnected\n", num);
      wifiClientConnected = false;
      break;
    case WStype_CONNECTED:
      {
        IPAddress ip = webSocket.remoteIP(num);
        Serial.printf("[WS] Client %u connected from %s\n", num, ip.toString().c_str());
        wifiClientConnected = true;
        // Send welcome message
        webSocket.sendTXT(num, "{\"type\":\"connected\",\"device\":\"MedicalEyeScanner\"}");
      }
      break;
    case WStype_TEXT:
      Serial.printf("[WS] Received: %s\n", payload);
      break;
    case WStype_BIN:
      break;
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Send data via both BLE and WiFi
// ═══════════════════════════════════════════════════════════════════════════
void sendMaxData(uint8_t* packet, size_t len, uint32_t ir, uint32_t red) {
  // Send via BLE
  if (bleConnected) {
    pMaxCharacteristic->setValue(packet, len);
    pMaxCharacteristic->notify();
  }
  
  // Send via WebSocket (JSON format for easier parsing)
  if (wifiClientConnected) {
    char json[128];
    snprintf(json, sizeof(json), "{\"type\":\"max\",\"ir\":%lu,\"red\":%lu,\"ts\":%lu}", 
             ir, red, millis());
    webSocket.broadcastTXT(json);
  }
}

void sendSpectralData(uint8_t* packet, size_t len, uint16_t* channels) {
  // Send via BLE
  if (bleConnected) {
    pSpectralCharacteristic->setValue(packet, len);
    pSpectralCharacteristic->notify();
  }
  
  // Send via WebSocket (JSON format)
  if (wifiClientConnected) {
    char json[256];
    snprintf(json, sizeof(json), 
      "{\"type\":\"spectral\",\"f1\":%u,\"f2\":%u,\"f3\":%u,\"f4\":%u,\"f5\":%u,\"f6\":%u,\"f7\":%u,\"f8\":%u,\"clear\":%u,\"nir\":%u}",
      channels[0], channels[1], channels[2], channels[3], channels[4],
      channels[5], channels[6], channels[7], channels[8], channels[9]);
    webSocket.broadcastTXT(json);
  }
}

// BLE Callbacks
class ServerCallbacks: public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) {
    bleConnected = true;
    sampleCount = 0;
    Serial.println("✓ BLE Connected - Streaming raw samples");
  }
  void onDisconnect(BLEServer* pServer) {
    bleConnected = false;
    Serial.println("BLE Disconnected");
    delay(500);
    BLEDevice::startAdvertising();
  }
};

void setup() {
  Serial.begin(115200);
  delay(1000);
  
  Serial.println("\n");
  Serial.println("╔══════════════════════════════════════════════════════════════╗");
  Serial.println("║   MEDICAL EYE SCANNER - DUAL CONNECTIVITY                    ║");
  Serial.println("║   BLE + WiFi WebSocket Fallback                               ║");
  Serial.println("╠══════════════════════════════════════════════════════════════╣");
  Serial.println("║   MAX30102: 50Hz raw IR/RED for Hb/SpO2                       ║");
  Serial.println("║   AS7341: 10Hz 8-channel spectral for R/G/B                   ║");
  Serial.println("╚══════════════════════════════════════════════════════════════╝\n");

  pinMode(LED_PIN, OUTPUT);

  // Initialize I2C
  Wire.begin(I2C_SDA, I2C_SCL);
  Wire.setClock(400000);
  Serial.println("I2C: 400kHz");

  // ═══════════════════════════════════════════════════════════════════════════
  // Initialize MAX30102
  // ═══════════════════════════════════════════════════════════════════════════
  if (maxSensor.begin(Wire, I2C_SPEED_FAST)) {
    Serial.println("✓ MAX30102 OK");
    maxSensor.setup(60, 1, 2, 50, 411, 4096);
    maxSensor.setPulseAmplitudeRed(0x30);
    maxSensor.setPulseAmplitudeIR(0x1A);
    maxSensor.setPulseAmplitudeGreen(0);
    maxSensorAvailable = true;
  } else {
    Serial.println("✗ MAX30102 NOT FOUND");
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Initialize AS7341 Spectral Sensor
  // ═══════════════════════════════════════════════════════════════════════════
  if (as7341.begin()) {
    Serial.println("✓ AS7341 OK");
    as7341.setATIME(100);
    as7341.setASTEP(999);
    as7341.setGain(AS7341_GAIN_64X);
    as7341.enableLED(true);
    as7341.setLEDCurrent(10);
    spectralSensorAvailable = true;
    Serial.println("  → Gain: 64x, LED: ON @ 10mA");
  } else {
    Serial.println("✗ AS7341 NOT FOUND");
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Initialize WiFi Access Point
  // ═══════════════════════════════════════════════════════════════════════════
  WiFi.mode(WIFI_AP);
  WiFi.softAP(WIFI_SSID, WIFI_PASSWORD);
  IPAddress IP = WiFi.softAPIP();
  Serial.printf("✓ WiFi AP Started: %s\n", WIFI_SSID);
  Serial.printf("  → IP: %s\n", IP.toString().c_str());
  Serial.printf("  → WebSocket: ws://%s:%d\n", IP.toString().c_str(), WEBSOCKET_PORT);
  
  // Start mDNS
  if (MDNS.begin(MDNS_NAME)) {
    MDNS.addService("ws", "tcp", WEBSOCKET_PORT);
    Serial.printf("  → mDNS: %s.local\n", MDNS_NAME);
  }
  
  // Start WebSocket server
  webSocket.begin();
  webSocket.onEvent(webSocketEvent);
  Serial.println("✓ WebSocket Server Started");

  // ═══════════════════════════════════════════════════════════════════════════
  // Initialize BLE
  // ═══════════════════════════════════════════════════════════════════════════
  BLEDevice::init("MedicalEyeScanner");
  pServer = BLEDevice::createServer();
  pServer->setCallbacks(new ServerCallbacks());
  
  BLEService *pService = pServer->createService(SERVICE_UUID);
  
  pMaxCharacteristic = pService->createCharacteristic(
    MAX_CHAR_UUID,
    BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY
  );
  pMaxCharacteristic->addDescriptor(new BLE2902());
  
  pSpectralCharacteristic = pService->createCharacteristic(
    SPECTRAL_CHAR_UUID,
    BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY
  );
  pSpectralCharacteristic->addDescriptor(new BLE2902());
  
  pControlCharacteristic = pService->createCharacteristic(
    CONTROL_CHAR_UUID,
    BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE
  );
  
  pService->start();
  BLEDevice::startAdvertising();
  
  Serial.println("✓ BLE Advertising");
  Serial.println("\n=== DUAL CONNECTIVITY READY ===");
  Serial.printf("BLE:  MedicalEyeScanner\n");
  Serial.printf("WiFi: %s\n", WIFI_SSID);
  Serial.printf("WS:   ws://%s:%d\n", IP.toString().c_str(), WEBSOCKET_PORT);
  Serial.println("");
}

void loop() {
  // Handle WebSocket events
  webSocket.loop();
  
  // Skip if no connection
  if (!bleConnected && !wifiClientConnected) {
    delay(50);
    return;
  }

  unsigned long now = millis();

  // ═══════════════════════════════════════════════════════════════════════════
  // MAX30102 Streaming (50Hz)
  // ═══════════════════════════════════════════════════════════════════════════
  if (maxSensorAvailable && now - lastMaxSampleTime >= MAX_SAMPLE_RATE_MS) {
    lastMaxSampleTime = now;

    maxSensor.check();
    if (maxSensor.available()) {
      uint32_t ir = maxSensor.getIR();
      uint32_t red = maxSensor.getRed();
      maxSensor.nextSample();

      bool fingerOn = ir > 50000;
      digitalWrite(LED_PIN, fingerOn ? HIGH : LOW);

      // Pack: [IR 4B][RED 4B][timestamp 4B] = 12 bytes
      uint8_t packet[12];
      uint32_t timestamp = now;
      memcpy(packet + 0, &ir, 4);
      memcpy(packet + 4, &red, 4);
      memcpy(packet + 8, &timestamp, 4);

      sendMaxData(packet, 12, ir, red);
      
      sampleCount++;

      // Debug every 50 samples (1 second)
      if (sampleCount % 50 == 0) {
        Serial.printf("[MAX] IR=%lu RED=%lu finger=%s (BLE:%d WS:%d)\n", 
                      ir, red, fingerOn ? "YES" : "NO", bleConnected, wifiClientConnected);
      }
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // AS7341 Spectral Reading (10Hz)
  // ═══════════════════════════════════════════════════════════════════════════
  if (spectralSensorAvailable && now - lastSpectralSampleTime >= SPECTRAL_SAMPLE_RATE_MS) {
    lastSpectralSampleTime = now;

    if (as7341.readAllChannels()) {
      uint16_t channels[10];
      
      channels[0] = as7341.getChannel(AS7341_CHANNEL_415nm_F1);
      channels[1] = as7341.getChannel(AS7341_CHANNEL_445nm_F2);
      channels[2] = as7341.getChannel(AS7341_CHANNEL_480nm_F3);
      channels[3] = as7341.getChannel(AS7341_CHANNEL_515nm_F4);
      channels[4] = as7341.getChannel(AS7341_CHANNEL_555nm_F5);
      channels[5] = as7341.getChannel(AS7341_CHANNEL_590nm_F6);
      channels[6] = as7341.getChannel(AS7341_CHANNEL_630nm_F7);
      channels[7] = as7341.getChannel(AS7341_CHANNEL_680nm_F8);
      channels[8] = as7341.getChannel(AS7341_CHANNEL_CLEAR);
      channels[9] = as7341.getChannel(AS7341_CHANNEL_NIR);

      // Pack for BLE
      uint8_t spectralPacket[20];
      for (int i = 0; i < 10; i++) {
        spectralPacket[i * 2] = channels[i] & 0xFF;
        spectralPacket[i * 2 + 1] = (channels[i] >> 8) & 0xFF;
      }

      sendSpectralData(spectralPacket, 20, channels);

      // Debug every 10 samples (1 second)
      static uint32_t spectralCount = 0;
      spectralCount++;
      if (spectralCount % 10 == 0) {
        uint16_t red = channels[6];
        uint16_t green = channels[3];
        uint16_t blue = channels[1];
        Serial.printf("[AS7341] R=%u G=%u B=%u (Clear=%u)\n", red, green, blue, channels[8]);
      }
    }
  }
}

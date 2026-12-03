/**
 * I2C Scanner for ESP32
 * 
 * Scans all I2C addresses (0x01 - 0x7F) and reports found devices.
 * 
 * Expected devices:
 *   - MAX30102: 0x57 (pulse oximeter/heart rate sensor)
 *   - AS7341:   0x39 (spectral sensor - if connected)
 * 
 * Wiring for ESP32 DEVKIT V1:
 *   SDA = GPIO21
 *   SCL = GPIO22
 *   VCC = 3.3V
 *   GND = GND
 */

#include <Arduino.h>
#include <Wire.h>

void setup() {
    Serial.begin(115200);
    delay(2000);  // Wait for serial to initialize
    
    Serial.println();
    Serial.println("╔══════════════════════════════════════════════════════╗");
    Serial.println("║           ESP32 I2C SCANNER - DIAGNOSTIC             ║");
    Serial.println("╠══════════════════════════════════════════════════════╣");
    Serial.println("║  Expected: 0x57 (MAX30102)                           ║");
    Serial.println("║  Optional: 0x39 (AS7341)                             ║");
    Serial.println("╚══════════════════════════════════════════════════════╝");
    Serial.println();
    
    // Initialize I2C with explicit pins
    Wire.begin(21, 22);  // SDA=21, SCL=22
    
    Serial.println("I2C initialized on SDA=GPIO21, SCL=GPIO22");
    Serial.println("Starting scan...");
    Serial.println();
}

void loop() {
    byte error, address;
    int devicesFound = 0;
    
    Serial.println("═══════════════════════════════════════════════════════");
    Serial.println("Scanning I2C bus (0x01 - 0x7F)...");
    Serial.println("═══════════════════════════════════════════════════════");
    
    for (address = 1; address < 127; address++) {
        Wire.beginTransmission(address);
        error = Wire.endTransmission();
        
        if (error == 0) {
            devicesFound++;
            Serial.print("✓ FOUND device at address 0x");
            if (address < 16) Serial.print("0");
            Serial.print(address, HEX);
            
            // Identify known devices
            if (address == 0x57) {
                Serial.println(" ← MAX30102 (Pulse Oximeter)");
            } else if (address == 0x39) {
                Serial.println(" ← AS7341 (Spectral Sensor)");
            } else if (address == 0x76 || address == 0x77) {
                Serial.println(" ← BMP280/BME280 (Pressure/Temp)");
            } else if (address == 0x3C || address == 0x3D) {
                Serial.println(" ← OLED Display");
            } else if (address == 0x68 || address == 0x69) {
                Serial.println(" ← MPU6050 (Accelerometer)");
            } else {
                Serial.println(" ← Unknown device");
            }
        } else if (error == 4) {
            Serial.print("✗ ERROR at address 0x");
            if (address < 16) Serial.print("0");
            Serial.println(address, HEX);
        }
    }
    
    Serial.println();
    Serial.println("═══════════════════════════════════════════════════════");
    Serial.print("Scan complete. Found ");
    Serial.print(devicesFound);
    Serial.println(" device(s).");
    Serial.println("═══════════════════════════════════════════════════════");
    
    // Diagnostic summary
    Serial.println();
    if (devicesFound == 0) {
        Serial.println("⚠️  NO DEVICES FOUND!");
        Serial.println();
        Serial.println("Troubleshooting checklist:");
        Serial.println("  □ Check VCC connection (3.3V, NOT 5V)");
        Serial.println("  □ Check GND connection");
        Serial.println("  □ Check SDA wire → GPIO21");
        Serial.println("  □ Check SCL wire → GPIO22");
        Serial.println("  □ Verify sensor LED blinks when powered");
        Serial.println("  □ Try different jumper wires");
        Serial.println("  □ Check for cold solder joints");
    } else {
        // Check for MAX30102 specifically
        Wire.beginTransmission(0x57);
        if (Wire.endTransmission() == 0) {
            Serial.println("✅ MAX30102 DETECTED at 0x57 - Sensor is ALIVE!");
        } else {
            Serial.println("⚠️  MAX30102 NOT FOUND at expected address 0x57");
            Serial.println("    Check wiring to the pulse oximeter module.");
        }
    }
    
    Serial.println();
    Serial.println("Next scan in 5 seconds...");
    Serial.println();
    
    delay(5000);  // Scan every 5 seconds
}

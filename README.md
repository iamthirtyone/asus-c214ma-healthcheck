# ASUS Chromebook C214MA (AMPTON) — Daily Driver & Sleeper Audit

A comprehensive Bash diagnostic script tailored for the **ASUS Chromebook C214MA (Board: `AMPTON`)** running Debian/Kali Linux on MrChromebox UEFI firmware. It audits hardware health, thermal management, memory/eMMC tuning, convertible input devices, battery conservation, and "sleeper" pentesting OPSEC in one pass.

---

## What It Checks

1. **Firmware, CPU, Thermals & Kernel**
   - Verifies MrChromebox UEFI firmware and ChromeOS Embedded Controller (`cros_ec_lpcs`).
   - Checks peak CPU package temperature and `thermald` status (critical for fanless Gemini Lake throttling prevention).
   - Scans `dmesg` for unexpected errors while filtering out known benign Chromebook noise (e.g., SGX, `cros-ec-keyb`, `sof-glkrt5682max`).

2. **Memory, ZRAM & eMMC Storage**
   - Reports available vs. total RAM.
   - Confirms ZRAM compressed swap is active, displays its compression algorithm, and checks `vm.swappiness` (recommends `100–150`).
   - Audits root eMMC disk usage, reads the hardware wear register (`/sys/block/mmcblk0/device/life_time`), and verifies `fstrim.timer`.

3. **Audio, Display Acceleration & Convertible Input**
   - Checks for Intel SOF Gemini Lake audio (`sof-glkrt5682max`).
   - Confirms Intel UHD 600 VA-API hardware video decoding via `vainfo`.
   - Verifies `croskbd` (top-row keys/hinge mapping), `iio-sensor-proxy` (auto-rotation), touchscreen/stylus digitizer, side volume rocker, and Tablet Mode Switch.

4. **Battery Care, USB-C PD, TLP & Sleep State**
   - Calculates battery health percentage relative to design capacity and checks that the charge cap is set to `90%`.
   - Reports online USB-C Power Delivery charger voltage.
   - Audits `tlp`/`tlp-pd` status, USB autosuspend exclusions (to protect external Wi-Fi adapters), and confirms S3 `deep` sleep.

5. **Clock Sync, Wireless & Sleeper OPSEC Audit**
   - Checks NTP synchronization and timezone.
   - Flags default `kali` hostnames to prevent broadcasting on local networks.
   - Checks `rfkill` soft-blocks, counts Wi-Fi interfaces (internal Intel Wireless-AC 9560 vs. external USB adapters), and verifies 802.11 **monitor mode** support via `iw`.
   - Verifies wireless regulatory domain, NetworkManager MAC address randomisation, Bluetooth service, and kernel headers for DKMS drivers.
   - Confirms core CLI tools (`nmap`, `aircrack-ng`, `tshark`, `msfconsole`, `sqlmap`, `hydra`, `john`, `hashcat`, `responder`).
   - Checks for an active host firewall (`ufw`/`nftables`) and flags heavy idle background services (`postgresql`, `apache2`, `mysql`, `docker`).

---

## Prerequisites

Most checks use built-in Linux utilities, though a few optional packages give more complete results:

- `vainfo` & `intel-media-va-driver-non-free` (for VA-API verification)
- `iw` (for monitor mode and regdomain checks)
- `systemd-timesyncd` (for NTP status)
- `tlp` & `tlp-pd` (for battery charge caps and power profiles)

---

## Usage

1. Make the script executable & run:
   ```bash
   chmod +x audit-c214ma.sh
   sudo ./audit-c214ma.sh

#!/usr/bin/env bash
export PATH="$PATH:/sbin:/usr/sbin"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

pass() { echo -e "  [${GREEN}PASS${NC}] $1"; ((++PASS_COUNT)); }
warn() { echo -e "  [${YELLOW}WARN${NC}] $1"; ((++WARN_COUNT)); }
fail() { echo -e "  [${RED}FAIL${NC}] $1"; ((++FAIL_COUNT)); }
head_sec() { echo -e "\n${CYAN}${BOLD}=== $1 ===${NC}"; }

echo -e "${BOLD}ASUS Chromebook C214MA (AMPTON) — Daily Driver & Sleeper Audit (v3)${NC}"
echo "Date: $(date '+%Y-%m-%d %H:%M:%S %Z') | Kernel: $(uname -r)"

# ---------------------------------------------------------
head_sec "1. FIRMWARE, CPU, THERMALS & KERNEL"
# ---------------------------------------------------------
BIOS_VER=$(cat /sys/class/dmi/id/bios_version 2>/dev/null || echo "Unknown")
BOARD_NAME=$(cat /sys/class/dmi/id/board_name 2>/dev/null || echo "Unknown")
if [[ "$BIOS_VER" == *"MrChromebox"* ]]; then
    pass "Firmware: $BIOS_VER (Board: $BOARD_NAME)"
else
    warn "Firmware: $BIOS_VER (Expected MrChromebox UEFI)"
fi

if lsmod | grep -q "^cros_ec_lpcs"; then
    pass "cros_ec_lpcs kernel module loaded (ChromeOS EC active)"
else
    fail "cros_ec_lpcs not loaded (Battery limits & EC sensors unavailable)"
fi

MAX_TEMP=0
for tz in /sys/class/thermal/thermal_zone*/temp; do
    if [ -r "$tz" ]; then
        T=$(cat "$tz" 2>/dev/null)
        if [[ "$T" =~ ^[0-9]+$ ]] && [ "$T" -gt "$MAX_TEMP" ]; then
            MAX_TEMP=$T
        fi
    fi
done
TEMP_C=$((MAX_TEMP / 1000))
if [ "$TEMP_C" -gt 0 ] && [ "$TEMP_C" -lt 70 ]; then
    pass "CPU Package Temp: ${TEMP_C}°C (Normal passive cooling range)"
elif [ "$TEMP_C" -ge 70 ]; then
    warn "CPU Package Temp: ${TEMP_C}°C (Warm — check heavy background tasks)"
else
    warn "CPU Temperature sensor unreadable"
fi

if systemctl is-active --quiet thermald; then
    pass "thermald passive cooling daemon is active"
else
    warn "thermald is not active (Install/enable thermald to prevent fanless throttling)"
fi

IGNORE_DMESG="SGX disabled or unsupported|cros-ec-keyb GOOG0007:00|ASoC: driver name too long 'sof-glkrt5682max'"
if dmesg -l err,crit,alert,emerg >/dev/null 2>&1; then
    ERR_CNT=$(dmesg -l err,crit,alert,emerg | grep -Ev "$IGNORE_DMESG" | wc -l)
    if [ "$ERR_CNT" -eq 0 ]; then
        pass "Zero unexpected kernel/firmware errors in dmesg"
    else
        warn "$ERR_CNT unexpected kernel error(s) logged (Inspect with: dmesg -l err,crit)"
    fi
else
    warn "dmesg restricted (Run as root/sudo to inspect kernel error buffer)"
fi

# ---------------------------------------------------------
head_sec "2. MEMORY, ZRAM & eMMC STORAGE"
# ---------------------------------------------------------
TOTAL_RAM_MB=$(awk '/MemTotal/ {printf "%.0f", $2/1024}' /proc/meminfo)
AVAIL_RAM_MB=$(awk '/MemAvailable/ {printf "%.0f", $2/1024}' /proc/meminfo)
pass "RAM: ${AVAIL_RAM_MB} MB available / ${TOTAL_RAM_MB} MB total"

if swapon --show 2>/dev/null | grep -q "zram"; then
    ZRAM_SIZE=$(swapon --show --noheadings | awk '/zram/ {s = s (s ? ", " : "") $3} END {print s}')
    ZRAM_ALG=$(grep -o '\[[^]]*\]' /sys/block/zram0/comp_algorithm 2>/dev/null | tr -d '[]')
    if [ -n "$ZRAM_ALG" ]; then
        pass "ZRAM compressed swap active ($ZRAM_SIZE, algo: $ZRAM_ALG)"
    else
        pass "ZRAM compressed swap active ($ZRAM_SIZE)"
    fi
else
    warn "ZRAM swap not active (Recommended on 4GB Celeron systems)"
fi

SWAPPINESS=$(sysctl -n vm.swappiness 2>/dev/null || echo 60)
if [ "$SWAPPINESS" -ge 100 ]; then
    pass "vm.swappiness=$SWAPPINESS (Tuned to favor ZRAM over eMMC)"
else
    warn "vm.swappiness=$SWAPPINESS (Set to 100-150 so ZRAM is favored over eMMC)"
fi

ROOT_USE=$(df -h / | awk 'NR==2 {print $5}' | tr -d '%')
ROOT_AVAIL=$(df -h / | awk 'NR==2 {print $4}')
if [ "$ROOT_USE" -lt 85 ]; then
    pass "Root eMMC storage healthy (${ROOT_AVAIL} free, ${ROOT_USE}% used)"
else
    warn "Root eMMC storage is ${ROOT_USE}% full (${ROOT_AVAIL} free — run apt clean)"
fi

if [ -r /sys/block/mmcblk0/device/life_time ]; then
    EMMC_LIFE=$(cat /sys/block/mmcblk0/device/life_time)
    pass "eMMC wear register: $EMMC_LIFE (0x01=0-10% used, 0x0A=90-100%)"
fi

if systemctl is-enabled --quiet fstrim.timer 2>/dev/null; then
    pass "fstrim.timer enabled (Protects eMMC write speed)"
else
    warn "fstrim.timer not enabled (Run: systemctl enable --now fstrim.timer)"
fi

# ---------------------------------------------------------
head_sec "3. AUDIO, DISPLAY ACCELERATION & CONVERTIBLE INPUT"
# ---------------------------------------------------------
if grep -qi "sofglkrt5682ma" /proc/asound/cards 2>/dev/null; then
    pass "Intel SOF Gemini Lake audio (sof-glkrt5682max) initialized"
elif aplay -l 2>/dev/null | grep -qi "sof"; then
    pass "Intel SOF internal audio detected"
elif aplay -l 2>/dev/null | grep -q "card "; then
    warn "Audio card detected, but not Intel SOF (Verify speakers & headphone jack)"
else
    fail "No ALSA soundcards found (Dummy Output — re-run setup-audio)"
fi

if command -v vainfo >/dev/null 2>&1 && vainfo 2>/dev/null | grep -q "VAProfileH264"; then
    pass "Intel UHD 600 VA-API hardware video decoding active"
else
    warn "VA-API hardware video decode not confirmed (Install intel-media-va-driver-non-free)"
fi

if systemctl is-active --quiet croskbd; then
    pass "croskbd active (Top-row keys & 360° hinge events mapped)"
else
    warn "croskbd service not active (Top-row keys / tablet mode may not trigger)"
fi

if systemctl is-active --quiet iio-sensor-proxy; then
    pass "iio-sensor-proxy active (360° tablet screen auto-rotation ready)"
else
    warn "iio-sensor-proxy inactive (Screen will not auto-rotate in tablet mode)"
fi

if grep -qiE "touch|wacom|elan|stylus" /proc/bus/input/devices 2>/dev/null; then
    pass "Touchscreen / Stylus digitizer detected in input bus"
else
    warn "Touchscreen / Stylus input device not detected"
fi

if grep -qi "Intel Virtual Buttons" /proc/bus/input/devices 2>/dev/null && \
   grep -qi "Tablet Mode Switch" /proc/bus/input/devices 2>/dev/null; then
    pass "Side volume rocker (Intel Virtual Buttons) & Tablet Mode Switch registered"
else
    warn "Side volume buttons or Tablet Mode Switch missing from input bus"
fi

# ---------------------------------------------------------
head_sec "4. BATTERY CARE, USB-C PD, TLP & SLEEP STATE"
# ---------------------------------------------------------
BAT_DIR=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)
if [ -n "$BAT_DIR" ]; then
    BAT_CAP=$(cat "$BAT_DIR/capacity" 2>/dev/null || echo "?")
    BAT_STAT=$(cat "$BAT_DIR/status" 2>/dev/null || echo "?")
    FULL=$(cat "$BAT_DIR/energy_full" "$BAT_DIR/charge_full" 2>/dev/null | head -n1)
    DESIGN=$(cat "$BAT_DIR/energy_full_design" "$BAT_DIR/charge_full_design" 2>/dev/null | head -n1)
    if [ -n "$FULL" ] && [ -n "$DESIGN" ] && [ "$DESIGN" -gt 0 ]; then
        HEALTH=$(awk "BEGIN {printf \"%.1f\", ($FULL/$DESIGN)*100}")
        pass "Battery at ${BAT_CAP}% (${BAT_STAT}) | Health: ${HEALTH}% of design capacity"
    else
        pass "Battery at ${BAT_CAP}% (${BAT_STAT})"
    fi

    THRESH=$(cat "$BAT_DIR/charge_control_end_threshold" 2>/dev/null || echo "unset")
    if [ "$THRESH" = "90" ]; then
        pass "Battery charge cap enforced at 90%"
    else
        warn "Charge threshold is '$THRESH' (Expected 90% via TLP)"
    fi
else
    fail "Battery interface (/sys/class/power_supply/BAT*) not detected"
fi

for pd in /sys/class/power_supply/CROS_USBPD_CHARGER* /sys/class/power_supply/ucsi*; do
    if [ -r "$pd/online" ] && [ "$(cat "$pd/online" 2>/dev/null)" = "1" ]; then
        VOLT_MV=$(( $(cat "$pd/voltage_now" 2>/dev/null || echo 0) / 1000 ))
        pass "USB-C PD charger online at ${VOLT_MV} mV"
    fi
done

if systemctl is-active --quiet tlp && systemctl is-active --quiet tlp-pd; then
    pass "TLP and tlp-pd power profile services are active"
else
    warn "TLP or tlp-pd service is not running"
fi

if grep -rnE "^(USB_AUTOSUSPEND=0|USB_DENYLIST=)" /etc/tlp.conf /etc/tlp.d/ 2>/dev/null | grep -q .; then
    pass "TLP USB autosuspend exception configured (Protects external Wi-Fi adapters)"
else
    warn "TLP USB autosuspend active (Exclude external Wi-Fi USB IDs via USB_DENYLIST in TLP)"
fi

SLEEP_MODE=$(cat /sys/power/mem_sleep 2>/dev/null || echo "unknown")
if [[ "$SLEEP_MODE" == *"[deep]"* ]]; then
    pass "Sleep mode: $SLEEP_MODE (Low-drain S3 deep sleep active)"
else
    warn "Sleep mode: $SLEEP_MODE (Using s2idle; check if deep sleep is supported)"
fi

# ---------------------------------------------------------
head_sec "5. CLOCK SYNC, WIRELESS & SLEEPER OPSEC AUDIT"
# ---------------------------------------------------------
NTP_ACTIVE=$(timedatectl show -p NTP --value 2>/dev/null)
NTP_SYNCED=$(timedatectl show -p NTPSynchronized --value 2>/dev/null)
SYS_TZ=$(timedatectl show -p Timezone --value 2>/dev/null || timedatectl status 2>/dev/null | awk '/Time zone:/ {print $3}')
if [ "$NTP_SYNCED" = "yes" ]; then
    pass "NTP clock synchronized (Service: ${NTP_ACTIVE:-active}, TZ: ${SYS_TZ:-unknown})"
elif [ "$NTP_ACTIVE" = "yes" ]; then
    warn "NTP service enabled, waiting for clock sync (TZ: ${SYS_TZ:-unknown})"
else
    warn "NTP synchronization inactive (Install systemd-timesyncd & run: timedatectl set-ntp true)"
fi

CUR_HOST=$(hostname 2>/dev/null)
if [ -n "$CUR_HOST" ] && [ "$CUR_HOST" != "kali" ]; then
    pass "Sleeper hostname active: '$CUR_HOST' (No 'kali' network broadcast)"
else
    warn "Hostname is still 'kali' (Rename via: hostnamectl set-hostname debian)"
fi

if rfkill list 2>/dev/null | grep -qi "Soft blocked: yes"; then
    warn "One or more wireless radios are soft-blocked in rfkill"
else
    pass "No wireless/Bluetooth radios soft-blocked by rfkill"
fi

WIFI_IFACES=$(ls -d /sys/class/net/*/wireless 2>/dev/null | wc -l)
if [ "$WIFI_IFACES" -ge 2 ]; then
    pass "Multiple Wi-Fi interfaces detected ($WIFI_IFACES) — External USB adapter ready"
elif [ "$WIFI_IFACES" -eq 1 ]; then
    pass "Internal Wi-Fi active (1 interface — Intel Wireless-AC 9560)"
    warn "No external USB Wi-Fi adapter plugged in (Internal Intel 9560 supports passive monitor mode, but external USB adapter is recommended for packet injection)"
else
    fail "No wireless network interfaces detected"
fi

MON_PHYS=()
if command -v iw >/dev/null 2>&1; then
    for phy_path in /sys/class/ieee80211/*; do
        [ -e "$phy_path" ] || continue
        phy=$(basename "$phy_path")
        if iw phy "$phy" info 2>/dev/null | awk '
            /Supported interface modes:/ { flag=1; next }
            flag && !/^[[:space:]]*\*/ { flag=0 }
            flag && /\* monitor$/ { found=1 }
            END { exit !found }
        '; then
            IFACE_NAME=$(ls "$phy_path/device/net" 2>/dev/null | head -n1)
            if [ -n "$IFACE_NAME" ]; then
                MON_PHYS+=("$phy ($IFACE_NAME)")
            else
                MON_PHYS+=("$phy")
            fi
        fi
    done
fi
if [ ${#MON_PHYS[@]} -gt 0 ]; then
    pass "802.11 monitor mode supported on: ${MON_PHYS[*]}"
else
    warn "Monitor mode not reported by 'iw' on any phy"
fi

REG_COUNTRY=$(iw reg get 2>/dev/null | awk '/^country/ {print $2; exit}' | tr -d ':')
if [ -n "$REG_COUNTRY" ] && [ "$REG_COUNTRY" != "00" ]; then
    pass "Wireless regulatory domain set to $REG_COUNTRY"
else
    warn "Wireless regdomain is '00' (Set with 'iw reg set IN' for full channel/TX support)"
fi

if grep -rnE "cloned-mac-address=(random|stable)" /etc/NetworkManager/ 2>/dev/null | grep -vq "^#"; then
    pass "NetworkManager MAC address randomization configured"
else
    warn "NetworkManager MAC randomization not configured in /etc/NetworkManager/conf.d/"
fi

if systemctl is-active --quiet bluetooth; then
    pass "Bluetooth service is active"
else
    warn "Bluetooth service is inactive"
fi

if [ -d "/lib/modules/$(uname -r)/build" ]; then
    pass "Kernel headers present for $(uname -r) (DKMS Wi-Fi drivers supported)"
else
    warn "Missing linux-headers-$(uname -r) (External USB Wi-Fi DKMS modules will fail)"
fi

CORE_TOOLS=(nmap aircrack-ng tshark msfconsole sqlmap hydra john hashcat responder)
MISSING_TOOLS=()
for tool in "${CORE_TOOLS[@]}"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        MISSING_TOOLS+=("$tool")
    fi
done
if [ ${#MISSING_TOOLS[@]} -eq 0 ]; then
    pass "All core CLI tools present (${CORE_TOOLS[*]})"
else
    warn "Missing tools (likely kali-linux-default not full): ${MISSING_TOOLS[*]}"
fi

if (command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active") || \
   (command -v nft >/dev/null 2>&1 && [ -n "$(nft list ruleset 2>/dev/null)" ]); then
    pass "Host firewall rules active"
else
    warn "No active host firewall rules detected (ufw/nftables)"
fi

HEAVY_SVCS=()
for svc in postgresql apache2 mysql docker; do
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
        HEAVY_SVCS+=("$svc")
    fi
done
if [ ${#HEAVY_SVCS[@]} -eq 0 ]; then
    pass "No heavy background daemons (Postgres/Apache/MySQL/Docker) wasting idle RAM"
else
    warn "Heavy services running in background: ${HEAVY_SVCS[*]} (Stop when not pentesting to save RAM/battery)"
fi

# ---------------------------------------------------------
echo -e "\n${BOLD}=== SUMMARY ===${NC}"
echo -e "${GREEN}PASS: $PASS_COUNT${NC} | ${YELLOW}WARN: $WARN_COUNT${NC} | ${RED}FAIL: $FAIL_COUNT${NC}"
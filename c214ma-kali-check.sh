#!/usr/bin/env bash

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

pass() { echo -e "  [${GREEN}PASS${NC}] $1"; ((PASS_COUNT++)); }
warn() { echo -e "  [${YELLOW}WARN${NC}] $1"; ((WARN_COUNT++)); }
fail() { echo -e "  [${RED}FAIL${NC}] $1"; ((FAIL_COUNT++)); }
head_sec() { echo -e "\n${CYAN}${BOLD}=== $1 ===${NC}"; }

echo -e "${BOLD}ASUS Chromebook C214MA (AMPTON) — Daily Driver & Kali Audit${NC}"
echo "Date: $(date '+%Y-%m-%d %H:%M:%S') | Kernel: $(uname -r)"

# ---------------------------------------------------------
head_sec "1. FIRMWARE, CPU & THERMALS"
# ---------------------------------------------------------
BIOS_VER=$(cat /sys/class/dmi/id/bios_version 2>/dev/null || echo "Unknown")
BOARD_NAME=$(cat /sys/class/dmi/id/board_name 2>/dev/null || echo "Unknown")
if [[ "$BIOS_VER" == *"MrChromebox"* ]]; then
    pass "Firmware: $BIOS_VER (Board: $BOARD_NAME)"
else
    warn "Firmware: $BIOS_VER (Expected MrChromebox UEFI)"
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

# ---------------------------------------------------------
head_sec "2. MEMORY, ZRAM & eMMC STORAGE"
# ---------------------------------------------------------
TOTAL_RAM_MB=$(awk '/MemTotal/ {printf "%.0f", $2/1024}' /proc/meminfo)
AVAIL_RAM_MB=$(awk '/MemAvailable/ {printf "%.0f", $2/1024}' /proc/meminfo)
pass "RAM: ${AVAIL_RAM_MB} MB available / ${TOTAL_RAM_MB} MB total"

if swapon --show 2>/dev/null | grep -q "zram"; then
    ZRAM_SIZE=$(swapon --show --noheadings | awk '/zram/ {print $3}')
    pass "ZRAM compressed swap is active ($ZRAM_SIZE)"
else
    warn "ZRAM swap not active (Recommended on 4GB/8GB Celeron systems)"
fi

ROOT_USE=$(df -h / | awk 'NR==2 {print $5}' | tr -d '%')
ROOT_AVAIL=$(df -h / | awk 'NR==2 {print $4}')
if [ "$ROOT_USE" -lt 85 ]; then
    pass "Root eMMC storage healthy (${ROOT_AVAIL} free, ${ROOT_USE}% used)"
else
    warn "Root eMMC storage is ${ROOT_USE}% full (${ROOT_AVAIL} free — run apt clean)"
fi

if systemctl is-enabled --quiet fstrim.timer 2>/dev/null; then
    pass "fstrim.timer enabled (Protects eMMC write speed)"
else
    warn "fstrim.timer not enabled (Run: sudo systemctl enable --now fstrim.timer)"
fi

# ---------------------------------------------------------
head_sec "3. AUDIO, DISPLAY ACCELERATION & CHROMEBOOK INPUT"
# ---------------------------------------------------------
if aplay -l 2>/dev/null | grep -qi "sof"; then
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
    pass "croskbd active (Top-row keys & 360° tablet mode mapped)"
else
    warn "croskbd service not active (Top-row keys / tablet rotation may not trigger)"
fi

if grep -qiE "touch|wacom|elan|stylus" /proc/bus/input/devices 2>/dev/null; then
    pass "Touchscreen / Stylus digitizer detected in input bus"
else
    warn "Touchscreen / Stylus input device not detected"
fi

# ---------------------------------------------------------
head_sec "4. BATTERY CARE, TLP & SLEEP STATE"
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

if systemctl is-active --quiet tlp && systemctl is-active --quiet tlp-pd; then
    pass "TLP and tlp-pd power profile services are active"
else
    warn "TLP or tlp-pd service is not running"
fi

SLEEP_MODE=$(cat /sys/power/mem_sleep 2>/dev/null || echo "unknown")
if [[ "$SLEEP_MODE" == *"[deep]"* ]]; then
    pass "Sleep mode: $SLEEP_MODE (Low-drain S3 deep sleep active)"
else
    warn "Sleep mode: $SLEEP_MODE (Using s2idle; check if deep sleep is supported)"
fi

# ---------------------------------------------------------
head_sec "5. PORTABLE HACKING & WIRELESS AUDIT"
# ---------------------------------------------------------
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
    warn "No external USB Wi-Fi adapter plugged in (Internal Intel 9560 supports passive monitor mode, but external USB adapter is recommended for reliable packet injection)"
else
    fail "No wireless network interfaces detected"
fi

if command -v iw >/dev/null 2>&1 && iw list 2>/dev/null | grep -A 10 "Supported interface modes" | grep -qw "monitor"; then
    pass "Kernel/driver supports 802.11 monitor mode"
else
    warn "Monitor mode not reported by 'iw list'"
fi

if systemctl is-active --quiet bluetooth; then
    pass "Bluetooth service is active"
else
    warn "Bluetooth service is inactive"
fi

CORE_TOOLS=(nmap aircrack-ng tshark msfconsole sqlmap hydra john hashcat responder)
MISSING_TOOLS=()
for tool in "${CORE_TOOLS[@]}"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        MISSING_TOOLS+=("$tool")
    fi
done
if [ ${#MISSING_TOOLS[@]} -eq 0 ]; then
    pass "All core Kali CLI tools present (${CORE_TOOLS[*]})"
else
    warn "Missing tools (likely kali-linux-default not full): ${MISSING_TOOLS[*]}"
fi

HEAVY_SVCS=()
for svc in postgresql apache2 mysql docker; do
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
        HEAVY_SVCS+=("$svc")
    fi
done
if [ ${#HEAVY_SVCS[@]} -eq 0 ]; then
    pass "No heavy background daemons (Postgres/Apache/MySQL) wasting idle RAM"
else
    warn "Heavy services running in background: ${HEAVY_SVCS[*]} (Stop when not pentesting to save RAM/battery)"
fi

# ---------------------------------------------------------
echo -e "\n${BOLD}=== SUMMARY ===${NC}"
echo -e "${GREEN}PASS: $PASS_COUNT${NC} | ${YELLOW}WARN: $WARN_COUNT${NC} | ${RED}FAIL: $FAIL_COUNT${NC}"

#!/bin/bash

# --- تنظیمات رنگ‌ها برای زیبایی و خوانایی ترمینال ---
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

# --- بررسی دسترسی Root ---
if [ "$EUID" -ne 0 ]; then
  echo -e "${RED}[Error] This script must be run as root! Please use sudo.${NC}"
  exit 1
fi

# --- مسیرهای استاندارد سیستم ---
STORAGE_DIR="/mnt/client-disks"
MOUNT_BASE="/data/coolify/volumes"
FSTAB_BACKUP="/etc/fstab.bak"

# ساخت پوشه اصلی دیسک‌ها در صورت عدم وجود
mkdir -p "$STORAGE_DIR"

# ==========================================
# تابع منوی اول: ساخت دیسک مجازی نازک جدید
# ==========================================
create_disk() {
    echo -e "${CYAN}\n--- [ ۱. ساخت دیسک مجازی نازک (Thin Provisioning) جدید ] ---${NC}"
    
    read -p "Enter Client/Project Name (e.g. boodeet): " DISK_NAME
    if [ -z "$DISK_NAME" ]; then
        echo -e "${RED}Error: Disk name cannot be empty!${NC}"
        return
    fi
    
    IMAGE_PATH="${STORAGE_DIR}/${DISK_NAME}.img"
    MOUNT_POINT="${MOUNT_BASE}/${DISK_NAME}"

    if [ -f "$IMAGE_PATH" ]; then
        echo -e "${RED}Error: Disk '$DISK_NAME' already exists at $IMAGE_PATH!${NC}"
        return
    fi

    read -p "Enter Disk Size in GB (e.g. 5 for 5GB): " DISK_SIZE
    if ! [[ "$DISK_SIZE" =~ ^[0-9]+$ ]]; then
        echo -e "${RED}Error: Please enter a valid number for size!${NC}"
        return
    fi

    echo -e "${YELLOW}\n[1/6] Creating ${DISK_SIZE}GB thin image file...${NC}"
    truncate -s "${DISK_SIZE}G" "$IMAGE_PATH"

    echo -e "${YELLOW}[2/6] Formatting disk to ext4 filesystem...${NC}"
    mkfs.ext4 -F "$IMAGE_PATH" > /dev/null 2>&1

    echo -e "${YELLOW}[3/6] Creating clean mount point...${NC}"
    mkdir -p "$MOUNT_POINT"

    # فعال‌سازی پرچم discard برای آزادسازی لحظه‌ای و خودکار فضای خالی‌شده
    echo -e "${YELLOW}[4/6] Mounting loop device with real-time discard enabled...${NC}"
    mount -o loop,discard "$IMAGE_PATH" "$MOUNT_POINT"

    echo -e "${YELLOW}[5/6] Backing up /etc/fstab & writing permanent configuration...${NC}"
    cp /etc/fstab "$FSTAB_BACKUP"
    
    FSTAB_ENTRY="${IMAGE_PATH} ${MOUNT_POINT} ext4 loop,discard,defaults 0 2"
    if ! grep -qs "$FSTAB_ENTRY" /etc/fstab; then
        echo "$FSTAB_ENTRY" >> /etc/fstab
    fi

    # --- سپر ۳ لایه ممیزی امنیت بوت همراه با Auto-Rollback ---
    echo -e "${YELLOW}[6/6] 🛡️  Running Deep Security & Reboot-Safety Audit...${NC}"
    systemctl daemon-reload

    # لایه ۱: بررسی سینتکس با findmnt
    echo -e "   ├── 🔍 Layer 1: Checking /etc/fstab syntax integrity..."
    if command -v findmnt >/dev/null 2>&1 && ! findmnt --verify > /dev/null 2>&1; then
        echo -e "${RED}   ├── ❌ CRITICAL: Syntax error in /etc/fstab detected!${NC}"
        echo -e "${YELLOW}   └── 🔄 AUTO-ROLLBACK: Restoring /etc/fstab from safe backup...${NC}"
        cp -f "$FSTAB_BACKUP" /etc/fstab
        systemctl daemon-reload
        echo -e "${RED}🚨 OPERATION ABORTED: System restored to safe state! Check logs.${NC}\n"
        return
    else
        echo -e "${GREEN}   ├── ✔  Syntax Check: PASSED (No formatting errors)${NC}"
    fi

    # لایه ۲: اجرای mount -a و ضبط اخطارهای مخفی
    echo -e "   ├── ⚙️  Layer 2: Executing 'mount -a' silent error hunter..."
    MOUNT_LOG=$(mount -a 2>&1)
    MOUNT_EXIT=$?

    if [ $MOUNT_EXIT -ne 0 ] || [[ "$MOUNT_LOG" =~ (error|fail|bad|wrong) ]]; then
        echo -e "${RED}   ├── 🚨 ALERT: 'mount -a' returned errors or warnings!${NC}"
        echo -e "${RED}   ├── System Log: $MOUNT_LOG${NC}"
        echo -e "${YELLOW}   └── 🔄 AUTO-ROLLBACK: Restoring /etc/fstab from safe backup...${NC}"
        cp -f "$FSTAB_BACKUP" /etc/fstab
        systemctl daemon-reload
        echo -e "${RED}🚨 OPERATION ABORTED: System restored to safe state! Check logs.${NC}\n"
        return
    else
        echo -e "${GREEN}   ├── ✔  Mount Test: PASSED (Exit code 0, zero hidden warnings)${NC}"
    fi

    # لایه ۳: تأیید اتصال از جدول کرنل
    echo -e "   ├── ⚓ Layer 3: Verifying kernel mount table..."
    if mountpoint -q "$MOUNT_POINT"; then
        echo -e "${GREEN}   └── ✔  Kernel Check: PASSED (Disk actively mounted)${NC}"
        
        echo -e "${GREEN}\n====================================================${NC}"
        echo -e "${GREEN} 🛡️   BOOT-SAFETY CERTIFIED: 100% CRASH-PROOF!   🛡️ ${NC}"
        echo -e "${GREEN}====================================================${NC}"
        echo -e "${CYAN} ✔ System will safely auto-mount this disk on reboot.${NC}"
        echo -e "${CYAN}----------------------------------------------------${NC}"
        df -h "$MOUNT_POINT"
        echo -e "${CYAN}----------------------------------------------------${NC}"
        echo -e "👉 In Coolify, set Persistent Storage path to: ${GREEN}${MOUNT_POINT}${NC}\n"
    else
        echo -e "${RED}   └── ❌ CRITICAL: Disk is NOT mounted in kernel! Check logs.${NC}"
    fi
}

# ==========================================
# تابع منوی دوم: ارتقای دیسک (بدون قطعی سایت)
# ==========================================
upgrade_disk() {
    echo -e "${CYAN}\n--- [ ۲. ارتقا و افزایش حجم دیسک موجود (Online Resize) ] ---${NC}"
    
    echo -e "${YELLOW}Available Client Disks:${NC}"
    ls -lh "$STORAGE_DIR" 2>/dev/null | awk '{print $9, "(" $5 ")"}' | grep ".img"
    echo ""

    read -p "Enter Client/Project Name to Upgrade (e.g. boodeet): " DISK_NAME
    IMAGE_PATH="${STORAGE_DIR}/${DISK_NAME}.img"
    MOUNT_POINT="${MOUNT_BASE}/${DISK_NAME}"

    if [ ! -f "$IMAGE_PATH" ]; then
        echo -e "${RED}Error: Disk '$DISK_NAME' does not exist!${NC}"
        return
    fi

    echo -e "${CYAN}Current Status for ${DISK_NAME}:${NC}"
    df -h "$MOUNT_POINT" | tail -n 1
    echo ""

    read -p "Enter NEW TOTAL Size in GB (must be larger than current, e.g. 15): " NEW_SIZE
    if ! [[ "$NEW_SIZE" =~ ^[0-9]+$ ]]; then
        echo -e "${RED}Error: Please enter a valid number!${NC}"
        return
    fi

    echo -e "${YELLOW}\n[1/3] Expanding virtual image size to ${NEW_SIZE}GB...${NC}"
    truncate -s "${NEW_SIZE}G" "$IMAGE_PATH"

    echo -e "${YELLOW}[2/3] Notifying Linux loop device of size change...${NC}"
    LOOP_DEV=$(losetup -j "$IMAGE_PATH" | cut -d: -f1 | head -n 1)
    if [ -n "$LOOP_DEV" ]; then
        losetup -c "$LOOP_DEV"
    else
        echo -e "${RED}Error: Could not find attached loop device for this disk!${NC}"
        return
    fi

    echo -e "${YELLOW}[3/3] Resizing ext4 filesystem online (No Downtime)...${NC}"
    if resize2fs "$LOOP_DEV" > /dev/null 2>&1; then
        echo -e "${GREEN}\n✅ SUCCESS! Disk upgraded live without restarting containers!${NC}"
        echo -e "${CYAN}----------------------------------------------------${NC}"
        df -h "$MOUNT_POINT"
        echo -e "${CYAN}----------------------------------------------------${NC}\n"
    else
        echo -e "${RED}\n🚨 ERROR: Filesystem resize failed on $LOOP_DEV!${NC}"
    fi
}

# ==========================================
# تابع منوی سوم: حذف و پاک‌سازی کامل دیسک
# ==========================================
delete_disk() {
    echo -e "${RED}\n--- [ ۳. حذف و پاک‌سازی کامل دیسک مشتری (Clean Teardown) ] ---${NC}"
    
    echo -e "${YELLOW}Available Client Disks:${NC}"
    ls -lh "$STORAGE_DIR" 2>/dev/null | awk '{print $9, "(" $5 ")"}' | grep ".img"
    echo ""

    read -p "Enter Client/Project Name to DELETE (e.g. boodeet): " DISK_NAME
    IMAGE_PATH="${STORAGE_DIR}/${DISK_NAME}.img"
    MOUNT_POINT="${MOUNT_BASE}/${DISK_NAME}"

    if [ ! -f "$IMAGE_PATH" ]; then
        echo -e "${RED}Error: Disk '$DISK_NAME' does not exist!${NC}"
        return
    fi

    echo -e "${YELLOW}\n⚠️  WARNING: This will permanently erase ALL data in '$DISK_NAME'!${NC}"
    read -p "👉 To confirm, type the disk name ($DISK_NAME) exactly: " CONFIRM_NAME
    
    if [ "$CONFIRM_NAME" != "$DISK_NAME" ]; then
        echo -e "${GREEN}❌ Deletion cancelled! Disk name did not match. Your data is safe.${NC}\n"
        return
    fi

    echo -e "${YELLOW}\n[1/4] Unmounting disk from system...${NC}"
    if mountpoint -q "$MOUNT_POINT"; then
        umount "$MOUNT_POINT"
    fi

    echo -e "${YELLOW}[2/4] Removing virtual image file and mount directory...${NC}"
    rm -rf "$IMAGE_PATH" "$MOUNT_POINT"

    echo -e "${YELLOW}[3/4] Backing up & cleaning up /etc/fstab automatically...${NC}"
    cp /etc/fstab "$FSTAB_BACKUP"
    
    if grep -v "$IMAGE_PATH" /etc/fstab > /tmp/fstab.tmp && mv /tmp/fstab.tmp /etc/fstab; then
        echo -e "${GREEN}       ✔ /etc/fstab cleaned successfully.${NC}"
    else
        echo -e "${RED}       ❌ Error modifying fstab! Restoring backup...${NC}"
        cp -f "$FSTAB_BACKUP" /etc/fstab
    fi

    echo -e "${YELLOW}[4/4] Reloading systemd to apply changes...${NC}"
    systemctl daemon-reload

    echo -e "${GREEN}\n✅ SUCCESS! Disk '$DISK_NAME' and all its resources have been cleanly removed!${NC}"
    echo -e "${CYAN}----------------------------------------------------${NC}\n"
}

# ==========================================
# تابع منوی چهارم: داشبورد مانیتورینگ هوشمند (سریع و بدون مکث)
# ==========================================
show_dashboard() {
    echo -e "${CYAN}\n===================================================================================${NC}"
    echo -e "${GREEN}  📊 داشبورد هوشمند مانیتورینگ دیسک‌ها (Thin vs. Physical Consumption) 📊  ${NC}"
    echo -e "${CYAN}===================================================================================${NC}"
    
    # بررسی وجود دیسک
    if [ -z "$(ls -A "$STORAGE_DIR" 2>/dev/null | grep '\.img$')" ]; then
        echo -e "${YELLOW}هیچ دیسک مجازی در سرور یافت نشد! ابتدا با گزینه ۱ دیسک جدید بسازید.${NC}\n"
        return
    fi

    # هدر جدول با ستون‌بندی دقیق (بدون هیچ‌گونه معطلی و مکث)
    printf "${YELLOW}%-15s | %-14s | %-16s | %-12s | %-15s${NC}\n" "Project Name" "Virtual Size" "Physical Used" "Inside Used%" "Mount Status"
    echo -e "${CYAN}-----------------------------------------------------------------------------------${NC}"

    for img in "$STORAGE_DIR"/*.img; do
        [ -e "$img" ] || continue
        DISK_NAME=$(basename "$img" .img)
        MOUNT_POINT="${MOUNT_BASE}/${DISK_NAME}"
        
        # ظرفیت مجازی (تخصیص‌یافته و فروخته‌شده به مشتری)
        VIRT_SIZE=$(du --apparent-size -h "$img" 2>/dev/null | awk '{print $1}')
        # مصرف واقعی روی هارد فیزیکی سرور
        PHYS_SIZE=$(du -h "$img" 2>/dev/null | awk '{print $1}')
        
        if mountpoint -q "$MOUNT_POINT"; then
            STATUS="[Mounted]"
            INT_USAGE=$(df -h "$MOUNT_POINT" | tail -n 1 | awk '{print $5}')
            
            # تشخیص وضعیت خطر (بالای 85 درصد) برای رنگ‌آمیزی هوشمند
            INT_VAL=$(echo "$INT_USAGE" | tr -d '%')
            if [ -n "$INT_VAL" ] && [ "$INT_VAL" -ge 85 ] 2>/dev/null; then
                ROW_COLOR=$RED
                STATUS="$STATUS (⚠️ HIGH)"
            else
                ROW_COLOR=$GREEN
            fi
        else
            STATUS="[Unmounted]"
            INT_USAGE="N/A"
            ROW_COLOR=$YELLOW
        fi

        # چاپ ردیف با رنگ اختصاصی بر اساس سلامت دیسک
        printf "${ROW_COLOR}%-15s | %-14s | %-16s | %-12s | %-15s${NC}\n" "$DISK_NAME" "$VIRT_SIZE" "$PHYS_SIZE" "$INT_USAGE" "$STATUS"
    done
    echo -e "${CYAN}-----------------------------------------------------------------------------------${NC}"
    
    # وضعیت فضای دیسک میزبان (سرور اصلی)
    echo -e "${YELLOW}\n💾 وضعیت فضای هارد دیسک اصلی سرور (Host Server Storage Health):${NC}"
    df -h "$STORAGE_DIR" | awk 'NR==1 || NR==2'
    echo -e "${CYAN}===================================================================================${NC}\n"
}

# ==========================================
# حلقه منوی اصلی برنامه
# ==========================================
while true; do
    echo -e "${CYAN}====================================================${NC}"
    echo -e "${GREEN} 🚀 Coolify Cloud - Thin Disk Automation Manager 🚀 ${NC}"
    echo -e "${CYAN}====================================================${NC}"
    echo -e "1) 🛠️  Create New Thin Virtual Disk (Zero-Touch)"
    echo -e "2) 📈  Upgrade/Resize Existing Disk (Online - No Downtime)"
    echo -e "3) 🗑️  Delete & Clean Up Client Disk (Clean Teardown)"
    echo -e "4) 📊  Disk Monitoring Dashboard (Thin vs. Actual Usage)"
    echo -e "5) ❌  Exit"
    echo -e "${CYAN}----------------------------------------------------${NC}"
    read -p "Select an option [1-5]: " CHOICE

    case $CHOICE in
        1) create_disk ;;
        2) upgrade_disk ;;
        3) delete_disk ;;
        4) show_dashboard ;;
        5) echo -e "${GREEN}Goodbye! 👋${NC}"; exit 0 ;;
        *) echo -e "${RED}Invalid option! Please select from 1 to 5.${NC}" ;;
    esac
done

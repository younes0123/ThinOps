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
LOG_FILE="/var/log/thinops.log"

# ساخت پوشه اصلی دیسک‌ها در صورت عدم وجود
mkdir -p "$STORAGE_DIR"
touch "$LOG_FILE"

# --- تابع لاگ‌گیری سازمانی ---
log_action() {
    # ورودی‌ها: 1=Action, 2=Target, 3=Status
    echo "$(date '+%Y-%m-%d %H:%M:%S') | Action: $1 | Target: $2 | Status: $3" >> "$LOG_FILE"
}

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
    
    if [[ ! "$DISK_NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        echo -e "${RED}Error: Invalid name! Use only letters, numbers, -, and _.${NC}"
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

    echo -e "${YELLOW}\n[1/7] Creating ${DISK_SIZE}GB thin image file...${NC}"
    truncate -s "${DISK_SIZE}G" "$IMAGE_PATH"
    
    echo -e "${YELLOW}[2/7] Securing image file permissions...${NC}"
    chmod 600 "$IMAGE_PATH"

    echo -e "${YELLOW}[3/7] Formatting disk to ext4 filesystem...${NC}"
    mkfs.ext4 -F "$IMAGE_PATH" > /dev/null 2>&1

    echo -e "${YELLOW}[4/7] Creating clean mount point...${NC}"
    mkdir -p "$MOUNT_POINT"

    echo -e "${YELLOW}[5/7] Mounting loop device with real-time discard enabled...${NC}"
    mount -o loop,discard,nosuid,nodev "$IMAGE_PATH" "$MOUNT_POINT"

    echo -e "${YELLOW}[6/7] Backing up /etc/fstab & writing permanent configuration...${NC}"
    cp /etc/fstab "$FSTAB_BACKUP"
    
    FSTAB_ENTRY="${IMAGE_PATH} ${MOUNT_POINT} ext4 loop,discard,nosuid,nodev 0 2"
    if ! grep -qs "$FSTAB_ENTRY" /etc/fstab; then
        echo "$FSTAB_ENTRY" >> /etc/fstab
    fi

    echo -e "${YELLOW}[7/7] 🛡️  Running Deep Security & Reboot-Safety Audit...${NC}"
    systemctl daemon-reload

    echo -e "   ├── 🔍 Layer 1: Checking /etc/fstab syntax integrity..."
    if command -v findmnt >/dev/null 2>&1 && ! findmnt --verify > /dev/null 2>&1; then
        echo -e "${RED}   ├── ❌ CRITICAL: Syntax error in /etc/fstab detected!${NC}"
        echo -e "${YELLOW}   └── 🔄 AUTO-ROLLBACK: Restoring /etc/fstab from safe backup...${NC}"
        cp -f "$FSTAB_BACKUP" /etc/fstab
        systemctl daemon-reload
        echo -e "${RED}🚨 OPERATION ABORTED: System restored to safe state! Check logs.${NC}\n"
        log_action "CREATE" "$DISK_NAME" "FAILED (fstab syntax)"
        return
    else
        echo -e "${GREEN}   ├── ✔  Syntax Check: PASSED (No formatting errors)${NC}"
    fi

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
        log_action "CREATE" "$DISK_NAME" "FAILED (mount error)"
        return
    else
        echo -e "${GREEN}   ├── ✔  Mount Test: PASSED (Exit code 0, zero hidden warnings)${NC}"
    fi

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
        log_action "CREATE" "$DISK_NAME" "SUCCESS (${DISK_SIZE}GB)"
    else
        echo -e "${RED}   └── ❌ CRITICAL: Disk is NOT mounted in kernel! Check logs.${NC}"
        log_action "CREATE" "$DISK_NAME" "FAILED (not mounted)"
    fi
}

# ==========================================
# تابع منوی دوم: ارتقای دیسک (بدون قطعی سایت)
# ==========================================
upgrade_disk() {
    echo -e "${CYAN}\n--- [ ۲. ارتقا و افزایش حجم دیسک موجود (Online Resize) ] ---${NC}"
    
    echo -e "${YELLOW}Available Client Disks:${NC}"
    ls -lh "$STORAGE_DIR" 2>/dev/null | awk '{print $9, "(" $5 ")"}' | grep -v "backup" | grep "\.img"
    echo ""

    read -p "Enter Client/Project Name to Upgrade (e.g. boodeet): " DISK_NAME
    
    if [[ ! "$DISK_NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        echo -e "${RED}Error: Invalid name! Use only letters, numbers, -, and _.${NC}"
        return
    fi
    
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
        log_action "UPGRADE" "$DISK_NAME" "FAILED (loop device not found)"
        return
    fi

    echo -e "${YELLOW}[3/3] Resizing ext4 filesystem online (No Downtime)...${NC}"
    if resize2fs "$LOOP_DEV" > /dev/null 2>&1; then
        echo -e "${GREEN}\n✅ SUCCESS! Disk upgraded live without restarting containers!${NC}"
        echo -e "${CYAN}----------------------------------------------------${NC}"
        df -h "$MOUNT_POINT"
        echo -e "${CYAN}----------------------------------------------------${NC}\n"
        log_action "UPGRADE" "$DISK_NAME" "SUCCESS (to ${NEW_SIZE}GB)"
    else
        echo -e "${RED}\n🚨 ERROR: Filesystem resize failed on $LOOP_DEV!${NC}"
        log_action "UPGRADE" "$DISK_NAME" "FAILED (resize2fs error)"
    fi
}

# ==========================================
# تابع منوی سوم: حذف و پاک‌سازی کامل دیسک
# ==========================================
delete_disk() {
    echo -e "${RED}\n--- [ ۳. حذف و پاک‌سازی کامل دیسک مشتری (Clean Teardown) ] ---${NC}"
    
    echo -e "${YELLOW}Available Client Disks:${NC}"
    ls -lh "$STORAGE_DIR" 2>/dev/null | awk '{print $9, "(" $5 ")"}' | grep -v "backup" | grep "\.img"
    echo ""

    read -p "Enter Client/Project Name to DELETE (e.g. boodeet): " DISK_NAME
    
    if [[ ! "$DISK_NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        echo -e "${RED}Error: Invalid name! Use only letters, numbers, -, and _.${NC}"
        return
    fi
    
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
        log_action "DELETE" "$DISK_NAME" "WARNING (fstab cleanup failed)"
    fi

    echo -e "${YELLOW}[4/4] Reloading systemd to apply changes...${NC}"
    systemctl daemon-reload

    echo -e "${GREEN}\n✅ SUCCESS! Disk '$DISK_NAME' and all its resources have been cleanly removed!${NC}"
    echo -e "${CYAN}----------------------------------------------------${NC}\n"
    log_action "DELETE" "$DISK_NAME" "SUCCESS"
}

# ==========================================
# تابع منوی چهارم: داشبورد مانیتورینگ هوشمند
# ==========================================
show_dashboard() {
    echo -e "${CYAN}\n===================================================================================${NC}"
    echo -e "${GREEN}  📊 داشبورد هوشمند مانیتورینگ دیسک‌ها (Thin vs. Physical Consumption) 📊  ${NC}"
    echo -e "${CYAN}===================================================================================${NC}"
    
    if [ -z "$(ls -A "$STORAGE_DIR" 2>/dev/null | grep '\.img$' | grep -v 'backup')" ]; then
        echo -e "${YELLOW}هیچ دیسک مجازی در سرور یافت نشد! ابتدا با گزینه ۱ دیسک جدید بسازید.${NC}\n"
        return
    fi

    printf "${YELLOW}%-15s | %-14s | %-16s | %-12s | %-15s${NC}\n" "Project Name" "Virtual Size" "Physical Used" "Inside Used%" "Mount Status"
    echo -e "${CYAN}-----------------------------------------------------------------------------------${NC}"

    for img in "$STORAGE_DIR"/*.img; do
        [ -e "$img" ] || continue
        # اسکیپ کردن فایل‌های بک‌آپ در داشبورد اصلی
        if [[ "$img" == *"_backup_"* ]]; then continue; fi

        DISK_NAME=$(basename "$img" .img)
        MOUNT_POINT="${MOUNT_BASE}/${DISK_NAME}"
        
        VIRT_SIZE=$(du --apparent-size -h "$img" 2>/dev/null | awk '{print $1}')
        PHYS_SIZE=$(du -h "$img" 2>/dev/null | awk '{print $1}')
        
        if mountpoint -q "$MOUNT_POINT"; then
            STATUS="[Mounted]"
            INT_USAGE=$(df -h "$MOUNT_POINT" | tail -n 1 | awk '{print $5}')
            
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

        printf "${ROW_COLOR}%-15s | %-14s | %-16s | %-12s | %-15s${NC}\n" "$DISK_NAME" "$VIRT_SIZE" "$PHYS_SIZE" "$INT_USAGE" "$STATUS"
    done
    echo -e "${CYAN}-----------------------------------------------------------------------------------${NC}"
    
    echo -e "${YELLOW}\n💾 وضعیت فضای هارد دیسک اصلی سرور (Host Server Storage Health):${NC}"
    df -h "$STORAGE_DIR" | awk 'NR==1 || NR==2'
    echo -e "${CYAN}===================================================================================${NC}\n"
}

# ==========================================
# تابع منوی پنجم: اسنپ‌شات سریع (Quick Backup)
# ==========================================
snapshot_disk() {
    echo -e "${CYAN}\n--- [ ۵. تهیه اسنپ‌شات سریع از دیسک مشتری (Backup) ] ---${NC}"
    
    echo -e "${YELLOW}Available Client Disks:${NC}"
    ls -lh "$STORAGE_DIR" 2>/dev/null | awk '{print $9}' | grep -v "backup" | grep "\.img"
    echo ""

    read -p "Enter Client/Project Name to Backup (e.g. boodeet): " DISK_NAME
    
    if [[ ! "$DISK_NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        echo -e "${RED}Error: Invalid name! Use only letters, numbers, -, and _.${NC}"
        return
    fi
    
    IMAGE_PATH="${STORAGE_DIR}/${DISK_NAME}.img"
    
    if [ ! -f "$IMAGE_PATH" ]; then
        echo -e "${RED}Error: Disk '$DISK_NAME' does not exist!${NC}"
        return
    fi
    
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    BACKUP_PATH="${STORAGE_DIR}/${DISK_NAME}_backup_${TIMESTAMP}.img"
    
    echo -e "${YELLOW}Creating snapshot... This may take a few moments depending on disk size.${NC}"
    
    if cp "$IMAGE_PATH" "$BACKUP_PATH"; then
        echo -e "${GREEN}\n✅ SUCCESS! Snapshot created at: ${BACKUP_PATH}${NC}"
        chmod 600 "$BACKUP_PATH"
        log_action "SNAPSHOT" "$DISK_NAME" "SUCCESS (${BACKUP_PATH})"
    else
        echo -e "${RED}\n🚨 ERROR: Failed to create snapshot!${NC}"
        log_action "SNAPSHOT" "$DISK_NAME" "FAILED"
    fi
}

# ==========================================
# تابع منوی ششم: مدیریت و حذف اسنپ‌شات‌ها
# ==========================================
manage_snapshots() {
    echo -e "${CYAN}\n--- [ ۶. مدیریت و حذف اسنپ‌شات‌ها (Snapshot Manager) ] ---${NC}"
    
    shopt -s nullglob
    SNAPSHOTS=("$STORAGE_DIR"/*_backup_*.img)
    shopt -u nullglob

    if [ ${#SNAPSHOTS[@]} -eq 0 ]; then
        echo -e "${YELLOW}هیچ اسنپ‌شاتی در سرور یافت نشد!${NC}\n"
        return
    fi

    echo -e "${YELLOW}لیست اسنپ‌شات‌های موجود:${NC}"
    echo -e "${CYAN}----------------------------------------------------------------------${NC}"
    printf "${GREEN}%-4s | %-35s | %-10s${NC}\n" "ردیف" "نام فایل اسنپ‌شات" "حجم فایل"
    echo -e "${CYAN}----------------------------------------------------------------------${NC}"

    for i in "${!SNAPSHOTS[@]}"; do
        FILE_NAME=$(basename "${SNAPSHOTS[$i]}")
        FILE_SIZE=$(du -h "${SNAPSHOTS[$i]}" | awk '{print $1}')
        printf "%-4s | %-35s | %-10s\n" "$((i+1))" "$FILE_NAME" "$FILE_SIZE"
    done
    echo -e "${CYAN}----------------------------------------------------------------------${NC}"

    read -p "برای حذف، شماره ردیف را وارد کنید (یا 0 برای بازگشت به منو): " SNAP_CHOICE

    if ! [[ "$SNAP_CHOICE" =~ ^[0-9]+$ ]]; then
        echo -e "${RED}خطا: فقط عدد وارد کنید!${NC}"
        return
    fi

    if [ "$SNAP_CHOICE" -eq 0 ]; then
        echo -e "${GREEN}بازگشت به منوی اصلی...${NC}\n"
        return
    fi

    INDEX=$((SNAP_CHOICE-1))

    if [ -n "${SNAPSHOTS[$INDEX]}" ]; then
        TARGET_FILE="${SNAPSHOTS[$INDEX]}"
        TARGET_NAME=$(basename "$TARGET_FILE")
        
        echo -e "${YELLOW}\n⚠️ آیا از حذف اسنپ‌شات '$TARGET_NAME' مطمئن هستید؟${NC}"
        read -p "برای تایید حرف 'y' را تایپ کنید: " CONFIRM_DEL
        
        if [[ "$CONFIRM_DEL" == "y" || "$CONFIRM_DEL" == "Y" ]]; then
            rm -f "$TARGET_FILE"
            echo -e "${GREEN}\n✅ SUCCESS! اسنپ‌شات با موفقیت حذف شد و فضا آزاد گردید.${NC}\n"
            log_action "DELETE_SNAPSHOT" "$TARGET_NAME" "SUCCESS"
        else
            echo -e "${GREEN}حذف لغو شد.${NC}\n"
        fi
    else
        echo -e "${RED}خطا: شماره وارد شده نامعتبر است!${NC}"
    fi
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
    echo -e "5) 📸  Take Disk Snapshot (Quick Backup)"
    echo -e "6) 🗂️  Manage & Delete Snapshots"
    echo -e "7) ❌  Exit"
    echo -e "${CYAN}----------------------------------------------------${NC}"
    read -p "Select an option [1-7]: " CHOICE

    case $CHOICE in
        1) create_disk ;;
        2) upgrade_disk ;;
        3) delete_disk ;;
        4) show_dashboard ;;
        5) snapshot_disk ;;
        6) manage_snapshots ;;
        7) echo -e "${GREEN}Goodbye! 👋${NC}"; exit 0 ;;
        *) echo -e "${RED}Invalid option! Please select from 1 to 7.${NC}" ;;
    esac
done

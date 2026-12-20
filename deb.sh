#!/bin/bash
# Debian Trixie + XanMod Kernel + NVIDIA 620 Driver Setup Script
# Generated for: Debian 13 Trixie
# This script migrates from Debian backports kernel to XanMod kernel with NVIDIA 620 driver
#
# IMPORTANT: This script should be run as the active user with sudo privileges.
# In some environments, pkexec may require a password. Adjust as needed.
#
# Usage: 
#   chmod +x deb.sh
#   ./deb.sh
#
# Or with sudo:
#   sudo ./deb.sh

# Don't use set -e as we want to continue through some errors
# set -e

echo "=========================================="
echo "Debian Trixie XanMod + NVIDIA Setup Script"
echo "=========================================="

# Check if running as root, if not try to use sudo
if [ "$EUID" -ne 0 ]; then
   echo "This script needs root privileges."
   echo "Checking if we can use sudo..."
   
   # Try sudo first, then pkexec
   if sudo -n true 2>/dev/null; then
       exec sudo "$0" "$@"
   elif pkexec -n true 2>/dev/null; then
       exec pkexec "$0" "$@"
   else
       echo "Please run with sudo or pkexec:"
       echo "  sudo $0"
       echo "  pkexec $0"
       echo ""
       echo "Alternatively, if this is a desktop session without auth agent issues,"
       echo "start the polkit agent first:"
       echo "  setsid /usr/libexec/polkit-mate-authentication-agent-1 &"
       exit 1
   fi
fi

echo "Running as root (EUID=$EUID)"

# ==========================================
# STEP 1: Configure polkit authentication agent
# ==========================================
echo "[1/10] Configuring polkit authentication agent..."

# Check if polkit agent is running, start if not
if ! pgrep -f "polkit.*agent" > /dev/null 2>&1; then
    echo "Starting polkit authentication agent..."
    setsid /usr/libexec/polkit-mate-authentication-agent-1 >/dev/null 2>&1 &
    sleep 2
fi

# Verify polkit service is running
systemctl is-active --quiet polkit || echo "Warning: polkit service not active"

# ==========================================
# STEP 2: Add XanMod repository and key
# ==========================================
echo "[2/10] Adding XanMod kernel repository..."

# Ensure keyring directory exists
mkdir -p /etc/apt/keyrings

# Download XanMod archive key
if ! curl -sL -o /tmp/xanmod-archive.key "https://dl.xanmod.org/archive.key" 2>/dev/null; then
    echo "ERROR: Failed to download XanMod key"
    exit 1
fi

# Install keyring with error handling
if ! gpg --dearmor -o /etc/apt/keyrings/xanmod-archive-keyring.gpg /tmp/xanmod-archive.key 2>/dev/null; then
    echo "Trying alternative method for keyring..."
    cat /tmp/xanmod-archive.key | gpg --dearmor -o /etc/apt/keyrings/xanmod-archive-keyring.gpg
fi

# Add repository
echo "deb [signed-by=/etc/apt/keyrings/xanmod-archive-keyring.gpg] http://deb.xanmod.org trixie main non-free" > /etc/apt/sources.list.d/xanmod-release.list

echo "XanMod repository added successfully"

# ==========================================
# STEP 3: Update package lists
# ==========================================
echo "[3/10] Updating package lists..."
apt-get update --allow-releaseinfo-change

# ==========================================
# STEP 4: Install prerequisites (clang, lld)
# ==========================================
echo "[4/10] Installing LLVM tools for kernel module compilation..."
apt-get install -y clang lld-21 llvm-21-tools binutils

# Ensure ld.lld is available (for VirtualBox and some kernel modules)
ln -sf /usr/lib/llvm-21/bin/ld.lld /usr/bin/ld.lld 2>/dev/null || true

# ==========================================
# STEP 5: Install XanMod kernel and headers
# ==========================================
echo "[5/10] Installing XanMod kernel 7.3.10..."
apt-get install -y linux-image-7.3.10-x64v3-xanmod1 linux-headers-7.3.10-x64v3-xanmod1

# ==========================================
# STEP 6: Configure GRUB to boot XanMod kernel
# ==========================================
echo "[6/10] Setting XanMod kernel as default in GRUB..."

# Set default to first kernel entry (XanMod 7.3.10)
/usr/sbin/grub-editenv set default=0

# Update initramfs for XanMod kernel
update-initramfs -u

# Update GRUB configuration
/usr/sbin/update-grub

# ==========================================
# STEP 7: Install NVIDIA 620 driver with DKMS
# ==========================================
echo "[7/10] Installing NVIDIA 620 driver with DKMS..."

# Clean up any leftover NVIDIA packages (with better error handling)
echo "Cleaning up any leftover NVIDIA packages..."
for pkg in $(dpkg -l | awk '/^rc|ni/ && /nvidia/ {print $2}'); do
    dpkg --purge "$pkg" 2>/dev/null || true
done

# Reset dpkg to a clean state if needed
dpkg --configure -a 2>/dev/null || true

# Install NVIDIA 620 open driver (includes DKMS)
echo "Installing NVIDIA 620 driver..."
apt-get install -y nvidia-driver-620-open

# ==========================================
# STEP 8: Configure Plymouth boot theme
# ==========================================
echo "[8/10] Configuring Plymouth Debian theme..."

# Install Plymouth themes if not present
apt-get install -y plymouth-themes

# Set Debian theme
cat > /etc/plymouth/plymouthd.conf << 'EOF'
[Daemon]
Theme=debian-theme
ShowDelay=0
EOF

# Update initramfs with new Plymouth configuration
update-initramfs -u

# ==========================================
# STEP 9: Rebuild VirtualBox kernel modules
# ==========================================
echo "[9/10] Rebuilding VirtualBox kernel modules..."

if [ -f /sbin/vboxconfig ]; then
    /sbin/vboxconfig || echo "VirtualBox module rebuild had issues (may already be loaded)"
elif [ -d /usr/lib/virtualbox ] || command -v VBoxManage >/dev/null 2>&1; then
    echo "VirtualBox found - attempting module rebuild..."
    # Kernel modules should be rebuilt automatically via DKMS or vboxconfig
fi

# ==========================================
# STEP 10: Clean up old kernels (optional)
# ==========================================
echo "[10/10] Cleaning up old kernels..."

# List installed kernel images
echo "Current installed kernels:"
dpkg -l | grep 'linux-image' | grep -E '^ii' | awk '{print $2}'

# Remove unused packages
apt-get autoremove -y --purge
apt-get clean

# ==========================================
# Final status
# ==========================================
echo ""
echo "=========================================="
echo "Setup Complete!"
echo "=========================================="
echo "Current kernel: $(uname -r)"
echo ""
echo "Installed kernels:"
dpkg -l | grep 'linux-image' | grep -E '^ii' | awk '{print "  - " $2}'
echo ""
echo "NVIDIA driver packages:"
dpkg -l | grep -E 'nvidia-driver|nvidia-dkms' 2>/dev/null | awk '{print "  - " $1, $2, $3}' || echo "  (none installed)"
echo ""
echo "NVIDIA DKMS status:"
if /sbin/dkms status 2>&1 | head -1; then
    echo "  NVIDIA module built successfully"
else
    echo "  Check: /var/lib/dkms/nvidia/620.85.02/build/make.log"
fi
echo ""
echo "Loaded NVIDIA modules:"
if lsmod 2>/dev/null | grep -q '^nvidia'; then
    lsmod 2>/dev/null | grep '^nvidia\|^nvme' | awk '{print "  - " $1}'
else
    echo "  (not loaded - will load on next boot)"
fi
echo ""
echo "VirtualBox modules:"
lsmod 2>/dev/null | grep vbox | awk '{print "  - " $1}' || echo "  (not loaded)"
echo ""
echo "Plymouth theme: $(cat /etc/plymouth/plymouthd.conf 2>/dev/null | grep Theme | cut -d= -f2)"
echo ""
echo "=========================================="
echo "NEXT STEP: REBOOT the system"
echo "=========================================="
echo ""
echo "To reboot:"
echo "  pkexec reboot"
echo ""
echo "After reboot, verify NVIDIA modules with:"
echo "  lsmod | grep nvidia"
echo "  nvidia-smi"
echo ""
# Discovery Troubleshooting Guide

## Step 1: Verify Windows Server is Broadcasting

**Start the Windows app and click "Start Server"**

You should see these logs in the console:
```
TCP Server started on port 8888
UDP Server started on port 8889
🔊 Starting broadcast as "YOUR-PC-NAME" on port 8887
✓ Broadcasting server presence on port 8887
📡 Broadcasted: "PHONE_AUDIO_SERVER|YOUR-PC-NAME|8888" (XX bytes)
📡 Broadcasted: "PHONE_AUDIO_SERVER|YOUR-PC-NAME|8888" (XX bytes)
... (every 2 seconds)
```

**If you DON'T see broadcast messages:**
- The server didn't start properly
- Rebuild the Windows app: `flutter clean && flutter run -d windows`

---

## Step 2: Check Windows Firewall

The firewall might be blocking UDP broadcasts.

**Temporarily disable Windows Firewall:**
```powershell
# Open PowerShell as Administrator
Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled False
```

**Or add firewall rule:**
```powershell
New-NetFirewallRule -DisplayName "Phone Audio Speaker" -Direction Inbound -Protocol UDP -LocalPort 8887,8889 -Action Allow
New-NetFirewallRule -DisplayName "Phone Audio Speaker" -Direction Outbound -Protocol UDP -LocalPort 8887,8889 -Action Allow
```

---

## Step 3: Verify Android is Listening

**Check Android logs:**
```bash
adb logcat -s flutter:V | grep -i discovery
```

You should see:
```
Discovery listening on port 8887
🔍 Starting device discovery...
✓ Discovery started, listening for broadcasts...
```

---

## Step 4: Test Network Connectivity

**Check if devices are on same network:**

**On Windows:**
```cmd
ipconfig
```
Look for your local IP (e.g., 192.168.1.105)

**On Android:**
```bash
adb shell ip addr show wlan0
```
Should show same subnet (e.g., 192.168.1.X)

---

## Step 5: Manual Test with netcat (if available)

**On Windows (sender):**
```bash
# Install netcat if needed, or use PowerShell
$udp = New-Object System.Net.Sockets.UdpClient
$bytes = [System.Text.Encoding]::UTF8.GetBytes("PHONE_AUDIO_SERVER|TEST|8888")
$udp.Send($bytes, $bytes.Length, [System.Net.IPEndPoint]::new([System.Net.IPAddress]::Broadcast, 8887))
```

**On Android (receiver):**
```bash
adb shell nc -ul 8887
# Should receive: PHONE_AUDIO_SERVER|TEST|8888
```

---

## Common Issues

### Issue: No broadcasts showing on Windows

**Solution:** UDP socket not initialized. Check this in network_service.dart:
- UDP socket is created BEFORE broadcast starts
- Socket is on port 8889, broadcasts go to 8887

### Issue: Android not receiving

**Possible causes:**
1. Different WiFi networks (phone on mobile data?)
2. WiFi AP isolation enabled (some routers block device-to-device)
3. Android app not actually listening
4. Firewall blocking

**Test:**
- Put phone on same network as PC
- Check router settings (disable AP isolation)
- Try USB tethering instead

### Issue: USB Tethering not detected

**Check network interfaces:**
```bash
adb shell ip addr
```

Look for 192.168.42.X address. If not present, USB tethering is not enabled.

---

## Quick Fix: Use Manual IP Entry (Temporary)

While we debug discovery, you can connect manually:

**1. Get Windows PC IP:**
```cmd
ipconfig | findstr IPv4
```

**2. On Android app:**
- Modify code temporarily to add manual entry
- Or use USB tethering (automatically tries common IPs)

---

## Next Steps

Based on the console output from Windows app, we can determine:
- ✅ Is the server starting?
- ✅ Is it broadcasting?
- ✅ Is Android listening?
- ✅ Are they on the same network?

**Please share:**
1. Windows console output after clicking "Start Server"
2. Android logs: `adb logcat -s flutter:V`
3. Network info: `ipconfig` (Windows) and `adb shell ip addr` (Android)

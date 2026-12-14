#!/bin/zsh

# ─── 路径配置（由 Agent 在安装时自动替换为实际路径）─────────────────
ADB_PATH="/Users/charliej/platform-tools/adb"
SCRCPY="/opt/homebrew/Cellar/scrcpy/3.2/bin/scrcpy"
# ─────────────────────────────────────────────────────────────────────

TMP_DEV="/tmp/adb_devices_output.txt"
TMP_MODELS="/tmp/adb_models_output.txt"
TMP_SH="/tmp/scrcpy_app_get_models.sh"
rm -f "$TMP_DEV" "$TMP_MODELS" "$TMP_SH"

# ===== 1. Terminal 跑 adb devices（借道 Terminal 解决 USB 权限问题）=====
osascript <<APPLESCRIPT >/dev/null
tell application "Terminal"
    do script "$ADB_PATH devices > $TMP_DEV 2>&1; echo DONE >> $TMP_DEV; exit"
end tell
APPLESCRIPT

# 等待 adb devices 执行完成
for i in 1 2 3 4 5 6 7 8 9 10; do
  if [ -f "$TMP_DEV" ] && grep -q "DONE" "$TMP_DEV"; then break; fi
  sleep 0.5
done

# 解析设备列表
DEVICES=$(awk 'NR>1 && $2=="device" {print $1}' "$TMP_DEV")
rm -f "$TMP_DEV"

if [ -z "$DEVICES" ]; then
  osascript -e 'display dialog "未检测到已连接的安卓设备。\n请检查 USB 连接后重试。" buttons {"好的"} default button 1 with icon stop'
  exit 0
fi

# ===== 2. 写临时脚本让 Terminal 获取设备品牌型号 =====
{
  echo "#!/bin/zsh"
  echo "rm -f \"$TMP_MODELS\""
  while IFS= read -r d; do
    [ -z "$d" ] && continue
    echo "printf '%s|' '$d' >> \"$TMP_MODELS\""
    echo "$ADB_PATH -s $d shell getprop ro.product.brand | tr -d '\r' | tr -d '\n' >> \"$TMP_MODELS\""
    echo "printf '|' >> \"$TMP_MODELS\""
    echo "$ADB_PATH -s $d shell getprop ro.product.model | tr -d '\r' >> \"$TMP_MODELS\""
  done <<< "$DEVICES"
  echo "echo DONE >> \"$TMP_MODELS\""
} > "$TMP_SH"
chmod +x "$TMP_SH"

osascript <<APPLESCRIPT >/dev/null
tell application "Terminal"
    do script "zsh $TMP_SH; exit"
end tell
APPLESCRIPT

for i in 1 2 3 4 5 6 7 8 9 10; do
  if [ -f "$TMP_MODELS" ] && grep -q "DONE" "$TMP_MODELS"; then break; fi
  sleep 0.5
done
rm -f "$TMP_SH"

# ===== 3. 解析 [serial|brand|model] 构建显示名称 =====
LIST=""
while IFS= read -r line; do
  [ -z "$line" ] && continue
  [[ "$line" == "DONE" ]] && continue

  SERIAL_LINE="${line%%|*}"
  REST="${line#*|}"
  BRAND="${REST%%|*}"
  MODEL="${REST#*|}"

  # 品牌首字母大写
  if [ -n "$BRAND" ]; then
    BRAND_PRETTY=$(echo "$BRAND" | awk '{print toupper(substr($0,1,1)) tolower(substr($0,2))}')
  else
    BRAND_PRETTY=""
  fi

  [ -z "$MODEL" ] && MODEL="unknown"

  if [ -n "$BRAND_PRETTY" ]; then
    DISPLAY="$BRAND_PRETTY $MODEL ($SERIAL_LINE)"
  else
    DISPLAY="$MODEL ($SERIAL_LINE)"
  fi

  LIST+="\"$DISPLAY\", "
done < "$TMP_MODELS"
LIST="${LIST%, }"
rm -f "$TMP_MODELS"

# 兜底：如果品牌型号都没拿到，直接用序列号
if [ -z "$LIST" ]; then
  while IFS= read -r d; do
    [ -z "$d" ] && continue
    LIST+="\"$d ($d)\", "
  done <<< "$DEVICES"
  LIST="${LIST%, }"
fi

# ===== 4. 系统弹窗选择设备 =====
CHOICE=$(osascript <<EOF
set deviceList to {$LIST}
set picked to choose from list deviceList with prompt "选择要投屏的设备：" default items {item 1 of deviceList} OK button name "投屏" cancel button name "取消"
if picked is false then return ""
return item 1 of picked
EOF
)

[ -z "$CHOICE" ] && exit 0

# 从显示字符串中提取序列号
SERIAL=$(echo "$CHOICE" | awk -F'[()]' '{print $(NF-1)}')
TITLE=$(echo "$CHOICE" | awk -F' \\(' '{print $1}')

# ===== 5. 启动 scrcpy 投屏 =====
osascript <<APPLESCRIPT >/dev/null
tell application "Terminal"
    do script "$SCRCPY -s $SERIAL --window-title=\"$TITLE\""
end tell
APPLESCRIPT

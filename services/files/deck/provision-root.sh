#!/usr/bin/env bash
# ============================================================
#  deckkit / files —— Deck 侧 root 配置（一次性，幂等）
#
#  做四件事：
#    1. 启用 NFS 服务端（nfs-utils 官方预装，不用解锁只读层）
#    2. 把 Deck 家目录导出给局域网
#    3. firewalld 放行 2049 / 20048 / **111**（少 111 则 macOS 的 vers=3 挂不上）
#    4. 装开机自愈单元 deckkit-nfs-restore（把这些在每次开机补回去）
#
#  全部落在 overlay 上，SteamOS 大版本更新后可能被清掉 —— 重跑本脚本即可。
#
#    bash provision-root.sh              配置
#    bash provision-root.sh --revert     撤销（停 NFS、删 /etc/exports）
#    bash provision-root.sh --powersave  额外持久关闭 WiFi 省电（默认不动）
# ============================================================
set -uo pipefail

DECK_HOME_DIR="${DECK_HOME_DIR:-/home/deck}"   # deck 的家目录（sudo 下 $HOME 是 /root）
EXPORT_DIR="${DECK_NFS_DIR:-$DECK_HOME_DIR}"
CLIENT_NET="${DECK_NFS_NET:-10.0.0.0/24}"
NM_CONF="/etc/NetworkManager/conf.d/99-wifi-powersave-off.conf"

ok()   { printf '\033[1;32m[✓]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[✗]\033[0m %s\n' "$*" >&2; exit 1; }
step() { printf '\n\033[1;36m══ %s\033[0m\n' "$*"; }

# 拿 sudo 的三种情况，按顺序试：
#   ① 免密（-n）→ 直接用，不碰密码；
#   ② 有交互终端 → `sudo -v` 现场问一次密码（缓存 15 分钟，后面每条 sudo 都不再问）；
#   ③ 都没有 → 才 die。
# 为什么②必须有：SteamOS 更新会把 /etc/sudoers.d 一起重置，而「修好这套东西」
# 的唯一入口就是本脚本 —— 硬性要求免密等于在故障时把自己锁在门外（踩过）。
if sudo -n true 2>/dev/null; then
  :
elif [ -t 0 ] && sudo -v 2>/dev/null; then
  ok "已取得 sudo（交互授权，15 分钟内有效）"
else
  die "没有可用的 sudo。两条路：
    1) 在 Deck 的 Konsole 里直接跑本脚本（会问一次密码）；
    2) 配免密：echo \"deck ALL=(ALL) NOPASSWD:ALL\" | sudo tee /etc/sudoers.d/zz-deck-nopasswd >/dev/null
       sudo chmod 440 /etc/sudoers.d/zz-deck-nopasswd"
fi

DECK_HOME_DIR="${DECK_HOME_DIR:-/home/deck}"
RESTORE_SH="${DECK_HOME_DIR}/deckkit/bin/nfs-restore.sh"
RESTORE_UNIT_SRC="${DECK_HOME_DIR}/deckkit/services/files/deckkit-nfs-restore.service"
RESTORE_UNIT_DST="/etc/systemd/system/deckkit-nfs-restore.service"

# ---------------- 撤销 ----------------
if [ "${1:-}" = "--revert" ]; then
  step "撤销"
  sudo systemctl disable --now deckkit-nfs-restore 2>/dev/null
  sudo rm -f "$RESTORE_UNIT_DST" && ok "开机自愈单元已删除"
  sudo systemctl daemon-reload 2>/dev/null
  sudo rm -f /etc/exports && ok "/etc/exports 已删除"
  sudo exportfs -ra 2>/dev/null
  sudo systemctl disable --now nfs-server 2>/dev/null && ok "NFS 已停用"
  sudo rm -f "$NM_CONF" && ok "WiFi 省电配置已删除"
  sudo systemctl reload NetworkManager 2>/dev/null
  echo "  （rpcbind 保留：其他服务可能也在用）"
  exit 0
fi

step "1/4  WiFi 省电"
# 默认不动：Deck 常用于挂机游戏，省电模式对续航有意义。
if [ "${1:-}" = "--powersave" ]; then
  echo "  改前: $(iw dev wlan0 get power_save 2>&1)"
  sudo iw dev wlan0 set power_save off 2>/dev/null && ok "运行时已关闭"
  sudo mkdir -p "$(dirname "$NM_CONF")"
  printf '[connection]\nwifi.powersave = 2\n' | sudo tee "$NM_CONF" >/dev/null
  ok "已写 ${NM_CONF}（重启后仍生效）"
else
  echo "  跳过（保持 $(iw dev wlan0 get power_save 2>&1 | awk '{print $NF}')）"
  echo "  想持久关闭：bash $0 --powersave"
fi

step "2/4  启用 NFS 服务端"
sudo systemctl enable --now rpcbind.socket rpcbind.service >/dev/null 2>&1
sudo systemctl enable --now nfs-server.service >/dev/null 2>&1
sleep 1
printf '  nfs-server: %s\n' "$(systemctl is-active nfs-server)"
printf '  rpcbind   : %s\n' "$(systemctl is-active rpcbind)"
systemctl is-active nfs-server >/dev/null || die "nfs-server 没起来，看 journalctl -u nfs-server"

step "3/4  导出 $EXPORT_DIR"
[ -d "$EXPORT_DIR" ] || die "导出目录不存在：$EXPORT_DIR"
# all_squash + anonuid=1000：Mac（uid 501）的写入全映射成 deck，
# 否则 NFS 按原始 uid 落盘，Mac 写进来的文件 deck 自己反而改不动。
# insecure：允许客户端用 >1024 的源端口（macOS 客户端常见）。
sudo tee /etc/exports >/dev/null <<EOF
# Steam Deck 家目录共享 —— 由 deckkit/files 的 provision-root.sh 生成
# 撤销：bash provision-root.sh --revert
$EXPORT_DIR  $CLIENT_NET(rw,sync,no_subtree_check,all_squash,anonuid=1000,anongid=1000,insecure)
EOF
ok "已写 /etc/exports"
sudo exportfs -ra 2>&1 | sed 's/^/  /'
echo "  --- 当前导出 ---"
sudo exportfs -v 2>/dev/null | sed 's/^/  /'

if systemctl is-active firewalld >/dev/null 2>&1; then
  warn "firewalld 在跑，放行 NFS"
  # 三个服务一个都不能少：nfs=2049、mountd=20048、**rpc-bind=111**。
  # 少 rpc-bind 是最阴的一种：2049/20048 都通（public 区域放了 1024-65535），
  # 但 macOS 的 NFSv3 客户端要先问 portmapper，于是连 111 被 RST，
  # 客户端只看到「Connection refused」，Finder 回一句和账号有关的套话。
  sudo firewall-cmd --permanent --add-service=nfs >/dev/null 2>&1
  sudo firewall-cmd --permanent --add-service=mountd >/dev/null 2>&1
  sudo firewall-cmd --permanent --add-service=rpc-bind >/dev/null 2>&1
  sudo firewall-cmd --reload >/dev/null 2>&1
  ok "已放行（含 111/rpc-bind）"
fi

step "4/4  开机自愈单元"
# 上面这几样全在 /etc 上，SteamOS 更新会把 overlay 恢复成出厂状态。单元本身
# 也吃 /etc（大版本更新同样会带走），但它能扛住「重启 / firewalld 自己 reload /
# 手误删了 exports」这些日常丢失 —— 大更新之后仍然重跑一次本脚本。
[ -f "$RESTORE_UNIT_SRC" ] || warn "找不到单元模板 $RESTORE_UNIT_SRC（跳过；重跑 deck files provision 会传上来）"
if [ -f "$RESTORE_UNIT_SRC" ] && [ -f "$RESTORE_SH" ]; then
  sudo chmod +x "$RESTORE_SH"
  # 模板里的 @…@ 换成这台机器的实际值，装成系统单元
  sudo sed -e "s|@DECK_HOME@|$DECK_HOME_DIR|g" \
           -e "s|@EXPORT_DIR@|$EXPORT_DIR|g" \
           -e "s|@CLIENT_NET@|$CLIENT_NET|g" \
           "$RESTORE_UNIT_SRC" | sudo tee "$RESTORE_UNIT_DST" >/dev/null || die "写 $RESTORE_UNIT_DST 失败"
  sudo systemctl daemon-reload 2>/dev/null
  sudo systemctl enable deckkit-nfs-restore >/dev/null 2>&1 && ok "已启用 deckkit-nfs-restore（排在 nfs-server 之前跑）"
  sudo systemctl start deckkit-nfs-restore >/dev/null 2>&1
  echo "  日志：journalctl -u deckkit-nfs-restore -b"
fi

echo
ok "完成。Mac 侧挂载："
echo "     deck files mount"
echo "     或 Finder cmd+K → nfs://$(hostname 2>/dev/null || echo steamdeck.local)${EXPORT_DIR}"

#!/usr/bin/env bash
# ============================================================
#  deckkit / files —— 开机自愈（root，systemd oneshot）
#
#  为什么有它：NFS 这一整套的地基全在 /etc 上，而 SteamOS 更新会把 overlay
#  上的 /etc 恢复成出厂状态 —— 于是：
#    · /etc/exports 变回整份注释 → exportfs 「安静地什么都没导出」
#    · firewalld 的 public 区域回到「1024-65535 + ssh」→ portmapper 的 111
#      （低端口）被 REJECT，而 2049/20048 反而通，现象特别像「服务端没问题」
#  两者叠在一起的后果是 Mac 挂不上，且报错完全指不到根因（实测踩到：
#  2026-10 那次 Finder 只回「此文件服务器将不允许任何额外的用户登录」）。
#
#  这个脚本做的事就三件，全部幂等、失败不阻塞开机：
#    1. /etc/exports 里没有导出就补一行
#    2. 把 rpcbind / nfs-server 重新 enable（更新后可能被停用）
#    3. firewalld 在跑就永久放行 rpc-bind / nfs / mountd，并 reload
#
#    nfs-restore.sh <导出目录> <客户端网段>
#      例：nfs-restore.sh /home/deck 10.0.0.0/24
#
#  单元：/etc/systemd/system/deckkit-nfs-restore.service（由 provision 安装，
#  排在 nfs-server.service 之前跑）。手动跑一次：systemctl start deckkit-nfs-restore
# ============================================================
set -uo pipefail

EXPORT_DIR="${1:-/home/deck}"
CLIENT_NET="${2:-10.0.0.0/24}"

log() { printf '[nfs-restore] %s\n' "$*"; }   # 进 journal：journalctl -u deckkit-nfs-restore

[ -d "$EXPORT_DIR" ] || { log "跳过：导出目录不存在 $EXPORT_DIR"; exit 0; }

# ① 导出：只认「$1 就是这个目录」的那一行 —— 出厂模板里的例子全是注释，不算
if ! awk -v d="$EXPORT_DIR" '$1 == d { f = 1 } END { exit !f }' /etc/exports 2>/dev/null; then
  printf '%s  %s(rw,sync,no_subtree_check,all_squash,anonuid=1000,anongid=1000,insecure)\n' \
    "$EXPORT_DIR" "$CLIENT_NET" >> /etc/exports && log "补上导出 $EXPORT_DIR → $CLIENT_NET"
fi

# ② 服务端。只 enable、不 start nfs-server：本单元排在它前面（Before=），
#    在里面启它就成死锁。rpcbind 要先起来（exportfs 和 mountd 都靠它）。
systemctl enable rpcbind.socket rpcbind.service nfs-server >/dev/null 2>&1
systemctl start rpcbind.socket rpcbind.service >/dev/null 2>&1
# nfsd 已经在跑时立刻生效；没在跑时 nfs-server 自己起来会 exportfs -r 一遍
exportfs -ra >/dev/null 2>&1 || true

# ③ 防火墙。public 区域默认只开 1024-65535 —— 111 是低端口，必须单独放行，
#    否则 macOS 的 NFSv3 客户端连 portmapper 都问不到（会被 RST，客户端看到
#    的是「Connection refused」，Finder 则给一句和账号有关的套话）。
if systemctl is-active --quiet firewalld 2>/dev/null; then
  firewall-cmd --permanent --add-service=rpc-bind --add-service=nfs --add-service=mountd >/dev/null 2>&1
  firewall-cmd --reload >/dev/null 2>&1
  log "firewalld 已放行 rpc-bind / nfs / mountd"
fi

log "完成（导出 $EXPORT_DIR → $CLIENT_NET）"

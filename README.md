# aur-auto-update

定时检查你在 AUR 维护的包对应的上游仓库（GitHub release/tag），有新版本就更新 PKGBUILD 与 .SRCINFO 并推送到 `aur.archlinux.org`。

## 管理哪些包

| 包 | 上游 | 版本来源 | 特殊处理 |
|---|---|---|---|
| `wowtype-core` | Gloridust/WowType | release | checksum 取上游 SHA256SUMS |
| `flclash-myflavor-bin` | myflavor/FlClash | release | 架构特定 checksum |
| `linux-wallpaperengine-v3-bin` | Become-ILLUSORY/linux-wallpaperengine | release | x86-64-v3 自构建 |
| `mactahoe-icon-theme` | vinceliuice/MacTahoe-icon-theme | tag | 日期式 tag（`-`→`.`） |
| `wordcraft-private-bin` 等 14 个 craft 套件 | storytold/<app> | release | 官方 `.pkg.tar.zst` 重打包，checksum 锁官方 SHA256SUMS.txt；首次由 bootstrap/ 自动建仓 |
| `uu-remote-linux-private-bin` | VallierDev/uu-remote-linux | release | 非官方 UU 远程被控端，source 直连 GitHub，镜像官方 .deb 布局，双架构 checksum 锁伴随 .sha256 |
| `oplus-connect-private-bin` | YuKongA/oplus-connect（本仓库 build-oplus 自编译） | 本仓库 GitHub Release | CI 用 cachyos-v3 编译出 `.pkg.tar.zst` 发到 `oplus-connect-latest`，AUR 包重打包它；版本=上游 git rev-count `1.0.0.r<N>.g<sha>`，checksum 取 Release asset digest |
| `misterdownloadmanager-private-bin` | anefzaoui/misterdownloadmanager | release | 预编译 Linux tar.gz 重打包，checksum 取上游 `SHA256SUMS.txt`；上游 tar.gz 不含 `.desktop`/图标，由 PKGBUILD 补 |
| `umbriel-git-v3-bin` | noctalia-dev/umbriel（本仓库 build-umbriel 自编译） | 本仓库 GitHub Release | CI 用 `cachyos/cachyos-v3` 编译出 `.pkg.tar.zst` 发到 `umbriel-latest`，AUR 包重打包它；版本=上游 git rev-count `0.1.0.r<N>.g<sha>`，checksum 取 Release asset digest。上游无 tag/release，只跟 main |
| `zed-private-bin` | LI-NA/zed-i18n | release | Zed 多语言版（13 语言合成包）Debian 包重打包，仅 x86_64。版本用 deb control 的 `1.31.0+i18n.1` 写法（tag 是 `v1.31.0-i18n.1`）。上游 deb 是 `usr/lib/zed-i18n/` 下的自包含树，启动脚本 `usr/bin/zed-i18n` 改名为 `zedg`；不装随包的 9 个 Ubuntu 库，也不装 `zed` 软链，故不与 `extra/zed` 冲突。每次更新从 `bootstrap/zed-private-bin/` 模板整份重写 PKGBUILD。checksum 取 release asset digest → 上游 `SHA256SUMS.txt` → 下载现算，三级回退 |
| `zed-v3-bin` | Become-ILLUSORY/zed-v3-build（本仓库外单独建的构建仓） | 该仓 GitHub Release | Zed 汉化版的 **x86-64-v3** 自编译重打包（普通 x86_64 版见 `zed-private-bin`）。CI 用 `cachyos/cachyos-v3` 容器，系统库与自身代码都是 v3（`-C target-cpu=x86-64-v3`）；产物是 `.pkg.tar.zst`，直接解包重装。tag=`v3-v<版本>`，checksum 取 Release asset digest。需 AVX2/FMA/BMI2（Haswell 2013+ / 全部 Zen），更老 CPU 会 SIGILL。运行时自动更新已在编译期禁用，升级走 pacman |
| `scrcpy-gui-private-bin` | SimonAKing/scrcpy-gui | release | scrcpy 的现代桌面 GUI（Electron）。取上游 `Scrcpy.GUI-<ver>-linux-amd64.deb` 重打包（比 tar.gz 多 desktop+图标）；包里内置 adb/scrcpy/scrcpy-server 二进制，运行时不需要系统再装 scrcpy。`resources/app-update.yml` 被删以禁用应用内自更新（升级走 pacman）。checksum 取 release asset digest → 上游 `SHA256SUMS.txt` → 下载现算。每次更新从 `bootstrap/scrcpy-gui-private-bin/` 模板整份重写 PKGBUILD |
| `flclash-private-bin` | concord-net/FlClash | release | FlClash 代理客户端（Concord 内核，官方主线）。取上游 `FlClash-<ver>-linux-amd64.deb` 重打包，保留 `/opt/FlClash/` 布局并补 `/usr/bin/FlClash` 软链；TUN 模式由内置 `FlClashHelperService` 经 pkexec 注册 `/etc/systemd/system/flclash-helper.service`（单元带运行者 UID/GID，不能随包预置），卸载时由 `.install` 的 `post_remove` 清理。`options=('!strip' '!debug')`：`FlClashCore` 的 sha256 锁在 `manifest.json` 里，strip 会让 helper 拒绝启动内核。删掉未使用的 `libdartjni.so`（仅 Android JNI，NEEDED `libjvm.so`）。conflicts 同上游的 `flclash` / `flclash-bin` / `flclash-oixcloud` / `flclash-appimage-bin`，以及与它共用 application-id `com.follow.clash`、数据目录 `~/.local/share/com.follow.clash` 的 `flclash-myflavor-bin`。checksum 取 release asset digest → 上游 `FlClash-<ver>-SHA256SUMS` → 下载现算。每次更新从 `bootstrap/flclash-private-bin/` 模板整份重写 PKGBUILD 与 `.install` |

craft 系列（14 个）：`wordcraft` `deckcraft` `photocraft` `vectorcraft` `filmcraft` `lightcraft` `pdfcraft` `effectcraft` `designcraft` `figcraft` `soundcraft` `cadcraft` `gridcraft` `texturecraft`，均为 `*-private-bin` 自用包，脚本由 `/tmp` 生成的统一模板派生。

## 工作方式

- `lib/common.sh`：共享函数（GitHub API 查版本、比较版本、改 PKGBUILD、算 checksum、push AUR）
- `packages/<pkg>.sh`：每个包一个更新逻辑（`run()` 函数）
- `update-all.sh`：遍历每个包——先探测 AUR 仓库是否存在（RPC 探测，git ls-remote 不可靠），不存在则用 `bootstrap/<pkg>/` 的初版 PKGBUILD+.SRCINFO 首次建仓推送，存在则 clone AUR 仓库 → 执行包的 `run()` → 有改动就 commit+push

每个包的 `run()` 独立、幂等：当前已是最新时就跳过。

### 上游重发同版本资产

`run()` 只看版本号，上游用同一 tag 重发 release（删掉重建，资产内容变了但版本号不变）时会被判定为"无需更新"，AUR 里锁的 sha256 就会失效，用户 `makepkg` 必然校验失败。

`update-all.sh` 在 `run()` 之后额外跑一遍 `detect_upstream_republish`（`lib/common.sh`）：它不依赖包脚本，直接解析 `.SRCINFO` 里每个 `source` 的 URL 与 `sha256`，与 GitHub API 返回的 asset `digest`（GitHub 侧计算的真值）比对。不一致就写回新校验和并把 `pkgrel` +1（版本号没变但内容变了，不 bump 则已装该版本的用户不会升级）。仅当能定位到同一个 release 资产时才判定；release 被删或 API 查询失败一律放行，不做猜测。

### 下载直连

`source` 一律直连 GitHub（`https://github.com/...`），不再挂第三方加速镜像前缀。

2026-12 起停用镜像：常用的几个代理（`ghfast.top`、`gh-proxy.cn`、`cdn.gh-proxy.org`）反复 503 或中途断流，比直连更不可靠，且镜像故障会被误判成包本身有问题。直连 GitHub release 实测约 8MB/s。

## 手动运行

```bash
bash update-all.sh                 # 全部包
bash update-all.sh packages/pkg-flclash-myflavor-bin.sh   # 只跑一个
```

dry-run（改动本地提交，不 push AUR）：

```bash
AUR_PUSH=0 bash update-all.sh
```

## GitHub Actions 配置

仓库 `Settings → Secrets and variables → Actions` 里加一个 secret：

- `AUR_SSH_KEY`：你访问 `aur.archlinux.org` 的 SSH 私钥全文（`ssh-keygen` 生成的那个 `id_ed25519` 内容）。对应公钥要已在 AUR 账户页面登记。

workflow（`.github/workflows/update-aur.yml`）每天 22:30 UTC 自动跑一次，也可在 Actions 页面手动触发（`workflow_dispatch`；`force-rebuild-oplus` / `force-rebuild-umbriel` 可强制重编）。

> 自编译包（`oplus-connect`、`umbriel`）先由 `build-*` job 用容器编译出 `.pkg.tar.zst` 发到本仓库 Release，`update` job 再读 Release 里的资产 digest 更新对应 AUR 包。所以这两个包在 AUR 上的版本会滞后最多一轮（构建产物发布后，下一次 `update-all.sh` 才同步）。`build-*` job 失败不影响其余包更新（`if: always()`）。

- `build-oplus`：`archlinux:latest` 容器（官方 rust 无 AVX-512，避免 cachyos-v3 `target-cpu=native` 编出 zmm 指令在无 AVX-512 的 CPU 上 SIGILL）。
- `build-umbriel`：`cachyos/cachyos-v3` 容器，`-march=x86-64-v3` 由镜像的 `/etc/makepkg.conf` 注入，产物面向 x86-64-v3。

## 新增一个自编译包（源码构建 → Release → AUR 重打包）

参照 `umbriel`：
1. `build/<upstream>/PKGBUILD`：源码构建用，`pkgver()` 从源码 git 生成单调递增版本（如 `0.1.0.r<N>.g<sha>`），构建依赖写全在 `makedepends`。
2. `.github/workflows/update-aur.yml` 里复制 `build-umbriel` 改仓库/镜像/tag。
3. `bootstrap/<pkg>/` 放 AUR 侧重打包 PKGBUILD（`source` 直连本仓库 Release asset，`package()` 用 `bsdtar` 解包），`makepkg --printsrcinfo > .SRCINFO`。
4. `packages/pkg-<pkg>.sh`：仿 `pkg-umbriel-git-v3-bin.sh`，从 Release asset 名解析版本、取 `.digest`，字符串相等判更新。

## 新增一个包

1. 在 `packages/` 下写 `<pkg>.sh`，`source lib/common.sh`，实现 `run()`：
   - 用 `srcinfo_val pkgver` 读当前版本
   - 用你可靠的方式拿上游最新版本（`gh api .../releases/latest` 或 `/tags`）
   - 版本落后就改 PKGBUILD（`set_var` / `set_checksum_item` / `shasum_of_url`），再 `gen_srcinfo`
2. 用 `AUR_PUSH=0 bash update-all.sh packages/<pkg>.sh` dry-run 验证
3. commit 推到本仓库即可

## 依赖检查

两个检查互补，都在 `.github/workflows/check-deps.yml`：

| 脚本 | 做法 | 能发现 |
|---|---|---|
| `scripts/check-deps.sh` | 只 `pacman -Sp` 解析依赖名 | 依赖在仓库里不存在 |
| `scripts/check-install-deps.sh` | 真实构建+安装，扫包内 ELF 的 NEEDED | depends 漏声明（库存在但没写进 depends） |

后者是必需的：pacman 只校验 depends 能否解析，不关心二进制实际 NEEDED 了什么。`flclash-myflavor-bin` 就是典型——托盘插件直接链接 `libayatana-indicator3.so.7`，而 `libayatana-appindicator` 从 0.6.0 起不再传递依赖 `libayatana-indicator`。开发机上因为别的包装了它而一切正常，干净系统上托盘插件却加载失败。

隔离方式：每个包都在「只装它自己声明的 depends」的环境里安装，测完立即卸载（连同依赖）回到基线，再测下一个。不隔离的话，上一个包的依赖会掩盖下一个包缺失的依赖，检查就形同虚设。每个包一个 matrix job 并行跑（单包要下载上游产物，串行会超时）。

本地只查一个包：

```bash
sudo ONLY=flclash-myflavor-bin bash scripts/check-install-deps.sh
```

注意：这个检查会真实 `pacman -S`/`pacman -Rns`，只适合在容器或一次性环境里跑，别在主力机上执行。
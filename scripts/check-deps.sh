#!/usr/bin/env bash
# 依赖可解析性检查（只读）。
#
# 在 archlinux 容器里用 pacman 实际解析每个包的 depends / optdepends / makedepends，
# 判断能否在官方仓库解析到（包含 provides 提供的虚拟包，例如 sdl2 由 sdl2-compat 提供）。
#
# 设计原则：任何单点失败都不中止，全部跑完后统一输出一份 markdown 报告。
# 不修改 AUR、不构建、不 push。

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

AUR_BASE="${AUR_BASE:-https://aur.archlinux.org}"
OUT="${OUT:-/tmp/deps-report}"
SUMMARY="${REPORT:-}"

# 清理目录：允许失败（目录可能属主不同），失败也不该让检查中断
rm -rf "$OUT" 2>/dev/null || true
mkdir -p "$OUT" 2>/dev/null || true
TSV="$OUT/deps.tsv"
: > "$TSV" 2>/dev/null || { echo "!! 无法写入 $TSV"; exit 1; }

mapfile -t PKGS < <(ls packages/pkg-*.sh 2>/dev/null | sed 's|.*/pkg-||; s|\.sh$||' | sort)
if [[ ${#PKGS[@]} -eq 0 ]]; then
  # 不用 exit 1：让 workflow 保持绿，信息写进报告与 annotation
  echo "::error::没有找到 packages/pkg-*.sh（工作目录不对？）"
  PKGS=()
  NOINPUT=1
else
  NOINPUT=0
  echo "共 ${#PKGS[@]} 个包待检查"
fi

for pkg in "${PKGS[@]}"; do
  echo "===== $pkg"
  work="$OUT/$pkg"
  rm -rf "$work"
  mkdir -p "$work"

  # 自编译包（如 umbriel-git-v3-bin）在 AUR 上是“重打包”包，其 PKGBUILD 只有在
  # bootstrap/ 里才有；AUR 网页接口取不到。优先用本仓库 bootstrap/，其次 build/，
  # 都没有才回退到 AUR。
  if [[ -f "$ROOT/bootstrap/$pkg/PKGBUILD" ]]; then
    cp "$ROOT/bootstrap/$pkg/PKGBUILD" "$work/PKGBUILD"
    # 可选安装脚本（pkgname.install）也一并带入，否则 makepkg 会因缺文件失败
    for f in "$ROOT/bootstrap/$pkg"/*.install; do
      [[ -f "$f" ]] && cp "$f" "$work/"
    done
  elif [[ -f "$ROOT/build/$pkg/PKGBUILD" ]]; then
    cp "$ROOT/build/$pkg/PKGBUILD" "$work/PKGBUILD"
  elif ! curl -fsSL --retry 3 --max-time 60 \
      "$AUR_BASE/cgit/aur.git/plain/PKGBUILD?h=$pkg" -o "$work/PKGBUILD"; then
    printf '%s\t%s\t%s\tERROR\t%s\n' "$pkg" "-" "-" "取不到 AUR PKGBUILD" >> "$TSV"
    echo "  !! 取不到 PKGBUILD"
    continue
  fi

  if ! ( cd "$work" && makepkg --printsrcinfo > .SRCINFO 2>"$work/makepkg.err" ); then
    # install=/changelog= 指向的文件不在 AUR 网页接口里，先按名字补齐再试一次
    if grep -qiE "install file|changelog" "$work/makepkg.err" 2>/dev/null; then
      # makepkg 的报错里直接带文件名（PKGBUILD 里常写成 $pkgname.install，无法静态展开）
      mapfile -t missfiles < <(sed -n 's/.*file *(\([^)]*\)) does not exist.*/\1/p' "$work/makepkg.err")
      for inst in "${missfiles[@]}"; do
        curl -fsSL --retry 2 --max-time 30 \
          "$AUR_BASE/cgit/aur.git/plain/$inst?h=$pkg" -o "$work/$inst" 2>/dev/null || true
      done
    fi
    if ! ( cd "$work" && makepkg --printsrcinfo > .SRCINFO 2>"$work/makepkg.err" ); then
      printf '%s\t%s\t%s\tERROR\t%s\n' "$pkg" "-" "-" \
        "makepkg 失败: $(tr '\n' ' ' < "$work/makepkg.err" | cut -c1-160)" >> "$TSV"
      echo "  !! makepkg --printsrcinfo 失败"
      continue
    fi
  fi

  # .SRCINFO 每行形如 "\tdepends = glibc"（行首是 TAB），先去掉前导空白再匹配。
  mapfile -t ENTRIES < <(sed 's/^[[:space:]]*//' "$work/.SRCINFO" | awk -F' = ' '
    $1 ~ /^(depends|makedepends|optdepends)(_[a-z0-9_]+)?$/ {
      key = $1
      sub(/_[a-z0-9_]+$/, "", key)
      print key "\t" $2
    }')

  if [[ ${#ENTRIES[@]} -eq 0 ]]; then
    echo "  (无依赖条目)"
    continue
  fi

  while IFS=$'\t' read -r cat raw; do
    [[ -z "${raw:-}" ]] && continue

    # optdepends 形如 "alsa-lib: sound support"，取冒号前
    name="${raw%%:*}"
    # 去掉版本约束 "foo>=1.2"
    name="${name%%[<>=]*}"
    name="$(printf '%s' "$name" | tr -d '[:space:]')"
    [[ -z "$name" ]] && continue

    # -Sp 只解析不安装；rc=0 即代表 pacman 能在仓库里满足该目标（含 provides）
    printed="$(pacman -Sp --print-format '%n' --noconfirm "$name" 2>/dev/null)"
    rc=$?

    if (( rc == 0 )); then
      resolved="$(printf '%s\n' "$printed" | head -n1)"
      [[ -z "$resolved" ]] && resolved="$name"
      printf '%s\t%s\t%s\tOK\t%s\n' "$pkg" "$name" "$cat" "$resolved" >> "$TSV"
    else
      printf '%s\t%s\t%s\tMISSING\t-\n' "$pkg" "$name" "$cat" >> "$TSV"
      echo "::warning::$pkg 的依赖 $name 在官方仓库解析不到"
    fi
  done < <(printf '%s\n' "${ENTRIES[@]}")
done

sort -u "$TSV" -o "$TSV" 2>/dev/null || true
# grep -c 在无匹配时返回 1（且输出 0），加 || true 保证不会因 set -e 语义意外中断
total=$(grep -c . "$TSV" 2>/dev/null || true)
missing=$(grep -c $'\tMISSING\t' "$TSV" 2>/dev/null || true)
errors=$(grep -c $'\tERROR\t' "$TSV" 2>/dev/null || true)
: "${total:=0}" "${missing:=0}" "${errors:=0}"
# 硬依赖解析不到才是真问题；可选/构建依赖缺失只作提示
hard_missing=$(awk -F'\t' '$4=="MISSING" && $3=="depends"' "$TSV" | wc -l)
hard_missing="${hard_missing//[^0-9]/}"
: "${hard_missing:=0}"
soft_missing=$(( missing - hard_missing ))

{
  echo "## 依赖解析检查报告"
  echo
  echo "- 检查时间：$(date -u '+%Y-%m-%d %H:%M UTC')"
  echo "- 包数量：${#PKGS[@]}"
  echo "- 依赖条目：${total}"
  echo "- 硬依赖（depends）解析失败：${hard_missing}"
  echo "- 可选/构建依赖解析失败：${soft_missing}"
  echo "- 检查出错：${errors}"
  echo
  if (( NOINPUT == 1 )); then
    echo "> **没有找到 packages/pkg-*.sh**，检查未执行（工作目录或 checkout 有问题）。"
  elif (( hard_missing > 0 )); then
    echo "> **有 ${hard_missing} 条 depends 无法在官方仓库解析**，这些包会装不上，见下方 ❌ 行。"
  elif (( total == 0 )); then
    echo "> **未采集到任何依赖条目**，检查可能失效，请核对脚本。"
  elif (( errors > 0 )); then
    echo "> 已检查到的依赖中没有 depends 解析失败，但有 ${errors} 个包未能完成检查，结果不完整，见下方 ⚠️ 行。"
  elif (( missing > 0 )); then
    echo "> 全部 depends 均可解析；有 ${missing} 条可选/构建依赖解析不到（多为 AUR 包或未收录，通常不影响安装）。"
  else
    echo "> 全部依赖均可在官方仓库解析（已包含 provides 提供的虚拟包）。"
  fi
  echo
  echo "| 包 | 依赖 | 类别 | 结果 | 解析到 |"
  echo "|---|---|---|---|---|"
  while IFS=$'\t' read -r p n c r res; do
    case "$r" in
      OK)      icon="✅" ;;
      MISSING) [[ "$c" == "depends" ]] && icon="❌" || icon="🔸" ;;
      *)       icon="⚠️" ;;
    esac
    printf '| %s | `%s` | %s | %s %s | %s |\n' "$p" "$n" "$c" "$icon" "$r" "$res"
  done < "$TSV"
} > "$OUT/report.md"

cat "$OUT/report.md"
if [[ -n "$SUMMARY" ]]; then
  cat "$OUT/report.md" >> "$SUMMARY"
fi

# 有意不因检查结果而失败：报告即结论，是否处理由人决定。
exit 0

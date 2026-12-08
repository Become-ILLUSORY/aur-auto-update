# zed-private-bin 自动更新配置
#   上游: LI-NA/zed-i18n  GitHub release 资产
#         （zed-i18n-linux-x86_64.deb + SHA256SUMS.txt）
#   版本: tag v1.31.0-i18n.1 → pkgver 1.31.0+i18n.1（与 deb control 的 Version 同形）。
#
#   迁移（2026-12）：旧上游 x6nux-oss/zed-globalization 已停维护。本脚本不再
#   对 AUR 上的旧 PKGBUILD 做字段替换，而是每次都从 bootstrap/zed-private-bin/
#   的模板整份重写 PKGBUILD 再填版本/校验和。所以"从旧上游迁过来"和"日常跟着
#   上游升版本"走的是同一条代码路径，迁一次就自动定型，之后不会退回旧布局。
#
#   校验和来源优先级：release asset 的 digest（GitHub 侧算好的，免下载）
#                     → 上游 SHA256SUMS.txt（9KB）
#                     → 下载 71MB deb 现算。
source "${ROOT}/lib/common.sh"

# 用模板整份重写 PKGBUILD，再写入版本相关变量。模板缺失时返回非零。
render_from_template() {
  local ver="$1" rel="$2" sha="$3" tpl="$ROOT/bootstrap/zed-private-bin/PKGBUILD"
  [[ -f "$tpl" ]] || { echo "  !! 模板 $tpl 缺失"; return 1; }
  cp "$tpl" PKGBUILD
  sed -i \
    -e "s|^pkgver=.*|pkgver=${ver}|" \
    -e "s|^pkgrel=.*|pkgrel=${rel}|" \
    -e "s|^sha256sums=.*|sha256sums=('${sha}')|" \
    PKGBUILD
}

run() {
  local repo="LI-NA/zed-i18n"
  local last_tag last_ver asset cur cur_rel cur_sha cur_ver sha listing

  last_tag="$(gh_api_retry "repos/$repo/releases/latest" --jq '.tag_name' || true)"
  [[ -n "$last_tag" ]] || { echo "  !! 无法获取 $repo 最新版本"; return 1; }

  # v1.31.0-i18n.1 → 1.31.0+i18n.1
  last_ver="${last_tag#v}"
  last_ver="${last_ver/-i18n./+i18n.}"
  [[ -n "$last_ver" ]] || { echo "  !! tag 解析失败: $last_tag"; return 1; }

  asset="zed-i18n-linux-x86_64.deb"

  # 一次取回资产清单：查询失败（空）与确实缺资产要区分开，各给不同信息。
  listing="$(gh_api_retry "repos/$repo/releases/tags/$last_tag" \
               --jq '.assets[] | "\(.name)\t\(.digest // "")"' || true)"
  [[ -n "$listing" ]] || { echo "  !! 查询 $last_tag 资产列表失败（网络？）"; return 1; }
  printf '%s\n' "$listing" | awk -F'\t' -v a="$asset" '$1 == a { found = 1 } END { exit !found }' \
    || { echo "  !! 上游 release $last_tag 缺少资产 $asset（上游改了命名？）"; return 1; }

  # 取上游给定资产的 sha256：digest → SHA256SUMS.txt → 下载现算
  sha="$(printf '%s\n' "$listing" | awk -F'\t' -v a="$asset" '$1 == a { print $2 }' | sed 's/^sha256://')"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || sha=""
  local base_url="https://github.com/$repo/releases/download/$last_tag"
  if [[ -z "$sha" ]]; then
    sha="$(curl -fsSL --retry 3 --connect-timeout 20 "$base_url/SHA256SUMS.txt" \
             | awk -v a="$asset" '$2 == a { print $1; exit }' || true)"
    [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || sha=""
  fi
  if [[ -z "$sha" ]]; then
    sha="$(shasum_of_url "$base_url/$asset" || true)"
    [[ -n "$sha" ]] || { echo "  !! 无法获取 $asset 的 sha256"; return 1; }
  fi

  cur_ver="$(srcinfo_val pkgver)"
  cur_rel="$(srcinfo_val pkgrel)"
  cur_sha="$(srcinfo_val sha256sums | tr -d "()'\"")"
  cur="$cur_ver"
  echo "  zed-private-bin: 当前 $cur_ver (rel $cur_rel)，上游 $last_ver"

  # 版本相同就不比版本号，只比 digest：上游同 tag 重发资产时 sha256 会变，
  # 不变 pkgrel 已装该版本的用户不会升级。
  if [[ "$last_ver" == "$cur_ver" && "$sha" == "$cur_sha" ]]; then
    # 即使无需更新也重渲染一次：保证 AUR 上是新模板（迁移的第一次运行走这里）
    render_from_template "$cur_ver" "$cur_rel" "$sha" || return 1
    echo "  -> 版本与 sha256 均一致，仅按模板重写 PKGBUILD"
  else
    local new_rel=1
    if [[ "$last_ver" == "$cur_ver" ]]; then
      [[ "$cur_rel" =~ ^[0-9]+$ ]] || cur_rel=1
      new_rel=$((cur_rel + 1))
      echo "  -- 同版本重发：sha256 $cur_sha -> $sha，pkgrel $cur_rel -> $new_rel"
    fi
    render_from_template "$last_ver" "$new_rel" "$sha" || return 1
    echo "  -- 已更新 to $last_ver (pkgrel=$new_rel, sha256=$sha)"
  fi

  gen_srcinfo
}
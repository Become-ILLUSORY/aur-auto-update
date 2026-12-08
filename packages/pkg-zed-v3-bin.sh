# zed-v3-bin 自动更新配置
#   上游: Become-ILLUSORY/zed-v3-build 的 CI 自编译 GitHub release。
#         资产 zed-<版本>-1-x86_64.pkg.tar.zst，tag v3-v<版本>。
#   版本: tag v3-v1.31.0 → pkgver 1.31.0；若 tag 带 -pre（v3-v1.32.0-pre）
#         则 pkgver 用下划线 1.32.0_pre（Arch pkgver 不允许连字符）。
#
#   与 zed-private-bin 同构：不对 AUR 上的现有 PKGBUILD 做字段替换，而是
#   每次都从 bootstrap/zed-v3-bin/ 的模板整份重写再填版本/校验和 —— AUR 上
#   内容偏离模板时会被自动纠正，日常升版本与首次落地走同一条代码路径。
#
#   校验和来源优先级：release asset 的 digest（GitHub 侧算好的，免下 70MB）
#                     → 下载现算。
source "${ROOT}/lib/common.sh"

# $1=pkgver(下划线形式) $2=pkgrel $3=sha256 $4=上游原样版本(连字符形式，用于拼 URL)
render_from_template() {
  local ver="$1" rel="$2" sha="$3" zver="$4" tpl="$ROOT/bootstrap/zed-v3-bin/PKGBUILD"
  [[ -f "$tpl" ]] || { echo "  !! 模板 $tpl 缺失"; return 1; }
  cp "$tpl" PKGBUILD
  sed -i \
    -e "s|^pkgver=.*|pkgver=${ver}|" \
    -e "s|^pkgrel=.*|pkgrel=${rel}|" \
    -e "s|^_zedver=.*|_zedver=${zver}|" \
    -e "s|^sha256sums=.*|sha256sums=('${sha}')|" \
    PKGBUILD
}

run() {
  local repo="Become-ILLUSORY/zed-v3-build"
  local last_tag last_ver raw_ver asset cur_ver cur_rel cur_sha sha listing base_url

  last_tag="$(gh_api_retry "repos/$repo/releases/latest" --jq '.tag_name' || true)"
  [[ -n "$last_tag" ]] || { echo "  !! 无法获取 $repo 最新 release"; return 1; }

  # v3-v1.31.0 → 1.31.0；v3-v1.32.0-pre → 1.32.0_pre（pkgver 不允许连字符）
  # raw_ver 保留原样（连字符）形式，用于拼上游 URL。
  raw_ver="${last_tag#v3-v}"
  last_ver="${raw_ver//-/_}"
  [[ -n "$last_ver" && "$last_ver" != "$last_tag" ]] \
    || { echo "  !! tag 解析失败: $last_tag"; return 1; }

  # 一次取回资产清单：查询失败（空）与确实缺资产要区分开。
  listing="$(gh_api_retry "repos/$repo/releases/tags/$last_tag" \
               --jq '.assets[] | "\(.name)\t\(.digest // "")"' || true)"
  [[ -n "$listing" ]] || { echo "  !! 查询 $last_tag 资产列表失败（网络？）"; return 1; }

  # 资产名形如 zed-1.31.0-1-x86_64.pkg.tar.zst，版本段可能含下划线
  asset="$(printf '%s\n' "$listing" | awk -F'\t' \
            '$1 ~ /^zed-.*-[0-9]+-x86_64\.pkg\.tar\.zst$/ { print $1; exit }')"
  [[ -n "$asset" ]] || { echo "  !! $last_tag 里没有 .pkg.tar.zst 资产"; return 1; }

  # digest → 下载现算
  sha="$(printf '%s\n' "$listing" | awk -F'\t' -v a="$asset" '$1 == a { print $2 }' | sed 's/^sha256://')"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || sha=""
  base_url="https://github.com/$repo/releases/download/$last_tag"
  if [[ -z "$sha" ]]; then
    sha="$(shasum_of_url "$base_url/$asset" || true)"
    [[ -n "$sha" ]] || { echo "  !! 无法获取 $asset 的 sha256"; return 1; }
  fi

  cur_ver="$(srcinfo_val pkgver)"
  cur_rel="$(srcinfo_val pkgrel)"
  cur_sha="$(srcinfo_val sha256sums | tr -d "()'\"")"
  echo "  zed-v3-bin: 当前 $cur_ver (rel $cur_rel)，上游 $last_ver"

  # 版本与 digest 都一致时仍重渲染一次，纠正 AUR 上偏离模板的内容。
  if [[ "$last_ver" == "$cur_ver" && "$sha" == "$cur_sha" ]]; then
    render_from_template "$cur_ver" "$cur_rel" "$sha" "$raw_ver" || return 1
    echo "  -> 版本与 sha256 均一致，仅按模板重写 PKGBUILD"
  else
    local new_rel=1
    if [[ "$last_ver" == "$cur_ver" ]]; then
      # 同版本重发（上游改了构建脚本重编）：变更 checksum 并 bump pkgrel，
      # 否则已装该版本的用户不会升级。
      [[ "$cur_rel" =~ ^[0-9]+$ ]] || cur_rel=1
      new_rel=$((cur_rel + 1))
      echo "  -- 同版本重发：sha256 $cur_sha -> $sha，pkgrel $cur_rel -> $new_rel"
    fi
    render_from_template "$last_ver" "$new_rel" "$sha" "$raw_ver" || return 1
    echo "  -- 已更新 to $last_ver (pkgrel=$new_rel, sha256=$sha)"
  fi

  gen_srcinfo
}
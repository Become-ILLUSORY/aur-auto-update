# flclash-private-bin 自动更新配置
#   上游: concord-net/FlClash  GitHub release 资产
#         （FlClash-<ver>-linux-amd64.deb + FlClash-<ver>-SHA256SUMS）
#   版本: tag v0.9.6 → pkgver 0.9.6；重建 tag 的 + 在资产名里记作 .（v0.9.6+1 → 0.9.6.1），
#         预发布 tag 的 - 换成 _（pkgver 不允许连字符）。
#
#   本脚本不对 AUR 上的现有 PKGBUILD 做字段替换，而是每次都从
#   bootstrap/flclash-private-bin/ 的模板整份重写再填版本/校验和 —— AUR 上
#   的内容与模板不同时会被自动纠正，日常升版本与首次落地走同一条代码路径。
#
#   校验和来源优先级：release asset 的 digest（GitHub 侧算好的，免下载）
#                     → 上游 FlClash-<ver>-SHA256SUMS（1.5KB）
#                     → 下载 35MB deb 现算。
source "${ROOT}/lib/common.sh"

# 用模板整份重写 PKGBUILD 与 .install，再写入版本相关变量。模板缺失时返回非零。
render_from_template() {
  local ver="$1" rel="$2" tag="$3" assetver="$4" sha="$5"
  local dir="$ROOT/bootstrap/flclash-private-bin"
  local tpl="$dir/PKGBUILD" inst="$dir/flclash-private-bin.install"
  [[ -f "$tpl" ]] || { echo "  !! 模板 $tpl 缺失"; return 1; }
  [[ -f "$inst" ]] || { echo "  !! 模板 $inst 缺失"; return 1; }
  cp "$tpl" PKGBUILD
  cp "$inst" flclash-private-bin.install
  sed -i \
    -e "s|^pkgver=.*|pkgver=${ver}|" \
    -e "s|^pkgrel=.*|pkgrel=${rel}|" \
    -e "s|^_tag=.*|_tag='${tag}'|" \
    -e "s|^_assetver=.*|_assetver='${assetver}'|" \
    -e "s|^sha256sums=.*|sha256sums=('${sha}')|" \
    PKGBUILD
}

run() {
  local repo="concord-net/FlClash"
  local last_tag last_raw assetver last_ver asset cur cur_rel cur_sha sha listing

  last_tag="$(gh_api_retry "repos/$repo/releases/latest" --jq '.tag_name' || true)"
  [[ -n "$last_tag" ]] || { echo "  !! 无法获取 $repo 最新版本"; return 1; }

  last_raw="${last_tag#v}"
  [[ -n "$last_raw" ]] || { echo "  !! tag 解析失败: $last_tag"; return 1; }
  # 上游资产命名规则：tag 里的 + 写成 .（lib/common/release_asset.dart）
  assetver="${last_raw//+/.}"
  last_ver="${assetver//-/_}"

  asset="FlClash-${assetver}-linux-amd64.deb"

  # 一次取回资产清单：查询失败（空）与确实缺资产要区分开，各给不同信息。
  listing="$(gh_api_retry "repos/$repo/releases/tags/$last_tag" \
               --jq '.assets[] | "\(.name)\t\(.digest // "")"' || true)"
  [[ -n "$listing" ]] || { echo "  !! 查询 $last_tag 资产列表失败（网络？）"; return 1; }
  printf '%s\n' "$listing" | awk -F'\t' -v a="$asset" '$1 == a { found = 1 } END { exit !found }' \
    || { echo "  !! 上游 release $last_tag 缺少资产 $asset（上游改了命名？）"; return 1; }

  # 取上游给定资产的 sha256：digest → SHA256SUMS → 下载现算
  sha="$(printf '%s\n' "$listing" | awk -F'\t' -v a="$asset" '$1 == a { print $2 }' | sed 's/^sha256://')"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || sha=""
  local base_url="https://github.com/$repo/releases/download/$last_tag"
  if [[ -z "$sha" ]]; then
    sha="$(curl -fsSL --retry 3 --connect-timeout 20 "$base_url/FlClash-${assetver}-SHA256SUMS" \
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
  echo "  flclash-private-bin: 当前 $cur_ver (rel $cur_rel)，上游 $last_ver"

  # 版本相同且 sha256 也一致：无需升级，仅按模板重写（纠正 AUR 上偏离模板的内容）。
  if [[ "$last_ver" == "$cur_ver" && "$sha" == "$cur_sha" ]]; then
    render_from_template "$cur_ver" "$cur_rel" "$last_tag" "$assetver" "$sha" || return 1
    echo "  -> 版本与 sha256 均一致，仅按模板重写 PKGBUILD"
    gen_srcinfo
    return 0
  fi

  local new_rel=1
  if [[ "$last_ver" == "$cur_ver" ]]; then
    # 只有「当前 sha 是有效值且确实变了」才算上游重发同版本，
    # 此时必须 bump pkgrel（否则已装该版本的用户不会升级）。
    # 若当前是首次落地（模板里的 SKIP），则沿用 pkgrel，不无谓 +1。
    if [[ "$cur_sha" =~ ^[0-9a-f]{64}$ ]]; then
      [[ "$cur_rel" =~ ^[0-9]+$ ]] || cur_rel=1
      new_rel=$((cur_rel + 1))
      echo "  -- 同版本重发：sha256 $cur_sha -> $sha，pkgrel $cur_rel -> $new_rel"
    else
      new_rel="${cur_rel:-1}"
      echo "  -- 首次填入校验和（原为模板 $cur_sha），沿用 pkgrel $new_rel"
    fi
  fi

  render_from_template "$last_ver" "$new_rel" "$last_tag" "$assetver" "$sha" || return 1
  gen_srcinfo
  echo "  -- 已更新 to $last_ver (pkgrel=$new_rel, sha256=$sha)"
}

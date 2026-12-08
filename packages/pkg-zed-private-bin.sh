# zed-private-bin 自动更新配置
#   上游: x6nux-oss/zed-globalization  GitHub release 资产
#         （zedg-zh-cn-linux-x86_64-v<ver>.tar.gz + sha256sums.txt）
#   版本: tag v1.31.0 → pkgver 1.31.0。上游会发 "-pre" 预发布 tag，
#         这类 tag 不在 /releases/latest 里，正好被 release/latest 过滤掉。
#   注意: PKGBUILD source 用 ${pkgver} 拼 URL，set_var pkgver 后自动指向新版本；
#         checksum 优先取上游 sha256sums.txt（免下载 130MB 本体），回退下载计算。
#         GitHub API 偶发 EOF，不能把单次失败当成"上游缺资产"，统一走 gh_api_retry。
source "${ROOT}/lib/common.sh"

run() {
  local repo="x6nux-oss/zed-globalization"
  local last_tag last_ver cur listing
  last_tag="$(gh_api_retry "repos/$repo/releases/latest" --jq '.tag_name' || true)"
  last_ver="${last_tag#v}"
  [[ -n "$last_ver" ]] || { echo "  !! 无法获取 $repo 最新版本"; return 1; }

  cur="$(srcinfo_val pkgver)"
  echo "  zed-private-bin: 当前 $cur，上游 $last_ver"
  [[ "$(ver_cmp "$last_ver" "$cur")" -le 0 ]] && { echo "  -> 无需更新"; return 0; }

  local asset="zedg-zh-cn-linux-x86_64-v${last_ver}.tar.gz"
  # 一次取回资产名列表：查询失败(空)与确实没有该资产要区分开，各给不同信息。
  listing="$(gh_api_retry "repos/$repo/releases/tags/$last_tag" --jq '.assets[].name' || true)"
  [[ -n "$listing" ]] || { echo "  !! 查询 $last_tag 的资产列表失败（网络？）"; return 1; }
  printf '%s\n' "$listing" | grep -qxF "$asset" \
    || { echo "  !! 上游 release $last_tag 缺少资产 $asset（上游改了命名？）"; return 1; }

  set_var PKGBUILD pkgver "$last_ver"

  local base_url="https://github.com/$repo/releases/download/$last_tag"
  local sha
  sha="$(curl -fsSL --retry 3 "$base_url/sha256sums.txt" \
         | awk -v a="$asset" '$2 == a { print $1; exit }' || true)"
  [[ -n "$sha" ]] || sha="$(shasum_of_url "$base_url/$asset" || true)"
  [[ -n "$sha" ]] || { echo "  !! 无法获取 $asset 的 sha256"; return 1; }

  set_checksum_item PKGBUILD sha256sums 1 "$sha"

  gen_srcinfo
  echo "  -- 已更新 to $last_ver (sha256=$sha)"
}
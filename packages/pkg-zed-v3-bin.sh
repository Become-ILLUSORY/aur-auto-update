# zed-v3-bin 自动更新配置
#   "上游"是 Become-ILLUSORY/zed-v3-build 的 CI 自编译 Release（tag: v3-v<版本>）。
#   资产名：zed-<版本>-1-x86_64.pkg.tar.zst，版本可直接从名字取。
#   版本是纯数字三段（1.31.0）或带 pre（1.32.0_pre 出现在 pkgver 时上游 tag 仍是
#   v1.32.0-pre），用字符串相等判断更新即可。
source "${ROOT}/lib/common.sh"

run() {
  local repo="Become-ILLUSORY/zed-v3-build"
  local api="https://api.github.com/repos/${repo}/releases"
  local tag asset last_ver sha cur cur_sha cur_rel last_json

  # 取最新一个正式 Release（tag 形如 v3-v1.31.0），忽略草稿/预发布。
  # 列表按创建时间倒序，第一条即最新。
  last_json="$(gh api "${api}?per_page=10" --jq '[.[] | select(.draft==false)] | .[0]' 2>/dev/null || true)"
  [[ -n "$last_json" && "$last_json" != "null" ]] || { echo "  !! 取 zed-v3-build Release 失败"; return 1; }

  tag="$(printf '%s' "$last_json" | jq -r '.tag_name // empty')"
  [[ -n "$tag" ]] || { echo "  !! 解析 tag 失败"; return 1; }

  # 资产名形如 zed-1.31.0-1-x86_64.pkg.tar.zst
  asset="$(printf '%s' "$last_json" \
    | jq -r '.assets[]? | select(.name|test("^zed-.*-1-x86_64\\.pkg\\.tar\\.zst$")) | .name' 2>/dev/null \
    | head -1 || true)"
  [[ -n "$asset" ]] || { echo "  !! Release $tag 里没有 .pkg.tar.zst 资产"; return 1; }

  # zed-1.31.0-1-x86_64.pkg.tar.zst → 1.31.0
  last_ver="$(printf '%s' "$asset" | sed -E 's/^zed-(.+)-[0-9]+-x86_64\.pkg\.tar\.zst$/\1/')"
  [[ -n "$last_ver" && "$last_ver" != "$asset" ]] || { echo "  !! 资产名解析失败: $asset"; return 1; }
  # pkgver 里不允许连字符：1.32.0-pre → 1.32.0_pre（与 PKGBUILD 的写法保持一致）
  last_ver="${last_ver//-/_}"

  cur="$(srcinfo_val pkgver)"
  echo "  zed-v3-bin: 当前 $cur，上游(CI Release) $last_ver"

  # digest 形如 "sha256:<hex>"，取冒号后段；没有就下载算
  sha="$(printf '%s' "$last_json" \
    | jq -r --arg n "$asset" '.assets[] | select(.name==$n) | .digest // empty' 2>/dev/null || true)"
  sha="${sha#sha256:}"
  if [[ -z "$sha" ]]; then
    sha="$(shasum_of_url "https://github.com/${repo}/releases/download/${tag}/${asset}")" \
      || { echo "  !! 计算 sha256 失败"; return 1; }
  fi

  # 版本相同但 digest 不同 = 同一上游版本被重编（我们改了构建脚本等）：
  # 同步 sha256 并 bump pkgrel，否则 AUR 永远锁着旧产物 checksum。
  cur_sha="$(srcinfo_val sha256sums | tr -d "()'\"" )"
  cur_rel="$(srcinfo_val pkgrel)"
  if [[ "$last_ver" == "$cur" ]]; then
    if [[ "$cur_sha" != "$sha" ]]; then
      local newrel=$((cur_rel + 1))
      echo "  同版本但 digest 变化：$cur_sha -> $sha，pkgrel $cur_rel -> $newrel"
      set_var PKGBUILD sha256sums "('$sha')"
      set_var PKGBUILD pkgrel "$newrel"
      gen_srcinfo
      echo "  -- pkgrel bump + checksum 已同步"
    else
      echo "  -> 版本与 digest 均一致，无需更新"
    fi
    return 0
  fi

  set_var PKGBUILD pkgver "$last_ver"
  set_var PKGBUILD pkgrel 1
  set_var PKGBUILD sha256sums "('$sha')"
  gen_srcinfo
  echo "  -- 已更新 to $last_ver (sha256=$sha)"
}
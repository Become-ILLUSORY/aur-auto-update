# umbriel-git-v3-bin 自动更新配置
#   "上游"是构成本仓库 CI 自编译的 Release（tag: umbriel-latest）。
#   版本从 asset 名解析：umbriel-0.1.0.r<N>.g<sha>-1-x86_64.pkg.tar.zst → 0.1.0.r<N>.g<sha>
#   sha256 优先取 Release API 的 digest（构建时锁死），回退下载计算。
#   注意：版本段 r<N> 非纯数字，字典序会 r99>r100 误判，用字符串相等判断更新。
source "${ROOT}/lib/common.sh"

run() {
  local capi="https://api.github.com/repos/Become-ILLUSORY/aur-auto-update/releases/tags/umbriel-latest"
  local asset last_ver sha cur

  asset="$(gh api "$capi" --jq '.assets[] | select(.name|startswith("umbriel-") and endswith(".pkg.tar.zst")) | .name' 2>/dev/null | head -1 || true)"
  [[ -n "$asset" ]] || { echo "  !! 本仓库 Release 里没找到 umbriel 资产（<$capi>）"; return 1; }

  last_ver="$(printf '%s' "$asset" | sed -E 's/^umbriel-(.*)-[0-9]+-x86_64\.pkg\.tar\.zst$/\1/')"
  [[ -n "$last_ver" && "$last_ver" != "$asset" ]] || { echo "  !! 资产名解析失败: $asset"; return 1; }

  cur="$(srcinfo_val pkgver)"
  echo "  umbriel-git-v3-bin: 当前 $cur，上游(CI Release) $last_ver"

  # digest 形如 "sha256:<hex>"，取冒号后段；没有就下载算
  local stored
  stored="$(gh api "$capi" --jq --arg n "$asset" '.assets[] | select(.name==$n) | .digest // empty' 2>/dev/null || true)"
  sha="${stored#sha256:}"
  if [[ -z "$sha" ]]; then
    sha="$(shasum_of_url "https://github.com/Become-ILLUSORY/aur-auto-update/releases/download/umbriel-latest/$asset")" || { echo "  !! 计算 sha256 失败"; return 1; }
  fi

  # 版本相同但 digest 不同 = 同一 commit 重新编译 —— 也算更新：同步 sha256
  # 并 bump pkgrel，否则 AUR 永远锁着旧产物 checksum。
  local cur_sha cur_rel
  cur_sha="$(srcinfo_val sha256sums | tr -d "()'\"")"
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

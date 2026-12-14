#!/usr/bin/env bash
set -euo pipefail

config="$HOME/.config/mise/conf.d/configs-ubuntu.toml"
backup="${config}.backup-$(date +%Y%m%d-%H%M%S)"
test_dir="$(mktemp -d /tmp/compiler-check.XXXXXX)"
trap 'rm -rf "$test_dir"' EXIT

command -v mise >/dev/null
test -f "$config"

echo '[1/5] 安装 APT 工具链（不安装推荐包）'
sudo apt-get install --yes --no-install-recommends \
  build-essential clang clangd lld lldb libclang-dev gdb pkg-config

echo '[2/5] 验证 GCC 和 Clang 编译 C++'
printf '#include <iostream>\nint main(){std::cout << "ok\\n";}\n' > "$test_dir/check.cpp"
g++ "$test_dir/check.cpp" -o "$test_dir/gcc-check"
clang++ "$test_dir/check.cpp" -o "$test_dir/clang-check"
test "$("$test_dir/gcc-check")" = ok
test "$("$test_dir/clang-check")" = ok

echo '[3/5] 备份 mise 配置'
cp --archive "$config" "$backup"
echo "备份：$backup"

echo '[4/5] 从 mise 配置和安装目录移除 LLVM'
mise unuse --yes --path "$config" 'github:llvm/llvm-project'
mise reshim
hash -r

echo '[5/5] 验证命令来源'
for tool in gcc g++ clang clang++ clangd ld.lld lldb gdb; do
  path="$(command -v "$tool")"
  case "$path" in
    /usr/bin/*|/bin/*) ;;
    *) echo "错误：$tool 未由 APT 接管：$path" >&2; exit 1 ;;
  esac
  printf '%-9s %s\n' "$tool" "$path"
done

if mise ls --installed 'github:llvm/llvm-project' 2>/dev/null | grep -q .; then
  echo '错误：mise LLVM 仍有安装残留。' >&2
  exit 1
fi

echo
echo '完成：GCC 和 Clang 已由 APT 管理，mise LLVM 已移除。'

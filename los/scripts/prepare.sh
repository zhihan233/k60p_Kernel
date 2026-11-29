#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 下载 LineageOS sm8550 内核源码 + AOSP clang，打补丁并准备构建环境。
# 运行目录: <repo>/los
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
mkdir -p dist kernel toolchain .cache

readarray -t LOCK < <(python3 - <<'PY'
import json
x = json.load(open('config/sources.lock.json'))
k, t, s = x['kernel'], x['toolchain'], x['sukisu']
for v in (k['archive_url'], k['archive_sha256'], t['archive_url'], t['commit'],
          t['directory'], t['tree'], k['scmversion'],
          s['archive_url'], s['archive_sha256']):
    print(v)
PY
)
K_URL="${LOCK[0]}"; K_SHA="${LOCK[1]}"; T_URL="${LOCK[2]}"; T_COMMIT="${LOCK[3]}"
T_DIR="${LOCK[4]}"; T_TREE="${LOCK[5]}"; SCMVER="${LOCK[6]}"
KSU_URL="${LOCK[7]}"; KSU_SHA="${LOCK[8]}"

# 带校验的下载：Gitiles/codeload 偶发截断，解压前用 gzip -t 验证，失败重试。
download_checked() { # $1=url  $2=output
  local url="$1" out="$2" i
  for i in 1 2 3 4 5; do
    rm -f "$out"
    if curl -fL --retry 3 --retry-all-errors --retry-delay 2 -o "$out" "$url" \
         && gzip -t "$out" 2>/dev/null; then
      return 0
    fi
    echo "!! download attempt ${i} failed or truncated: ${url}"
    sleep 5
  done
  echo "!! download failed after retries: ${url}"
  return 1
}

echo "== LOS pipeline: kernel ${SCMVER}, toolchain ${T_DIR}"

# ---------- 1. kernel source ----------
if [[ ! -f kernel/Makefile ]]; then
  echo "== downloading LOS kernel source"
  download_checked "${K_URL}" .cache/kernel-source.tar.gz
  printf '%s  %s\n' "${K_SHA}" .cache/kernel-source.tar.gz | sha256sum --check
  tar -xzf .cache/kernel-source.tar.gz --strip-components=1 -C kernel
  rm -f .cache/kernel-source.tar.gz
fi

python3 - <<'PY'
import json, re
from pathlib import Path
lock = json.load(open('config/sources.lock.json'))['kernel']
make = Path('kernel/Makefile').read_text()
want = lock['release'].split('-')[0]
got = '.'.join(re.search(rf'^{k} = (\d+)$', make, re.M).group(1)
               for k in ('VERSION', 'PATCHLEVEL', 'SUBLEVEL'))
print(f"== kernel source version: {got} (expect {want})")
assert got == want, (got, want)
PY

# ---------- 2. toolchain ----------
if [[ ! -x "toolchain/${T_DIR}/bin/clang" ]]; then
  echo "== downloading clang: ${T_DIR}"
  mkdir -p "toolchain/${T_DIR}"
  download_checked "${T_URL}" .cache/clang.tar.gz
  sha256sum .cache/clang.tar.gz > dist/compiler-archive.sha256
  tar -xzf .cache/clang.tar.gz -C "toolchain/${T_DIR}"
  rm -f .cache/clang.tar.gz
fi

python3 scripts/verify_git_tree.py "toolchain/${T_DIR}" "${T_TREE}"
python3 - <<'PY'
import json, urllib.request
x = json.load(open('config/sources.lock.json'))['toolchain']
url = f"{x['url']}/+/{x['commit']}/{x['directory']}/?format=JSON"
with urllib.request.urlopen(url, timeout=60) as r:
    tree = json.loads(r.read()[4:])['id']
assert tree == x['tree'], (tree, x['tree'])
print("== toolchain tree verified")
PY
"toolchain/${T_DIR}/bin/clang" --version | tee dist/compiler.txt

# ---------- 3. patches ----------
cp kernel/include/linux/sched.h .cache/sched.h.original
cp kernel/arch/arm64/configs/gki_defconfig .cache/gki_defconfig.original
: > dist/patches-applied.txt
: > dist/patches-skipped.txt

# 所有补丁的路径都相对于内核源码根目录 (a/include/... / a/kernel/...)
apply_patch() {
  local p="$1" fuzz="$2" mode="$3" name
  name="$(basename "$p")"
  (
    cd kernel
    if patch --batch --fuzz="$fuzz" --strip=1 --dry-run < "../$p" >/dev/null 2>&1; then
      patch --batch --fuzz="$fuzz" --strip=1 < "../$p"
    else
      exit 3
    fi
  ) && echo "$name" >> dist/patches-applied.txt && return 0
  if [[ "$mode" == "hard" ]]; then
    echo "!! required patch failed to apply: $name"
    exit 1
  fi
  echo "$name" >> dist/patches-skipped.txt
  echo "-- skipped incompatible patch: $name"
}

echo "== applying SYSVIPC kABI padding (required)"
apply_patch patches/0001-sysvipc-kabi-padding-6-7-8.patch 0 hard
echo "== applying Baseband-guard (required)"
apply_patch patches/0010-baseband-guard-5.15.patch 3 hard
# 5.15.223 的 gdsc.c 给 struct gdsc 加了 struct device *dev，改变了 qcom_cc_* 导出符号的
# genksyms CRC（camcc/dispcc/gcc/gpucc/videocc 等原厂时钟模块会 disagrees about version）。
# 还原 gdsc.c/h 到 5.15.211 版本以保持 KMI（vendor 模块按旧布局编译）。
echo "== applying qcom gdsc KMI restore (required)"
apply_patch patches/0030-qcom-gdsc-kmi-restore.patch 0 hard
echo "== applying optional game/perf patches"
for p in patches/0020-*.patch patches/0021-*.patch patches/0022-*.patch \
         patches/0023-*.patch patches/0024-*.patch; do
  [[ -e "$p" ]] || continue
  apply_patch "$p" 3 soft
done

# ---------- 3.5 SukiSU Nova（内置 root，KernelSU 分支）----------
# 与上游 kernel/setup.sh 等价：源码放仓库根 KernelSU/，在 kernel/drivers 下建软链，
# 并向 drivers/Makefile、drivers/Kconfig 追加条目；CONFIG_KSU 由 build.sh 打开。
if [[ ! -f KernelSU/kernel/Kbuild ]]; then
  echo "== downloading SukiSU Nova source"
  download_checked "${KSU_URL}" .cache/sukisu.tar.gz
  printf '%s  %s\n' "${KSU_SHA}" .cache/sukisu.tar.gz | sha256sum --check
  rm -rf KernelSU && mkdir -p KernelSU
  tar -xzf .cache/sukisu.tar.gz --strip-components=1 -C KernelSU
  rm -f .cache/sukisu.tar.gz
fi
ln -sfn ../../KernelSU/kernel kernel/drivers/kernelsu
grep -q "kernelsu" kernel/drivers/Makefile || printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> kernel/drivers/Makefile
python3 - <<'PY'
from pathlib import Path
p = Path('kernel/drivers/Kconfig')
t = p.read_text()
if 'drivers/kernelsu/Kconfig' not in t:
    i = t.rfind('endmenu')
    assert i > 0, 'endmenu not found in drivers/Kconfig'
    p.write_text(t[:i] + 'source "drivers/kernelsu/Kconfig"\n' + t[i:])
PY
test -f kernel/drivers/kernelsu/Kconfig
echo "== SukiSU Nova ready"

# ---------- 4. version string & source diff ----------
printf '%s\n' "$SCMVER" > kernel/.scmversion
{
  diff -u --label a/include/linux/sched.h --label b/include/linux/sched.h \
    .cache/sched.h.original kernel/include/linux/sched.h || test "$?" -eq 1 || true
  diff -u --label a/arch/arm64/configs/gki_defconfig --label b/arch/arm64/configs/gki_defconfig \
    .cache/gki_defconfig.original kernel/arch/arm64/configs/gki_defconfig || test "$?" -eq 1 || true
} > dist/source.patch
cp config/sources.lock.json dist/
echo "== applied patches:"; cat dist/patches-applied.txt 2>/dev/null || true
echo "== skipped patches:"; cat dist/patches-skipped.txt 2>/dev/null || true
df -h .
du -sh kernel toolchain

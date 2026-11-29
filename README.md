# Redmi K60 Pro (socrates) 5.15 定制内核 — LineageOS 基线

> ✅ 已在真机 `fastboot boot` 验证通过（2026-11-26）｜构建方式：GitHub Actions 云端编译（**手动触发**）

> [!WARNING]
> **⚠️ 刷机有风险，操作需谨慎！**
>
> - 刷入第三方内核**可能导致设备变砖、数据丢失、保修失效、无法开机**。
> - 刷入前请**备份数据与原厂 boot 分区**，确认 Bootloader 已解锁、自己有能力通过 fastboot / 9008 救砖。
> - **强烈建议先 `fastboot boot boot-los.img` 临时启动验证**，确认正常后再 `fastboot flash boot` 永久刷入。
> - 本内核已在实机验证（见下文），但**作者不对任何直接或间接损失负责**；刷机即代表你自行承担全部风险。
> - 请勿在未解锁（有锁）的设备上刷入；不同 ROM 版本之间可能存在兼容性差异。

---

## 项目简介

| 项目 | 内容 |
|---|---|
| 设备 | Redmi K60 Pro（`socrates`，SM8550 / kalama，22127RK46C） |
| 目标系统 | HyperOS 3.0.304.0.WMKCNXM（Android 16，原厂 vendor / 400+ 原厂内核模块） |
| 内核基线 | [LineageOS `android_kernel_xiaomi_sm8550`](https://github.com/LineageOS/android_kernel_xiaomi_sm8550)，`lineage-24.0` @ `86c2c5c4787b`（Linux **5.15.223**，含 android13-5.15 的 ASB-2026-09/10/11 与 stable 5.15.212–223） |
| 版本串 | `5.15.223-g86c2c5c4787b` |
| 编译 | AOSP Clang r563880c（21.0.0），**ThinLTO** + CFI + MODVERSIONS + KASAN_HW_TAGS |
| 构建方式 | GitHub Actions（**手动触发**：Actions 页面 → Run workflow；约 18–20 分钟；push 不会自动构建） |

**为什么用 LineageOS 内核**：官方 HyperOS 内核是小米用自家 5.15.78 vendor 树编译并伪装成 GKI 版本串的，公开源码（MiCode `socrates-t-oss`）只有 5.15.41，无法复现其 ABI；而 LineageOS sm8550 内核与官方同属高通 msm-kernel vendor 树血统，kABI / 结构体布局一致。v1 实测 **400 个原厂 vendor 模块全部加载，符号 CRC 0 差异**（v2 起 SukiSU Nova 内置，不再有 `kernelsu.ko` 模块）——这正是不换内核源码时厂商驱动（扬声器、摄像头等）能正常工作的关键。

---

## 功能特性

- **Droidspaces 容器支持**：GKI 5.15 官方配置 + **SYSVIPC kABI padding（task_struct 槽 6/7/8）** 补丁（Droidspaces 官方提供，内核配置要求见[官方文档](https://github.com/ravindu644/Droidspaces-OSS/blob/main/Documentation/Kernel-Configuration.md)）；
  `SYSVIPC` / `POSIX_MQUEUE` / `IPC_NS` / `PID_NS` / `USER_NS` / `NET_NS` / `UTS_NS` / `DEVTMPFS` / `TMPFS` / `MACVLAN` / `ipset` / IPv6 NAT / `NETFILTER_XT_MATCH_ADDRTYPE` 等全部开启。
- **BBG（Baseband-guard）防格机**：LSM 安全模块，拦截 `su` / `magisk` / `ksu` 等**非受信 root 进程**对 modem / persist 等关键分区的写入、`setattr` 与破坏性 ioctl（`CONFIG_BBG=y`；boot / recovery 分区是否保护可通过 Kconfig 选项 `CONFIG_BBG_BLOCK_BOOT` / `CONFIG_BBG_BLOCK_RECOVERY` 开启，本内核默认不保护 boot，避免影响正常刷内核）。
- **游戏 / 性能优化**：**MGLRU 默认开启**；默认队列 **fq_codel**（CAKE / FQ / FQ_CODEL 全量编译）；**BBR** 拥塞控制；CPU 扫描顺序优化、dcache 减压、`clear_page` 16 字节对齐、`int_sqrt`、alarmtimer 唤醒最小化等小补丁（补丁清单见 `los/patches/`）。
- **内置 SukiSU Nova（v2 起）**：KernelSU 分支 `SukiSU-Nova/SukiSU-Nova` v3.0.0 直接编进内核（`CONFIG_KSU=y` + `CONFIG_KSU_MANUAL_SU=y`，KPM 关闭），用 SukiSU Nova 管理器授权；不再加载 `kernelsu.ko` LKM。v1 的 LKM 模式实测同样正常（`uid=0 context=u:r:ksu:s0`）。

---

## 实机验证结果

> **v2（2026-11-29，已运行）**：`5.15.223-g86c2c5c4787b`，ABI 0 差异，401 模块（400 原厂 + yukizygisk，无 kernelsu），dmesg 零错误；BBG / MGLRU / fq_codel / BBR / 相机 / 音频 / Droidspaces 前置全部正常。详见 [HANDOFF.md](HANDOFF.md) §0.5。
>
> **v1（2026-11-26，`fastboot boot` 临时启动，HyperOS 3.0.304 原厂系统）** 明细如下：

| 项目 | 结果 |
|---|---|
| 开机 / 系统启动 | ✅ 正常进入系统，无黑屏 / 异常重启 |
| 扬声器 / 麦克风 / 录音 | ✅ 实测正常 |
| 摄像头（前后 / 录像） | ✅ 实测正常 |
| WiFi / 网络 | ✅ `wlan0` 11ax 2401Mbps，ping 外网 0% 丢包 |
| 蜂窝网络 / 基带 | ✅ 中国移动 NR_SA（IN_SERVICE），信号正常 |
| 充电 / 电池 | ✅ USB 充电、5A 限流、温度 ~24°C |
| 显示 / 触摸 | ✅ 1440×3200，60 / 90 / **120Hz** 模式正常 |
| 蓝牙 | ✅ 协议栈服务运行（HAL + `com.android.bluetooth`） |
| KernelSU（LKM） | ✅ `su -c id` → `uid=0 ... context=u:r:ksu:s0` |
| 内核模块加载 | ✅ 401 个（400 原厂 + KernelSU）、**0 加载失败**；无 CRC / vermagic / CFI 报错 |
| **BBG 防格机** | ✅ LSM 含 `baseband_guard`；实测 root 对受保护分区（`persist` / `modem_a`）`chmod` → `Operation not permitted` + dmesg `baseband_guard: deny setattr on protected partition`；白名单（`boot_a`）正常放行 |
| Droidspaces | ✅ `unshare -Ur` / `unshare -Urmpf` 全部成功，cgroup v2 可用 |
| 内核稳定性 | ✅ dmesg 中 `WARNING / BUG / Oops / Call trace / panic` 计数均为 0 |
| 内核特性 | ✅ MGLRU=`0x0003`、默认队列 `fq_codel`、`bbr` 可用、zram 12GB（lzo-rle） |

> 说明：模块 ABI 报告（`abi-report-los.json`）显示 `crc_mismatches = 0`、`missing_symbols = 0`；
> 其中 `not_in_kernel_symvers` 的 573 个符号是由**其他厂商模块**导出的（属正常情况）；
> `los/evidence/vendor-module-versions.json` 收录的 404 个 `.ko` 中另有 4 个是 debug / 其它机型 WiFi 模块，原厂系统同样不会加载。

---

## 下载与刷入

**Release**：https://github.com/zhihan233/k60p_Kernel/releases/tag/k60p-kernel-los-v2（v2 = 5.15.223 + SukiSU Nova，待实机验证；`k60p-kernel-los-v1` = 已实机验证的 5.15.211 版本，资产保留）

| 文件 | 说明 |
|---|---|
| `boot-los.img` | fastboot 用 boot 镜像（boot header v4，kernel 偏移 4096，无 ramdisk） |
| `ak3-los.zip` | AnyKernel3 刷机包（可配合 KernelSU / 刷机 App 使用） |
| `Image-los` | 裸内核 Image（自行打包用） |
| `SHA256SUMS-los` | 校验值 |
| `abi-report-los.json` / `build-los.json` | ABI 报告 / 构建元数据 |
| `kernel-los.config` | 最终内核配置（可自行核对所有 CONFIG） |

当前 Release 校验值（run 8 / 2026-11-27 恢复 ABI 后重建）：

```text
boot-los.img  27d086ae7b37419fa51569fa6a3a38aaaf9797d8b9ac60d80b45c09e45041d22  43,315,200 B
ak3-los.zip   512485c58150a0c3e90080889f6f753f691e79725ed46bcaebcae1a5112a9344  22,598,131 B
```

校验方式：把 `SHA256SUMS-los` 与要刷的文件放在同一目录，执行 `sha256sum -c SHA256SUMS-los`。

> 注意：CI 重建即使源码不变也可能产生**不同的二进制哈希**（ThinLTO 构建非字节可复现，实测多次构建哈希不同）；
> 请始终以 Release 内 `SHA256SUMS-los` 为准，功能 / ABI 一致性以 `abi-report-los.json` 为准。
> Release 说明正文为首次创建时生成，许可信息以包内 `LICENSE` / `LICENSE.k60p-kernel.txt` 为准。

### 刷入步骤（A/B 设备，只刷当前槽的 boot 分区）

> 前置条件：Bootloader 已解锁、电脑已安装 platform-tools、手机已开启 USB 调试（`adb devices` 能看到设备）。

```bash
# 0) 备份原厂 boot（设备已 root；当前槽位可用 getprop ro.boot.slot_suffix 查看，示例为 _a）
adb shell "su -c 'dd if=/dev/block/by-name/boot_a of=/sdcard/Download/stock-boot.img bs=1M'"
adb pull /sdcard/Download/stock-boot.img

# 1) 进入 fastboot
adb reboot bootloader

# 2) 先临时启动验证（不写分区，重启即回原系统）
fastboot boot boot-los.img

# 3) 确认一切正常后再永久刷入
fastboot flash boot boot-los.img
fastboot reboot
```

**回滚**：`fastboot flash boot stock-boot.img`（第 0 步备份的原厂 boot），或刷官方固件包中的 `boot.img`。

---

## 刷后自检

以下命令在 **root shell** 中执行（`adb shell` 后 `su`）：

```bash
uname -r                                                    # 5.15.223-g86c2c5c4787b
lsmod | tail -n +2 | wc -l                                  # 400（原厂；SukiSU 已内置，无 kernelsu 模块）
mkdir -p /sys/kernel/security                               # Android 默认不挂载 securityfs
mount -t securityfs none /sys/kernel/security 2>/dev/null || true
cat /sys/kernel/security/lsm                                # 应含 baseband_guard
cat /proc/sys/net/ipv4/tcp_available_congestion_control     # reno bbr cubic
cat /sys/kernel/mm/lru_gen/enabled                          # 0x0003
dmesg | grep -iE 'disagrees about version|CFI failure|Unknown symbol'   # 应为空
```

---

## 注意事项 / 已知差异

- **版本串与官方不同是预期行为**：原厂模块带 `__versions`，比对 vermagic 时会忽略 release 段；真正决定驱动能否工作的是符号 CRC / KMI 兼容性，本内核 0 差异。
- **boot.img 不带原厂 AVB 签名**（vbmeta 及其余分区未改动）：需要保持 **Bootloader 解锁**；一旦回锁，boot 校验失败将无法启动本内核。
- **只替换 boot 分区的内核**：`vendor_dlkm`、`vendor_boot`、`init_boot`、`dtbo` 等均不触碰；系统 OTA 前建议先刷回原厂 boot，否则可能因 boot 校验失败导致 OTA 失败。
- **ThinLTO 与 Full LTO 生成代码等价**，不影响 genksyms CRC、CFI 类型哈希与 vermagic；切成 ThinLTO 只是为了在 GitHub Actions runner 的内存限制下稳定完成构建。
- **KASAN 保持编译开启（ABI 必需）**：原厂 vendor 模块按 KASAN-on 内核编译（`struct kmem_cache` / `struct page` 布局与 KASAN 配置相关），编译期关闭 KASAN 会造成 **435 条符号 CRC 不匹配**、原厂模块无法加载。原厂 vendor_boot cmdline 自带 `kasan=off`，**运行时 KASAN 检查本就是关闭的**，日常使用无额外开销。
- **刷入后第一次开机**可能比平时略慢（系统服务首次初始化），属正常现象。

---

## 常见问题

- **刷完扬声器 / 摄像头失效？** 本内核目标系统是 HyperOS 3.0.304.0.WMKCNXM（Android 16 原厂 vendor）；其他 ROM / 版本可能因 vendor 模块 ABI 不同而异常。root 下先用 `dmesg | grep -iE 'disagrees about version|CFI failure|Unknown symbol'` 确认。
- **模块加载失败？** 先看 Release 里的 `abi-report-los.json`：`crc_mismatches` / `missing_symbols` 应为 0；若自行构建，可用 `los/scripts/check_module_abi.py` 重新生成报告对照。
- **怎么验证 BBG 生效？** root 下执行 `mkdir -p /sys/kernel/security && mount -t securityfs none /sys/kernel/security && cat /sys/kernel/security/lsm`（应含 `baseband_guard`）；再对一个受保护分区做无害测试，如 `chmod 640 /dev/block/by-name/persist`（只改设备节点权限位、不写分区数据），应在 dmesg 看到 `baseband_guard: deny setattr on protected partition`。
- **忘记备份原厂 boot？** 下载官方固件包（`boot.img`）后 `fastboot flash boot boot.img`，或使用 9008 线刷包恢复。

---

## 模块来源（源码 / 补丁 / 工具链）

本内核**所有代码与补丁均来自公开来源**，构建脚本自动下载并校验；本仓库不修改第三方源码分发的许可证。

| 类别 | 项目 |
|---|---|
| 内核源码 | [LineageOS/android_kernel_xiaomi_sm8550](https://github.com/LineageOS/android_kernel_xiaomi_sm8550) `lineage-23.2` @ `093e3da978e7b954d041a261d40975957c7fe6f1`（sha256 记录于 `los/config/sources.lock.json`） |
| 工具链 | AOSP Clang r563880c / 21.0.0，`platform/prebuilts/clang/host/linux-x86` @ `9916fb51ccb914d62d35ad9a7b9b21d2ef046928` |
| SYSVIPC kABI padding | [ravindu644/Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) 官方 GKI patch |
| BBG 防格机 | [vc-teahouse/Baseband-guard](https://github.com/vc-teahouse/Baseband-guard) @ `48d9fdea643bcb41d204541400e9d8656b97a54f` |
| 调度 / 内存 / 定时器优化 | 社区常见 5.15 优化补丁（已逐个核对 kABI 安全），见 `los/patches/0020`–`0024` |
| AnyKernel3 模板 | [osm0sis/AnyKernel3](https://github.com/osm0sis/AnyKernel3) @ `c072981836cd3ee46ad52a5f2cba76ecb927cb1b` |
| boot.img 打包 | `los/scripts/make_bootimg.py`（Android boot header v4） |

**原厂组件**：`vendor_dlkm` / `vendor_boot` / `init_boot` / `dtbo` 等均原样保留，仅替换 boot 分区的内核 Image；原厂 400+ 模块按原方式工作，KernelSU 以 LKM 模式加载 `kernelsu` 模块（非本内核内置）。

**许可**

- 本仓库自行编写的构建脚本、内核配置与 `tools/` 辅助脚本以 **MIT** 发布（脚本文件头带 `SPDX-License-Identifier: MIT`），完整许可文本见 [`LICENSE`](LICENSE)；
- 内核源码（LineageOS，GPL-2.0）与 `los/patches/` 中的补丁为**第三方上游作品**（作者 / 来源见各补丁头），版权归各自作者，按其原始许可证分发；
- `ak3-los.zip` 由 AnyKernel3 模板打包：AnyKernel3 脚本为 **BSD-3-Clause 风格的自定义许可**（Copyright © 2019 Chris Renshaw / osm0sis），随包二进制 `magiskboot` / `magiskpolicy` 为 GPL-3.0+、`busybox` 为 GPL-2.0 等（详见包内 `LICENSE` 及其中的源码链接）；本仓库 `anykernel.sh` 的 MIT 许可以 `LICENSE.k60p-kernel.txt` 随包附带；
- 本仓库仅做源码下载、打补丁与构建编排，不修改第三方源码分发的许可证。

---

## 自行构建

- CI 工作流：`.github/workflows/build-los.yml`（**手动触发**：Actions 页面 → Run workflow；ThinLTO，约 18–20 分钟；**push 不会自动构建**）
- 构建脚本：`los/scripts/{prepare-runner,prepare,build,package}.sh`
- 版本锁定：`los/config/sources.lock.json`；设备基线配置：`los/config/device-baseline.config`
- 本地辅助工具：`tools/`（流水线监控、产物校验、设备验收脚本）
- 交接文档（维护向）：[`HANDOFF.md`](HANDOFF.md)
- 云端 runner 自带外网，**不需要**本地开代理

---

## 变更记录

- **2026-11-29（v2，已构建 + 真机验证）**：合入 android13-5.15 安全补丁——基线升到 `lineage-24.0` @ `86c2c5c`（Linux **5.15.223**，含 ASB-2026-09-05 / 10-05 / 11-02 与 stable 5.15.212–223）；内置 **SukiSU Nova v3.0.0**（`CONFIG_KSU=y`，KPM 关闭）；另加 `0030-qcom-gdsc-kmi-restore.patch` 还原 `struct gdsc` 布局（否则 4 个 `qcom_cc_*` 符号 CRC 破坏、原厂时钟模块加载失败）；`release_tag` 升为 `k60p-kernel-los-v2`，v1 资产保留。run 10 构建通过：ABI **0 差异**、boot 镜像校验通过，待实机验证。

- **2026-11-26 — `k60p-kernel-los-v1`**：首个 LOS 基线版本（5.15.211 + Droidspaces + BBG + 游戏优化，ThinLTO 构建）；
  实机验证：扬声器 / 麦克风 / 摄像头 / WiFi / 蜂窝 / 充电 / 120Hz / KernelSU LKM / BBG / Droidspaces 全部通过，内核模块 0 加载失败。
- **2026-11-27**：许可证调整——本仓库自写脚本 / 配置由 GPL-2.0-only 改为 **MIT**，补充 AnyKernel3（BSD-3-Clause 脚本 + GPL 二进制）许可说明；
  打包时在 `ak3-los.zip` 内附带 MIT 许可文本并重建发布（run 6，约 18 分钟，ABI 仍 0 mismatch）；
  同时**关闭 push 自动构建**（CI 改为手动 `workflow_dispatch`，避免误触发重建/覆盖 Release）。
- **2026-11-27（下午）**：尝试按需求关闭 `KASAN_HW_TAGS` 重建（run 7）→ ABI 报告出现 **435 条 CRC 不一致**
  （`kmalloc_caches` / `kmem_cache_alloc_trace` / `__alloc_pages` / `kasan_flag_enabled` 等，`struct kmem_cache`/`struct page`
  布局与 KASAN 配置相关）→ 判定编译期不可关闭，已回退并重建恢复 ABI（run 8）。KASAN 运行时由原厂 `kasan=off` 关闭，
  编译期保留仅为 ABI 兼容（详见「注意事项 / 已知差异」）。

---

## 致谢

感谢 Google Android Common Kernel、LineageOS、Droidspaces、Baseband-guard、AnyKernel3 等所有上游开源项目与作者。

---

**本内核由 deepseek v4.1flash 开发。**

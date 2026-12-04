# MuHuan · 慕环

Android 平台上的 root 与数据同步方案集合。本仓库公开其中 **MuPatch** 组件的完整源码、构建方法与客户端集成方式。

> 本仓库只包含源码与文档，不提供预编译安装包。构建产物需自行编译并自行承担刷机风险。

## MuPatch 是什么

MuPatch 是一套内核级 root 方案，由两个上游项目源码级分叉而来，不是壳、不是封装：

| 组件 | 上游 | 作用 | 本仓库位置 |
|---|---|---|---|
| `kpimg` | [KernelPatch](https://github.com/bmax121/KernelPatch) 0.13.9 | 注入内核的补丁镜像，提供 supercall 与内核态 hook 能力 | `mupatch/kernelpatch/` |
| `kptools` | 同上 | 在 PC / 设备上解包、修补、重打包 boot 镜像 | `mupatch/kernelpatch/tools/` |
| `mupd` | [APatch](https://github.com/bmax121/APatch) 11289 的 `apd` | 开机后由内核拉起的守护进程，负责模块挂载、su 管理、事件分发 | `mupatch/apd/` |

分叉的目标是独立品牌与独立数据目录，同时**保持 APatch 模块生态可用**。

### 路径分叉

| 用途 | 上游 | MuPatch |
|---|---|---|
| 运行时工作目录 | `/data/adb/ap/` | `/data/adb/mup/` |
| 守护进程 | `/data/adb/apd` | `/data/adb/mupd` |
| 模块目录 | `/data/adb/modules/` | `/data/adb/modules/`（**刻意不变**） |
| 模块更新暂存 | `/data/adb/modules_update/` | `/data/adb/modules_update/`（**刻意不变**） |

模块目录保持原名，是为了让现成模块的安装脚本、`module.prop` 约定、挂载点全部照旧。改动它等于放弃整个生态。

### 与上游的差异

- 所有面向用户的字符串、安装脚本文案改为 MuPatch
- 守护进程名 `apd` → `mupd`，late-load 重启时唤起的包名指向 `cn.muhuan`
- 移除了随包的 `kpatch` 兼容壳（上游用于 < 0.10.7，路径写死 `/data/adb/ap`，与分叉后的布局冲突）
- `APATCH_VER`、`APatch` 等标识**保留**，模块安装脚本依赖它们做兼容判断，改名会直接导致模块装不上

完整改动见 `mupatch/patches/kpatch_src.patch` 与 `mupatch/patches/apd.patch`。

## 仓库结构

```
mupatch/
├── kernelpatch/          KernelPatch 0.13.9 全量源码（含分叉改动）
│   ├── kernel/           裸机 C，编译产出 kpimg
│   ├── tools/            kptools
│   └── user/             用户态组件
├── apd/                  APatch 守护进程源码（含分叉改动）
├── patches/              两份 unified diff，便于对照上游
└── tools/
    ├── build_kpimg.sh    kpimg 交叉编译脚本（本项目的关键适配都在这里）
    ├── fix_got.py        目标文件层 GOT 重定位改写
    └── kpimg_vis.h       强制隐藏符号可见性
client/
└── pages/MuPatchManager/ 客户端集成页面（Lua + LuaJIT 运行时容器）
docs/
└── 项目基线与更新流程.md
```

## 构建

### 依赖

- Android NDK r29（`clang` 交叉编译器）
- GNU binutils for aarch64（`aarch64-linux-gnu-ld`、`objcopy`、`nm`）
- Rust stable + `aarch64-linux-android` target
- Python 3（仅 `fix_got.py` 需要 `pyelftools`）

`lld` **不能**用于链接 kpimg：KernelPatch 使用自定义链接脚本，lld 不支持其段布局断言。必须用 GNU ld。

### kpimg

```bash
cd mupatch/kernelpatch/kernel
bash ../tools/build_kpimg.sh
```

脚本内部完成三处必要适配，缺一处都链接不过：

1. **`-fno-pic -fno-pie -fno-plt -mcmodel=small`**
   kpimg 是裸二进制，运行时没有动态链接器，任何 GOT 访问都会在目标机上变成野指针。

2. **`kpimg_vis.h`（`#pragma GCC visibility push(hidden)`）**
   clang 即使在 `-fno-pic` 下，对"取外部函数地址"仍会生成 GOT 间接寻址。把符号可见性压成 hidden 后，编译器才会退化成 `ADRP + ADD` 直达。

3. **`fix_got.py`**
   `memset` / `memcpy` 这类由编译器 loop-idiom 合成的 libcall，其声明是编译器内部生成的，不受头文件里的 visibility 约束，仍会留下 2 处 GOT 引用。脚本在目标文件层做等价改写：
   `ADR_GOT_PAGE → ADR_PREL_PG_HI21`、`LD64_GOT_LO12_NC → ADD_ABS_LO12_NC`，并把 `ldr x8,[x8]` 替换为 `add x8,x8,#0`。

另外 `base/map.c` 必须单独用 `-Os` 编译。链接脚本限制 `.setup.map` 不超过 4KB，`-O2` 下是 4576 字节，直接触发链接期断言。

产出自检：

```bash
aarch64-linux-gnu-readelf -r kpimg.elf | grep -c R_AARCH64   # 期望 0
aarch64-linux-gnu-nm kpimg.elf | grep -c ' U '              # 期望 0
./tools/kptools -l -k kpimg                                 # 能解析出版本与配置
```

`Makefile` 里的 `.got == 0`、`.rela.dyn == 0` 断言是最后一道闸，不要为了让构建通过而注释掉它。

### kptools

```bash
cd mupatch/kernelpatch/tools
# 需要 zlib；静态链接时把 preset.h 从 kernel/include/ 拷到工具目录
make CC=<ndk>/bin/aarch64-linux-android21-clang LDFLAGS="-static"
```

### mupd

```bash
cd mupatch/apd
export CC_aarch64_linux_android=<ndk>/bin/aarch64-linux-android21-clang
export AR_aarch64_linux_android=<ndk>/bin/llvm-ar
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=<ndk>/bin/aarch64-linux-android21-clang
cargo build --release --target aarch64-linux-android
```

`assets/installer.sh` 在构建期被打进二进制，改文案后必须 `touch src/module.rs` 触发重编，否则 cargo 不会重跑 `build.rs`。

## 客户端集成

`client/pages/MuPatchManager/` 是一个页面级集成示例，运行在应用的 Lua 运行时容器中，负责：

- 释放工具链到应用私有目录
- 从 `Download` 选择 boot 镜像并调用 `boot_patch.sh` 打补丁
- 安装运行环境（`mupd` + busybox 落到 `/data/adb`）
- 列出、启用、停用、删除 `/data/adb/modules` 下的模块

补丁本身在设备侧完成，产物 `new-boot.img` 需要自行刷入：

```bash
fastboot flash boot new-boot.img
```

刷入并重启后，内核会拉起 `mupd`，模块才会挂载。

## 安装方式

MuPatch 只有一条主路径：**给 boot 镜像打补丁 → 刷入 → 重启**。

| 方式 | 状态 |
|---|---|
| 镜像文件补丁 + fastboot 刷入 | 支持 |
| 脚本直接写块设备（`boot_patch.sh <key> <dev> true`） | 脚本支持，客户端界面未开放 |
| kpatch 免重启临时加载 | 已移除 |
| OTA 后自动保留 root | 未实现 |

前提：arm64，boot 镜像内的内核需为 kptools 可解析的格式，内核需开启 `CONFIG_KALLSYMS`。未开 `CONFIG_KALLSYMS_ALL` 时脚本会警告——能打进补丁，但不保证开机。

## 已知限制

- **kpimg 未在真机验证。** 本项目的校验只做到结构与静态层面：kptools 能完整解析、零重定位、零未定义符号。它是内核态代码，写错就是开机循环。上机前务必备份原厂 boot。
- 仅 arm64。
- 无 A/B 槽位感知，补丁只作用于传入的那一个镜像。
- 模块 zip 安装入口在客户端页面中尚未实现，目前需用 `mupd module install <zip>` 或手动解压到 `/data/adb/modules`。

## 许可

本仓库以 **GPL-3.0** 发布，全文见 `LICENSE`。

上游归属：

- `mupatch/kernelpatch/` 源自 KernelPatch，原作者 bmax121，上游许可以为 **GPL-2.0**。该目录下的代码仍受 GPL-2.0 约束，本仓库对其的修改同样以 GPL-2.0 提供。
- `mupatch/apd/` 源自 APatch，原作者 bmax121，上游许可为 **GPL-3.0**。

GPL-2.0 与 GPL-3.0 在严格意义上并不互相兼容。本仓库的做法是分目录保留各自许可：KernelPatch 派生部分按 GPL-2.0，其余部分按 GPL-3.0。分发二进制时，两种许可的源码都应一并提供——本项目通过随包附带源码包的方式履行该义务。

## 免责

内核补丁会修改 boot 分区。刷入错误镜像、断电、内核不兼容都可能导致设备无法开机。使用前请确认：

- 已备份原厂 boot 镜像，并知道如何用 fastboot 恢复
- 了解设备的内核版本与分区布局
- 接受自行承担全部风险

本项目与 KernelPatch、APatch 上游作者无关，未获其背书。

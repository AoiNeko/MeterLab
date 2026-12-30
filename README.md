# MeterLab · 电力与多能源设备模拟器

[Apache License 2.0](LICENSE) · Flutter 桌面端 · Rust 仿真内核 · SQLite 本地存储

**详细设计 V0.2 和可运行桌面原型。** 以 S-01 住宅早高峰为例，改变支路供给、模拟换向或网关离线，用两种协议核对同一示数，再将整个 SQLite 工作区迁到新目录。

[详细设计](docs/详细设计.md) · [数据库设计](docs/数据库设计.md) · [协议插件 SDK](docs/协议插件SDK.md) · [六页原型](docs/Flutter交互设计.md) · [验证记录](docs/验证记录.md) · [原概要设计](docs/概要设计.md)

![MeterLab 桌面原型，住宅早高峰 07:07:30](docs/previews/overview.png)

## 直接试用

已有构建产物的工作区可直接打开 `output/MeterLab.app`，也可解压 `output/MeterLab-macOS-arm64.zip`。本次构建面向 **macOS Apple 芯片**，使用本地临时签名，未经 Apple 公证。其他机器可能要求使用受信任的构建或从源码在本机编译。应用不要求另装 Rust 服务或 SQLite 服务。

1. 在“运行总览”查看 07:07:30。开关断开，电表为 100.200 kWh，网关上联正常。点击“场景结束”，电表变为 100.400 kWh。
2. 在“通信与插件”点击“试读报文”。Modbus 数据区为 `00 01 88 30`。切换私有协议再次试读，同一电量返回 `30 88 01 00`。
3. 在“仿真规则”把“换向断电”切到“上联中断”，期末电量变为 100.600 kWh。回到总览，把时间移到 07:05 至 07:10 之间，经网关试读会收到 `LINK_DOWN`，本地试读仍然有效。
4. 保存进度，在“备份与恢复”创建备份。修改方案并保存，再校验和恢复刚才的 `.emsim`。恢复会生成新的活动库，保留原库并暂停。需迁机时先“另存为”，再到目标机器“导入文件”。

新工作区默认创建 7 个规格和 6 台场景设备。DCU 只有规格。macOS 通过沙箱内 Application Support 的 `MeterLabStudio` 目录持久化。归档目录可在备份页复制。备份不加密，只使用可信来源。

## 本机构建

验证环境为 Rust 1.94.0、Flutter 3.35.5、Dart 3.9.2、Xcode 26.0.1、Apple 芯片 macOS。Cargo 工作区声明最低 Rust 1.89，需安装 rustfmt 与 Clippy。项目内已有 `.tools` 时 Makefile 优先采用该本地工具链，不改系统默认版本。源码包不带工具链、编译缓存、用户数据库或归档。

| 命令 | 作用 |
| --- | --- |
| `make check` | 检查 Rust 格式、Clippy、所有目标的编译，以及 Dart 格式和 Flutter 静态分析 |
| `make example` | 仅用 Rust SDK 试读同一份电量，不开库 |
| `make console` | 运行逐行 JSON 命令行服务，标准输入关闭时退出 |
| `make prototype` | 生成 macOS 临时宿主并打包 Rust 动态库，输出 `output/MeterLab.app` |
| `make run` | 构建后打开桌面原型 |
| `make package` | 生成应用 ZIP，并验证签名结构和压缩包 |
| `make source` | 使用 Python 3 打包项目源码、锁文件、说明和截图，中文文件名按 UTF-8 存储 |

首次构建需要能获取依赖的网络或已经填充的本地缓存。可使用 `make package PUB_FLAGS=--offline` 复用缓存。使用标准 Flutter SDK 生成的宿主位于 `build/macos_host`，应用源码在 `app/lib`，原生窗口、图标和文件选择器在 `app/runner`。维护时修改源码目录，构建目录会再生成。

## 不打开界面，运行一轮场景

在项目根目录执行。下面使用新建临时目录，对现有工作区没有影响。应用层返回一行一条 JSON，首次打开和保存会返回完整曲线。

```sh
workspace="$(mktemp -d)"
{
  printf '{"v":1,"id":"open-demo","command":{"op":"open_workspace","dir":"%s"}}\n' "$workspace"
  cat docs/examples/s01-session.jsonl
} | make -s console > "$workspace/results.jsonl"
grep -E 'meter-(modbus|private|offline|export)' "$workspace/results.jsonl"
printf '演示工作区 %s\n' "$workspace"
```

期望得到两个等值响应、一个刻意触发的 `LINK_DOWN` 和 R2 的归档清单。[样例会话](docs/examples/s01-session.jsonl) 预期从 R1 开始。[16 组报文向量](docs/examples/protocol-vectors.json) 另含错误帧和映射变化。

## 已实现的边界

Flutter 的时间、规则、协议和备份操作均调用本机 Rust。保存和恢复使用真实 SQLite。当前引擎只计算 S-01，规格页面支持查看，参数覆盖限本次试读。Modbus TCP 只实现应用内的 03 读帧，私有插件演示单字节查询。当前没有真实 TCP/UDP 监听、串口收发、HDLC 或 HPLC 驱动、外部 Wasm 宿主或 DCU 轮询。DLMS、ANSI 均为不可执行的配置草稿。产品实现路线和验收边界见[详细设计](docs/详细设计.md)。

## 许可证

本项目采用 [Apache License 2.0](LICENSE)，SPDX 标识为 `Apache-2.0`。第三方依赖遵循各自的许可证。

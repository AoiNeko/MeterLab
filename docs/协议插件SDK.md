# 协议插件 SDK v1｜实现和接入指南

[详细设计](详细设计.md) · [Rust 接口](../crates/protocol-sdk/src/lib.rs) · [清单约束](../crates/protocol-sdk/manifest.schema.json) · [参数约束](../crates/protocols/parameters.schema.json) · [可运行示例](../crates/protocols/examples/read_meter.rs) · [16 组报文](examples/protocol-vectors.json)

**一个插件负责报文到业务意图的双向转换。** 设备地址、点位许可、关联快照和执行预算由宿主掌握。插件接触的是一份定点读数，没有数据库连接、Flutter 控件或设备对象。首版为随应用编译的可信 Rust 插件。这里的 v1 是协议接口主版本，独立于工作区和 FFI 版本。

## 1. 三分钟运行同一电量的两种编码

在仓库根目录执行 `make example` 或 `cargo run --locked -p meter-protocols --example read_meter`。示例固定 S-01 期末 `100400000 mWh`，使用 SDK 解析半帧、补全并编码。

```text
modbus-tcp: 等待完整的 12 字节帧
modbus-tcp: 000100000006110300000002 -> 00010000000711030400018830
private-demo: 等待完整的 1 字节帧
private-demo: 21 -> 30880100
```

Modbus 响应去掉头和字节数后为 `00 01 88 30`。演示私有协议返回 `30 88 01 00`。分别按配置解码为 100400 个 Wh，均为 **100.400 kWh**。不同协议的计数粒度可能低于内部 mWh 精度，比较时先按各自的倍率和舍入策略归一化。

![Flutter 报文试读。图中是 07:07:30 的中途快照，响应数据为 00 01 87 68。](previews/protocols.png)

## 2. 分层和可用组合

| 接入 | 链路或封装 | 应用语义与边界 | 进度 |
| --- | --- | --- | --- |
| IPv4 / IPv6 + TCP | `tcp_mbap` | Modbus TCP，MBAP 长度、事务号和单元地址 | 已实现单帧离线试读。未监听端口 |
| IPv4 / IPv6 + UDP | `udp_datagram` | 一数据报一请求，对端、地址和事务标识共同隔离会话 | 私有插件声明此能力。实际绑定为 `virtual_bytes` |
| 本地虚拟字节流 | `virtual_bytes` | 厂商自定义指令，示例命令 0x21 | 已实现一字节查询、四字节响应 |
| 串口或虚拟总线 | `serial_rtu` | Modbus RTU，独立站号、静默间隔、CRC 和总线仲裁 | 仅预留 |
| 串口或虚拟总线 | `serial_hdlc` | HDLC 负责链路地址、序号、分段和校验，向 DLMS 交付重组后的数据单元 | 配置设计 |
| TCP / UDP | `tcp_wrapper / udp_wrapper` | DLMS/COSEM Wrapper，按关联及对象访问权限映射到点位 | DLMS 草稿 |
| 光口或 IP | 依目标 C12 版次确定 | C12.19 的数据表需配合对应通信和安全服务 | ANSI 草稿。`pending` 不可执行 |
| 虚拟或实际 HPLC 模块 | `carrier_module` | 适配厂商主机接口、站点注册、路由和负载封装 | 仅预留。需要模块角色、SDK、固件和脱敏样帧 |

IP 连接、串口读写、收发超时由传输模块管理。HDLC 会话与应用关联分别管理。若物理模块已经提供可靠的帧边界，宿主按帧传递，禁止把一段 HPLC 主机报文直接假定为 Modbus 或 COSEM 帧。组合由插件清单、端点配置、映射发布和运行时能力共同限定。

协议边界参考 [Modbus 应用规范](https://www.modbus.org/file/secure/modbusprotocolspecification.pdf)、[Modbus TCP 消息指南](https://www.modbus.org/file/secure/messagingimplementationguide.pdf)、[DLMS UA 核心规范](https://www.dlms.com/core-specifications/)、[IEC 62056-4-7](https://webstore.iec.ch/en/publication/22487) 和 [IEC 62056-7-6](https://webstore.iec.ch/en/publication/6411)。ANSI 需分别确认 [C12.18](https://webstore.ansi.org/standards/nema/ansic12182006r2023)、[C12.19](https://webstore.ansi.org/standards/nema/ansic12192021) 与 [C12.22](https://webstore.ansi.org/standards/nema/ansic12222026) 的项目版本。下文的寄存器位置、倍率、地址和厂商参数均为演示约定。

## 3. 注册、配置和会话

### 3.1 两层配置

**插件清单**描述程序能做什么。示例来自 [modbus-tcp.json](../crates/protocols/manifests/modbus-tcp.json)。

```json
{
  "id": "modbus-tcp",
  "version": "1.0.0",
  "api_major": 1,
  "profiles": ["tcp_mbap"],
  "roles": ["server"],
  "capabilities": ["read"],
  "max_frame_bytes": 260
}
```

- 标识长度为 1 至 64，首字符为小写英文字母，尾字符为小写英文字母或数字，中间可含 `-` 和 `.`。版本使用三个 0 至 65535 的十进制分量，禁止多余前导零。
- API 主版本必须为 1。组帧方式、角色、能力数组必须非空。未知字段和枚举拒绝加载。插件帧长上限 1 至 4096 字节，同时约束请求帧和应答帧。
- 清单可表达客户端、写和动作等后续能力。当前 `HostSession` 只打开服务端绑定，且能力数组必须恰好为 `["read"]`。模板的占位参数不符合可执行清单，必须完成实现和校验后才能发布。

**设备绑定**描述本次使用哪个端点、站址和点位。下列对象由 Rust 查询已启用的绑定并构造。设备所属项目、资源和插件版本留在宿主。

```json
{
  "profile": "tcp_mbap",
  "role": "server",
  "address": 17,
  "point": "energy.import",
  "parameters": {"offset":0,"wh_per_count":1,"high_word_first":true}
}
```

`Binding.address` 是 u16。Modbus 实现进一步限制为 0 至 255。点位键为 1 至 128 字节，大小写精确匹配。`parameters` 按插件完整反序列化。UI 覆盖只替换本次试读参数，不改已发布映射或设备地址。配置编辑器可以使用配套 JSON Schema 做结构和取值域预检，Rust 仍执行最终校验。

| 插件 | 参数 | 取值和行为 |
| --- | --- | --- |
| `modbus-tcp` | `offset` | 0 至 65534，零基起始偏移，需要连续两个寄存器 |
| `modbus-tcp` | `wh_per_count` | 1 至 4294967295。按 `raw_mwh / (1000 × wh_per_count)` 向下取整数 |
| `modbus-tcp` | `high_word_first` | 布尔值。每个寄存器内部按高字节在前，false 时交换两个 16 位字 |
| `private-demo` | `command` | 0 至 255 的整数。默认 33，对应十六进制 `21`。每计数 1 Wh，U32 小端 |

### 3.2 源码接口和调用顺序

```rust
pub trait Protocol: Send + Sync {
    fn manifest(&self) -> &'static str;
    fn open(&self, binding: &Binding) -> Result<Box<dyn Session>, Fault>;
}

pub trait Session: Send {
    fn boundary(&self, buffer: &[u8]) -> Result<Boundary, Fault>;
    fn decode(&mut self, frame: &[u8]) -> Result<Decoded, Fault>;
    fn encode(&mut self, ticket: &[u8], reading: Result<Reading, Fault>)
        -> Result<Exchange, Fault>;
    fn timeout(&mut self) -> Result<(), Fault> {
        Err(Fault::Timeout)
    }
}
```

| 阶段 | 插件职责 | 宿主保证 |
| --- | --- | --- |
| `manifest` | 提供编译期静态 JSON | 先验主版本、预算、组帧和角色，禁止擅自扩权 |
| `open` | 校验厂商参数，生成每会话私有状态 | 会话只交给一个执行者，不在全局插件对象中保存请求 |
| `boundary` | 返回 `Need(total)` 或 `Frame(total)` | total 为从帧首算起的总字节数。Need 必须大于已有长度，Frame 非零且不超过缓存。两者不能超过插件上限 |
| `decode` | 生成 `Request{target,ticket,intent}` 或可编码的 `Reject{target,response}` | 两条路径都校验地址。上下文票据最多 256 字节 |
| `transact` | 通过意图描述操作 | 宿主只允许与绑定键相同的 `Read`。读回调最多执行一次，无法通过多个寄存器读到撕裂数据 |
| `encode` | 依据票据和 `Reading` 编码，或给出协议异常 | 返回 `Exchange{response,rejected}`。响应必须非空且不超限。错误读数不能报告为成功 |
| `timeout` 与销毁 | 清理状态，默认返回超时 | 后续真实端点按单调时钟触发。Rust Drop 结束会话，禁止持有过期快照 |

`Reading` 携带 `raw: i64` 及 `Unit`。SDK 已定义 `mWh` 和 `mL`。两个演示编码器只接受非负 mWh。错误单位、负数、U32 越界均不得截断或绕回。Modbus 以异常 04 应答，私有实现返回 `VALUE_RANGE`。

### 3.3 数据流、边界与关联

- 外部 TCP 适配器应先向 `boundary` 提交当前前缀。收到 `Need(n)` 时只补齐至 n 再检查，收到 `Frame(n)` 时切出前 n 个字节交 `transact`，剩余部分进入下一轮。一次性试读刻意拒绝拼接多帧。TCP 首次读取不保证包含完整帧。
- Modbus 先需要 6 个字节计算总长。协议标识必须为 0，长度字段为 2 至 254，总长等于 6 加该值。正常 03 请求共 12 字节。票据保存事务号、单元号和功能码，响应逐一复用。03 仅支持命中配置起点且数量为 2 的完整 U32。
- 专用单字节查询没有帧内地址，宿主须提供独占虚拟通道或按对端隔离。多设备共享时必须另加明确路由信息。真实 UDP 应限制对端数量，按协议可识别的请求号设置有限时长的去重记录。
- 后续 Gateway 以 `上游连接 + 事务号 + 下游总线 + 站号 + 请求序号` 关联响应，串行化同一 RTU 总线在途请求。迟到响应丢弃并记录，避免串表。当前 `via_gateway` 只检查上联状态，未生成 RTU 帧或驱动串口。

## 4. 异常与报文验收

**区分三类结果。** 成功响应为 `data.rejected=false`。具备明确目标且能给出协议异常时，返回 `data.rejected=true` 与合法异常帧。输入不完整、目标错误或无权限时，返回 `error`，不伪造成功应答。

| 错误码 | 条件和处理 |
| --- | --- |
| `SDK_MANIFEST / SDK_API / SDK_CONFIG` | 清单无效、主版本不符、绑定或参数不符。拒绝打开 |
| `FRAME_INVALID / FRAME_SHORT / FRAME_EXTRA` | HEX、协议标识或长度错误，半帧，或试读包含多帧 |
| `ROUTE_MISS / ACCESS_DENIED` | 设备地址不匹配，或插件请求了未授权点位、写入和动作 |
| `VALUE_RANGE / LIMIT_REACHED` | 单位、数值或缓冲区超过预算 |
| `SESSION_TIMEOUT` | 真实宿主可触发的会话超时。当前示例无后台计时任务 |
| `PLUGIN_MISSING / LINK_DOWN` | 应用层找不到可执行插件，或指定的网关路径不可达 |

| Modbus 请求的 PDU | 返回 PDU | 解释 |
| --- | --- | --- |
| `03 00 00 00 02` | `03 04 00 01 88 30` | 默认 07:15 成功读取两个寄存器 |
| `06 00 00 00 01` | `86 01` | 未实现写寄存器 |
| `03 00 01 00 02` | `83 02` | 偏移不匹配 |
| `03 00 00 00 00` | `83 03` | 数量无效 |
| `03 00 00 00 02` | `83 04` | 读回调失败或量纲、数值无法编码，仅在宿主故障时产生 |

可在打开工作区的控制台中输入下面一行。对应输入见 [协议向量集](examples/protocol-vectors.json)。每一项继承顶层 `cursor`，自身携带 `cursor` 时整项替换。`response`、`rejected` 和 `error` 是期望结果，不发送给服务。

```json
{"v":1,"id":"probe-001","command":{"op":"probe","input":{"cursor":{"elapsed_s":900,"plan":{"amps":20,"demand_w":2400,"incident":"changeover","from_s":300,"to_s":600}},"plugin":"modbus-tcp","frame_hex":"00 01 00 00 00 06 11 03 00 00 00 02","via_gateway":false}}}
```

## 5. 接入新的协议

**新增私有指令而帧格式不变**时，先改试读参数做对照。将命令从 33 改为 49，请求从 `21` 改为 `31`。期末仍返回 `30 88 01 00`。正式保存需新建映射版本，旧映射保持可回退。原型的参数覆盖仅在单次请求内有效。

**新增帧格式**时，按下列顺序接入。

1. 以 [私有插件源码](../crates/protocols/src/private.rs) 为起点。新增清单、强类型参数和一个 `Protocol` 实现。定义帧边界、地址来源、请求关联、字节序、计数口径与溢出行为。参数拒绝未知字段。
2. 实现 `Session`。解析阶段只产生业务意图。宿主未返回读数前，不从全局对象获取设备信息。对每个输入切分位置、错误地址、异常长度、错误单位和输出预算给出预期结果。
3. 把实例加入 [BUILTINS](../crates/protocols/src/lib.rs)，与 `plugin_package` 的 ID、版本、清单保持一致。内置实现必须重新编译。当前试读路径固定 `home / EM-01 / energy.import / 1.0.0`，新版本或其他点位需要将 [绑定查询](../crates/store/src/workspace.rs) 和 [读路由](../crates/app/src/probe.rs) 扩展成按映射 ID 查找。
4. 在草稿中绑定规格、定位符及参数，完成正反样例后发布。配置独立端点或唯一地址，再启用绑定。Flutter 增加对应参数控件或按配置规范渲染。内置两种表单不能直接表达任意私有协议。
5. 通过 SDK 示例、应用命令、UI 三条路径复核同一读数。在仿真停止或会话排空后切换映射，记录变更前后版本。故障时禁用新绑定，重启旧映射。禁止在有分段报文的会话内热换版本。

**待确定的厂商输入**包括 DLMS 的对象类、逻辑名或短名、属性、关联、访问级别、安全配置及样帧，以及 ANSI 的版次、表号、子字段、宽度、几何布局、字序和权限。种子库提供 `class 3 / 1-0:1.8.0*255 / attribute 2` 和 `table 23` 的定位示例，均为草稿，不能据此推导目标固件的实际布局。

## 6. 外部插件的隔离方案

Rust trait 仅是源码级接口，不能直接作为跨编译器动态库 ABI。后续外部扩展采用版本化 Wasm 组件接口。宿主导出会话句柄和受限业务数据，组件导出 `manifest/open/boundary/decode/encode/timeout/close`。字节数组按长度复制，拒绝未知枚举与超限长度，宿主只接受合法的当前会话句柄。

拟定初值为每实例 16 MiB 线性内存、每次调用 200 万 fuel、50 ms 真实时间截止和 4096 字节报文预算。默认不授予目录、套接字、系统时钟和数据库权限。超限立即销毁该会话，同一绑定 60 秒内连续 3 次执行失败则暂停绑定并写告警。具体预算以 DLMS 分段、目标机器及真实样帧压测校准。参见 [Wasmtime 安全模型](https://docs.wasmtime.dev/security.html) 和 [执行中断](https://docs.wasmtime.dev/examples-interrupting-wasm.html)。

当前没有外部代码加载器、Wasm 运行时、权限沙箱或认证实现。加载未知包不能执行其携带的程序。只有已编译的内置插件能被当前注册表找到。

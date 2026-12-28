# harmony 目录

本目录放 Orca Harmony 的鸿蒙客户端工程（HarmonyOS 应用），由 DevEco Studio 创建。

## 现状

W0 第 5 步已完成：DevEco Studio 26.0.1 已在本目录生成 Empty Ability 工程（Stage 模型、ArkTS）。包名 `com.example.orcaharmony`，设备 phone / tablet / 2in1，`targetSdkVersion` 26.0.1，`compatibleSdkVersion` 6.1.1(24)。

命令行构建已验证通过：`hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon` 输出未签名 HAP（`entry/build/default/outputs/default/entry-default-unsigned.hap`）。真机运行与自动签名待配置。

当前已完成并在 API 26 模拟器（Mate 90 Pro）验证的能力：E2EE v2 原语与握手、配对码解析、直连连接与 RPC、终端流式订阅、压缩帧解压、重连与重订阅、中继连接（relay：升级头、relay-auth/relay-hello、E2EE over relay、续期凭据安装确认、director relay-moved）、终端仿真与页面渲染输入（terminal emulator / render / input）、终端输入发送与输出流控（terminal.send / outputAck）、会话层与通知订阅（session controller / notification feed / local notifier）、配对存储与真实页面接线（pairing store / pages）。测试构建 `hvigorw assembleHap --mode module -p module=entry@ohosTest -p product=default -p buildMode=debug --no-daemon`，`hdc install -r` 后 `hdc shell aa test -b com.example.orcaharmony -m entry_test -s unittest OpenHarmonyTestRunner`，常驻 ohosTest 153/153 通过；联调临时用例用 `tools/protocol-probe/host-sim-v2.ts` 验证会话层全流程（含断开重连重订阅与第二轮通知）后已删。

## 安装与建工程指引（W0，2026-12-27 确认）

> 现状：DevEco Studio 26.0.1.450 已安装到 `F:\Program Files\Huawei\DevEco Studio`，自带 SDK 为 HarmonyOS 26.0.1（API 26，版本 26.0.1.130），hdc 3.2.0f。新建工程从第 4 步开始。

1. 下载与安装（已完成）：从华为官网下载 **DevEco Studio 26.0.1.450（Windows 版）**，安装到 `F:\Program Files\Huawei\DevEco Studio`。
2. 电脑要求（官方）：Windows 10/11 64 位、内存 16GB 及以上、硬盘 100GB 及以上、分辨率 1280×800 以上。
3. 安装：运行 `deveco-studio-xxxx.exe`，安装选项保留默认勾选的 DevEco Studio；可选把安装目录下的 `tools` 加入 PATH。
4. 新建工程参数：
   - 模板：Empty Ability（ArkTS，Stage 模型，不要选 FA）
   - 项目名：`harmony`，保存位置选 `orca-harmony`（让工程直接生成在 `orca-harmony/harmony/`）；若向导提示目录非空，先把本 README 临时移出再移回
   - 设备：勾选 Phone、Tablet、2in1
   - SDK：HarmonyOS SDK API 26（26.0.1，随 IDE 自带）；最低兼容版本按真机系统选（不要高于真机版本）
   - 包名暂定：`com.example.orcaharmony`
5. 签名与真机：File > Project Structure > Signing Configs 勾选自动签名并登录华为账号；真机开“开发者选项 + USB 调试”，连上电脑后点 Run。
6. 完成标准：空工程在模拟器或真机上跑出 Hello World，截图存 `../works/evidence/`（或工作区 `works/`）。

## 目录约定（W0 创建工程后按此整理）

- `AppScope/`、`entry/`：DevEco 生成的工程外壳与主入口 HAP
- `entry/src/main/ets/features/`：页面与业务，按 domains 分（workspaces、sessions、terminal、diff、tasks、settings）
- `entry/src/main/ets/common/`：网络、配对鉴权、本地存储、主题
- `entry/src/main/ets/common/e2ee/`：E2EE v2 加密原语与协议层（X25519、HSalsa20 box.before、HKDF-SHA256、AES-256-GCM、Base64/UTF-8 编解码、v2 帧封解、hello/ready 握手契约、客户端会话、token 握手与物理信道、压缩帧解压），与主机端 `paired-e2ee-node-primitives.ts`、`mobile-e2ee-v2-contract.ts`、`paired-e2ee-v2-client-session.ts`、`paired-e2ee-client-handshake.ts`、`paired-e2ee-v2-physical-channel.ts`、`paired-e2ee-compressed-frame.ts` 对齐；不支持 legacy 与 device-key 凭据
- `entry/src/main/ets/common/pairing/`：配对码解析（Base64URL 归一化、orca 链接/片段/裸码、relay 邀请与错误原因细分）
- `entry/src/main/ets/common/network/`：`@ohos.net.webSocket` 适配层（支持升级请求头 `header`），向物理信道提供连接态与近似背压；`reconnect-policy.ets` 指数退避与抖动（500 ms 起、上限 30 s、保底 250 ms、稳定 30 s 归零）
- `entry/src/main/ets/common/transport/`：直连 E2EE 连接（WebSocket 建连、hello/ready、token 认证、声明 `transport.compressed-frames.v1` 并解压入站压缩帧）与 `direct-connection-supervisor.ets`（掉线退避重连，每次尝试新建连接，旧连接迟到回调按 generation 丢弃）
- `entry/src/main/ets/common/relay/`：中继连接（`relay-protocol.ets` 升级地址与严格解析 `relay-hello`/`relay-moved` 及关闭码、`relay-socket-types.ets`/`relay-socket.ets` socket 抽象与默认工厂、`relay-e2ee-link.ets` relay-auth + relay-hello + E2EE v2、`relay-director.ets` 邀请经 director 解析、`relay-credential.ets` 续期令牌生成/安装/确认、`relay-connection.ets` 适配监督器的 `SupervisedConnection`）；对应移动端 `mobile/src/transport/relay/` 与共享 `src/shared/remote-runtime/relay/`
- `entry/src/main/ets/common/rpc/`：直连 RPC 客户端（请求-响应、错误映射、超时、同一 id 连发的流式订阅与二进制终端流接入）
- `entry/src/main/ets/common/terminal/`：终端流协议编解码（16 字节帧头与 opcode 1–20）、按 `streamId` 分发并拼装快照的路由器、`terminal.subscribe` 参数与取消订阅客户端、`terminal-subscription-manager.ets`（重连后的期望订阅清单与重新订阅）；`emulator/` 子目录下 `terminal-types.ets`、`terminal-screen.ets`、`terminal-sgr.ets`、`terminal-emulator.ets` 为 VT/ANSI 终端仿真；`terminal-render.ets` 把一行单元格合并成文本段，`terminal-input.ets` 编码特殊键/控制键/文本/粘贴，`terminal-view-model.ets` 串起仿真、回看视口与输入编码（输入先交 `inputSink`）；`terminal-send-client.ets` 拼手机端参数发 `terminal.send`（结果 `accepted`/`bytesWritten`/`refusedReason`，FIFO 串行、不自动重试），`terminal-output-ack.ets` 对 `outputAck` 流按 UTF-16 单元记欠账，满 128 KiB 或 250 ms 发 `terminal.ackOutput`（失败退回、token 轮换清旧账）；`terminal-subscribe-client.ets` 订阅能力已带 `outputAck: 1`；`terminal-binding.ets` 把订阅事件分发给视图模型与输出流控
- `entry/src/main/ets/common/session/`：`session-controller.ets` 把连接（直连或中继）、连接监督器、RPC 与终端订阅管理器接在一起（认证后先 attach 订阅管理器再回调上层，掉线先 suspend 再拒绝在途请求并保留最后错误；主机带 `relay` 时切中继工厂，连接后由凭据协调器安装或确认续期凭据并经 `onHostUpdated` 交回新主机记录，中继明确拒绝凭据 4401 或无可用凭据时停止重试）；`relay-session.ets` 负责中继凭据选择（续期凭据优先，其次未过期的配对邀请）、中继连接工厂、director 尽力解析（失败回落原 cell）与外层错误文案；`relay-credential-coordinator.ets` 在连接建立后执行续期凭据安装与续期确认；`rpc-params.ets` 集中页面用到的请求参数类型；`offer-adapter.ets` 把配对码解析结果转成 `PairedHost`（直连要求 ws:// 或 wss://，带 relay 的配对码转成中继模式并携带临时邀请）
- `entry/src/main/ets/common/store/`：`pairing-store.ets` 把已配对主机存成 JSON 并逐字段校验（可选 `relay` 端点与持久化的 `relayResume` 续期凭据，临时 `relayInvite` 不落盘；中继字段非法只丢弃中继信息），`kv-backend.ets` 为键值接口与内存实现，`preferences-backend.ets` 用 preferences 同步读写并立即 flush
- `entry/src/main/ets/common/notify/`：`notification-models.ets` 解析 `notifications.subscribe` 事件，`notification-feed.ets` 订阅并转交通知出口（连接掉线后由上层重新启动），`local-notifier.ets` 用 NotificationKit 发布本地通知并申请通知开关
- `entry/src/main/ets/common/workspace/` 与 `entry/src/main/ets/common/diff/`：`workspace-models.ets` 解析 `worktree.ps`、`repo.list`、`terminal.list`；`git-models.ets` 解析 `git.status`、`git.diff`，`line-diff.ets` 做 LCS 行级差异
- `entry/src/main/ets/components/` 与 `entry/src/main/ets/pages/`：`TerminalView.ets` 终端页面组件（可见行、手势回看、回到底部、特殊键栏、输入框与编码预览，传入可选 `sendClient` 时输入经 `terminal.send` 发送并显示结果）；`Index.ets` 管理配对存储、会话与通知生命周期，`PairingPage`、`WorkspacesPage`、`TerminalsPage`、`TerminalPage`、`DiffPage`、`SettingsPage` 走真实 `SessionController` 与 RPC，终端页接订阅、输出流控、输入发送，重连后自动重订阅；工作区页在连接变为已连接后自动加载、未就绪时显示等待文案，终端页区分“终端流已结束”与连接断开，`Index` 接系统返回键逐级回退
- `entry/src/main/ets/sync/`：分布式数据对象、跨端迁移（流转）
- `entry/src/main/ets/widgets/`：服务卡片（FormExtensionAbility）
- `features/` 之下再按本目录约定细分

## 基线信息

- 参考项目：orca-main 1.4.214（MIT，版权归 Lovecast Inc.）
- 设计文档：`../docs/harmony/design.html`
- 连接方式：局域网 WebSocket，与 orca 现有移动端一致的配对与协议（细节以 `../mobile/` 源码为准）
- 开发工具：DevEco Studio（当前 LTS 版本，具体 API 版本以 W0 实机验证为准）

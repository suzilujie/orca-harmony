# protocol-probe

W0 阶段的协议联调工具：按 orca 移动端 legacy（v1）握手流程，连到本地模拟主机，验证“握手 → 认证 → RPC”链路。

## 运行

依赖装在本工具目录（`tools/protocol-probe/node_modules`，不入库）。模拟主机的依赖也指向它，PowerShell 里先设好再启动：

```powershell
cd orca-harmony
$env:NODE_PATH = "$PWD\tools\protocol-probe\node_modules"
bun run mobile/scripts/mock-server.ts
```

记下它打印的 `Server public key (base64): ...`，再另开终端跑探测脚本：

```sh
node tools/protocol-probe/probe.mjs --url ws://127.0.0.1:6768 --token mock-device-token --key <服务器公钥>
```

脚本会依次完成：`e2ee_hello` → `e2ee_ready` → `e2ee_auth` → `e2ee_authenticated` → 调用 `worktree.ps` 与 `repo.list`，最后输出 `PROBE OK`。

## 说明

- 只支持 legacy（v1）握手；v2 细节在 `../docs/harmony/protocol.html` 中列为待验证项。
- 参数也可以用环境变量传入：`ORCA_MOBILE_WS_URL`、`ORCA_MOBILE_DEVICE_TOKEN`、`ORCA_MOBILE_SERVER_KEY`。
- 依赖只装在工具目录（或仓库根 `node_modules`，不入库），不改动 orca 源码。

## v2 握手验证

v2 是当前主机默认的握手方式。没有真实 orca 主机时，可用 `host-sim-v2.ts` 起一个模拟主机，它直接复用 orca 官方主机端会话 `DesktopMobileE2EEV2Session`，用来交叉验证独立实现的 `probe-v2.mjs`。

```powershell
cd orca-harmony
$env:NODE_PATH = "$PWD\tools\protocol-probe\node_modules"
bun tools/protocol-probe/host-sim-v2.ts
# 另开终端（记下 host-sim-v2 打印的服务器公钥）
node tools/protocol-probe/probe-v2.mjs --url ws://127.0.0.1:6769 --token mock-device-token --key <服务器公钥>
```

成功时依次输出 `handshake: e2ee_ready (v2)`、`auth: e2ee_authenticated (v2)`、`worktree.ps ok`、`repo.list ok`、`PROBE-V2 OK`。

`host-sim-v2.ts` 并用仓库官方主机端逻辑：认证阶段调用 `mobile-e2ee-auth-validation.ts` 的 `authenticateMobileE2EE`（`transport: 'direct'`，按 `hostReadsTokenCapabilities` 读取 `clientCapabilities`），把结果写入 `RuntimeClientCapabilities`，响应再经 `compressMobileE2EEV2Item` 判断是否压缩，日志会打印 `clientCapabilities=...` 与 `reply <method> bytes=... compressed=...`。`worktree.ps` 返回 24 条长路径记录，JSON 约 4.7 KB，超过 1024 字节压缩门槛，便于核对能力协商：客户端带 `transport.compressed-frames.v1` 时日志为 `compressed=true`，`probe-v2.mjs` 不带能力时为 `compressed=false`。另实现 `terminal.subscribe`：以共享 `encodeTerminalStreamFrame` 发 `subscribed`（固定 `streamId` 7）流式文本帧，再发快照（`SnapshotStart`/`SnapshotChunk`/`SnapshotEnd`）、`Resized`、`Output` 二进制终端帧并推 `{"type":"end"}` 结束，`terminal.unsubscribe` 回 `result: null`；`subscribed` 帧另带 `outputAck: true` 与 `streamToken: "host-sim-output-token-1"`，并应答 `terminal.send`（回 `{send:{handle, accepted:true, bytesWritten}}`）与 `terminal.ackOutput`（回 `{credited:true}`，日志打印 token 与 units）；用于鸿蒙端流式订阅、输入发送与输出流控联调。设 `ORCA_HOST_SIM_DROP_AFTER_TERMINAL_SEND=1` 时，每次应答 `terminal.send` 后 50 ms 以 4001 关闭该连接，用于在客户端完成第一轮订阅、输出流控与输入发送之后验证自动重连与重新订阅；重复跑用例时不必重启模拟主机。可用环境变量 `ORCA_HOST_SIM_SECRET_HEX` 固定 32 字节主机私钥，配合 `hdc rport tcp:6769 tcp:6769` 让模拟器里的鸿蒙端连上。

## 中继连接验证

`relay-sim.ts` 模拟中继 cell 与 director，复用官方 `DesktopMobileE2EEV2Session`：校验 `wss://.../v1/connect/<relayHostId>` 升级路径与 `authorization`、`x-orca-e2ee-hello` 头，校验 `relay-auth` 帧并回 `relay-hello`，随后在同一 socket 上完成 E2EE v2 认证，支持 `pairing.getEndpoints`、`pairing.provisionRelay`、`ping`，对 `director-invite` 回 `relay-moved`，对未知凭据回 4401 拒绝。

```powershell
cd orca-harmony/tools/protocol-probe
bun relay-sim.ts 6770
# 另开终端，把模拟器本地 6770 转到宿主 6770
hdc -t 127.0.0.1:5555 rport tcp:6770 tcp:6770
```

固定值：`relayHostId=AbCdEfGhIjKlMnOp`、主机公钥 `D6poTtKIZ7l/Smot7l34zpdOdrcBjj8iocTPJnhXDyA=`、设备令牌 `relay-device-token`、邀请令牌 `relay-invite-test`、director 令牌 `director-invite`、续期令牌为 32 字节 0..31 的 Base64URL（`AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8`，哈希 `6oZqdX5MOLq_qBJ8vppAnT4fk6AP8UiP9zX8-Rev_9A`）；`relay-moved` 指向 `https://relay-c2.onorca.dev`、epoch 7。联调时临时用例可连 `http://127.0.0.1:6770`（地址拼接会转成 `ws://`）。

## 生成接口清单

```sh
cd orca-harmony
bun tools/protocol-probe/build-rpc-catalog.ts
```

产物为 `docs/harmony/mobile-rpc-catalog.html`，按领域列出手机端可调用的全部 RPC 方法及路由。

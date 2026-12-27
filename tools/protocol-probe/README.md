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

## 生成接口清单

```sh
cd orca-harmony
bun tools/protocol-probe/build-rpc-catalog.ts
```

产物为 `docs/harmony/mobile-rpc-catalog.html`，按领域列出手机端可调用的全部 RPC 方法及路由。

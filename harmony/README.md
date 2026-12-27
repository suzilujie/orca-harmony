# harmony 目录

本目录放 Orca Harmony 的鸿蒙客户端工程（HarmonyOS 应用），由 DevEco Studio 创建。

## 现状

目前只有本说明文件。W0 阶段用 DevEco Studio 新建 Stage 模型工程，直接生成在本目录下（`harmony/` 作为工程根），再把骨架提交进仓库。

## 安装与建工程指引（W0，2026-12-27 确认）

1. 下载：打开 <https://cn.devecostudio.huawei.com/>，登录华为账号后下载 **DevEco Studio 26.0.0 Release（Windows 版）**。
2. 电脑要求（官方）：Windows 10/11 64 位、内存 16GB 及以上、硬盘 100GB 及以上、分辨率 1280×800 以上。
3. 安装：运行 `deveco-studio-xxxx.exe`，安装选项保留默认勾选的 DevEco Studio；可选把安装目录下的 `tools` 加入 PATH。
4. 新建工程参数：
   - 模板：Empty Ability（ArkTS，Stage 模型，不要选 FA）
   - 项目名：`harmony`，保存位置选 `orca-harmony`（让工程直接生成在 `orca-harmony/harmony/`）；若向导提示目录非空，先把本 README 临时移出再移回
   - 设备：勾选 Phone、Tablet、2in1
   - SDK：HarmonyOS SDK API 26.0.0；最低兼容版本按真机系统选（不要高于真机版本）
   - 包名暂定：`com.example.orcaharmony`
5. 签名与真机：File > Project Structure > Signing Configs 勾选自动签名并登录华为账号；真机开“开发者选项 + USB 调试”，连上电脑后点 Run。
6. 完成标准：空工程在模拟器或真机上跑出 Hello World，截图存 `../works/evidence/`（或工作区 `works/`）。

## 目录约定（W0 创建工程后按此整理）

- `AppScope/`、`entry/`：DevEco 生成的工程外壳与主入口 HAP
- `entry/src/main/ets/features/`：页面与业务，按 domains 分（workspaces、sessions、terminal、diff、tasks、settings）
- `entry/src/main/ets/common/`：网络、配对鉴权、本地存储、主题
- `entry/src/main/ets/sync/`：分布式数据对象、跨端迁移（流转）
- `entry/src/main/ets/widgets/`：服务卡片（FormExtensionAbility）
- `features/` 之下再按本目录约定细分

## 基线信息

- 参考项目：orca-main 1.4.214（MIT，版权归 Lovecast Inc.）
- 设计文档：`../docs/harmony/design.html`
- 连接方式：局域网 WebSocket，与 orca 现有移动端一致的配对与协议（细节以 `../mobile/` 源码为准）
- 开发工具：DevEco Studio（当前 LTS 版本，具体 API 版本以 W0 实机验证为准）

# LeapAshore 与 CUP 工程交接

## 先认准仓库

- [LeapAshore](https://github.com/MortyYJT/LeapAshore) 维护 Web、API、SwiftUI 客户端、共享规则和部署。Web 与 Mac 默认打开顾问，总览保留。Mac 只使用同一仓库内的规则与资源。桌面只安装一个正式 App。安装入口见[客户端指南](https://github.com/MortyYJT/LeapAshore/blob/main/docs/mac.md)。
- 本仓库只维护插件及独立测试。两端均不提供正式的电脑操控功能。新任务前先看各仓库的 git status 和远端主线。只在需要时启动本地服务，保留真实数据，隔离测试结束即清理。
- 任务二已通过 [LeapAshore PR 139](https://github.com/MortyYJT/LeapAshore/pull/139) 合入主线。任务三未接入。材料复查和新一轮采集仍在各自的分支，均未发布。

## 2026 年 12 月 30 日交付记录

| 对象 | 已核实的结果 | 证据或限制 |
| --- | --- | --- |
| Web | 顾问首页、总览和按申请查看材料已上线。服务器 Web 为 [8edde3a](https://github.com/MortyYJT/LeapAshore/commit/8edde3a8749094fdd57ab226812325ce48a54347)，API 保持 `67d0080` | [主线检查](https://github.com/MortyYJT/LeapAshore/actions/runs/52770952442)通过后[自动发布](https://github.com/MortyYJT/LeapAshore/actions/runs/52772495119)只更新 Web。七项服务运行中。发布前后账号、申请计划、文档、选校和资料的总条数一致 |
| Mac | 版本 0.4.0，构建号 4，源码标识 `8edde3a87490`。本地 ARM64 应用签名校验通过，只有一个正式入口 | 同一提交在云端完成 Intel 构建、离线原生测试和 Apple Silicon 交叉编译。本机通过 68 项窗口检查和 8 项 Swift 测试。客户端使用线上 API，无需安装 CUP |
| CUP | [插件拆分](https://github.com/MortyYJT/computer-use-pro/pull/1)和[协议检查](https://github.com/MortyYJT/computer-use-pro/pull/2)已合入主线，两个仓库均已公开 | [离线检查](https://github.com/MortyYJT/computer-use-pro/actions/runs/52762674100)覆盖 46 项 Node 测试、4 项管道测试和 62 次合成场景，其中 34 次到达目标、28 次按要求停止。删除临时工作区后，17 项隔离协议检查再次通过 |
| 未合入 | [材料复查 5f793c7](https://github.com/MortyYJT/LeapAshore/tree/5f793c7745b050a4a9caffa2134851d039607afa)与[材料采集 561d49f](https://github.com/MortyYJT/LeapAshore/tree/561d49f471a6c6f62aa1c19fe4dbd2d13f1ef1f1)分别保存在远端 | 两个分支都早于当前产品版本。恢复工作时从当时最新的主线逐项核对差异，保留现行的账号和顾问逻辑 |

两仓分别从 GitHub 克隆到空目录，产品仓库独立完成客户端打包和 Web 生产构建。发布候选 `51d34dc` 和合并提交的 Git 文件树相同。插件独立完成安装和离线检查。临时启动器、试用数据库、旧客户端、重复工作区和临时构建已删除。线上灾备和回滚机制保持不变。

### 验证范围

- Web 通过 547 项自动化测试和 418 项隔离浏览器检查。后端 CI 通过 1,486 项，跳过 2 项。在有院校原文和截止日期的隔离环境中，另行运行快照核对与提醒测试，两项通过。
- 公网使用 1440 和 390 像素两种视口，访问 `/`、`/overview`、`/materials`、`/advisor`，检查页面标题、常用提问填入草稿和横向溢出。未产生写请求或页面错误。注册、登录、头像、资料和申请修改使用隔离账号验证，未使用生产用户身份写入。数据条数核对不能代替逐行比对。
- 旧的固定预填属于测试资料。独立的严格 OCR 路径仍有误停，见下文。任何真实桌面能力必须另行设计与验收。

## 目录与使用

| 仓库 | 保存的内容 | 日常入口 |
| --- | --- | --- |
| LeapAshore | `web/` 界面、`api/` 业务与顾问、`macos/LeapAshore/` 原生客户端、`shared/` 共享规则、`deploy/` 发布脚本 | [Web 正式站](https://leapashore.mortyyjt.site/) 和桌面的 `LeapAshore.app` |
| CUP | `src/` 控制器、`adapters/` 协议和测试宿主、`runtime/` 运行时适配、`bench/` 实验、`tests/` 单测 | [插件自测](../README.md#run-the-offline-tests)，无需打开客户端 |

Web 和 Mac 共用账号与 API。Web 由 Next.js 渲染，Mac 使用 SwiftUI。`shared/Rules.ts` 从 `web/lib` 引入业务规则，构建时生成随应用打包的脚本。两端默认打开顾问，完整时间表在总览，材料清单按申请展示。

- 正常使用无需启动本地服务。重装客户端时先退出应用，在干净的 LeapAshore 主线运行 `make mac-install`。应用位于 `~/Desktop/LeapAshore.app`。在 Info.plist 核对 `CFBundleShortVersionString`、`CFBundleVersion` 和 `LeapSourceRevision`。本机构建使用临时签名，未公证。
- 首次开发参照[本地环境说明](https://github.com/MortyYJT/LeapAshore#running-locally)准备数据库、Python 和 Node 依赖。在 LeapAshore 运行 `make dev`，Web 端口为 3000，API 端口为 8000。测试数据和密钥均留在本机。
- [产品 CI](https://github.com/MortyYJT/LeapAshore/actions/workflows/ci.yml) 覆盖 Web、后端、顾问离线评测、部署脚本和 Mac 构建。主线通过后，[部署流水线](https://github.com/MortyYJT/LeapAshore/actions/workflows/deploy.yml)按差异更新 Web 或 API。桌面安装独立执行。发布结果需核对服务器的服务版本和线上页面。
- [插件 CI](https://github.com/MortyYJT/computer-use-pro/actions/workflows/ci.yml) 独立运行 Node 测试、管道授权与暂停恢复测试、浏览器控制器实验及原始记录核对。它不会向产品发布代码。

## 能力边界

历史演示把输入分为三类，向 MiniSkydive 发出固定目标。程序提供四份虚构申请，限制单步操作，使用隔离网页和脚本填写。悬浮窗、确认、暂停和回执只在演示内验证，无法证明通用桌面任务可用。原生演示源代码可在迁移前的 Git 历史中追溯，当前不打包、不安装。

通用委托、实时观察、跨应用操作、语音干预、用户实际接管与任务恢复均未验收。后续涉及产品体验、授权和上线范围的决定由用户确认。禁止以业务关键词、预编排样例或测试通过率代替真实任务验收。

## 如何复查

- 独立插件执行 README 中的离线测试。历史材料按当时版本解读。旧的 `npm run verify:results` 仍检查 12 月 28 日完整评测，源码变更会使摘要不一致。
- `npm run verify:controller` 只复核 12 月 30 日控制器记录。620 次中 340 次到达预设终点、280 次按要求停止。没有通用桌面成功率结论。
- 可选的 `test:mini` 和 `test:mac-protocol` 使用隔离的 API 和模拟页面。旧版 `test:leap` 使用另一条严格 Vision OCR 路径，在本机观察到空格丢失后拒绝核验。不得通过改写用户原值或字段特判绕过。
- 客户端在 LeapAshore 仓库运行 `make mac-test`。浏览器完整走查需要有对应快照正文的隔离库，先导入院校，再用 `python -m app.collect.chunks ingest` 建索引。不得在生产数据库运行测试。

## 维护约定

每个仓库日常只保留一个主工作区。源码按功能及时提交并推送。两仓的功能分支合并后自动删除，产品仓库只有主线通过检查才会自动上线。只让通过检查并获准合入主线的产品变更触发上线。保留仍有独立成果的分支。不要新建长期副本、临时安装入口或补丁备份。机密、本机用户文件和实验模型都不推送。

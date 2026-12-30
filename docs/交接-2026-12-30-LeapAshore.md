# LeapAshore 与 CUP 工程交接

## 先认准仓库

- [LeapAshore](https://github.com/MortyYJT/LeapAshore) 维护 Web、API、SwiftUI 客户端、共享规则和部署。Web 与 Mac 默认打开顾问，总览保留。Mac 只使用同一仓库内的规则与资源。桌面只安装一个正式 App。安装入口见[客户端指南](https://github.com/MortyYJT/LeapAshore/blob/main/docs/mac.md)。
- 本仓库只维护插件及独立测试。两端均不提供正式的电脑操控功能。新任务前先看各仓库的 git status 和远端主线。只在需要时启动本地服务，保留真实数据，隔离测试结束即清理。
- 任务二的功能在 [LeapAshore PR 139](https://github.com/MortyYJT/LeapAshore/pull/139) 中。材料复查和采集保持各自的开发分支，与任务二分开。是否上线以部署记录为准。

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

## 验证

- 独立插件执行 README 中的离线测试。历史材料按当时版本解读。旧的 `npm run verify:results` 仍检查 12 月 28 日完整评测，源码变更会使摘要不一致。
- `npm run verify:controller` 只复核 12 月 30 日控制器记录。620 次中 340 次到达预设终点、280 次按要求停止。没有通用桌面成功率结论。
- 可选的 `test:mini` 和 `test:mac-protocol` 使用隔离的 API 和模拟页面。旧版 `test:leap` 使用另一条严格 Vision OCR 路径，在本机观察到空格丢失后拒绝核验。不得通过改写用户原值或字段特判绕过。
- 客户端在 LeapAshore 仓库运行 `make mac-test`。浏览器完整走查需要有对应快照正文的隔离库，先导入院校，再用 `python -m app.collect.chunks ingest` 建索引。不得在生产数据库运行测试。

## 维护约定

源码按功能及时提交并推送。只让通过检查并获准合入主线的产品变更触发上线。保留仍有独立成果的分支。不要新建长期副本、临时安装入口或补丁备份。机密、本机用户文件和实验模型都不推送。

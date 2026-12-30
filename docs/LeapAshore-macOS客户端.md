# 鱼跃彼岸 · LeapAshore macOS 客户端

> 本页记录 0.1 版的委托演示。日常申请和选校请打开桌面上的 [Mac 0.2](LeapAshore-桌面客户端.md)。

2026-12-30 · 本机开发版 0.1.0 · [产品决定 D11](PRD.md) · [委托实现](LeapAshore-本机委托.md) · [实测记录](../bench/results/2026-12-30/macos/installed.json)

**从申请到预览**　打开 `~/Applications/LeapAshore.app`，无需登录。选「申请总览 → 湖畔大学 → 预演网申」，核对申请和范围，再点「确认并填写」。完成后可放大查看两张页面记录，也能在「申请顾问」看到回报。全程使用虚构资料和隔离浏览器。

[查看申请总览](images/leapashore-mac/overview.png) · [核对本次权限](images/leapashore-mac/approval.png) · [核验结果](images/leapashore-mac/verified.png) · [回到顾问对话](images/leapashore-mac/advisor-result.png)

## 另两种演示

- **从顾问发起**　在「申请顾问」选择湖畔大学，点预填例句并发送。模型只能建议下一步。点「核对湖畔大学的委托」后，仍需在独立确认页明确同意。只查材料的示例会留在对话里。
- **打断和重新委托**　在确认页取消，或在模型加载时点击「停止任务」。也可以按 ⇧⌘. 停止电脑任务。中止后不显示成功，不做自动重试。再次委托会生成新的任务编号并重新确认。切换侧栏继续显示任务进度。

## 实现范围

[SwiftUI 客户端源码](../macos/LeapAshore/Sources/LeapAshore)在 CUP 工作区维护。Web 平台没有电脑操控入口。原版 MiniSkydive 的桌面外壳无需启动，CUP 复用它的 Python 运行时，未修改上游架构。

| 位置 | 能做什么 | 当前边界 |
|---|---|---|
| 本机体验空间 | 申请总览、截止时间线、申请编辑、材料勾选、项目检索、档案查看、顾问和电脑操控 | 仅内置虚构申请可委托。项目库来自 250 所学校的 8,932 条本机快照，同名项目可按来源区分。申请前需复核官方资料 |
| 在线账号 | 已实现验证码登录、资料与申请读写、在线项目检索、顾问流式回复和确认接口 | 用户主动登录后才访问线上接口。正式账号与顾问的实际服务未验收。账号数据不能发起本机电脑任务。未覆盖 Web 全部功能 |
| CUP 本机执行 | 用户确认、进度、停止、页面记录、回报本次任务 | 目前只在隔离的模拟网申中工作。没有控制真实桌面、浏览器会话、键鼠或麦克风，也没有提交学校申请 |

### 一次委托经过哪些组件

1. [SwiftUI 确认控制器](../macos/LeapAshore/Sources/LeapAshore/Preview.swift)只把样例编号、清单勾选编号和样例版本摘要交给子进程。自填申请、备注、账号和对话原文不进入执行器。
2. [本机桥接](../bench/mac_session.py)在一次性 PostgreSQL 上通过 TestClient 运行现有 LeapAshore FastAPI 代码和 LangGraph 确认流程。它按内置样例构建独立记录，返回目标和单次任务编号。确认窗口为 90 秒。确认前复查客户端所选版本，确认后由宿主再查任务和数据。
3. [CUP 执行适配](../plugins/leapashore_cup/mini.py)启动 [MiniSkydive 0.2.1](https://github.com/MiG-NJU/MiniSkydive/tree/f64c0325d63e551028caa061f39ce9ee43fbe7ef) 的 SkyDiveRuntime。它通过[本地适配器](../scripts/mini_preview.py)使用千问 Qwen3.5-0.8B 4 位量化模型。首次判断使用截图和两个可见按钮的文字，模型选候选，适配器计算位置。CUP 按已知字段填两页，模型读取新画面判断是否到达核对页。DOM 逐项回读、目标校验、画面稳定性和提交计数共同决定是否接受结果。
4. 宿主检查任务记录与申请状态，客户端只接受任务编号、目标和核验结果匹配的回执。显示两张模拟页面图和用量摘要。本机演练任务结束即清理数据库，回执随本次客户端会话保留。

## 验证结果

| 测试 | 本次结果 | 证据与限制 |
|---|---|---|
| 已安装的原生窗口 | 25 项通过 | [安装版记录](../bench/results/2026-12-30/macos/installed.json)和[通过 macOS 启动服务复测](../bench/results/2026-12-30/macos/launchservices.json)均通过同一组检查。进程内向独立测试窗口发送按钮事件。含只读、取消、运行中停止、重新确认、回报和明暗布局。截图由该窗口自身渲染 |
| Swift 单元及接口测试 | 11 项通过 | [构建记录](../bench/results/2026-12-30/macos/build.json)。模拟在线响应，检查账号隔离、过期编辑、冲突和无效回执 |
| 本机委托协议 | 12 个用例通过 | [逐例记录](../bench/results/2026-12-30/macos/protocol.json)。4 份虚构申请均先补齐清单，再各核对 12 项，提交尝试均为 0。其余 8 例覆盖异常输入、资料变化、缺项、取消、错误编号和连接关闭 |
| 原有集成与单元测试 | MiniSkydive 32 项，Node 46 项通过 | [宿主记录](../bench/results/2026-12-30/macos/mini.json)和[构建记录](../bench/results/2026-12-30/macos/build.json)。两种目标位置均在受控布局中验证 |
| 自然语言意图诊断 | 37/72 符合预期，10 次误建议预填 | [原样本](../bench/results/2026-12-30/macos/intent.json)为 19/36，[换说法样本](../bench/results/2026-12-30/macos/intent-transfer.json)为 18/36。包含 4 次格式无效，按错误计。诊断不启动执行器 |

**最需要注意的失败**　例如「不要动我的申请表」也会被小模型误判为建议预填。体验顾问目前只判断三类意图，确认界面和操作范围独立于该判断。确定演示时推荐使用总览按钮。测试是开发样本，不能推算真实网申成功率。早期独立 Vision 文字核验的混排空格误停仍单独保留。

**用量口径**　安装版的一次成功记录中，执行器内部耗时 2.829 秒，两次图文调用合计 1,363 token。未计入顾问意图判断、后端启动、人工确认或失败尝试。该数据不能代表端到端耗时或 D23 的每成功任务成本。

## 本机维护与复现

当前为本机签名的开发安装包。需要 macOS 14 或更新版本，使用已有的 Apple Silicon 环境、Xcode 工具链、Node、Docker 和[已准备的本机委托环境](LeapAshore-本机委托.md)。本机体验数据在 `~/Library/Application Support/LeapAshore/Practice/practice.json`。在左下角菜单选择恢复示例会清除自建体验记录。

打包时记录 CUP 和 LeapAshore API 的本机目录，项目库快照随包安装。本机模型推理使用 `.local/mlx-env`，执行器使用 `.local/mini` 下的 Python 环境，权重在 `.local/models`。演练需要 Docker 正在运行，并已具备 `pgvector/pgvector:pg16` 镜像。移动项目目录或删除这些运行环境会影响委托。该版本尚不能把 App 单独复制到另一台 Mac 使用。

在 CUP 根目录可执行以下命令。测试目录在 `.local/native`，每次窗口测试都有独立数据目录。安装命令只在需要更新时运行，更新前先正常退出已启动的客户端。

```sh
npm run build:mac
npm run install:mac
npm run test:mac
npm run test:mac-protocol
npm run test:mini
npm test
npm run bench:intent
npm run bench:intent -- --transfer
```

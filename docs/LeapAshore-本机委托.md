# LeapAshore 委托本机 CUP

2026-12-30 · [项目总控](项目总控.md) · [产品决定 D11](PRD.md) · [本次检查记录](../bench/results/2026-12-30/mini-local.json)

**已跑通的最小任务**　LeapAshore 从一条虚构申请生成确认单。用户同意后，CUP 在独立 Chromium 中选择对应院校，填完两页表，核对 12 项，停在预览。LeapAshore 从发起委托的同一个任务里读回结果。全程不经过 Hermes。

**原生客户端**　用户已选择在 Mac 客户端内完成委托，Web 不提供电脑操控。可直接使用[客户端演示与验证说明](LeapAshore-macOS客户端.md)。以下保留命令行基线。

## 在这台 Mac 上重跑

在 CUP 仓库根目录运行以下命令。需要本机 Docker 正在运行。

```sh
npm run demo:mini
```

终端会列出院校、专业、字段数和权限。输入 `y` 运行虚构演示，其他输入取消。完成后会打印任务编号和截图目录。本次运行的临时数据库随程序退出删除。重新运行会生成新任务。

- 看过程可打开终端打印的 `before.jpg` 和 `after.jpg`。两张图只来自隔离页面。安装的桌面 App 不需要启动。
- 运行 `npm run test:mini` 会自动执行这条链路的 32 项检查，包括调换候选位置和拒绝错误操作。它只使用虚构资料。
- 这是本机受控验收。正式顾问聊天入口、真实账号登录、云端下发、实时进度推送、语音、macOS 键鼠和实际院校网站均未接入。

## 哪一步由谁完成

| 环节 | 实际执行 | 边界 |
|---|---|---|
| 发起 | 在[演示入口](../bench/leapashore.py)中给真实 LeapAshore FastAPI 应用临时挂载 [CUP 路由和 LangGraph 子图](../plugins/leapashore_cup/__init__.py)。通过 TestClient 进程内调用，读取申请和个人档案 | 测试身份，临时 PostgreSQL。没有让顾问主模型自动选工具，未改动 LeapAshore 源码 |
| 确认 | 子图暂停，展示范围。确认后校验所属用户、申请版本与资料摘要，同一票据只能消费一次 | 只批准本次模拟预览。资料变动需要重新发起。拒绝时不启动执行器 |
| 委托 | [本机适配器](../plugins/leapashore_cup/mini.py)通过子进程标准输入传递 12 项值，宿主关闭数据库连接前可回读检查点 | 不传登录凭据、数据库地址、任意命令或业务备注。当前是同机父子进程，尚无远程鉴权 |
| 选择 | [MiniSkydive 运行时](https://github.com/MiG-NJU/MiniSkydive/blob/f64c0325d63e551028caa061f39ce9ee43fbe7ef/src/skydive_agent/agent/runtime.py)触发第一次图文推理。模型看截图和两个可见标签，输出候选项。CUP 根据实时边界计算坐标并核对原按钮身份 | 模型只能提议一个候选。点击由受限的 [Chromium 执行器](../scripts/mini_preview.py)发出。选错、同名替换、意外请求均阻断 |
| 填写 | 点击成立后调用既有 [FormSession](../src/form/session.js) 和[受控表单](../examples/study/preview.js)，按已知字段映射逐项填写、回读 | 12 项由确定性代码完成。模型没有独立探索未知网申站点 |
| 核验与回传 | 同一个本机模型再看操作后的画面，判断是否到达核对页。CUP 复查标签与值逐项对应、提交尝试为零、核验前后浏览器原始画面未变。宿主校验回执并从原任务读回 | MiniSkydive 会给送入模型的截图加点击标记，比较稳定性时使用两次原始截图。模型没有逐字 OCR。只有应答、状态未知或回执格式不符时，宿主不报完成，也不自动重发 |

## 验证记录

- 两次端到端联调使用相同的虚构申请，目标先在 A 位再在 B 位。两次都选中正确申请，每次一个受控入口点击、两次本机模型调用，核对 12 项，提交尝试均为 0。另在终端分别走过确认与取消。
- 32 项由 23 项宿主和运行时检查与 [9 项浏览器检查](../bench/mini_guards.py)组成。覆盖越权确认、过期申请、重复确认、重启恢复、同名控件替换、字段对调和画面变化等。另有 CUP 的 46 项 Node 测试和上游选取的 13 项 Python 测试通过。这些数量不代表完成了同样多的独立申请。
- 调试中，最初的提示让小模型复述输入，输出格式无效，未点击。后来改用枚举和短答案提示。两个布局均属开发样本，不据此估算泛化成功率、实际桌面延迟或 D23 的节省率。日志里的耗时仅覆盖本机执行器的一段，未包含用户确认和完整宿主处理时间。
- **旧路径仍有误停。** 独立运行 `npm run test:leap` 时，macOS Vision 将虚构资料中的“2028 年秋季”读成“2028年秋季”，严格核验返回 `visual-unconfirmed`。保留原有校验，未为日期加特例。新路径依靠 DOM 逐项核对、模型识别页面和画面稳定性，不能据此声称旧版逐字 OCR 已通过。

## 安装与复现条件

- 已安装原版 [MiniSkydive 0.2.1](https://github.com/MiG-NJU/MiniSkydive/tree/f64c0325d63e551028caa061f39ce9ee43fbe7ef) 到 `~/Applications/MiniSkydive.app`，本地签名验证通过。Swift 桌面外壳未启动，未配置它的外部模型服务，也未授予录屏、麦克风或辅助功能权限。
- Python 3.12 环境和上游源码位于 `.local/mini/MiniSkydive-f64c0325d63e551028caa061f39ce9ee43fbe7ef/`。App 的 `~/Library/Application Support/Skydive-Agent/brain.json` 指向该目录和其中的 `.venv/bin/python`。移动仓库或清理该目录会影响 App。上游包、Playwright 1.61.0 和 mlx-vlm 0.8.6 安装在该虚拟环境内。CUP 的适配代码在仓库内单独维护。
- 本机使用 Apple Silicon、Node.js 22 或更新版本、CUP 的 npm 依赖、Playwright Chromium Headless Shell、[本地 Qwen3.5-0.8B-4bit 权重](../bench/model.json)和已准备好的 `../leapashore/api/.venv`。可用 `LEAPASHORE_API` 指定其他已准备好的 API 工作区。Docker 使用已存在的 `pgvector/pgvector:pg16` 镜像，只把临时数据库映射到回环地址。
- 在新环境只复现运行时，可从上面的固定版本解压至相同相对位置，在源码目录用 `uv venv --python 3.12 .venv` 和 `uv pip install --python .venv/bin/python '.[dev]' playwright==1.61.0 mlx-vlm==0.8.6` 安装。若缺少浏览器，执行 `.venv/bin/python -m playwright install --only-shell chromium`。模型在 CUP 根目录用 `uv run --no-project --python 3.12 scripts/get-model.py` 按清单校验和准备。演示本身只使用离线推理。

## 历史备选方案 · Web 发起远程委托

下列方案留存供对照，已退出当前范围。D11 采用原生客户端在本机发起委托。

**先将设备登录与任务授权分开。** 在本机模式下保留子进程通信。后端移到云端时，沿用同一份委托内容，由 Mac 主动向服务端建立连接。服务端保存待办和事件，不开放从公网直接操纵 Mac 的入口。

1. **绑定设备。** 用户在 Mac 上通过系统浏览器登录 LeapAshore，核对账号和设备名称，允许随时解绑。原生登录可按 [RFC 8252](https://www.rfc-editor.org/rfc/rfc8252.html) 使用授权码与 PKCE。凭证保存在系统钥匙串，服务端可撤销。设备登录仅允许查询属于该设备的任务。
2. **授权单次操作。** 网页选定一条申请和设备，生成短时委托，绑定用户、设备、原会话、任务编号、资料版本、允许的目标与字段、到期时间和停止条件。Mac 展示范围，用户确认后再取必要资料。设备、身份、版本或权限任一不符即拒绝。任务说明和网页内容都不能扩权。遵循 [RFC 9700 的权限限制建议](https://www.rfc-editor.org/rfc/rfc9700.html#section-2.3)。
3. **领取与回报。** 初版用出站 HTTPS 长轮询领任务，服务端原子认领，避免两个执行器同时抢到同一份申请。按任务编号和递增序号回报等待确认、执行中、待接管、已核验或结果未知等事件。网页显示进度，原会话只收摘要。默认不上传桌面截图、登录 Cookie 或原始输入。需要更低推送延迟时再考虑 WSS，仍按消息校验任务权限，可参考 [OWASP WebSocket 指南](https://cheatsheetseries.owasp.org/cheatsheets/WebSocket_Security_Cheat_Sheet.html)。
4. **中断和恢复。** 用户接管时由 Mac 直接停手。断线、授权过期或撤销后停止新增输入。恢复时先同步任务和未决动作，重新核验已发动作是否生效，未知就保留暂停。事件允许重传去重，桌面动作不能因为超时而自动重做。

当前原生体验版在 Mac 上逐单确认，每次重新委托都需重新授权。

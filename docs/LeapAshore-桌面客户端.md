# 鱼跃彼岸 · Mac 桌面版

2026-12-30 · 0.3.0 · Apple Silicon · macOS 14 及以上

打开桌面的 `LeapAshore.app`。首次启动可以直接浏览学校、项目、路线图和材料示例，左下角登录后会切换到自己的申请。客户端和浏览器分别登录，使用同一邮箱即可访问同一份服务端资料。客户端会把登录后的申请编辑、文件和顾问请求发给 [LeapAshore](https://leapashore.mortyyjt.site)。

桌面上已安装的 0.3.0 不包含 MiniSkydive、模型权重、练习任务或桌面控制入口。12 月 30 日晚的[独立本地预览](LeapAshore-MiniSkydive.md)使用同一客户端的新源码，左下角可唤起隔离演示。原有 `~/Applications/LeapAshore.app` 继续保留作 [0.1 委托实验](LeapAshore-macOS客户端.md)。两者的应用标识和数据相互独立。

## 已有账号怎么用

1. **登录。** 旧账号继续使用原邮箱。在左下角点「登录」，未设密码时选「验证码登录」。新用户从「注册账号」进入，验证邮箱，设置并确认密码。
2. **导入旧头像和昵称。** 在原来保存资料的浏览器刷新网页，核对登录邮箱，在用户菜单点「同步本机资料」，确认后点「同步到账号」。也能从「设置 → 个人资料」进入。原来仅存于某台 Mac 的资料也能在那台 Mac 上同步。请先在想保留资料的那一端操作。没有旧资料时直接编辑并保存即可。
3. **后续修改。** 在「设置 → 个人资料」保存或移除资料，另一端切回窗口或刷新即可看到。多人同时编辑同一个账号时，若提示资料已经变化，点「重新载入」后核对再改。外观、模型密钥和登录状态仍分设备保存。
4. **补设或找回密码。** 登录后进入「设置 → 账号 → 设置密码」，也可以从登录窗口点「忘记密码」。通过邮箱验证设置 15–128 个字符的新密码后，所有设备需要重新登录。密码长度参考 [NIST SP 800-63B](https://pages.nist.gov/800-63-4/sp800-63b.html#passwordver)。

升级在原账号记录上新增可选密码哈希、昵称、头像缩略图和资料版本。原有账号 ID、个人背景、申请归属和角色沿用原值。之前保存于浏览器或 Mac 的头像昵称没有自动上传。密码采用 [Argon2id](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html)，登录、注册和重置分别使用对应的验证码。

## 和 Web 端对照

本版账号流程和打包资源对应 LeapAshore [PR #137](https://github.com/MortyYJT/LeapAshore/pull/137)，基线为 `e4f38e6`。15 个页面入口对应 [SwiftUI 路由](../macos/LeapAshore/Sources/LeapAshoreDesktop/Pages.swift)。界面由 SwiftUI 和 AppKit 绘制，去掉了常驻使用说明，保留操作、数据、状态和有实际后果的提示。JavaScriptCore 在本机加载随包构建的[计算规则](../macos/LeapAshore/Desktop/Rules.ts)，复用 Web 端的时间、材料关系、分档、组合、顾问消息与冲突处理逻辑。客户端通过 URLSession 访问同站 API，展示引用时才按用户选择打开外链。

| Web 页面 | 桌面版入口与行为 |
| --- | --- |
| 总览 | 最近截止日、时间轴、材料状态、下一步、当前准备事项。点侧栏项目能在图上聚焦 |
| 申请路线图 | 选择入学时间、六段准备路线、步骤完成状态、依据、关联文件和各项目截止日 |
| 我的申请 | 添加、状态筛选、编辑、日期出处与自查、材料、删除。新建重试保留同一编号，编辑基于版本核对 |
| 材料 | 共用与差异要求、引文和来源、分项目勾选、自定义清单、材料库、版本与送审 |
| 学校库、学校详情、项目详情 | 学校与项目搜索、地区和 QS 筛选、翻页、录取要求与出处、背景对照、加入申请、撤销和定位 |
| 我的、分档结果、选校组合 | 背景和本科院校匹配、项目分档、手动定档、首选、状态、放弃或确认草稿。未确认草稿在本次运行中跨页面保留 |
| AI 顾问 | 侧栏和独立页面共用一段对话，支持流式回复、步骤、引文、待确认改动、停止、重试和新对话 |
| 隐私政策、退订提醒 | 查看隐私说明和数据来源。邮件退订链接可在设置的截止提醒页粘贴并确认 |
| 管理、来源核验 | 仅管理员可见，含运行情况、知识缺口、证据高亮、确认核验与撤销 |

设置包含头像、显示名、浅色和深色外观、跟随系统、邮件提醒、个人模型密钥、退出和账号删除。个人密钥可选，保存在这台 Mac 的钥匙串。顾问历史按账号核对，退出登录会清除本机对话。首次启动默认按窗口宽度决定是否展开顾问，之后记住上次选择。

**动画**　选中项沿导航移动，页面淡入，截止日期线从「今天」展开，材料分支依序出现。切换顾问、弹窗和提示有过渡。数据在 100 毫秒内返回时跳过加载条。系统开启「减弱动态效果」时减少动效。

| 快捷键 | 操作 |
| --- | --- |
| ⌘K、⌘J | 全局搜索、切换顾问 |
| ⌘1 至 ⌘6 | 总览、路线图、我的申请、材料、学校库、AI 顾问 |
| ⌘7 至 ⌘9 | 申请背景、分档结果、选校组合 |
| ⌘N、⌘R、⌘, | 新建申请、刷新、设置 |
| ⌘[、⌘] | 后退、前进 |

## 安装版画面

[密码登录](images/leapashore-desktop/login.png) · [验证码登录](images/leapashore-desktop/login-code.png) · [注册](images/leapashore-desktop/register.png) · [小窗口注册](images/leapashore-desktop/register-narrow.png) · [找回密码](images/leapashore-desktop/forgot.png) · [设置密码](images/leapashore-desktop/set-password.png) · [个人资料](images/leapashore-desktop/nickname.png)

[时间轴展开中](images/leapashore-desktop/overview-moving.png) · [总览](images/leapashore-desktop/overview.png) · [路线图](images/leapashore-desktop/roadmap.png) · [材料图](images/leapashore-desktop/materials.png) · [学校筛选](images/leapashore-desktop/filtered.png) · [顾问侧栏](images/leapashore-desktop/dock.png) · [深色模式](images/leapashore-desktop/home-dark.png)

[申请编辑](images/leapashore-desktop/record-edit.png)和[顾问确认卡](images/leapashore-desktop/advisor-confirm.png)使用临时测试账号的数据和本地回放的消息，均由应用自己的测试窗口绘制。

## 验证范围

2026-12-30 在 macOS 26.7.3 上验证。调试版、发布版和桌面安装版分别运行同一组 54 项窗口检查，全部通过。8 项桌面版测试和 11 项原有 Swift 测试全部通过。匿名线上读取返回 287 所学校，检索「Data Science」返回 262 个匹配项目。

- 隔离环境中，给含旧账号、会话、背景和申请的数据库执行升级、回退和再次升级，每一步都核对了归属。项目的 `make verify` 使用独立服务端口，后端 1,488 项、Web 566 项、部署脚本 62 项、浏览器 401 项通过。
- 浏览器全流程按项目约定使用开发服务器。此前将同一脚本额外用于生产构建时通过 394/401 项。预加载会使 7 项依赖中间占位的时序检查无法观察到占位，脚本第 247 行说明了这一限制。在最终生产构建上另行核对了桌面和手机共 9 次导航的最终地址、标题、选中项与布局，全部通过。
- 在隔离后端连接 Web 生产构建和 Swift 客户端，验证主动导入旧资料、两端更新、过期修改冲突和移除资料。另用两个浏览器窗口验证注册密码确认、照片上传、手机找回密码、原窗口登出和同一账号重新登录。

- [安装版检查记录](../bench/results/2026-12-30/desktop/verification.json)记录签名、安装路径、打包文件摘要、窗口检查、公开接口和测试范围。测试窗口只向自己的控件派发事件，不采集真实桌面。
- [客户端集成测试](../macos/LeapAshore/Tests/DesktopTests/)使用一次性 PostgreSQL、LeapAshore 本地 FastAPI 和临时邮箱日志。覆盖登录、读写、幂等、版本冲突、只撤销本次新建的申请、材料勾选、组合、路线图、文件、管理员核验和退出。测试结束清理数据库和邮箱日志。
- 顾问的消息分片、确认、拒绝、中断、停止、限流和历史隔离用本地 SSE 回放验证。线上只做匿名读取，未用真实账号、实际邮件、付费推理或生产管理员操作验收。材料复查入口来自本地 Web 分支，能否在线完成取决于服务端是否已部署这一接口。
- 断网时只提供随包学校目录和少量公开项目示例。账号同步、完整项目检索和顾问服务需要联网。此版本在本机签名，未做 Apple 公证或外部分发。

## 上线核对

[PR #137](https://github.com/MortyYJT/LeapAshore/pull/137) 经[分支检查](https://github.com/MortyYJT/LeapAshore/actions/runs/52657298840)、[主分支检查](https://github.com/MortyYJT/LeapAshore/actions/runs/52657856438)和[发布流程](https://github.com/MortyYJT/LeapAshore/actions/runs/52658679717)后上线。主分支版本为 `67d0080`。生产脚本在切换 API 和 Web 前完成 PostgreSQL 备份，校验压缩文件以及转储结束标记。服务切换后健康检查通过。没有对生产数据库做恢复演练。

线上仅使用匿名请求。确认登录服务为第 2 版，浏览器在 1280 和 390 像素宽度下都能从登录窗口切换密码、验证码、注册和找回密码。没有发送邮件或读取实际用户资料。远端 CI 的后端套件通过 1,486 项，另外两项依赖本地公开网页快照和已采集的截止日，已在备齐这些数据的隔离环境中补齐验证。

## 复现

直接运行桌面上的应用无需开发环境。重建时需要本机 Swift 工具链、Node、已安装的 esbuild、Python 3 和包含 PR #137 的 LeapAshore 源码。集成测试另需 API 的 Python 虚拟环境和 Docker 本机的 `pgvector/pgvector:pg16` 镜像。本次使用独立工作区，保留了原仓库里尚未提交的改动。使用其他工作区时替换下面两行中的目录。

```sh
export LEAPASHORE_WEB="$PWD/../leapashore-accounts/web"
export LEAPASHORE_API="$PWD/../leapashore-accounts/api"
npm run build:desktop
LEAP_READ_PUBLIC=1 npm run test:desktop
npm run install:desktop
```

省略 `LEAP_READ_PUBLIC=1` 即跳过在线只读检查。安装命令先构建、签名并跑窗口检查，保留不同标识的同名项目。将来更新相同标识的桌面版前需先退出该应用。老版委托演练的命令仍使用 `:mac` 后缀。

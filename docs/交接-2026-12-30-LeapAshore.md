# LeapAshore 与 CUP 工程交接

## 2026-12-30 的仓库分工

- **LeapAshore** 维护 Web、SwiftUI 客户端、API、共享规则和部署。顾问首页与总览已随 [#139](https://github.com/MortyYJT/LeapAshore/pull/139) 合入。正式产品没有桌面委托入口。产品发布证据见[产品交接](https://github.com/MortyYJT/LeapAshore/blob/main/note/handoff.md)，安装和窗口检查见[客户端指南](https://github.com/MortyYJT/LeapAshore/blob/main/docs/mac.md)。
- **CUP** 维护控制器、适配器、可选运行时和合成评测。[插件拆分](https://github.com/MortyYJT/computer-use-pro/pull/1)与[协议检查](https://github.com/MortyYJT/computer-use-pro/pull/2)已合入。[当次 CI](https://github.com/MortyYJT/computer-use-pro/actions/runs/52762674100)只验证离线范围。插件不会向产品发布代码或安装演示客户端。
- **未合入的材料工作** 留在产品仓库的[复查标签](https://github.com/MortyYJT/LeapAshore/tree/archive/a1-material-review-5f793c7)和[采集标签](https://github.com/MortyYJT/LeapAshore/tree/archive/materials-wave-1-561d49f)。恢复时逐文件对照产品主线。

## 如何复查

1. 在 CUP 根目录按 [README](../README.md#run-the-offline-tests)生成新的离线结果。复核存档时用[对应命令](../README.md#recheck-saved-results)，区分当次 CI、历史控制器记录和旧版综合实验。
2. [适配器实验](LeapAshore-本机委托.md)只在隔离环境使用虚构申请。模型从两个目标中选择，固定脚本填写。旧版 Vision 对空格仍有误停。真实语音、接管、跨应用操作、完整宿主会话和恢复均未验收。
3. 客户端的测试、部署和账号核验按[产品仓库说明](https://github.com/MortyYJT/LeapAshore#running-locally)独立处理。历史版本、当次服务核查和旧演示的数字见[原交接记录](https://github.com/MortyYJT/computer-use-pro/blob/3561d5b5efbf918cead73118980320b53dedbe1c/docs/交接-2026-12-30-LeapAshore.md)，不代表后续版本状态。

## 后续决策

[PRD D11](PRD.md) 选择原生 Mac 作为首个宿主方向。正式客户端接入尚未开始，下一步需单独确认授权和验收范围。[V18](验证计划.md#独立插件的补充验收)保留同场景的多宿主对照。全部模块设计完成后再按 PRD 第 5.1 节做整体评审。

每仓只保留一个日常工作区。避免长期副本、临时安装入口和补丁备份。机密、本机用户数据及模型权重不提交。

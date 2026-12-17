# AGENTS.md

## 项目目标

- 本项目是安卓优先、保留 iOS 支持的 Flutter 竖屏拍照 App。默认打开后摄，拍照、切镜头、保存和重拍是主要流程。取景器每次只给一条中文指令，智能引导出错时仍然可手动拍照。
- 应用离线可用。模型、姿势素材和滤镜随应用部署，不加入运行时 CDN、公网依赖或默认的照片上传。采集权限按平台最小化，只有用户选择保存时才写入系统相册。
- Windows 的 Flutter SDK、Android SDK、Gradle、Pub 和临时文件统一使用 D 盘。通过 `scripts/flutter-d.ps1` 构建，避免 Windows Android 工具的中文路径问题。用户的系统环境配置由其本人管理。

## Flutter 工程规范

- 遵循 [Effective Dart](https://dart.dev/effective-dart)、[Flutter 架构建议](https://docs.flutter.dev/app-architecture/recommendations)、[性能实践](https://docs.flutter.dev/perf/best-practices)、[测试指南](https://docs.flutter.dev/testing/overview) 和 [`camera` 使用说明](https://pub.dev/packages/camera)。框架专属规则以 Flutter / Dart 官方资料为准。
- `lib/` 存放界面和业务代码。小模块保持文件职责清晰，界面负责展示和用户操作，取景帧格式转换、推理与构图规则分别负责自身的逻辑。平台通道和系统相册集成留在 `android/`、`ios/`。测试置于 `test/`，需要设备的端到端验证使用 `integration_test/` 或记录真机步骤。
- Dart 文件采用 `lowercase_with_underscores` 命名，遵循现有 `analysis_options.yaml` 和 Dart formatter。复用组件、逻辑和依赖，只有在重复或复杂度已经出现时才增加抽象。引用第三方方案前核对维护状态、许可证、兼容版本以及离线运行约束，并在变更文档记出处。
- 相机控制器跟随应用生命周期释放和恢复。前后摄切换、拍照、保存与倍率变更应有明确的并发处理。推理限制在单帧执行，避免逐帧重建整页。相机错误和模型错误保留可操作的恢复路径。
- 相机相关改动的验证范围包括前后摄、权限拒绝及重试、前摄镜像方向、后台恢复、连续拍照、重拍、保存和手动变焦接管。纯构图逻辑优先用单元测试，页面交互用 widget 测试，硬件行为在安卓真机验收。
- 复杂业务逻辑、状态转换、边界条件和非直观实现需要简洁中文注释。需求、验收标准或业务规则存在实质歧义时，先澄清，已明确且可逆的实现细节按仓库证据处理。
- 按用户授权的任务范围执行构建、测试、lint、格式化、性能检查和运行。单独补规范时做结构检查，独立的功能任务按其验收范围验证。不要为规范对齐安装额外 lint 工具或 Git 钩子。

## 记录与 Git

- 每次修改或新增功能在 `docs/changes/YYYY-MM-DD-<topic>.md` 记录目标、变更文件、实现、验证及未执行项。保留用户已有需求、过程图、历史原型及其他工作改动。
- Git 提交信息使用中文，格式为“模块：具体变更”，一个独立模块对应一次提交。只有用户明确要求时才执行 Git 提交或推送。

<!-- CODEGRAPH_START -->
## CodeGraph

仓库根目录存在 `.codegraph/` 时，定位和理解代码前先用 CodeGraph。优先调用 `codegraph_explore` 和 `codegraph_node`，工具不在场时使用 `codegraph explore "<问题或符号>"` 或 `codegraph node <符号或文件>`。

根目录缺少 `.codegraph/` 时跳过 CodeGraph。索引由用户决定，只有用户明确要求初始化时才执行 `codegraph init .`。
<!-- CODEGRAPH_END -->

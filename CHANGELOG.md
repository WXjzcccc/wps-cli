# Changelog

本项目遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 与 [Semantic Versioning](https://semver.org/lang/zh-CN/)。

## [0.2.0] - Unreleased

### Changed — Zig 重写

- 使用 Zig 0.17.1 重写整个项目，通过 Windows COM（ole32 / oleaut32）直接驱动 WPS Office，不再依赖 Python 运行时。
- 构建系统改为 `zig build` / `zig build test`，产物为单个可执行文件 `zig-out/bin/wps.exe`。
- 保留 Writer / Calc / Impress / PDF / Export 共 36 条 CLI 命令，以及 `version`、`doctor` 命令。
- 保留安全加固：禁用宏自动执行、公式注入防护、路径边界与 UNC/符号链接限制、PDF 页码上限、错误路径脱敏。
- CLI 增加参数规范校验与统一帮助文本，`--json` 输出结构保持一致。
- CI 与发布流程切换为 Zig 构建，GitHub Release 发布 Windows 可执行文件压缩包。

### Removed

- 移除旧版运行时实现与测试。
- 移除 `pyproject.toml`、`.pre-commit-config.yaml`、旧版发布脚本及旧版 CI 配置。
- 移除文档中不再适用的功能说明与所有邮箱联系方式，反馈渠道统一为 GitHub Issues。

## [0.1.0] - 2026-05-28

### Added

- 首个版本，提供 Writer / Calc / Impress / PDF / Export 基础子命令。
- 三层解耦架构、`--json` 输出支持与 `wps doctor` 环境诊断命令。

# 贡献指南

感谢你对 wps-cli 的关注。

## 开发环境

需求：

- Windows 10/11（COM 自动化需要）
- Zig 0.17.1+
- WPS Office 2019+

获取源码并构建：

```bash
git clone https://github.com/WXjzcccc/wps-cli.git
cd wps-cli
zig build
zig build test
```

构建产物位于 `zig-out/bin/wps.exe`。

## 工作流

1. 在 [Issues](https://github.com/WXjzcccc/wps-cli/issues) 中确认或创建议题。
2. 从 `main` 分支拉新分支，命名建议 `feat/xxx`、`fix/xxx`、`docs/xxx`。
3. 写代码 + 写测试。
4. 本地跑通：

   ```bash
   zig build
   zig build test
   ```

5. 提交 PR，标题用 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/) 规范：
   - `feat: ...` 新功能
   - `fix: ...` Bug 修复
   - `refactor: ...` 重构
   - `docs: ...` 文档
   - `test: ...` 测试
   - `chore: ...` 构建/工具链

## 代码规范

- **语言版本**：使用项目 `build.zig.zon` 声明的 Zig 版本，不引入第三方运行时依赖。
- **内存管理**：优先复用 `Ctx` 中的 arena 分配器，避免不必要的长期堆分配。
- **错误处理**：通过 `Ctx.fail` 返回带错误类型、退出码、消息与建议的错误，避免静默吞掉 COM 错误。
- **路径输入**：CLI 层必须经过 `pathmod.ensureInput` / `pathmod.ensureOutput` 校验，禁止裸路径透传到 Service 层。
- **COM 调用**：所有文档打开调用必须经过统一的加固流程（禁用宏自动执行、关闭交互提示）。

## 测试

- 使用 `zig build test` 运行源码内测试。
- 新增公开行为时请配对测试；涉及真实 WPS 环境的验证请手动在本地 Windows 环境执行。
- 修改 CLI 参数或帮助文本时，请同步更新 `src/cli_spec.zig` 与相关文档。

## 安全相关贡献

如果你修复的是安全相关问题（路径穿越、注入、宏执行等），请：

1. 通过 [GitHub Issues](https://github.com/WXjzcccc/wps-cli/issues) 提交，说明影响范围与复现方式。
2. 不要在 Issue 中粘贴真实敏感路径或个人信息。
3. PR 描述中说明威胁模型与修复方式。
4. 加测试覆盖恶意输入。

## 提交检查清单

- [ ] `zig build` 通过
- [ ] `zig build test` 通过
- [ ] 新增/修改公开命令已更新文档
- [ ] CHANGELOG.md 添加 Unreleased 条目
- [ ] 没有提交 `.zig-cache/`、`zig-out/`、IDE 配置等本地文件

## 许可证

提交即表示你的贡献以 [MIT 许可证](LICENSE) 释出。

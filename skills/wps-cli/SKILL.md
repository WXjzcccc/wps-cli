---
name: wps-cli
description: "通过 WPS Office COM 自动化操作 Word/Excel/PPT/PDF 文档。36 条 CLI 命令，100% 格式保真，--json 输出适配 AI Agent。When you need to: create/edit Word documents (.docx), manipulate Excel spreadsheets (.xlsx) with formulas/charts, build PowerPoint presentations (.pptx), process PDF files, batch convert office formats, or diagnose WPS COM issues. 当用户需要操作办公文档、生成报表、处理PDF、诊断WPS环境时自动触发。"
---
# 设计参考: iOfficeAI/OfficeCLI (Apache 2.0, https://github.com/iOfficeAI/OfficeCLI)

# WPS CLI — AI Agent 办公文档操作

在终端里指挥 WPS Office 干活 — **真格式、真排版**。不模拟文件格式，直接驱动真实的 WPS 引擎。

## 工作决策树

```
用户请求操作办公文档？
├── Word (.docx/.doc/.wps)  → writer 子命令
│   ├── 查看/统计     → writer info / count
│   ├── 查找替换     → writer replace <file> <old> <new>
│   ├── 表格操作     → writer table-get / table-insert
│   ├── 图片/页面    → writer image-insert / page-setup
│   ├── 预设样式     → writer style-apply
│   └── 导出         → writer export-pdf
├── Excel (.xlsx/.xls/.csv)  → calc 子命令
│   ├── 单元格读写   → calc cell-get / cell-set / cell-range
│   ├── 公式设置     → calc cell-formula
│   ├── 图表创建     → calc chart-create
│   ├── 排序         → calc sort
│   ├── 工作表       → calc sheet-list
│   └── 导出         → calc export-csv
├── PPT (.pptx/.ppt)         → impress 子命令
│   ├── 幻灯片管理   → impress slide-list / slide-add / slide-delete
│   ├── 文本/图片    → impress text-get / text-set / image-insert
│   └── 导出         → impress export-pdf
├── PDF (.pdf)               → pdf 子命令
│   ├── 合并/拆分    → pdf merge / split / extract-pages
│   ├── 水印         → pdf watermark
│   └── 信息         → pdf info
├── 格式转换                  → export 子命令
│   ├── 单文件       → export convert <file> <format>
│   └── 批量         → export batch "*.docx" -t pdf
└── 环境诊断                  → wps doctor / version
```

## 核心概念

### 分层架构

```
CLI 层 (Zig) → Service 层 (业务逻辑) → COM 封装层 (com.zig) → WPS Office 桌面应用
```

- **CLI 层**：Zig 参数解析 + JSON 输出格式化
- **Service 层**：业务逻辑，封装文档操作
- **COM 封装层**：直接调用 Windows COM 接口与 WPS 交互

## 使用须知（AI Agent 必读）

1. **命令是同步阻塞的**：每次 COM 操作需数秒（启动 WPS + 打开文件），设计工作流时预留等待时间。
2. **文件扩展名白名单**：writer 仅接受 `.doc/.docx/.wps/.rtf/.txt/.html`；calc 仅接受 `.xls/.xlsx/.xlsm/.et/.csv`；impress 仅接受 `.ppt/.pptx/.pps/.dps`。
3. **公式安全限制**：`calc cell-formula` 禁止 SHELL/DDE/HYPERLINK/WEBSERVICE 等危险函数。
4. **路径限制**：不支持 UNC 路径和符号链接，仅本地绝对/相对路径。
5. **仅 Windows**：依赖 COM 自动化，WPS Office 2019+ 必须安装。
6. **全局选项**：所有命令支持 `--json` / `-j` 输出机器可读 JSON；`--help` 查看帮助。

## 诊断工作流

遇到问题时按此顺序排查：
1. `wps doctor` — 环境诊断（WPS 版本 / COM 注册表）
2. `wps doctor --report` — 生成脱敏报告，粘贴到 GitHub Issue
3. 确认文件路径、扩展名与 WPS 进程状态

## 参考文档

以下参考文档按需加载，避免占用上下文窗口：

- [commands.md](references/commands.md) — 36 条命令速查表
- [patterns.md](references/patterns.md) — 常见使用模式（报表生成、批量转换等）
- [json-schema.md](references/json-schema.md) — JSON 输出格式、错误 Schema、退出码语义

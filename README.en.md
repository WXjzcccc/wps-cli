# WPS CLI

[![Zig](https://img.shields.io/badge/zig-%3E%3D0.17.1-F7A41D?logo=zig&logoColor=white)](https://ziglang.org)
[![Commands](https://img.shields.io/badge/commands-36-important)]()
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Windows-0078D6?logo=windows&logoColor=white)]()
[![WPS](https://img.shields.io/badge/requires-WPS%20Office%202019%2B-C00000)]()

Drive WPS Office from the terminal — real formatting, real layout, 36 commands.

> Not "guess what you see" — **what you see is what you get**. Don't simulate the file format, just drive the actual WPS engine.

> **Disclaimer**: wps-cli is an unofficial, community-driven project. It is **not affiliated with, endorsed by, or sponsored by** Kingsoft Office Software. "WPS" and "WPS Office" are trademarks of their respective owners. This project drives a locally-installed WPS Office via its COM automation interface; it does not bundle, redistribute, or modify any WPS Office binaries.

[中文](README.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md)

---

## Why

If you've ever generated Chinese Word documents with a library that only parses and assembles XML, you've probably hit moments like these:

- The code says "**SimSun**" but the file opens as **Calibri**.
- English-only field names mangle Chinese paragraph layout — every indent feels like a roll of the dice.
- Table borders disappear after merging cells; headers and footers refuse to cooperate.
- You write a formula, but Excel won't compute it; conditional formatting is a saga.

These libraries fundamentally **parse and assemble XML file formats**. They don't know how the font will actually render in WPS, so they can't guarantee the final output.

**wps-cli takes a different path: don't simulate the file format — drive the running WPS Office desktop process via COM automation.**

When you set "Heiti, size 3, bold," it actually executes that operation inside WPS. Fonts, spacing, page numbers, table of contents, headers and footers — every pixel is identical to manual operation, because the same program is doing the work. You can even watch the document grow on screen while debugging.

---

## Three highlights

|  | | |
|---|---|---|
| **100% formatting fidelity** | Not parsing files — directly commanding the WPS engine | What you see is what you get |
| **AI Agent native** | All commands support `--json` with a unified schema | Built for LLM agents and automation pipelines |
| **One tool for four apps** | Writer / Calc / Impress / PDF, 36 commands | Office automation in one place |

---

## Build & Install

**Requirements**: Windows 10/11 · WPS Office 2019+ · Zig 0.17.1+ (build time only)

```bash
git clone https://github.com/WXjzcccc/wps-cli.git
cd wps-cli
zig build --release=fast
```

The binary is written to `zig-out/bin/wps.exe`. Add that directory to your `PATH` to invoke `wps` directly:

```bash
# Verify install
wps doctor
```

The project has no Python or other third-party runtime dependencies — only the Zig standard library and the Windows COM libraries (ole32 / oleaut32).

---

## Three-step demo

Three lines turn `budget.xlsx` into a chart + extracted data + PDF:

```bash
# Step 1: insert a bar chart
wps calc chart-create budget.xlsx --data "A1:C10" --type bar --title "2026 sales"

# Step 2: extract a value as JSON for downstream scripts or LLMs
wps calc cell-get budget.xlsx C12 --json

# Step 3: export to PDF with WPS-grade fidelity
wps export convert budget.xlsx pdf
```

---

## Commands

```
wps
├── writer          Word documents
│   ├── new / info
│   ├── replace / count
│   ├── table-insert / table-get
│   ├── image-insert
│   ├── page-setup
│   ├── style-apply
│   └── export-pdf
├── calc            Excel spreadsheets
│   ├── new / info
│   ├── sheet-list
│   ├── cell-get / cell-set / cell-range / cell-formula
│   ├── chart-create
│   ├── sort
│   └── export-csv
├── impress         PPT presentations
│   ├── new / info
│   ├── slide-list / slide-add / slide-delete
│   ├── text-set / text-get / image-insert
│   └── export-pdf
├── pdf             PDF processing
│   ├── info
│   ├── merge / extract-pages / split
│   └── watermark
├── export          Format conversion
│   ├── convert
│   └── batch
├── version         Print version info
└── doctor          Environment diagnostics
```

All commands support `--json` / `-j` for AI-friendly structured output:

```json
{ "success": true, "command": "calc.cell_get", "data": {"ref": "C12", "value": 285600} }
```

On error:

```json
{
  "success": false,
  "command": "calc.cell_set",
  "error": { "type": "ValidationError", "message": "...", "code": 50,
              "suggestion": "...", "context": {} }
}
```

---

## Exit codes

| Code | Meaning |
|----:|---------|
| 0  | Success |
| 1  | Generic error |
| 2  | Command-line usage error |
| 10 | WPS not installed / detected |
| 11 | Session management error |
| 20 | File operation failed |
| 21 | File not found |
| 30 | COM call failed |
| 40 | Unsupported format |
| 50 | Validation failed |
| 60 | Operation timed out |
| 61 | Partial batch failure |

---

## Security

By default, wps-cli applies several hardenings to avoid common Office automation abuse paths:

- **Macros disabled**: every document open call sets `AutomationSecurity = msoAutomationSecurityForceDisable`, blocking `Auto_Open` / `Document_Open` style macros.
- **Formula injection blocked**: `calc cell-formula` rejects formulas containing `SHELL`, `DDE`, `DDEAUTO`, `EXEC`, `CALL`, `REGISTER`, `HYPERLINK`. `calc cell-set` rejects values starting with `=` to prevent secondary injection.
- **Path constraints**: file arguments must not be UNC paths or symlinks. `export batch` rejects absolute glob patterns and confines matches to the current working directory.
- **Page-range bombs blocked**: `pdf extract-pages` enforces upper bounds on page numbers and range size.
- **Path redaction**: JSON error responses redact local paths so logs/agent contexts don't leak filesystem structure.

See [SECURITY.md](SECURITY.md) for the full policy.

---

## Architecture

```
CLI layer (Zig argument parsing / help_texts)
    │
    ▼
Service layer (src/services/*.zig)
    │
    ▼
COM layer (src/com.zig, direct ole32/oleaut32 calls)
    │
    ▼
WPS Office desktop
```

Single executable, zero third-party runtime dependencies. The CLI layer handles argument parsing and output formatting, the service layer implements Writer / Calc / Impress / PDF / Export operations, and the COM layer talks to the WPS process.

---

## Develop

```bash
git clone https://github.com/WXjzcccc/wps-cli.git
cd wps-cli
zig build
zig build test
```

See [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Feedback

Open a [GitHub Issue](https://github.com/WXjzcccc/wps-cli/issues) to report problems or suggest improvements.

## License

[MIT](LICENSE)

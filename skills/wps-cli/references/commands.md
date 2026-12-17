# 命令速查

> 所有命令均支持 `--json` / `-j` 标志输出 JSON 格式。
> 全局选项：`--help` 查看帮助，`--json` 输出 JSON。

## 环境诊断

```bash
wps doctor                 # 诊断环境：WPS 组件与 COM 注册
wps doctor --report        # 输出脱敏 Markdown 诊断报告
wps version                # 输出版本号
```

## Word 操作 (writer)

| 命令 | 说明 | 示例 |
|------|------|------|
| `wps writer new -o <path>` | 新建空白文档 | `wps writer new -o blank.docx` |
| `wps writer info <file>` | 文档元信息 | `wps writer info report.docx --json` |
| `wps writer count <file>` | 字数统计 | `wps writer count report.docx --json` |
| `wps writer replace <file> <old> <new>` | 查找替换 | `wps writer replace doc.docx "旧" "新"` |
| `wps writer replace <file> <old> <new> -w` | 通配符替换 | `wps writer replace doc.docx "张?" "李?" -w` |
| `wps writer replace <file> <old> <new> --case` | 区分大小写 | `wps writer replace doc.docx "WPS" "wps" --case` |
| `wps writer table-get <file> -i 1` | 读取第1个表格 | `wps writer table-get data.docx -i 1 --json` |
| `wps writer table-insert <file> -r 3 -c 4 -d '[["A","B"]]'` | 插入表格 | `wps writer table-insert doc.docx -r 3 -c 4 -d '[[...]]'` |
| `wps writer image-insert <file> -i <image>` | 插入图片 | `wps writer image-insert doc.docx -i photo.png` |
| `wps writer image-insert <file> -i <image> -w 200 -h 150` | 插入图片指定尺寸 | `wps writer image-insert doc.docx -i photo.png -w 200 -h 150` |
| `wps writer page-setup <file>` | 页面布局 | `wps writer page-setup doc.docx --width 210 --height 297` |
| `wps writer style-apply <file> <preset>` | 应用预设样式 | `wps writer style-apply doc.docx "公文正文"` |
| `wps writer style-apply <file> "" -l` | 列出样式预设 | `wps writer style-apply doc.docx "" -l` |
| `wps writer export-pdf <file> -o <output>` | 导出 PDF | `wps writer export-pdf doc.docx -o output.pdf` |

**样式预设**：公文标题、公文一级标题、公文二级标题、公文正文、报告标题、报告正文

## Excel 操作 (calc)

| 命令 | 说明 | 示例 |
|------|------|------|
| `wps calc new -o <path>` | 新建工作簿 | `wps calc new -o blank.xlsx` |
| `wps calc info <file>` | 工作簿元信息 | `wps calc info data.xlsx --json` |
| `wps calc sheet-list <file>` | 列出所有工作表 | `wps calc sheet-list data.xlsx --json` |
| `wps calc cell-get <file> <ref>` | 读取单元格值 | `wps calc cell-get data.xlsx A1 --json` |
| `wps calc cell-get <file> <ref> -s <sheet>` | 指定工作表的单元格 | `wps calc cell-get data.xlsx B3 -s Sheet2 --json` |
| `wps calc cell-set <file> <ref> <value>` | 设置单元格值 | `wps calc cell-set data.xlsx A1 "Hello"` |
| `wps calc cell-set <file> <ref> <value> -s <sheet>` | 指定工作表设置值 | `wps calc cell-set data.xlsx A1 "Hi" -s Sheet2` |
| `wps calc cell-range <file> <ref>` | 读取区域 | `wps calc cell-range data.xlsx A1:D10 --json` |
| `wps calc cell-formula <file> <ref> <formula>` | 设置公式 | `wps calc cell-formula data.xlsx B10 "=SUM(B1:B9)"` |
| `wps calc chart-create <file> -d <range> -t <type> --title <title>` | 创建图表 | `wps calc chart-create data.xlsx -d A1:C10 -t pie --title "销售占比"` |
| `wps calc sort <file> -b <col> --order <asc/desc>` | 排序 | `wps calc sort data.xlsx -b A --order desc` |
| `wps calc export-csv <file> -o <output>` | 导出 CSV | `wps calc export-csv data.xlsx -o data.csv` |

**图表类型**：`bar`（柱状图）、`line`（折线图）、`pie`（饼图）、`scatter`（散点图）、`area`（面积图）

## PPT 操作 (impress)

| 命令 | 说明 | 示例 |
|------|------|------|
| `wps impress new -o <path>` | 新建演示文稿 | `wps impress new -o blank.pptx` |
| `wps impress info <file>` | 演示文稿元信息 | `wps impress info slides.pptx --json` |
| `wps impress slide-list <file>` | 列出所有幻灯片 | `wps impress slide-list slides.pptx --json` |
| `wps impress slide-add <file> -l 1 -t "标题"` | 新增幻灯片 | `wps impress slide-add slides.pptx -l 1 -t "新页面"` |
| `wps impress slide-delete <file> <index>` | 删除幻灯片 | `wps impress slide-delete slides.pptx 3` |
| `wps impress text-get <file> -s <idx>` | 获取幻灯片文本 | `wps impress text-get slides.pptx -s 2 --json` |
| `wps impress text-set <file> -s <idx> -p title -t "标题"` | 设置占位符文本 | `wps impress text-set slides.pptx -s 1 -p title -t "新标题"` |
| `wps impress image-insert <file> -s <idx> -i <image>` | 插入图片 | `wps impress image-insert slides.pptx -s 2 -i logo.png` |
| `wps impress export-pdf <file> -o <output>` | 导出 PDF | `wps impress export-pdf slides.pptx -o slides.pdf` |

**占位符类型**：`title`（标题）、`body`（正文）、`subtitle`（副标题）

## PDF 操作 (pdf)

| 命令 | 说明 | 示例 |
|------|------|------|
| `wps pdf info <file>` | PDF 元信息 | `wps pdf info document.pdf --json` |
| `wps pdf merge <f1> <f2> ... -o <output>` | 合并 PDF | `wps pdf merge a.pdf b.pdf -o merged.pdf` |
| `wps pdf extract-pages <file> <pages> -o <output>` | 提取页面 | `wps pdf extract-pages doc.pdf "1-3,5,7-9" -o extracted.pdf` |
| `wps pdf split <file> -e <N> -d <dir>` | 每 N 页拆分 | `wps pdf split doc.pdf -e 10 -d ./split/` |
| `wps pdf watermark <file> <text> -o <output>` | 添加水印 | `wps pdf watermark doc.pdf "机密" -o watermarked.pdf` |

## 格式转换 (export)

| 命令 | 说明 | 示例 |
|------|------|------|
| `wps export convert <file> <format> -o <output>` | 单文件转换 | `wps export convert doc.docx pdf -o doc.pdf` |
| `wps export batch <glob> -t <format> -d <dir>` | 批量转换 | `wps export batch "*.docx" -t pdf -d ./pdfs/` |

**支持转换**：Writer→pdf/docx/doc/rtf/txt/html；Calc→xlsx/csv；Impress→pptx/ppt/pdf

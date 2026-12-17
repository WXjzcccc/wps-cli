# 常见使用模式

## 模式 1：Word 文本修改并导出 PDF

```bash
# Step 1: 查找替换占位文本
wps writer replace template.docx "{{name}}" "张三"
wps writer replace template.docx "{{date}}" "2026-06-08"
# Step 2: 应用页面布局或样式
wps writer page-setup template.docx --width 210 --height 297
# Step 3: 导出 PDF
wps writer export-pdf template.docx -o output.pdf
```

## 模式 2：数据报表生成

```bash
# Step 1: 创建 Excel 工作簿
wps calc new -o report.xlsx
# Step 2: 写入表头和明细
wps calc cell-set report.xlsx A1 "项目"
wps calc cell-set report.xlsx B1 "金额"
wps calc cell-set report.xlsx A2 "收入"
wps calc cell-set report.xlsx B2 10000
wps calc cell-set report.xlsx A3 "支出"
wps calc cell-set report.xlsx B3 7500
# Step 3: 设置汇总公式
wps calc cell-formula report.xlsx B4 "=SUM(B2:B3)"
# Step 4: 创建图表
wps calc chart-create report.xlsx -d A1:B3 -t bar --title "财务概览"
# Step 5: 导出 CSV
wps calc export-csv report.xlsx -o report.csv
```

## 模式 3：批量格式转换

```bash
# 批量 docx → pdf
wps export batch "reports/*.docx" -t pdf -d reports/pdf/

# 批量 xlsx → csv
wps export batch "data/*.xlsx" -t csv -d data/csv/
```

## 模式 4：PPT 内容维护

```bash
# Step 1: 查看幻灯片结构
wps impress slide-list deck.pptx --json
# Step 2: 修改特定幻灯片文本
wps impress text-set deck.pptx -s 1 -p title -t "年度总结"
wps impress text-set deck.pptx -s 1 -p body -t "2026年工作回顾..."
# Step 3: 添加新幻灯片
wps impress slide-add deck.pptx -l 1 -t "新章节"
# Step 4: 导出 PDF
wps impress export-pdf deck.pptx -o deck.pdf
```

## 模式 5：PDF 处理流水线

```bash
# Step 1: 提取需要的页面
wps pdf extract-pages source.pdf "1-3,7" -o extracted.pdf
# Step 2: 添加水印
wps pdf watermark extracted.pdf "内部资料" -o watermarked.pdf
# Step 3: 合并到最终文档
wps pdf merge watermarked.pdf appendix.pdf -o complete.pdf
```

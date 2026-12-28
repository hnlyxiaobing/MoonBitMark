# Known Issues

这里只保留当前仍然会影响使用或开发判断的问题。

## 0.4.3 及更早的发布版本在消费者侧无法编译（请使用 >= 0.4.4）

- 位置：mooncakes registry 上的 `hnlyxiaobing/moonbitmark` 历史版本
- 影响：引用 `*@0.4.3` 及更早版本的模块 `moon check --target native` 直接失败。逐版本
  实测（独立消费者模块，仅依赖 registry 版本）：

  | 依赖版本 | 结果 |
  | --- | --- |
  | 0.3.0 / 0.4.0 / 0.4.1 / 0.4.2 / 0.4.3 | `Failed with 0 warnings, 7 errors` |
  | 0.4.4 | 0 error / 0 warning |

  7 个错误全部来自下载到 `.mooncakes/bobzhang/mbtpdf/` 的源码
  （`document/pdftree/pdftree.mbt:157`、`font/pdfcmap/pdfcmap.mbt:150,366`、
  `font/pdfglyphlist/pdfglyphlist.mbt:3650`、`syntax/pdfgenlex/pdfgenlex.mbt:198,200,209`），
  内容为 ``Value parse_int / parse_double not found in package `strconv` ``。
- 原因：这些版本的 PDF 支持依赖 registry 版 `bobzhang/mbtpdf@0.1.2`（上游最新，
  2026-01-28），而该版本仍调用当前工具链已从 `moonbitlang/core/strconv` 移除的
  `parse_int` / `parse_double`（相关 API 已迁至 `@string`）。本仓库内能通过是因为
  `moon.work` 曾把 mbtpdf 重定向到打过补丁的 `third_party/mbtpdf`，消费者拿不到该重定向。
- 现状：**0.4.4 起已把 `third_party/mbtpdf` 内联进本模块**并重写导入路径，不再依赖
  registry 版 mbtpdf；0.6.0 起改为内联**最小组件子集**（132 个源文件，移除测试文件与
  上游 async 适配依赖），同时移除 `moonbitlang/async@0.22.7` 外部依赖；消费者侧
  `moon check --target native` 为 0 error / 0 warning，且可实际完成 PDF → Markdown 转换。
- 处置限制：mooncakes 不提供模块所有者自助 yank 单个版本的能力。CLI 只有
  `moon deprecate`，它作用于整个模块的所有版本（`--reason` 标记 / `--undo` 撤销），
  会把 0.4.4 一起标记，且官方文档明确说明"Deprecation does not affect version
  selection"；网页端（`moonbitlang/mooncakes.io`）的 yank 相关代码仅为只读展示
  （`decode_yanked`、`yanked_banner`、`version_selector.current_yanked`），无所有者入口。
- 建议：新项目直接使用 `>= 0.4.4`（`moon view hnlyxiaobing/moonbitmark` 的 Latest
  已是 0.4.4，默认解析不会命中 0.4.3）；只有显式 pin 旧版本或沿用旧 lockfile 的项目
  会踩到该问题。若要彻底隐藏 0.4.3，需向 mooncakes 维护方申请管理员级 yank。

## OCR 仍是 bridge-backed 可选能力
- 位置：`src/capabilities/ocr/`、`scripts/ocr/bridge.py`
- 影响：OCR 依赖 Python 和可用 backend，不是纯 MoonBit 内建能力。

当前 OCR 只适合作为恢复路径：

- 图片 OCR 依赖 bridge 和 backend 可用性。
- PDF OCR 只做页级文本恢复，不提供成熟的版面理解、bbox 或表格结构恢复。
- backend 缺失、超时或 bridge 失败时，预期行为是产生 diagnostics / warnings，而不是保证成功。

健壮性现状（2026-08-12 起）：Python 解释器经 `src/python/` 的 resolver 显式解析
（可用 `MOONBITMARK_PYTHON` 覆盖），bridge 脚本路径按可执行文件位置探测
（可用 `MOONBITMARK_OCR_BRIDGE` / `MOONBITMARK_PDF_BRIDGE` 覆盖），失败诊断已按
"脚本缺失 / Python 缺失 / spawn 失败 / 依赖缺失 / 超时 / backend 缺失"分层并附
remedy。触发条件：出现"零 Python 依赖构建"的硬需求时，才考虑纯 MoonBit 原生
OCR（含原生图片预处理）；否则保持 bridge-backed 可选能力。

## Windows native release 构建依赖 MSVC（环境要求）

- 位置：`scripts/build.bat`
- 影响：Windows 上的原生 release 构建不能脱离 MSVC 环境。

这不是 bug，而是运行边界。`scripts/build.bat` 会按 `MOONBITMARK_VCVARS64` →
vswhere → 常见安装路径枚举的顺序探测 vcvars64，并在加载后预检 `cl.exe`；环境不
满足时会尽早失败并给出指向 Visual Studio Build Tools 下载页的提示。

## PDF 抽取的已知残留

- 位置：`src/formats/pdf/extract_spacing_native.mbt`（词距感知原生抽取路径）
- 影响：字间空格恢复（TJ 位移 / Td 水平移动 / Tm 文本矩阵物化）已覆盖主要场景，但仍有残留：

  - 无坐标/bbox 输出，密集表格结构不可恢复，`pdf_embedded_images_tables` case 的
    `table_compare` 保持关闭。扩展条件：出现必须开启 `table_compare` 或要求恢复
    密集表格结构的 case（原生路径当前只保留文本行，bbox 仅存在于 bridge JSON）。
  - 词距基于标准 14 字体的 AFM 度量估算：非标准 14 字体（内嵌/子集字体）没有度量表，
    `expected_x` 无法跟踪真实笔位，因此 Tm 文本矩阵的间距检查在没有度量时**跳过**，
    只依赖精确的 TJ 位移 / Td 水平移动 / Tc 字符间距信号。否则把整段跨距当作词距会
    在生产者仅为排版而拆分的相邻 Tm 段之间插入多余空格（例如
    `pdf_embedded_images_tables` 里的下标 `H2SO4` 被拆成 `H2 SO 4`）。代价是"每个词
    一个 Tm"的内嵌字体生产者会丢词间空格，这是有意的保守取舍
    （`extract_spacing_wbtest.mbt` 的 "Tm gap is not materialized when the font has no
    metrics" 固定了该行为）。
  - 间距计算使用 Tm 的平移量 `tm.e`，忽略水平缩放 `tm.a`；缩放文本矩阵下间距按该
    比例偏移。

- 上游 mbtpdf 问题：含重复 object 定义的 PDF（如 `code_and_formula.pdf`）页树
  遍历会丢页（第 2 页"Formula"一节缺失），导致该 case 的 `text_order` 暂未启用；
  修复需上游处理，见 `docs/archive/solution_plan_2026-08-12.md` 第 1 节 M4。
  0.6.0 起本仓库重新内联 `third_party/mbtpdf` 最小子集（源自上游
  `bobzhang/mbtpdf@0.2.0`）：因为 0.2.0 的 `text/pdftext/write.mbt` 在最新工具链下
  触发 `StringBuilder` 级联表达式隐式忽略编译错误（E4139），且上游仍声明
  `moonbitlang/async` 依赖，无法满足移除外部 async 依赖的要求。内联副本已修复该处
  表达式报错并移除 async 声明；上游遍历行为本身未改动，该 eval case 的 text_order
  仍未启用。触发条件：上游修复遍历问题与编译错误并发布新版本，且本仓库考虑切回
  registry 依赖。

## EPUB HTML 兜底路径的媒体元素处理

- 位置：`src/formats/epub/converter.mbt`（`preprocess_epub_html_fallback`）
- 现状：EPUB 侧在调用 HTML 兜底前预处理剥离 `<video>/<audio>` 配对标签和
  `<source>/<track>` _void 标签，并展开 `<hgroup>` 保留子标题。spine XHTML 的 XML
  解析路径已修复（tokenizer 支持 DOCTYPE/CDATA），良构 XHTML 不再触发该问题。
- 标签扫描：兜底扫描器（EPUB 侧与 HTML 侧共用 `src/core/markup_scan.mbt` 的
  `find_tag_close` / `markup_tag_matches` / `find_markup_tag`）现在跳过引号内的
  `>`（如 `<source src="a>b">`），并做标签名边界检查（`<tablet>` 不再被当作
  `<table>`、`<pre>` 不再被当作 `<p>`）。`src/xml` 的 SAX 解析器原本就正确处理
  引号内 `>`，行为未变，另有黑盒测试锁定该契约。

## Word 二进制（.doc/.wps）转换的已知残留

- 位置：`src/formats/doc/converter.mbt`、`src/ole2/cfb.mbt`（0.4.0 新增）
- 影响：Word 97-2003 二进制（.doc）与 WPS Writer 二进制（.wps）已可转换为
  Markdown（标题 / 段落 / 简单 pipe 表格 / SummaryInformation 元数据），但受
  FIB/FKP/PAPX 子集解析限制，仍有以下残留：

  - **字符级格式部分恢复**：已恢复 run 级 bold（→ `**strong**`）、italic（→
    `*emphasis*`）和下划线（→ 原始内联 HTML `<u>...</u>`）格式，通过解析
    PlcfBteChpx → FKP → Chpx → sprm（sprmFBold/sprmFItalic/sprmCKul）提取字符
    属性。字号、颜色等仍不恢复（Markdown 无对应语义）。字符 run 的 fc 边界按
    “每字符 2 个 fc 单位”换算后与段落文本对齐（此前按 fc 差值直接索引字符，
    存在 2× 错位，导致 bold/italic 基本不生效）。
  - **超链接字段展开，其余字段保留缓存结果**：段落文本中内联的域定界符
    （0x13/0x14/0x15）现已解析，`HYPERLINK "url"` 与 `\l "bookmark"` 分别展开为
    `[结果](url)` 与 `[结果](#bookmark)`。页码、TOC、交叉引用等其它字段仍显示
    Word 缓存的域结果文本（不解析域代码本身）。
  - **图片 / OLE 嵌入对象不提取**：内嵌图片（PIC 字段 / Escher 记录）与嵌入
    对象被忽略，转换结果只含文本。
  - **批注与修订标记不解析**：注解字符（0x05）与 track changes 标记不还原。
  - **页眉页脚 / 脚注尾注**：hdrftr / footnotes 分区未提取。
  - **合并单元格与嵌套表格**：pipe 表格按单元格段落顺序渲染，`gridSpan` /
    `vMerge` 合并信息不处理。
  - 上列图片/OLE、批注（0x05 字符）、页眉页脚/脚注、合并单元格的扩展触发条件：
    解析 FKP/PLC 的共享基础设施已随字符格式与字段解析落地；出现对这些结构有
    明确需求的 case 时，再逐项扩展（无需先重构现有管线）。
  - **非 cp1252 的 8-bit piece 会乱码**：8-bit piece 固定按 cp1252 解码；
    中文等使用 UTF-16LE piece 的文档正常，但以 GBK 存储的 8-bit piece 会乱码。
    只有当 8-bit 压缩 piece 实际含有 cp1252 的 C1 区字节（0x80–0x9F，即在单字节
    代码页之间含义不固定的区间）时才发出 codepage 诊断警告；纯 ASCII 的 8-bit
    piece 不再误报（0xA0–0xFF 映射与 Latin-1 一致，无法据此判断代码页）。

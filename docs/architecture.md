# MoonBitMark Architecture

MoonBitMark 以 `src/engine/` 为统一入口，把不同输入转换为统一 AST、Markdown 和结构化 diagnostics。CLI 是主入口；MCP 是实验性的本地服务接口。

## 主链路

```text
input path / url
  -> engine.detect
  -> converter registry
  -> concrete converter
  -> raw AST / metadata / diagnostics / assets
  -> normalize passes
  -> semantic document derivation
  -> renderer / postprocess / MCP debug payloads
  -> ConvertResult
```

统一结果由 `src/core/types.mbt` 中的 `ConvertResult` 承载，核心字段包括：

- `markdown`
- `document`
- `metadata`
- `diagnostics`
- `warnings`
- `assets`
- `stats`

## 目录职责

```text
src/
├── ast/              统一 AST 与 Markdown 渲染
├── capabilities/     横切能力层，目前包含 OCR
├── core/             结果类型、上下文、diagnostics、共享 helper
├── engine/           格式检测与统一调度
├── formats/          各格式转换器
├── libzip/           纯 MoonBit ZIP / Deflate
├── mcp/              MCP 协议、handler 与传输
├── normalize/        heading / list / table / paragraph 等共享归一化
├── ole2/             纯 MoonBit OLE2/CFB 复合文件读取
├── python/           Python 解释器解析与 bridge 脚本定位
├── semantic/         Section tree、SemanticRole、Provenance 等语义派生
└── xml/              纯 MoonBit XML parser

cmd/
├── main/             CLI 入口
├── demo/             engine 最小示例
├── mcp-server/       MCP STDIO 入口
└── mcp-http-server/  MCP HTTP 入口
```

## 模块边界

### `src/core/`

负责共享结果协议和跨格式通用能力：

- 文件读取与路径辅助
- UTF-8 BOM 清理
- diagnostics / warning 约定
- 资产与 OCR 相关的共享 metadata helper

### `src/ast/`

负责统一 Markdown 输出收敛：

- 标题、段落、列表、引用、代码块
- 表格列宽补齐
- 单元格内换行转 `<br>`

只要格式转换器产出相同 AST，最终 Markdown 行为就会收敛到同一套渲染规则。

### `src/normalize/`

负责 converter 之后、renderer 之前的共享结构整理：

- heading 层级修复
- list 形态归一
- table 结构修复与降级
- paragraph whitespace / merge 策略
- 这些 pass 的 block 级决策轨迹现在会通过 MCP explanations 对外暴露

### `src/semantic/`

负责从统一 AST 派生更强的语义中间层，用于调试、评测和 MCP 展示：

- section tree
- semantic role
- provenance
- block confidence 与诊断聚合

### `src/capabilities/ocr/`

OCR 是横切能力，不直接绑死在 CLI 或单个格式里，而是通过 `ConvertContext` 透传给各转换器。

## 格式簇

### 轻结构文本

- TXT、CSV、JSON 走较轻的解析路径。
- CSV 处理 quoted、escaped 和 multiline 单元格。

### Web 文档

- HTML、XHTML、URL 支持标题、段落、列表、表格、引用和代码块的基础恢复。
- URL 输入会优先提取主内容，并解析相对链接与图片地址。
- 不做 JavaScript 渲染，也不实现完整 DOM / CSS 语义。

### Office / Archive

- DOCX、PPTX、XLSX、EPUB 共享 `libzip + xml` 基础设施。
- `libzip` 已覆盖 stored、fixed Huffman 和 dynamic Huffman 三条解压路径。

### Word 二进制（.doc / .wps）

- DOC / WPS 走独立的二进制路径：`src/ole2/`（纯 MoonBit 的 OLE2/CFB 复合文件读取）
  + `src/formats/doc/`（FIB、CLX→piece table、PlcfBtePapx/PlcfBteChpx → FKP → Papx/Chpx、
  sprm 子集解析）。
- 这条路径**既不使用 `libzip`，也不使用 `xml`**：它不做 ZIP 解包，也不解析 XML，
  而是直接按 MS-DOC / MS-CFB 的二进制结构读取。
- 已支持标题、段落、简单 pipe 表格、SummaryInformation 元数据、run 级
  bold/italic/underline，以及超链接字段（`HYPERLINK`）展开。下划线渲染为原始
  内联 HTML `<u>...</u>`（Markdown 无下划线语法）。

### PDF

- PDF 管线拆分为 route、extract、normalize、structure、assemble 和 diagnostics。
- 默认路径使用内联的 `third_party/mbtpdf` 最小子集（上游 `bobzhang/mbtpdf@0.2.0` 的
  必要包，已移除测试与 async 依赖并修复最新工具链下的 `StringBuilder` 级联表达式报错）。
- 原生抽取使用项目内的词距感知抽取器（`src/formats/pdf/extract_spacing_native.mbt`），
  将 TJ 位移与 Td 水平移动物化为词间空格。
- 必要时可以走 Python bridge fallback。
- OCR 只作为恢复路径介入，不是完整版面理解系统。
- 当前已经支持页级 OCR fallback 决策链，并把恢复页号、原因和页决策摘要写回 metadata。
- 恢复页的 normalize/structure 路径已经与普通页重新汇合，当前额外保留 linewise whitespace 线索，并支持一类基于多空格分列的 OCR 表格重建。

## 外部依赖边界

| 能力 | 默认路径 | 外部依赖 |
| --- | --- | --- |
| TXT / CSV / JSON / HTML / DOCX / PPTX / XLSX / EPUB 容器解析 | 纯 MoonBit | 无 |
| DOC / WPS 二进制解析 | 纯 MoonBit（`src/ole2/` + `src/formats/doc/`，不使用 libzip/xml） | 无 |
| PDF 提取 | 纯 MoonBit（内联 `third_party/mbtpdf` 最小组件） | 无外部依赖；不包含上游 `io/pdfiofs` 系 fs 适配包以保持 wasm-gc 门控 |
| PDF fallback | 可选 bridge | `python scripts/pdf/bridge.py` |
| OCR | 可选 bridge | `python scripts/ocr/bridge.py`，backend 为 `mock`、`tesseract` 或 `auto` |
| MCP STDIO / HTTP | 本地服务 | 无额外运行时，但受环境变量限制 |
| Windows native release build | 原生构建 | MSVC |

Bridge 相关的环境变量：

- `MOONBITMARK_PYTHON`：显式指定 Python 解释器路径（最高优先级，跳过自动解析）。
- `MOONBITMARK_OCR_BRIDGE` / `MOONBITMARK_PDF_BRIDGE`：显式指定 OCR / PDF bridge
  脚本路径（默认按可执行文件位置向上探测，再退化到 CWD 相对路径）。
- `MOONBITMARK_VCVARS64`：显式指定 vcvars64.bat 路径（`scripts/build.bat` 探测
  MSVC 环境时最高优先级）。

## MCP 运行时边界

- `MOONBITMARK_MCP_ALLOWED_ROOTS`：限制可访问文件根目录。
- `MOONBITMARK_MCP_ALLOW_HTTP`：控制是否允许 `http://` 和 `https://` 输入。
- `MOONBITMARK_MCP_ENABLE_OCR`：控制 MCP 是否允许 OCR。
- `MOONBITMARK_MCP_MAX_OUTPUT_CHARS`：限制返回 Markdown 长度。
- `MOONBITMARK_MCP_MAX_UPLOAD_BYTES`：限制上传文档大小。
- `MOONBITMARK_MCP_HTTP_ALLOW_NONLOCAL`：控制 HTTP server 是否允许非 loopback 绑定。

## MCP 展示面

当前 MCP 已暴露以下核心工具：

- `inspect_document`
- `convert_to_markdown`
- `dump_normalized_ast`
- `extract_structure`
- `compare_with_baseline`
- `upload_document`
- `convert_uploaded_document`
- `list_documents`
- `delete_document`

其中 `response_mode=json` 会返回 `structuredContent`，包含：

- 主结果内容
- metadata / diagnostics / stats
- normalizer / headings / tables / OCR / uncertainties 的 explanations
- compare_with_baseline 额外提供 comparison debug explanations 与 agreement metrics 解读
- normalized AST 或 semantic document 等结构化调试对象

## 验证入口

- 基础验证：`moon check`、`moon test`
- 覆盖率：`moon test --enable-coverage`、`moon coverage analyze`
- 质量评测：`python tests/conversion_eval/scripts/run_eval.py run`
- CLI smoke：`tests/cli/*.ps1`
- OCR smoke：`tests/ocr/*.ps1`
- MCP smoke：`tests/integration/mcp*_smoke.ps1`
- OCR + MCP 联合 smoke：`scripts/run_ocr_mcp_smoke.ps1`

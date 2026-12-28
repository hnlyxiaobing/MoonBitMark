# MoonBitMark

MoonBitMark 是一个用 MoonBit 实现的文档转 Markdown 工具。当前主入口是 CLI；MCP 提供实验性的本地服务接口。

当前共享链路已经包含：

- 统一 engine / converter registry
- 共享 normalize passes
- semantic section tree / role / provenance 派生
- PDF 页级 OCR fallback 恢复链路
- 面向 MCP 与 eval 的结构化 diagnostics / explanations
- MCP normalizer 决策轨迹与 baseline compare debug 解释

## 支持的输入

- TXT
- CSV
- JSON
- PDF
- 图片：`png`、`jpg`、`jpeg`、`bmp`、`gif`、`tif`、`tiff`、`webp`
- HTML / XHTML
- URL：`http://...`、`https://...`
- DOCX
- PPTX
- XLSX
- EPUB
- DOC（Word 97-2003 二进制）
- WPS（WPS Writer 二进制）

## 快速开始

基础校验：

```bash
moon check
moon test
```

Windows 原生构建：

```bat
scripts\build.bat
```

或在已配置 MSVC 的环境中手动构建：

```bash
moon build --target native --release
```

运行 CLI：

```bash
_build/native/release/build/cmd/main/main.exe <input> [output]
```

示例：

```powershell
_build\native\release\build\cmd\main\main.exe tests\conversion_eval\fixtures\inputs\html\simple_table.html
_build\native\release\build\cmd\main\main.exe --diag-json tests\conversion_eval\fixtures\inputs\pdf\multi_page.pdf
_build\native\release\build\cmd\main\main.exe --dump-ast tests\conversion_eval\fixtures\inputs\html\simple_table.html
```

## 安装为 `mbd` 命令（Windows）

一次安装后可在任意目录直接使用 `mbd`（命令名可通过 `-CommandName` 调整，默认 `mbd`）：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\install.ps1 -OutDir D:\docs\markdown
```

安装脚本会：

- 构建（或复用）release 二进制，复制为 `%LOCALAPPDATA%\MoonBitMark\bin\mbd.exe`
- 复制 `scripts\ocr`、`scripts\pdf` bridge 脚本到安装目录
- 把 `bin` 目录加入用户 PATH（**新开终端**后生效）
- 设置 `MOONBITMARK_OCR_BRIDGE` / `MOONBITMARK_PDF_BRIDGE` 用户环境变量
- `-OutDir` 给定时写入 `%USERPROFILE%\.moonbitmark\config.json` 的 `out_dir` 字段

卸载：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\uninstall.ps1   # -RemoveConfig 同时删除配置
```

## 默认输出目录

不指定输出文件时，Markdown 会写入 `<out_dir>/<输入名>.md`。`out_dir` 按以下优先级解析（高到低）：

1. `MOONBITMARK_OUT_DIR` 环境变量（空值跳过该层）
2. `<home>/.moonbitmark/config.json` 的 `out_dir` 字段（JSON，如 `{"out_dir": "D:/docs/md"}`；缺失或空则禁用）

都没有时保持旧行为：输出到 stdout。显式给出输出文件路径时始终优先。输出目录不存在时自动创建。`--detect-only`、`--diag-json`、`--dump-*` 等调试模式始终输出到 stdout（除非显式给了输出文件）。

示例：

```powershell
# 配置了默认输出目录后：
mbd report.docx            # -> <out_dir>/report.md
mbd notes.html             # -> <out_dir>/notes.md
mbd report.docx out\x.md   # 显式输出，忽略默认目录
```

## 作为依赖使用（mooncakes）

`moon.mod` 中声明依赖（版本要求 `>= 0.6.0`）：

```toml
import {
  "hnlyxiaobing/moonbitmark@0.6.0",
}
```

在包的 `moon.pkg` 中导入转换器并使用：

```toml
import {
  "hnlyxiaobing/moonbitmark/src/engine",
}

supported_targets = "native"
```

```moonbit
///|
async fn main raise {
  let engine = @engine.MarkItDown::new()
  let result = engine.convert("input.docx")
  println(result.markdown)
}
```

注意：

- **版本要求 `>= 0.6.0`**：0.6.0 起不再依赖外部 `moonbitlang/async@0.22.7` 与
  `bobzhang/mbtpdf@0.2.0`，async 运行时/文件/进程/HTTP API 全部迁到当前工具链自带的
  `moonbitlang/core/async`，PDF 依赖改为内联的最小 `third_party/mbtpdf` 子集。
  0.3.0–0.4.3 的历史编译问题详见 [docs/KNOWN_ISSUES.md](docs/KNOWN_ISSUES.md)。
- `async fn main` 与 `moonbitlang/core/async` 随工具链提供；若代码中直接使用
  `@async.*` 或 `async test`，在 `moon.pkg` 中导入 `moonbitlang/core/async` 即可，
  不需要再在 `moon.mod` 中声明外部 async 依赖。
- `src/engine` 等包为 native-only，消费者侧需以 `--target native` 构建。

## CLI 选项

- `--frontmatter`
- `--plain-text`
- `--no-metadata`
- `--asset-dir <dir>`
- `--ocr <off|auto|force>`
- `--ocr-lang <lang>`
- `--ocr-images`
- `--ocr-backend <auto|mock|tesseract>`
- `--ocr-timeout <ms>`
- `--diag-json`
- `--detect-only`
- `--dump-ast`
- `--dump-raw-ast`
- `--dump-normalized-ast`
- `--dump-semantic`
- `--debug`
- `--help`

其中：

- `--diag-json` 输出结构化 diagnostics、stats 和 metadata。
- `--dump-ast` 输出统一 AST 的 strict JSON。
- `--dump-raw-ast` 输出 normalize 之前的原始 AST。
- `--dump-normalized-ast` 输出共享 normalize passes 之后的 AST。
- `--dump-semantic` 输出派生得到的 semantic section tree / role / provenance。
- MCP `response_mode=json` 会进一步暴露 explanations，其中包括 heading / table / OCR / uncertainty，以及 normalizer 决策轨迹与 baseline compare debug。
- `--detect-only` 只做检测，不执行转换。

## 项目结构

```text
src/
├── ast/              统一 AST 与 Markdown 渲染
├── capabilities/     横切能力层，目前包含 OCR
├── core/             结果类型、diagnostics、共享 helper
├── engine/           检测与统一调度
├── formats/          各格式转换器
├── libzip/           纯 MoonBit ZIP / Deflate
├── mcp/              MCP 协议、handler 与传输
├── normalize/        共享结构归一化 passes
├── ole2/             纯 MoonBit OLE2/CFB 复合文件读取
├── python/           Python 解释器解析与 bridge 脚本定位
├── semantic/         Section tree / role / provenance 派生层
└── xml/              纯 MoonBit XML parser

third_party/
└── mbtpdf/           内联的最小 PDF 解析子集（Apache-2.0，已适配最新工具链）

cmd/
├── main/             CLI 入口
├── demo/             最小示例
├── mcp-server/       MCP STDIO 入口
└── mcp-http-server/  MCP HTTP 入口
```

## 开发与验证

常用命令：

```bash
moon check
moon test
moon test --enable-coverage
moon coverage analyze
moon info
moon fmt
```

质量回归：

```bash
python tests/conversion_eval/scripts/run_eval.py run
```

最小性能基准：

```powershell
pwsh -File scripts/benchmark.ps1 -InputPath <input-file> -Iterations 10
```

MCP smoke tests：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_ocr_mcp_smoke.ps1
powershell -ExecutionPolicy Bypass -File tests/integration/mcp_stdio_smoke.ps1
powershell -ExecutionPolicy Bypass -File tests/integration/mcp_resources_smoke.ps1
powershell -ExecutionPolicy Bypass -File tests/integration/mcp_prompts_smoke.ps1
powershell -ExecutionPolicy Bypass -File tests/integration/mcp_security_smoke.ps1
powershell -ExecutionPolicy Bypass -File tests/integration/mcp_http_smoke.ps1
powershell -ExecutionPolicy Bypass -File tests/integration/mcp_http_security_smoke.ps1
```

OCR smoke tests：

```powershell
powershell -ExecutionPolicy Bypass -File tests/ocr/ocr_force_smoke.ps1
powershell -ExecutionPolicy Bypass -File tests/ocr/ocr_backend_missing.ps1
powershell -ExecutionPolicy Bypass -File tests/ocr/ocr_timeout_smoke.ps1
powershell -ExecutionPolicy Bypass -File tests/ocr/pdf_ocr_force_smoke.ps1
```

## 运行边界

- CLI 是当前主公共入口。
- DOCX、PPTX、XLSX、EPUB 的容器解析依赖仓库内的 `libzip + xml`。
- OCR 是可选能力，依赖 `scripts/ocr/bridge.py` 和可用 backend；Python 解释器经 `src/python/` 的 resolver 显式解析（可用 `MOONBITMARK_PYTHON` 覆盖）。
- PDF 主路径使用内联的 `third_party/mbtpdf` 最小子集（词距感知抽取在本仓库实现），必要时可按页触发 OCR fallback，并把恢复页信息写回 metadata / diagnostics / eval；当前已补到页级恢复、linewise normalization 和一类常见 OCR 空格分列表格重建。
- MCP 仍是实验性接口，默认以本地 STDIO 或 loopback HTTP 使用为前提。
- Windows native release 构建依赖 MSVC；`scripts/build.bat` 自动探测 vcvars64（可用 `MOONBITMARK_VCVARS64` 覆盖）。

## 文档

- [`docs/architecture.md`](docs/architecture.md)：当前架构、模块职责和外部依赖边界。
- [`docs/codex_development_guide.md`](docs/codex_development_guide.md)：面向 Codex 的自主开发指引和优先级路线图。
- [`docs/mcp.md`](docs/mcp.md)：MCP 入口、工具面和运行时限制。
- [`docs/KNOWN_ISSUES.md`](docs/KNOWN_ISSUES.md)：当前仍有效的已知问题。

## 许可证

Apache-2.0

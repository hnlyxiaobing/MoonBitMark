///|
#derive(FromJson)
priv struct PdfBridgeResponse {
  available : Bool
  provider : String?
  pages : Array[String]
  layout_json : String?
  warnings : Array[String]
}

///|
/// Stable, filename-safe tag identifying the PDF being converted.
///
/// The temp stem used to be `"pdf-bridge-" + now`, carrying **no document
/// identity at all**: two different PDFs converted in the same millisecond
/// wrote the same `.json` and `.stderr.txt`, silently pairing one document's
/// parsed pages with another document's stderr. Folding the basename into the
/// stem removes that equivalence class: two runs can now only collide when
/// they are the *same* document, and converting the same document twice
/// yields the same output, so such a collision is harmless.
///
/// Only `[A-Za-z0-9]` survives (everything else becomes `-`, runs are
/// collapsed, leading/trailing dashes trimmed) so the tag can never introduce
/// a path separator or an escape sequence into the temp file name.
fn pdf_bridge_document_tag(file_path : String) -> String {
  let base = @core.file_name_only(file_path)
  let mut tag = ""
  for ch in base {
    let keep = (ch >= 'a' && ch <= 'z') ||
      (ch >= 'A' && ch <= 'Z') ||
      (ch >= '0' && ch <= '9')
    if keep {
      tag = tag + ch.to_string()
    } else if tag != "" && !tag.has_suffix("-") {
      tag = tag + "-"
    }
  }
  let mut result = tag
  while result.has_suffix("-") {
    result = result[:result.length() - 1].to_owned()
  }
  // Cap the length so an absurdly long basename cannot blow up the path; the
  // cap is applied to the sanitised text, so no path separator can appear.
  if result.length() > 32 {
    result = result[:32].to_owned()
    while result.has_suffix("-") {
      result = result[:result.length() - 1].to_owned()
    }
  }
  if result == "" {
    return "document"
  }
  result
}

///|
async fn try_extract_pdf_bridge_pages(file_path : String) -> PdfBridgeResponse {
  let temp_dir = pdf_bridge_temp_dir()
  ensure_pdf_bridge_temp_dir(temp_dir)

  // Resolve the bridge script: explicit env override -> probe upward from
  // the executable -> CWD relative path. A missing script is reported as a
  // warning, never raised.
  let script_path = match
    @python.resolve_bridge_script(
      "scripts/pdf/bridge.py", "MOONBITMARK_PDF_BRIDGE",
    ) {
    Found(path~, ..) => path
    resolution =>
      return PdfBridgeResponse::{
        available: false,
        provider: None,
        pages: [],
        layout_json: None,
        warnings: [
          "PDF bridge unavailable: " +
          @python.bridge_script_diagnostic(resolution),
        ],
      }
  }
  // Resolve a real interpreter path: spawning bare "python" fails on Windows
  // pyenv-win setups (async appends ".exe" and calls CreateProcessW directly,
  // with no PATHEXT matching for shims).
  let (program, prefix_args) = match @python.resolve_python() {
    Some(resolved) => resolved
    None =>
      return PdfBridgeResponse::{
        available: false,
        provider: None,
        pages: [],
        layout_json: None,
        warnings: [
          "PDF bridge unavailable: " + @python.python_not_found_diagnostic(),
        ],
      }
  }

  // The document tag keeps different PDFs apart; the exclusive create keeps
  // same-millisecond runs of the *same* PDF from sharing output and stderr.
  let temp_stem = temp_dir +
    "/pdf-bridge-" +
    @async.now().to_string() +
    "-" +
    pdf_bridge_document_tag(file_path)
  let output_path = @tempfile.reserve_unique_path(temp_stem, ".json") catch {
    err =>
      return PdfBridgeResponse::{
        available: false,
        provider: None,
        pages: [],
        layout_json: None,
        warnings: [
          "PDF bridge could not create its output file: " + err.to_string(),
        ],
      }
  }
  let stderr_path = @tempfile.reserve_unique_path(temp_stem, ".stderr.txt") catch {
    err => {
      cleanup_pdf_bridge_file(output_path)
      return PdfBridgeResponse::{
        available: false,
        provider: None,
        pages: [],
        layout_json: None,
        warnings: [
          "PDF bridge could not create its output file: " + err.to_string(),
        ],
      }
    }
  }
  let args : Array[String] = [
    script_path, "--input", file_path, "--output-json", output_path,
  ]
  let run_args = prefix_args.copy()
  for arg in args {
    run_args.push(arg)
  }

  let exit_code_result : Result[Int32, Error] = try {
    let stderr = @process.redirect_to_file(
      stderr_path,
      create_mode=@fs.CreateOrTruncate,
    )
    let run_result = Ok(@process.run(program, run_args, stderr=Shared(stderr))) catch {
      err => Err(err)
    }
    stderr.close()
    match run_result {
      Ok(result) => Ok(result.exit_code)
      Err(err) => Err(err)
    }
  } catch {
    err => Err(err)
  }

  let response = match exit_code_result {
    Ok(exit_code) =>
      parse_pdf_bridge_response(output_path, stderr_path, exit_code)
    Err(err) =>
      PdfBridgeResponse::{
        available: false,
        provider: None,
        pages: [],
        layout_json: None,
        warnings: ["PDF bridge execution failed: " + err.to_string()],
      }
  }
  cleanup_pdf_bridge_file(output_path)
  cleanup_pdf_bridge_file(stderr_path)
  response
}

///|
async fn parse_pdf_bridge_response(
  output_path : String,
  stderr_path : String,
  exit_code : Int32,
) -> PdfBridgeResponse {
  let json_text_result : Result[String, Error] = Ok(
    @core.read_utf8_file(output_path),
  ) catch {
    err => Err(err)
  }
  let json_text = match json_text_result {
    // The output path is reserved up front, so an empty file means the bridge
    // never wrote its response; report it exactly like a missing file.
    Ok(text) if text.trim() != "" => text
    _ => {
      let stderr_text_result : Result[String, Error] = Ok(
        @core.read_utf8_file(stderr_path),
      ) catch {
        err => Err(err)
      }
      let warning = match stderr_text_result {
        Ok(text) if text.trim() != "" =>
          "PDF bridge execution failed: " + text.trim().to_owned()
        _ =>
          "PDF bridge execution failed with exit code " +
          exit_code.to_string() +
          "."
      }
      return PdfBridgeResponse::{
        available: false,
        provider: None,
        pages: [],
        layout_json: None,
        warnings: [warning],
      }
    }
  }

  let parsed_result : Result[PdfBridgeResponse, Error] = try {
    let parsed_json = @json.parse(json_text)
    let response : PdfBridgeResponse = @json.from_json(parsed_json)
    Ok(response)
  } catch {
    err => Err(err)
  }
  match parsed_result {
    Ok(response) =>
      PdfBridgeResponse::{
        ..response,
        provider: normalize_bridge_optional(response.provider),
        layout_json: normalize_bridge_optional(response.layout_json),
      }
    Err(err) =>
      PdfBridgeResponse::{
        available: false,
        provider: None,
        pages: [],
        layout_json: None,
        warnings: ["PDF bridge returned invalid JSON: " + err.to_string()],
      }
  }
}

///|
/// Bridge 侧对可选字段以 "" 代替 null（见 e625524）；解码后统一归一为 None，
/// 消除 Some("")/None 的语义漂移。
fn normalize_bridge_optional(value : String?) -> String? {
  match value {
    Some("") => None
    other => other
  }
}

///|
fn pdf_bridge_temp_dir() -> String {
  "_build/pdf-bridge-tmp"
}

///|
async fn ensure_pdf_bridge_temp_dir(path : String) -> Unit {
  ignore(@fs.mkdir(path, permission=0o755, recursive=true) catch { _ => () })
}

///|
async fn cleanup_pdf_bridge_file(path : String) -> Unit {
  ignore(@fs.remove(path) catch { _ => () })
}

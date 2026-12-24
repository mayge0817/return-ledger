///|
extern "js" fn arg_count() -> Int32 =
  #| () => process.argv.length - 2

///|
extern "js" fn read_input(index : Int32) -> String =
  #| (index) => {
  #|   try {
  #|     const fs = process.getBuiltinModule("node:fs")
  #|     const path = process.argv[2 + index]
  #|     const info = fs.statSync(path)
  #|     if (!info.isFile() || info.size > 8388608) throw new Error()
  #|     return new TextDecoder("utf-8", { fatal: true }).decode(fs.readFileSync(path))
  #|   } catch {
  #|     process.stderr.write("Expected a readable UTF-8 file up to 8 MiB at argument " + (index + 1) + "\n")
  #|     process.exitCode = 2
  #|     return ""
  #|   }
  #| }

///|
extern "js" fn emit_csv(data : String) -> Unit =
  #| (data) => { process.stdout.write(data) }

///|
extern "js" fn reject(message : String) -> Unit =
  #| (message) => { process.stderr.write(message + "\n"); process.exitCode = 2 }

///|
fn format_error(source : String, problem : @ledger.CsvProblem) -> Unit {
  reject(
    "\{source} record \{problem.record}, column \{problem.column}: \{problem.reason}",
  )
}

///|
/// Never echo source identifiers into the terminal on malformed data.
fn reason(problem : @ledger.Problem) -> String {
  match problem {
    InvalidClaim(_) => "blank claim ID or bad quantity"
    RepeatedClaim(_) => "duplicate claim"
    InvalidEvent(_) => "blank event ID or bad quantity"
    UnknownClaim(_) => "unknown claim"
    ConflictingEvent(_) => "conflicting event ID"
    QuantityOverflow(_) => "quantity overflow"
  }
}

///|
fn main {
  if arg_count() != 2 {
    reject("Usage: moon run cmd/audit --target js -- claims.csv events.csv")
    return
  }
  let claims = match @ledger.read_claims_csv(read_input(0)) {
    Err(e) => return format_error("claims", e)
    Ok(rows) => rows
  }
  let events = match @ledger.read_events_csv(read_input(1)) {
    Err(e) => return format_error("events", e)
    Ok(rows) => rows
  }
  let errors = @ledger.validate(claims, events)
  if !errors.is_empty() {
    for err in errors {
      let source = match err.source {
        Claims => "claims"
        Events => "events"
      }
      let original = match err.first_row {
        None => ""
        Some(n) => " (first record \{n+1})"
      }
      reject("\{source} record \{err.row+1}: \{reason(err.problem)}\{original}")
    }
    return
  }
  match @ledger.trace(claims, events) {
    Ok(lines) => emit_csv(@ledger.export_csv(lines))
    Err(e) => reject(reason(e))
  }
}

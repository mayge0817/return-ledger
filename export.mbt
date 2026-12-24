///|
// Quoting handles CSV syntax. A separate text prefix guards spreadsheet cells.
// Protect literal apostrophes too, so "=A1" and "'=A1" stay distinguishable.
fn export_needs_prefix(c : Char) -> Bool {
  match c {
    '=' | '+' | '-' | '@' | '＝' | '＋' | '－' | '＠' | '\'' => true
    '\u{FEFF}' | '\u{00A0}' | '\u{3000}' => true
    _ => c <= ' ' || (c >= '\u{2000}' && c <= '\u{200F}')
  }
}

///|
fn export_id(out : StringBuilder, id : String, spreadsheet_safe : Bool) -> Unit {
  out.write_char('"')
  let mut first = true
  for c in id {
    if first && spreadsheet_safe && export_needs_prefix(c) {
      out.write_char('\'')
    }
    first = false
    if c == '"' {
      out.write_char('"')
    }
    out.write_char(c)
  }
  out.write_char('"')
}

///|
fn export_row(
  out : StringBuilder,
  line : TracedLine,
  code : String,
  quantity : Int32,
  spreadsheet_safe : Bool,
) -> Unit {
  export_id(out, line.claim.id, spreadsheet_safe)
  let mode = if line.claim.refund_only { "refund_only" } else { "return" }
  let f = line.finding
  out.write_string(",\{mode},\{line.claim.units},\{f.refunded},\{f.received},")
  out.write_string("\{code},\{quantity},")
  for i, posting in line.postings {
    if i > 0 {
      out.write_char('|')
    }
    out.write_string("\{posting.first_row}")
  }
  out.write_char(',')
  let mut first = true
  for posting in line.postings {
    for row in posting.replay_rows {
      if !first {
        out.write_char('|')
      }
      first = false
      out.write_string("\{posting.first_row}->\{row}")
    }
  }
  out.write_string("\r\n")
}

///|
/// Export validated trace lines in claim and issue order with a header and CRLF.
/// Each issue gets a record. Claim totals and evidence repeat on those records.
/// With include_balanced=true a balanced claim contributes one "balanced,0" record.
/// source_rows lists one-based first occurrences separated by |. replay_rows
/// lists first->replay pairs grouped by posting, also separated by |.
///
/// Claim IDs are always quoted. The default prefixes an apostrophe for common
/// formula starters, leading apostrophes, ASCII controls, spaces and selected
/// invisible Unicode characters. For exact IDs use spreadsheet_safe=false
/// only with a CSV consumer that treats the field as text.
pub fn export_csv(
  lines : Array[TracedLine],
  include_balanced~ : Bool = false,
  spreadsheet_safe~ : Bool = true,
) -> String {
  let out = StringBuilder()
  out.write_string(
    "claim_id,mode,authorized,refunded,received,issue_code,quantity,source_rows,replay_rows\r\n",
  )
  for line in lines {
    if include_balanced && line.finding.issues.is_empty() {
      export_row(out, line, "balanced", 0, spreadsheet_safe)
    }
    for issue in line.finding.issues {
      let (code, quantity) = match issue {
        AwaitingReceipt(n) => ("awaiting_receipt", n)
        AwaitingRefund(n) => ("awaiting_refund", n)
        ExcessReceipt(n) => ("excess_receipt", n)
        ExcessRefund(n) => ("excess_refund", n)
        UnexpectedReceipt(n) => ("unexpected_receipt", n)
      }
      export_row(out, line, code, quantity, spreadsheet_safe)
    }
  }
  out.to_string()
}

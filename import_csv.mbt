///|
/// One-based CSV record and column numbers, including the header record.
/// Deliberately omit raw input values from errors.
#derive(Eq, Debug)
pub(all) struct CsvProblem {
  record : Int32
  column : Int32
  reason : String
}

///|
fn csv_error(record : Int32, column : Int32, reason : String) -> CsvProblem {
  { record, column, reason, }
}

///|
/// Parse records without normalizing IDs, embedded newlines or spaces.
/// Quotes may open only at the beginning of a field.
fn csv_records(
  input : String,
  header : Array[String],
) -> Result[Array[Array[String]], CsvProblem] {
  let data = input.to_array()
  let mut i = if data.length() > 0 && data[0] == '\u{FEFF}' { 1 } else { 0 }
  let mut record = 1
  let rows : Array[Array[String]] = []
  while i < data.length() {
    let cells : Array[String] = []
    let mut done = false
    while !done {
      let field = StringBuilder()
      let col = cells.length() + 1
      if col > header.length() {
        return Err(csv_error(record, col, "too many fields"))
      }
      if i < data.length() && data[i] == '"' {
        i = i + 1
        let mut closed = false
        while i < data.length() {
          let c = data[i]
          i = i + 1
          if c == '"' {
            if i < data.length() && data[i] == '"' {
              i = i + 1
              field.write_char('"')
            } else {
              closed = true
              break
            }
          } else {
            field.write_char(c)
          }
        }
        if !closed {
          return Err(csv_error(record, col, "unclosed quote"))
        }
      } else {
        while i < data.length() {
          let c = data[i]
          if c == ',' || c == '\n' || c == '\r' {
            break
          }
          if c == '"' {
            return Err(csv_error(record, col, "quote in bare field"))
          }
          field.write_char(c)
          i = i + 1
        }
      }
      cells.push(field.to_string())
      if i == data.length() {
        done = true
      } else {
        let sep = data[i]
        i = i + 1
        match sep {
          ',' => ()
          '\n' => done = true
          '\r' => {
            if i < data.length() && data[i] == '\n' {
              i = i + 1
            }
            done = true
          }
          _ => return Err(csv_error(record, col, "text after closing quote"))
        }
      }
    }
    if cells.length() < header.length() {
      return Err(csv_error(record, cells.length() + 1, "missing field"))
    }
    if record == 1 {
      for n, name in header {
        if cells[n] != name {
          return Err(csv_error(1, n + 1, "unexpected header"))
        }
      }
    } else {
      rows.push(cells)
    }
    record = record + 1
  }
  if record == 1 {
    return Err(csv_error(1, 1, "missing header"))
  }
  Ok(rows)
}

///|
fn csv_units(text : String) -> Int32? {
  let mut n = 0
  for c in text {
    if c < '0' || c > '9' {
      return None
    }
    let digit = c.to_int() - '0'.to_int()
    if n > (2147483647 - digit) / 10 {
      return None
    }
    n = n * 10 + digit
  }
  if n == 0 {
    None
  } else {
    Some(n)
  }
}

///|
/// Read claim_id,units,mode. Mode is return or refund_only.
/// Call validate or reconcile after parsing to check relationships and IDs.
pub fn read_claims_csv(input : String) -> Result[Array[Claim], CsvProblem] {
  let rows = match csv_records(input, ["claim_id", "units", "mode"]) {
    Err(p) => return Err(p)
    Ok(records) => records
  }
  let claims : Array[Claim] = []
  for i, cells in rows {
    guard csv_units(cells[1]) is Some(units) else {
      return Err(csv_error(i + 2, 2, "expected positive Int32"))
    }
    let refund_only = match cells[2] {
      "return" => false
      "refund_only" => true
      _ => return Err(csv_error(i + 2, 3, "invalid return mode"))
    }
    claims.push({ id: cells[0], units, refund_only, })
  }
  Ok(claims)
}

///|
/// Read event_id,claim_id,action,units. Action is receive or refund.
pub fn read_events_csv(input : String) -> Result[Array[Event], CsvProblem] {
  let rows = match
    csv_records(input, ["event_id", "claim_id", "action", "units"]) {
    Err(p) => return Err(p)
    Ok(records) => records
  }
  let events : Array[Event] = []
  for i, cells in rows {
    let action : Action = match cells[2] {
      "receive" => Receive
      "refund" => Refund
      _ => return Err(csv_error(i + 2, 3, "invalid event action"))
    }
    guard csv_units(cells[3]) is Some(units) else {
      return Err(csv_error(i + 2, 4, "expected positive Int32"))
    }
    events.push({ id: cells[0], claim_id: cells[1], action, units, })
  }
  Ok(events)
}

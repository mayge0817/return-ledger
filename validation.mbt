///|
/// Which input array contains the reported row.
#derive(Eq, Debug)
pub(all) enum DiagnosticSource {
  Claims
  Events
}

///|
/// Positions start at one within each input array. For a repeated claim or
/// conflicting event, first_row points to the original ID in that same array.
#derive(Eq, Debug)
pub(all) struct Diagnostic {
  source : DiagnosticSource
  row : Int32
  first_row : Int32?
  problem : Problem
}

///|
fn diagnostic(
  source : DiagnosticSource,
  row : Int32,
  problem : Problem,
  first_row : Int32?,
) -> Diagnostic {
  { source, row, first_row, problem, }
}

///|
/// Collect input problems in claim order followed by event order. An empty
/// result means reconcile can run. Otherwise the first problem matches its
/// error. A row may have independent problems, such as a reused event ID
/// and an unknown claim. InvalidClaim and InvalidEvent each cover a blank
/// ID, nonpositive units, or both. A blank claim reference is unknown.
///
/// Each nonblank ID is indexed by its first occurrence, even when that row
/// has bad units. Only positive first postings to known IDs enter the overflow
/// check. Each claim and action reports its first Int32 overflow separately.
/// Exact replays add no units. No partial balances are returned.
pub fn validate(
  claims : Array[Claim],
  events : Array[Event],
) -> Array[Diagnostic] {
  let problems : Array[Diagnostic] = []
  let claim_rows : Map[String, Int32] = Map([])
  for i, claim in claims {
    let row = i + 1
    let blank = claim.id.trim().is_empty()
    if blank || claim.units <= 0 {
      problems.push(diagnostic(Claims, row, InvalidClaim(claim.id), None))
    }
    if blank {
      continue
    }
    match claim_rows.get(claim.id) {
      None => claim_rows[claim.id] = row
      Some(first) =>
        problems.push(
          diagnostic(Claims, row, RepeatedClaim(claim.id), Some(first)),
        )
    }
  }
  let event_rows : Map[String, Int32] = Map([])
  let receipts : Map[String, Int64] = Map([])
  let refunds : Map[String, Int64] = Map([])
  for i, event in events {
    let row = i + 1
    let blank = event.id.trim().is_empty()
    if blank || event.units <= 0 {
      problems.push(diagnostic(Events, row, InvalidEvent(event.id), None))
    }
    let first = event_rows.get(event.id)
    if !blank {
      match first {
        None => event_rows[event.id] = row
        Some(original) =>
          if events[original - 1] != event {
            problems.push(
              diagnostic(
                Events,
                row,
                ConflictingEvent(event.id),
                Some(original),
              ),
            )
          }
      }
    }
    if !claim_rows.contains(event.claim_id) {
      problems.push(diagnostic(Events, row, UnknownClaim(event.claim_id), None))
      continue
    }
    if blank || event.units <= 0 || first != None {
      continue
    }
    let totals = match event.action {
      Receive => receipts
      Refund => refunds
    }
    // Even Int32::MAX positive Int32 postings fit in an Int64 counter.
    let before = match totals.get(event.claim_id) {
      None => 0L
      Some(units) => units
    }
    let after = before + event.units.to_int64()
    totals[event.claim_id] = after
    if before <= 2147483647L && after > 2147483647L {
      problems.push(
        diagnostic(Events, row, QuantityOverflow(event.claim_id), None),
      )
    }
  }
  problems
}

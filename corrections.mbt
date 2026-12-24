///|
/// A full reversal of a single original posting. The reversal ID must be
/// distinct from every event ID. The target is an event ID, not a claim ID.
#derive(Eq, Debug)
pub(all) struct Void {
  id : String
  event_id : String
}

///|
/// first_row and replay_rows refer to the void input. The original posting
/// includes the removed event and all its positions in the event input.
/// Both sets of row numbers start at one.
#derive(Eq, Debug)
pub(all) struct AppliedVoid {
  request : Void
  first_row : Int32
  replay_rows : Array[Int32]
  original : Posting
}

///|
/// Pass effective_events to reconcile. Each element retains its original
/// one-based event row in source_rows at the same index. Unaffected replays
/// remain in order. The audit lists distinct voids in first-seen order.
#derive(Eq, Debug)
pub(all) struct VoidResult {
  effective_events : Array[Event]
  source_rows : Array[Int32]
  applied : Array[AppliedVoid]
}

///|
/// OriginalProblem carries the underlying claim or event validation error.
/// Other errors start with the offending void row. A second row identifies
/// the first event for VoidIdCollision or the first void for ConflictingVoid
/// and AlreadyVoided. The string is the conflicting ID, or the target event
/// ID for UnknownVoidTarget and AlreadyVoided. All rows start at one.
#derive(Eq, Debug)
pub(all) enum VoidProblem {
  OriginalProblem(Problem)
  InvalidVoid(Int32, Void)
  VoidIdCollision(Int32, Int32, String)
  ConflictingVoid(Int32, Int32, String)
  UnknownVoidTarget(Int32, String)
  AlreadyVoided(Int32, Int32, String)
}

///|
/// Validate the complete original snapshot before processing any voids.
/// Identical requests are idempotent. Distinct void IDs cannot reverse the
/// same event. A void removes every copy of its target and nothing else.
/// On error no partial result is returned. The input arrays stay intact.
/// To repeat a review, supply the original snapshot and the full void log.
pub fn apply_voids(
  claims : Array[Claim],
  events : Array[Event],
  voids : Array[Void],
) -> Result[VoidResult, VoidProblem] {
  let lines = match trace(claims, events) {
    Err(problem) => return Err(OriginalProblem(problem))
    Ok(lines) => lines
  }
  let originals : Map[String, Posting] = Map([])
  for line in lines {
    for posting in line.postings {
      originals[posting.event.id] = posting
    }
  }
  let by_id : Map[String, AppliedVoid] = Map([])
  let by_target : Map[String, Int32] = Map([])
  let applied : Array[AppliedVoid] = []
  for i, request in voids {
    let row = i + 1
    if request.id.trim().is_empty() || request.event_id.trim().is_empty() {
      return Err(InvalidVoid(row, request))
    }
    match originals.get(request.id) {
      Some(posting) =>
        return Err(VoidIdCollision(row, posting.first_row, request.id))
      None => ()
    }
    match by_id.get(request.id) {
      Some(first) => {
        if first.request != request {
          return Err(ConflictingVoid(row, first.first_row, request.id))
        }
        first.replay_rows.push(row)
        continue
      }
      None => ()
    }
    guard originals.get(request.event_id) is Some(original) else {
      return Err(UnknownVoidTarget(row, request.event_id))
    }
    match by_target.get(request.event_id) {
      Some(first) => return Err(AlreadyVoided(row, first, request.event_id))
      None => by_target[request.event_id] = row
    }
    let entry : AppliedVoid = {
      request,
      first_row: row,
      replay_rows: [],
      original,
    }
    by_id[request.id] = entry
    applied.push(entry)
  }
  let effective_events : Array[Event] = []
  let source_rows : Array[Int32] = []
  for i, event in events {
    if !by_target.contains(event.id) {
      effective_events.push(event)
      source_rows.push(i + 1)
    }
  }
  Ok({ effective_events, source_rows, applied, })
}

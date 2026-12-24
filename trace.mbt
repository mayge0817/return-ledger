///|
/// Input positions count from one. Replays are not counted in the balance.
#derive(Eq, Debug)
pub(all) struct Posting {
  event : Event
  first_row : Int32
  replay_rows : Array[Int32]
}

///|
/// The authorization, its balance and the postings that explain that balance.
#derive(Eq, Debug)
pub(all) struct TracedLine {
  claim : Claim
  finding : Finding
  postings : Array[Posting]
}

///|
/// Attach evidence to every claim in a validated snapshot. Use reconcile
/// directly for totals only. No evidence is returned for an invalid batch.
pub fn trace(
  claims : Array[Claim],
  events : Array[Event],
) -> Result[Array[TracedLine], Problem] {
  let report = match reconcile(claims, events) {
    Err(problem) => return Err(problem)
    Ok(report) => report
  }
  let lines : Array[TracedLine] = []
  let by_claim : Map[String, Array[Posting]] = Map([])
  for i, claim in claims {
    let postings : Array[Posting] = []
    by_claim[claim.id] = postings
    lines.push({ claim, finding: report.lines[i], postings, })
  }
  let by_event : Map[String, Posting] = Map([])
  for i, event in events {
    match by_event.get(event.id) {
      None => {
        let posting : Posting = { event, first_row: i + 1, replay_rows: [], }
        by_event[event.id] = posting
        by_claim[event.claim_id].push(posting)
      }
      Some(posting) => posting.replay_rows.push(i + 1)
    }
  }
  Ok(lines)
}

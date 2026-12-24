///|
/// The original validation error and the snapshot that failed first.
#derive(Eq, Debug)
pub(all) enum SnapshotProblem {
  BeforeProblem(Problem)
  AfterProblem(Problem)
}

///|
/// An authorization and its reconciled balance at one point in time.
#derive(Eq, Debug)
pub(all) struct SnapshotLine {
  claim : Claim
  finding : Finding
}

///|
/// Added and removed lines are classified by presence. For a continuing
/// claim, the kind describes the transition between the two issue lists.
/// StillFlagged and BalancedChanged both require a business value to change.
#derive(Eq, Debug)
pub(all) enum SnapshotChangeKind {
  ClaimAdded
  ClaimRemoved
  IssuesResolved
  IssuesOpened
  StillFlagged
  BalancedChanged
}

///|
/// Signed deltas are after minus before. An absent line contributes zero
/// units and no issues. A changed issue amount removes the old issue and
/// adds the new one. Unchanged issues remain visible on both full lines.
#derive(Eq, Debug)
pub(all) struct SnapshotChange {
  claim_id : String
  kind : SnapshotChangeKind
  before : SnapshotLine?
  after : SnapshotLine?
  units_delta : Int32
  received_delta : Int32
  refunded_delta : Int32
  issues_added : Array[Issue]
  issues_removed : Array[Issue]
}

///|
fn snapshot_index(
  claims : Array[Claim],
  events : Array[Event],
) -> Result[Map[String, SnapshotLine], Problem] {
  let report = match reconcile(claims, events) {
    Err(problem) => return Err(problem)
    Ok(report) => report
  }
  let lines : Map[String, SnapshotLine] = Map([])
  // The claim order guarantee applies only within this call to reconcile.
  for i, claim in claims {
    lines[claim.id] = { claim, finding: report.lines[i], }
  }
  Ok(lines)
}

///|
fn snapshot_values(line : SnapshotLine?) -> (Int32, Int32, Int32, Array[Issue]) {
  match line {
    None => (0, 0, 0, [])
    Some(row) =>
      (
        row.claim.units,
        row.finding.received,
        row.finding.refunded,
        row.finding.issues,
      )
  }
}

///|
fn snapshot_issue_difference(
  issues : Array[Issue],
  other : Array[Issue],
) -> Array[Issue] {
  let result : Array[Issue] = []
  for issue in issues {
    if !other.contains(issue) {
      result.push(issue)
    }
  }
  result
}

///|
/// Compare two complete snapshots by exact claim ID. Validate the earlier
/// snapshot first and return no changes if either input is invalid.
/// Only changes to authorizations, balances or issues are reported, sorted
/// by claim ID. Event order, replay counts and posting IDs are ignored
/// once each snapshot has passed reconciliation.
pub fn compare_snapshots(
  before_claims : Array[Claim],
  before_events : Array[Event],
  after_claims : Array[Claim],
  after_events : Array[Event],
) -> Result[Array[SnapshotChange], SnapshotProblem] {
  let previous = match snapshot_index(before_claims, before_events) {
    Err(problem) => return Err(BeforeProblem(problem))
    Ok(lines) => lines
  }
  let current = match snapshot_index(after_claims, after_events) {
    Err(problem) => return Err(AfterProblem(problem))
    Ok(lines) => lines
  }
  let ids : Array[String] = []
  for claim in before_claims {
    ids.push(claim.id)
  }
  for claim in after_claims {
    if !previous.contains(claim.id) {
      ids.push(claim.id)
    }
  }
  ids.sort()
  let changes : Array[SnapshotChange] = []
  for claim_id in ids {
    let before = previous.get(claim_id)
    let after = current.get(claim_id)
    if before == after {
      continue
    }
    let (old_units, old_received, old_refunded, old_issues) = snapshot_values(
      before,
    )
    let (new_units, new_received, new_refunded, new_issues) = snapshot_values(
      after,
    )
    let kind : SnapshotChangeKind = match (before, after) {
      (None, _) => ClaimAdded
      (_, None) => ClaimRemoved
      (Some(_), Some(_)) =>
        match (old_issues.is_empty(), new_issues.is_empty()) {
          (false, true) => IssuesResolved
          (true, false) => IssuesOpened
          (false, false) => StillFlagged
          (true, true) => BalancedChanged
        }
    }
    changes.push({
      claim_id,
      kind,
      before,
      after,
      units_delta: new_units - old_units,
      received_delta: new_received - old_received,
      refunded_delta: new_refunded - old_refunded,
      issues_added: snapshot_issue_difference(new_issues, old_issues),
      issues_removed: snapshot_issue_difference(old_issues, new_issues),
    })
  }
  Ok(changes)
}

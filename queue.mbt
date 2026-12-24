///|
/// Pending means only missing receipts or refunds. Any excess or unexpected
/// receipt makes the line a Discrepancy, even if another action is pending.
#derive(Eq, Debug)
pub(all) enum ReviewKind {
  Pending
  Discrepancy
}

///|
/// Keep all issues and original postings together for one authorization.
#derive(Eq, Debug)
pub(all) struct ReviewItem {
  line : TracedLine
  kind : ReviewKind
  due_day : Int32?
}

///|
/// Unmatched IDs are deadline keys absent from the entire input snapshot.
/// A balanced line is known even though it does not enter any review group.
#derive(Eq, Debug)
pub(all) struct ReviewQueue {
  overdue : Array[ReviewItem]
  due_today : Array[ReviewItem]
  upcoming : Array[ReviewItem]
  undated : Array[ReviewItem]
  unmatched_due_ids : Array[String]
}

///|
fn review_kind(issues : Array[Issue]) -> ReviewKind {
  for issue in issues {
    match issue {
      ExcessReceipt(_) | ExcessRefund(_) | UnexpectedReceipt(_) =>
        return Discrepancy
      AwaitingReceipt(_) | AwaitingRefund(_) => ()
    }
  }
  Pending
}

///|
fn compare_review_items(left : ReviewItem, right : ReviewItem) -> Int32 {
  let by_day = match (left.due_day, right.due_day) {
    (Some(a), Some(b)) => a.compare(b)
    (Some(_), None) => -1
    (None, Some(_)) => 1
    (None, None) => 0
  }
  if by_day == 0 {
    left.line.claim.id.compare(right.line.claim.id)
  } else {
    by_day
  }
}

///|
/// Group unresolved lines from one trace snapshot. Supply as_of and due_days
/// as business day numbers on the same calendar. No dates are inferred.
/// Groups sort by ascending deadline, then by claim ID, regardless of kind.
/// Undated lines and unmatched keys sort by ID. The first occurrence of each
/// claim ID is used if a trace line is supplied more than once.
pub fn review_queue(
  lines : Array[TracedLine],
  as_of : Int32,
  due_days~ : Map[String, Int32] = Map([]),
) -> ReviewQueue {
  let queue : ReviewQueue = {
    overdue: [],
    due_today: [],
    upcoming: [],
    undated: [],
    unmatched_due_ids: [],
  }
  let known : Map[String, Bool] = Map([])
  for line in lines {
    let id = line.claim.id
    if known.contains(id) {
      continue
    }
    known[id] = true
    if line.finding.issues.is_empty() {
      continue
    }
    let item : ReviewItem = {
      line,
      kind: review_kind(line.finding.issues),
      due_day: due_days.get(id),
    }
    match item.due_day {
      None => queue.undated.push(item)
      Some(day) =>
        if day < as_of {
          queue.overdue.push(item)
        } else if day == as_of {
          queue.due_today.push(item)
        } else {
          queue.upcoming.push(item)
        }
    }
  }
  for id, _day in due_days {
    if !known.contains(id) {
      queue.unmatched_due_ids.push(id)
    }
  }
  queue.overdue.sort_by(compare_review_items)
  queue.due_today.sort_by(compare_review_items)
  queue.upcoming.sort_by(compare_review_items)
  queue.undated.sort_by(compare_review_items)
  queue.unmatched_due_ids.sort()
  queue
}

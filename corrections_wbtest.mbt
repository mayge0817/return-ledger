///|
fn void_request(id : String, event_id : String) -> Void {
  { id, event_id, }
}

///|
test "void all copies of a posting while preserving identical units under other IDs" {
  let claims = [order("A", 1), order("B", 1, only=true)]
  let bad = ev("scan:1", "A", Receive, 1)
  let good = ev("scan:2", "A", Receive, 1)
  let paid = ev("pay:1", "A", Refund, 1)
  let reversed = ev("pay:2", "B", Refund, 1)
  let events = [bad, good, paid, reversed, bad, good, reversed, bad]
  let a = void_request("v:1", "scan:1")
  let b = void_request("v:2", "pay:2")
  let requests = [b, a, b, a, b]
  guard apply_voids(claims, events, requests) is Ok(result) else {
    fail("valid void log")
  }
  assert_true(result.effective_events == [good, paid, good])
  assert_true(result.source_rows == [2, 3, 6])
  assert_true(result.applied.length() == 2)
  let first = result.applied[0]
  assert_true(first.request == b && first.first_row == 1)
  assert_true(first.replay_rows == [3, 5])
  assert_true(first.original.event == reversed)
  assert_true(
    first.original.first_row == 4 && first.original.replay_rows == [7],
  )
  let second = result.applied[1]
  assert_true(second.request == a && second.first_row == 2)
  assert_true(second.replay_rows == [4])
  assert_true(second.original.event == bad)
  assert_true(
    second.original.first_row == 1 && second.original.replay_rows == [5, 8],
  )
  guard reconcile(claims, result.effective_events) is Ok(report) else {
    fail("remaining rows must reconcile")
  }
  assert_true(report.replays == 1 && report.lines[0].issues.is_empty())
  assert_true(report.lines[1].issues == [AwaitingRefund(1)])
  assert_true(events == [bad, good, paid, reversed, bad, good, reversed, bad])
  assert_true(requests == [b, a, b, a, b])
  assert_true(apply_voids(claims, events, requests) == Ok(result))
}

///|
test "empty void logs return an independent array and all original positions" {
  let a = ev("r", "A", Receive, 1)
  let events = [a, a]
  guard apply_voids([order("A", 1)], events, []) is Ok(result) else {
    fail("no corrections")
  }
  assert_true(result.applied.is_empty())
  assert_true(result.source_rows == [1, 2])
  assert_true(result.effective_events == events)
  result.effective_events.push(ev("p", "A", Refund, 1))
  assert_true(events == [a, a])
}

///|
test "a full reversal preserves the claim and its missing quantities" {
  let claims = [order("A", 2)]
  let a = ev("r", "A", Receive, 2)
  let request = void_request("v", "r")
  guard apply_voids(claims, [a, a], [request, request]) is Ok(result) else {
    fail("valid full reversal")
  }
  assert_true(
    result.effective_events.is_empty() && result.source_rows.is_empty(),
  )
  assert_true(result.applied.length() == 1)
  guard reconcile(claims, result.effective_events) is Ok(report) else {
    fail("unposted claim")
  }
  assert_true(report.lines[0].issues == [AwaitingReceipt(2), AwaitingRefund(2)])
}

///|
test "void IDs and targets must be nonblank and resolve to original events" {
  let claims = [order("A", 1)]
  let events = [ev("r", "A", Receive, 1)]
  let one = void_request("v", "r")
  for invalid in [void_request(" ", "r"), void_request("x", "")] {
    assert_true(
      apply_voids(claims, events, [one, invalid]) ==
      Err(InvalidVoid(2, invalid)),
    )
  }
  for target in ["R", "v", "A"] {
    assert_true(
      apply_voids(claims, events, [one, void_request("x", target)]) ==
      Err(UnknownVoidTarget(2, target)),
    )
  }
}

///|
test "distinguish reused void IDs, event ID collisions and double reversals" {
  let claims = [order("A", 1)]
  let events = [ev("r", "A", Receive, 1), ev("p", "A", Refund, 1)]
  let one = void_request("v", "r")
  assert_true(
    apply_voids(claims, events, [one, one, void_request("v", "p")]) ==
    Err(ConflictingVoid(3, 1, "v")),
  )
  assert_true(
    apply_voids(claims, events, [one, one, void_request("other", "r")]) ==
    Err(AlreadyVoided(3, 1, "r")),
  )
  assert_true(
    apply_voids(claims, events, [void_request("p", "r")]) ==
    Err(VoidIdCollision(1, 2, "p")),
  )
  assert_true(
    apply_voids(claims, events, [void_request("r", "r")]) ==
    Err(VoidIdCollision(1, 1, "r")),
  )
}

///|
test "voids never conceal conflicting payloads or misassigned event IDs" {
  let claims = [order("A", 1), order("B", 1)]
  let first = ev("r", "A", Receive, 1)
  let requests = [void_request("v", "r")]
  for
    conflict in [
      ev("r", "A", Receive, 2),
      ev("r", "A", Refund, 1),
      ev("r", "B", Receive, 1),
    ] {
    assert_true(
      apply_voids(claims, [first, conflict], requests) ==
      Err(OriginalProblem(ConflictingEvent("r"))),
    )
  }
}

///|
test "original validation takes priority even if a reversal could hide the error" {
  let a = order("A", 1)
  let request = void_request("v", "r")
  let bad = ev("r", "A", Refund, 0)
  assert_true(
    apply_voids([a], [bad], [request]) ==
    Err(OriginalProblem(InvalidEvent("r"))),
  )
  assert_true(
    apply_voids([], [ev("r", "X", Refund, 1)], [request]) ==
    Err(OriginalProblem(UnknownClaim("X"))),
  )
  assert_true(
    apply_voids([a, a], [], [request]) ==
    Err(OriginalProblem(RepeatedClaim("A"))),
  )
  let events = [ev("x", "A", Refund, 2147483647), ev("r", "A", Refund, 1)]
  assert_true(
    apply_voids([a], events, [request]) ==
    Err(OriginalProblem(QuantityOverflow("A"))),
  )
}

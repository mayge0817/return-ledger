///|
test "snapshot comparison ignores row positions, replays and equivalent postings" {
  let a = order("A", 3)
  let b = order("B", 1, only=true)
  let scan = ev("scan", "A", Receive, 2)
  let pay = ev("pay", "B", Refund, 1)
  assert_true(compare_snapshots([], [], [], []) == Ok([]))
  assert_true(
    compare_snapshots([a, b], [scan, pay], [b, a], [pay, scan, pay]) == Ok([]),
  )
  let split = [ev("s1", "A", Receive, 1), ev("s2", "A", Receive, 1), pay]
  assert_true(compare_snapshots([a, b], [scan, pay], [b, a], split) == Ok([]))
}

///|
test "presence changes retain full lines and sort by ID across input permutations" {
  let a = order("A", 2)
  let b = order("B", 1, only=true)
  let c = order("C", 3)
  let old_scan = ev("old", "C", Receive, 2)
  let new_pay = ev("new", "A", Refund, 2)
  let diff = compare_snapshots([c, b], [old_scan], [b, a], [new_pay])
  assert_true(diff == compare_snapshots([b, c], [old_scan], [a, b], [new_pay]))
  guard diff is Ok(rows) else { fail("valid snapshots") }
  assert_true(rows.length() == 2)
  let added = rows[0]
  assert_true(added.claim_id == "A" && added.kind == ClaimAdded)
  assert_true(added.before == None && added.units_delta == 2)
  guard added.after is Some(new_line) else { fail("missing added line") }
  assert_true(new_line.claim == a && new_line.finding.refunded == 2)
  assert_true(added.received_delta == 0 && added.refunded_delta == 2)
  assert_true(added.issues_added == [AwaitingReceipt(2)])
  assert_true(added.issues_removed.is_empty())
  let removed = rows[1]
  assert_true(removed.claim_id == "C" && removed.kind == ClaimRemoved)
  assert_true(removed.after == None && removed.units_delta == -3)
  guard removed.before is Some(old_line) else { fail("missing removed line") }
  assert_true(old_line.claim == c && old_line.finding.received == 2)
  assert_true(removed.received_delta == -2 && removed.refunded_delta == 0)
  assert_true(removed.issues_removed == [AwaitingReceipt(1), AwaitingRefund(3)])
  assert_true(removed.issues_added.is_empty())
}

///|
test "snapshot reversal swaps opened and resolved issues without netting lines" {
  let a = order("A", 1)
  let b = order("B", 1)
  let old = [ev("r", "B", Receive, 1), ev("f", "B", Refund, 1)]
  let now = [ev("r", "A", Receive, 1), ev("f", "A", Refund, 1)]
  guard compare_snapshots([b, a], old, [a, b], now) is Ok(rows) else {
    fail("valid snapshots")
  }
  assert_true(rows.length() == 2)
  assert_true(rows[0].claim_id == "A" && rows[0].kind == IssuesResolved)
  assert_true(rows[0].issues_removed == [AwaitingReceipt(1), AwaitingRefund(1)])
  assert_true(rows[0].issues_added.is_empty())
  assert_true(rows[0].received_delta == 1 && rows[0].refunded_delta == 1)
  assert_true(rows[1].claim_id == "B" && rows[1].kind == IssuesOpened)
  assert_true(rows[1].issues_added == rows[0].issues_removed)
  assert_true(rows[1].issues_removed.is_empty())
  assert_true(rows[1].received_delta == -1 && rows[1].refunded_delta == -1)
}

///|
test "ongoing discrepancies report only changed issue amounts" {
  let claims = [order("A", 3)]
  let scan = ev("r", "A", Receive, 1)
  guard compare_snapshots(claims, [], claims, [scan, scan]) is Ok(rows) else {
    fail("valid snapshots")
  }
  assert_true(rows.length() == 1 && rows[0].kind == StillFlagged)
  assert_true(rows[0].units_delta == 0 && rows[0].received_delta == 1)
  assert_true(rows[0].issues_removed == [AwaitingReceipt(3)])
  assert_true(rows[0].issues_added == [AwaitingReceipt(2)])
  guard rows[0].after is Some(line) else { fail("expected current line") }
  assert_true(line.finding.issues == [AwaitingReceipt(2), AwaitingRefund(3)])
}

///|
test "a policy change can alter issues without a single posting change" {
  let claims = [order("A", 1)]
  let amended = [order("A", 1, only=true)]
  let events = [ev("r", "A", Receive, 1), ev("f", "A", Refund, 1)]
  guard compare_snapshots(claims, events, amended, events) is Ok(rows) else {
    fail("valid policy change")
  }
  assert_true(rows.length() == 1 && rows[0].kind == IssuesOpened)
  assert_true(rows[0].issues_added == [UnexpectedReceipt(1)])
  assert_true(rows[0].units_delta == 0 && rows[0].received_delta == 0)
  assert_true(rows[0].refunded_delta == 0)
}

///|
test "balanced amendments retain quantity changes and extreme signed counts" {
  let big = order("A", 2147483647)
  let small = order("A", 1, only=true)
  let old = [
    ev("r", "A", Receive, 2147483647),
    ev("f", "A", Refund, 2147483647),
  ]
  let now = [ev("f", "A", Refund, 1)]
  guard compare_snapshots([big], old, [small], now) is Ok(rows) else {
    fail("valid snapshots")
  }
  assert_true(rows.length() == 1 && rows[0].kind == BalancedChanged)
  assert_true(rows[0].units_delta == -2147483646)
  assert_true(rows[0].received_delta == -2147483647)
  assert_true(rows[0].refunded_delta == -2147483646)
  assert_true(
    rows[0].issues_added.is_empty() && rows[0].issues_removed.is_empty(),
  )
}

///|
test "snapshot validation preserves the failing side and the exact problem" {
  let a = order("A", 2)
  let first = ev("p", "A", Refund, 1)
  let conflict = ev("p", "A", Refund, 2)
  assert_true(
    compare_snapshots([a], [first, conflict], [a], [first]) ==
    Err(BeforeProblem(ConflictingEvent("p"))),
  )
  assert_true(
    compare_snapshots([a], [first], [], [first]) ==
    Err(AfterProblem(UnknownClaim("A"))),
  )
  assert_true(
    compare_snapshots([a, a], [], [order("B", 0)], []) ==
    Err(BeforeProblem(RepeatedClaim("A"))),
  )
  let too_many = [first, ev("q", "A", Refund, 2147483647)]
  assert_true(
    compare_snapshots([], [], [a], too_many) ==
    Err(AfterProblem(QuantityOverflow("A"))),
  )
}

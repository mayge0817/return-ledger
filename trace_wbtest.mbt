///|
test "evidence separates two lines of the same return and marks repeated scans" {
  let claims = [order("R/1", 2), order("R/2", 1, only=true)]
  let scan = ev("warehouse:100", "R/1", Receive, 1)
  let pay = ev("refund:100", "R/2", Refund, 1)
  let events = [pay, scan, pay, ev("refund:101", "R/1", Refund, 2), scan, scan]
  guard trace(claims, events) is Ok(lines) else { fail("valid batch") }
  assert_true(lines.length() == 2)
  assert_true(lines[0].claim == claims[0])
  assert_true(lines[0].finding.issues == [AwaitingReceipt(1)])
  assert_true(lines[0].postings.length() == 2)
  assert_true(lines[0].postings[0].event == scan)
  assert_true(lines[0].postings[0].first_row == 2)
  assert_true(lines[0].postings[0].replay_rows == [5, 6])
  assert_true(lines[0].postings[1].first_row == 4)
  assert_true(lines[1].postings.length() == 1)
  assert_true(lines[1].postings[0].first_row == 1)
  assert_true(lines[1].postings[0].replay_rows == [3])
  assert_true(lines[1].finding.issues.is_empty())
}

///|
test "unposted claims retain both the expected quantity and empty evidence" {
  guard trace([order("R/1", 5)], []) is Ok(lines) else { fail("valid batch") }
  assert_true(lines[0].postings.is_empty())
  assert_true(lines[0].claim.units == 5)
  assert_true(
    lines[0].finding.issues == [AwaitingReceipt(5), AwaitingRefund(5)],
  )
  assert_true(trace([], []) == Ok([]))
}

///|
test "same event ID cannot be reassigned to a different action or line" {
  let claims = [order("A", 1), order("B", 1)]
  let original = ev("record", "A", Receive, 1)
  for changed in [ev("record", "A", Refund, 1), ev("record", "B", Receive, 1)] {
    assert_true(
      trace(claims, [original, changed]) == Err(ConflictingEvent("record")),
    )
  }
}

///|
test "evidence propagates invalid inputs instead of returning a partial report" {
  let claims = [order("A", 1)]
  let first = ev("valid", "A", Receive, 1)
  assert_true(
    trace(claims, [first, ev("r", "B", Receive, 1)]) == Err(UnknownClaim("B")),
  )
  assert_true(
    trace(claims, [first, ev(" ", "A", Refund, 1)]) == Err(InvalidEvent(" ")),
  )
  assert_true(
    trace(claims, [first, ev("z", "A", Receive, 0)]) == Err(InvalidEvent("z")),
  )
  assert_true(
    trace(claims, [first, ev("x", "A", Receive, 2147483647)]) ==
    Err(QuantityOverflow("A")),
  )
}

///|
test "rows in a trace account for every input exactly once" {
  let claims = [order("A", 2), order("B", 1)]
  let one = ev("A1", "A", Receive, 1)
  let two = ev("A2", "A", Refund, 2)
  let three = ev("B1", "B", Receive, 1)
  let events = [three, one, three, two, two, one, three]
  guard trace(claims, events) is Ok(lines) else { fail("valid batch") }
  guard reconcile(claims, events) is Ok(report) else { fail("valid snapshot") }
  let positions : Map[Int32, String] = Map([])
  let mut repeats = 0
  for i, line in lines {
    assert_true(line.finding == report.lines[i])
    for posting in line.postings {
      let rows = [posting.first_row]
      for row in posting.replay_rows {
        repeats = repeats + 1
        rows.push(row)
      }
      for row in rows {
        assert_true(!positions.contains(row))
        positions[row] = posting.event.id
        assert_true(events[row - 1] == posting.event)
      }
    }
  }
  assert_true(positions.length() == events.length())
  assert_true(repeats == report.replays)
}

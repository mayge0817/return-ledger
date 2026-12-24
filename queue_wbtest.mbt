///|
fn review_ids(items : Array[ReviewItem]) -> Array[String] {
  items.map(item => item.line.claim.id)
}

///|
test "deadlines use the caller's day and match even balanced authorizations" {
  let claims = [
    order("C", 1),
    order("B", 1),
    order("A", 1),
    order("D", 1),
    order("E", 1),
    order("F", 1),
    order("G", 1),
    order("done", 1, only=true),
  ]
  let events = [ev("pay", "done", Refund, 1), ev("over", "C", Refund, 2)]
  guard trace(claims, events) is Ok(lines) else { fail("valid snapshot") }
  let days = Map([
    ("missing-2", 1),
    ("C", 8),
    ("A", 8),
    ("B", 6),
    ("D", 9),
    ("E", 12),
    ("F", 10),
    ("done", 3),
    ("missing-1", 16),
  ])
  let queue = review_queue(lines, 9, due_days=days)
  assert_true(review_ids(queue.overdue) == ["B", "A", "C"])
  assert_true(queue.overdue[1].kind == Pending)
  assert_true(queue.overdue[2].kind == Discrepancy)
  assert_true(review_ids(queue.due_today) == ["D"])
  assert_true(queue.due_today[0].due_day == Some(9))
  assert_true(review_ids(queue.upcoming) == ["F", "E"])
  assert_true(review_ids(queue.undated) == ["G"])
  assert_true(queue.undated[0].due_day == None)
  assert_true(queue.unmatched_due_ids == ["missing-1", "missing-2"])
  let later = review_queue(lines, 10, due_days=days)
  assert_true(review_ids(later.overdue) == ["B", "A", "C", "D"])
  assert_true(review_ids(later.due_today) == ["F"])
  assert_true(review_ids(later.upcoming) == ["E"])
  assert_true(lines[0].claim.id == "C")
}

///|
test "one entry preserves both issues and the original event evidence" {
  let claims = [
    order("D", 2, only=true),
    order("C", 1),
    order("B", 1),
    order("A", 2),
  ]
  let scan = ev("scan", "D", Receive, 1)
  let events = [
    scan,
    ev("excess", "B", Receive, 2),
    ev("pay", "C", Refund, 2),
    scan,
  ]
  guard trace(claims, events) is Ok(lines) else { fail("valid snapshot") }
  let repeated = [lines[0], lines[1], lines[2], lines[3], lines[0]]
  let queue = review_queue(repeated, 100)
  assert_true(queue.overdue.is_empty())
  assert_true(queue.due_today.is_empty())
  assert_true(queue.upcoming.is_empty())
  assert_true(queue.unmatched_due_ids.is_empty())
  let items = queue.undated
  assert_true(review_ids(items) == ["A", "B", "C", "D"])
  assert_true(items[0].kind == Pending)
  assert_true(
    items[0].line.finding.issues == [AwaitingReceipt(2), AwaitingRefund(2)],
  )
  assert_true(items[1].kind == Discrepancy)
  assert_true(items[2].kind == Discrepancy)
  assert_true(
    items[2].line.finding.issues == [AwaitingReceipt(1), ExcessRefund(1)],
  )
  assert_true(items[3].kind == Discrepancy)
  assert_true(
    items[3].line.finding.issues == [UnexpectedReceipt(1), AwaitingRefund(2)],
  )
  assert_true(items[3].line == lines[0])
  assert_true(items[3].line.postings[0].replay_rows == [4])
}

///|
test "zero and negative day numbers are real dates and never mean undated" {
  let claims = [order("B", 1), order("A", 1), order("C", 1), order("D", 1)]
  guard trace(claims, []) is Ok(lines) else { fail("valid snapshot") }
  let days = Map([("D", 2147483647), ("C", -1), ("B", 0), ("A", 0)])
  let queue = review_queue(lines, 0, due_days=days)
  assert_true(review_ids(queue.overdue) == ["C"])
  assert_true(review_ids(queue.due_today) == ["A", "B"])
  assert_true(review_ids(queue.upcoming) == ["D"])
  assert_true(queue.undated.is_empty())
  let empty = review_queue([], 0, due_days=days)
  assert_true(empty.unmatched_due_ids == ["A", "B", "C", "D"])
}

///|
fn order(id : String, units : Int32, only~ : Bool = false) -> Claim {
  { id, units, refund_only: only, }
}

///|
fn ev(id : String, claim_id : String, action : Action, units : Int32) -> Event {
  { id, claim_id, action, units, }
}

///|
test "one parcel, separate claims and split receipts" {
  let claims = [order("A", 3), order("B", 1)]
  let sales = [
    ev("box:1", "A", Receive, 1),
    ev("box:2", "B", Receive, 1),
    ev("box:3", "A", Receive, 2),
    ev("pay:1", "A", Refund, 3),
  ]
  guard reconcile(claims, sales) is Ok(r) else { fail("valid receipt") }
  assert_true(r.lines[0].issues.is_empty())
  assert_true(r.lines[1].issues == [AwaitingRefund(1)])
  assert_true(r.lines[1].claim_id == "B")
}

///|
test "refund only must not be reported missing stock" {
  let c = order("A", 2, only=true)
  let e = ev("paid", "A", Refund, 2)
  guard reconcile([c], [e, e]) is Ok(r) else { fail("valid replay") }
  assert_true(r.lines[0].issues.is_empty() && r.replays == 1)
}

///|
test "a refund-only receipt goes to review" {
  let c = order("A", 1, only=true)
  guard reconcile([c], [ev("r", "A", Receive, 2)]) is Ok(r) else {
    fail("valid")
  }
  assert_true(r.lines[0].issues == [UnexpectedReceipt(2), AwaitingRefund(1)])
}

///|
test "over-refund cannot net against missing stock" {
  let events = [ev("r", "A", Receive, 1), ev("f", "A", Refund, 4)]
  guard reconcile([order("A", 3)], events) is Ok(r) else { fail("valid") }
  assert_true(r.lines[0].issues == [AwaitingReceipt(2), ExcessRefund(1)])
}

///|
test "new payload under an existing event ID fails closed" {
  let a = ev("same", "A", Receive, 1)
  let b = ev("same", "A", Receive, 2)
  assert_true(
    reconcile([order("A", 1)], [a, b]) == Err(ConflictingEvent("same")),
  )
}

///|
test "reject unassigned receipt" {
  assert_true(
    reconcile([], [ev("r", "Z", Receive, 5)]) == Err(UnknownClaim("Z")),
  )
}

///|
test "reject missing IDs, negative units, repeated claims" {
  let c = order("A", 1)
  assert_true(reconcile([c, c], []) == Err(RepeatedClaim("A")))
  assert_true(reconcile([order(" ", 1)], []) == Err(InvalidClaim(" ")))
  assert_true(
    reconcile([c], [ev("e", "A", Receive, -1)]) == Err(InvalidEvent("e")),
  )
  assert_true(reconcile([order("A", 0)], []) == Err(InvalidClaim("A")))
}

///|
test "no wraparound on repeated positive increments" {
  for kind in [Receive, Refund] {
    let events = [ev("e1", "A", kind, 2147483647), ev("e2", "A", kind, 1)]
    assert_true(
      reconcile([order("A", 1)], events) == Err(QuantityOverflow("A")),
    )
  }
}

///|
test "receipt first and refund first agree across partial counts" {
  for n in 1..<9 {
    for q in 1..<12 {
      let c = order("A", n)
      let a = ev("a", "A", Receive, q)
      let b = ev("b", "A", Refund, n)
      let r = reconcile([c], [a, b])
      assert_true(r == reconcile([c], [b, a]))
      guard r is Ok(report) else { fail("valid") }
      let expected : Array[Issue] = if n == q {
        []
      } else if n < q {
        [ExcessReceipt(q - n)]
      } else {
        [AwaitingReceipt(n - q)]
      }
      assert_true(report.lines[0].issues == expected)
    }
  }
}

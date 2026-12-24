///|
test "collect independent row problems and preserve each original ID position" {
  let claims = [order(" ", 1), order("B", 0), order("A", 3), order("B", -1)]
  let scan = ev("one", "A", Receive, 1)
  let events = [
    scan,
    scan,
    ev("one", "missing", Refund, 0),
    ev("one", "B", Receive, 2),
    ev("", "", Refund, 1),
    ev("other", "B", Refund, 1),
  ]
  let errors = validate(claims, events)
  assert_true(errors.length() == 10)
  assert_true(errors[0] == diagnostic(Claims, 1, InvalidClaim(" "), None))
  assert_true(errors[1] == diagnostic(Claims, 2, InvalidClaim("B"), None))
  assert_true(errors[2] == diagnostic(Claims, 4, InvalidClaim("B"), None))
  assert_true(errors[3].source == Claims && errors[3].row == 4)
  assert_true(errors[3].first_row == Some(2))
  assert_true(errors[3].problem == RepeatedClaim("B"))
  assert_true(errors[4] == diagnostic(Events, 3, InvalidEvent("one"), None))
  assert_true(errors[5].source == Events && errors[5].row == 3)
  assert_true(errors[5].first_row == Some(1))
  assert_true(errors[5].problem == ConflictingEvent("one"))
  assert_true(errors[6] == diagnostic(Events, 3, UnknownClaim("missing"), None))
  assert_true(
    errors[7] == diagnostic(Events, 4, ConflictingEvent("one"), Some(1)),
  )
  assert_true(errors[8] == diagnostic(Events, 5, InvalidEvent(""), None))
  assert_true(errors[9] == diagnostic(Events, 5, UnknownClaim(""), None))
}

///|
test "overflow is local to an action and a claim, and counts first postings only" {
  let claims = [order("A", 1), order("B", 1)]
  let scan = ev("scan", "A", Receive, 2147483647)
  let events = [
    scan,
    scan,
    ev("scan", "A", Receive, 1),
    ev("bad", "A", Receive, -1),
    ev("pay", "A", Refund, 2147483647),
    ev("add", "A", Receive, 1),
    ev("more", "A", Receive, 2),
    ev("extra", "A", Refund, 1),
    ev("b1", "B", Receive, 2147483646),
    ev("b2", "B", Receive, 1),
    ev("b3", "B", Receive, 1),
  ]
  let expected = [
    diagnostic(Events, 3, ConflictingEvent("scan"), Some(1)),
    diagnostic(Events, 4, InvalidEvent("bad"), None),
    diagnostic(Events, 6, QuantityOverflow("A"), None),
    diagnostic(Events, 8, QuantityOverflow("A"), None),
    diagnostic(Events, 11, QuantityOverflow("B"), None),
  ]
  assert_true(validate(claims, events) == expected)
}

///|
test "legitimate replays and business findings are valid inputs" {
  let claims = [order("A", 1, only=true), order("B", 2)]
  let scan = ev("scan", "A", Receive, 2147483647)
  let pay = ev("pay", "A", Refund, 2147483647)
  assert_true(validate([], []).is_empty())
  assert_true(validate(claims, [scan, pay, scan, pay]).is_empty())
}

///|
test "validation agrees with reconcile on success and the first failure" {
  let a = order("A", 1)
  let batches : Array[Array[Claim]] = [
    [],
    [a],
    [a, a],
    [a, order("A", -1)],
    [order(" ", 1), a],
  ]
  let pool = [
    ev("x", "A", Receive, 2147483647),
    ev("x", "A", Refund, 1),
    ev("x", "B", Receive, 1),
    ev("y", "A", Receive, 1),
    ev("x", "A", Receive, 0),
    ev(" ", "A", Refund, 1),
    ev("z", "", Refund, 1),
  ]
  for claims in batches {
    for left in pool {
      for right in pool {
        let events = [left, right]
        let errors = validate(claims, events)
        match reconcile(claims, events) {
          Ok(_) => assert_true(errors.is_empty())
          Err(problem) =>
            assert_true(!errors.is_empty() && errors[0].problem == problem)
        }
      }
    }
  }
}

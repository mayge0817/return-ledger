///|
test "UTF8 BOM, escaped quote, CRLF, non-BMP text and a split return" {
  let input = "\u{FEFF}claim_id,units,mode\r\n\"衣,服\"\"🧵\",03,return\r\n002,1,refund_only"
  let events = "event_id,claim_id,action,units\n\"scan\n1\",\"衣,服\"\"🧵\",receive,2\nx,002,refund,1\n"
  guard read_claims_csv(input) is Ok(c) else { fail("claims") }
  guard read_events_csv(events) is Ok(e) else { fail("events") }
  assert_true(c[0].id == "衣,服\"🧵" && c[1].id == "002")
  assert_true(e[0].id == "scan\n1")
  guard reconcile(c, e) is Ok(report) else { fail("snapshot") }
  assert_true(report.lines[0].issues == [AwaitingReceipt(1), AwaitingRefund(3)])
  assert_true(report.lines[1].issues.is_empty())
}

///|
test "header must be complete and ordered" {
  assert_true(read_claims_csv("claim_id,units,mode\r\n") == Ok([]))
  assert_true(read_events_csv("") == Err(csv_error(1, 1, "missing header")))
  assert_true(
    read_claims_csv("claim_id,mode,units") ==
    Err(csv_error(1, 2, "unexpected header")),
  )
  assert_true(
    read_claims_csv("claim_id,units,mode\nA,1") ==
    Err(csv_error(2, 3, "missing field")),
  )
  assert_true(
    read_claims_csv("claim_id,units,mode\nA,1,return,") ==
    Err(csv_error(2, 4, "too many fields")),
  )
}

///|
test "malformed fields cannot silently shift events" {
  let head = "event_id,claim_id,action,units\n"
  for bad in ["a,\"c,receive,1", "a,\"b\"c,receive,1", "a,b\",receive,1"] {
    guard read_events_csv(head + bad) is Err(err) else { fail("bad quote") }
    assert_true(err.record == 2 && err.column == 2)
  }
  assert_true(
    read_events_csv(head + "e,c,pay,1") ==
    Err(csv_error(2, 3, "invalid event action")),
  )
  assert_true(
    read_claims_csv("claim_id,units,mode\na,1,") ==
    Err(csv_error(2, 3, "invalid return mode")),
  )
}

///|
test "quantity bounds and strict positive decimal only" {
  let head = "event_id,claim_id,action,units\nx,a,refund,"
  for
    bad in ["-1", "+1", "1.0", "0", "", " ", "2147483648", "900000000000000000"] {
    assert_true(
      read_events_csv(head + bad) ==
      Err(csv_error(2, 4, "expected positive Int32")),
    )
  }
  assert_true(
    read_events_csv(head + "2147483647") ==
    Ok([ev("x", "a", Refund, 2147483647)]),
  )
}

///|
fn export_expected_header() -> String {
  "claim_id,mode,authorized,refunded,received,issue_code,quantity,source_rows,replay_rows\r\n"
}

///|
test "CSV keeps both discrepancies and groups replays with their original rows" {
  let claims = [order("B", 3), order("A", 2, only=true)]
  let scan = ev("s", "B", Receive, 1)
  let pay = ev("p", "B", Refund, 4)
  let events = [ev("a", "A", Refund, 2), scan, pay, pay, scan, scan]
  guard trace(claims, events) is Ok(lines) else { fail("valid batch") }
  let expected = export_expected_header() +
    "\"B\",return,3,4,1,awaiting_receipt,2,2|3,2->5|2->6|3->4\r\n" +
    "\"B\",return,3,4,1,excess_refund,1,2|3,2->5|2->6|3->4\r\n"
  assert_true(export_csv(lines) == expected)
  assert_true(
    export_csv(lines, include_balanced=true) ==
    expected + "\"A\",refund_only,2,2,0,balanced,0,1,\r\n",
  )
  assert_true(export_csv(lines) == expected)
}

///|
test "CSV distinguishes absent evidence, unexpected stock and excess stock" {
  let claims = [order("Z", 2), order("X", 1, only=true), order("A", 2)]
  let events = [
    ev("a", "A", Receive, 5),
    ev("x", "X", Receive, 2),
    ev("p", "A", Refund, 2),
  ]
  guard trace(claims, events) is Ok(lines) else { fail("valid batch") }
  assert_true(
    export_csv(lines) ==
    export_expected_header() +
    "\"Z\",return,2,0,0,awaiting_receipt,2,,\r\n" +
    "\"Z\",return,2,0,0,awaiting_refund,2,,\r\n" +
    "\"X\",refund_only,1,0,2,unexpected_receipt,2,2,\r\n" +
    "\"X\",refund_only,1,0,2,awaiting_refund,1,2,\r\n" +
    "\"A\",return,2,2,5,excess_receipt,3,1|3,\r\n",
  )
}

///|
test "CSV quotes Unicode IDs and preserves embedded CRLF and LF" {
  let id = "退货📦,\"甲\"\r\nB\nC"
  guard trace([order(id, 1, only=true)], []) is Ok(lines) else {
    fail("valid ID")
  }
  let expected = export_expected_header() +
    "\"退货📦,\"\"甲\"\"\r\nB\nC\",refund_only,1,0,0,awaiting_refund,1,,\r\n"
  assert_true(export_csv(lines) == expected)
  assert_true(export_csv(lines, spreadsheet_safe=false) == expected)
}

///|
test "CSV shields formula prefixes by default and supports literal IDs" {
  for
    id in [
      "=A1", "+1", "-2", "@x", " =1", "\t=1", "\r=1", "\n=1", "＝1", "'=A1",
    ] {
    guard trace([order(id, 1, only=true)], []) is Ok(lines) else {
      fail("valid ID")
    }
    let suffix = "\",refund_only,1,0,0,awaiting_refund,1,,\r\n"
    assert_true(
      export_csv(lines) == export_expected_header() + "\"'" + id + suffix,
    )
    assert_true(
      export_csv(lines, spreadsheet_safe=false) ==
      export_expected_header() + "\"" + id + suffix,
    )
  }
}

///|
test "CSV emits only its header for an empty or fully balanced review" {
  assert_true(export_csv([]) == export_expected_header())
  assert_true(export_csv([], include_balanced=true) == export_expected_header())
  let events = [ev("p", "A", Refund, 1), ev("r", "A", Receive, 1)]
  guard trace([order("A", 1)], events) is Ok(lines) else { fail("valid") }
  assert_true(export_csv(lines) == export_expected_header())
  assert_true(
    export_csv(lines, include_balanced=true) ==
    export_expected_header() + "\"A\",return,1,1,1,balanced,0,1|2,\r\n",
  )
}

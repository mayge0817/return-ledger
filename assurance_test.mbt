///|
// Reference for the four-row fixtures only. Rescan the original rows for
// each ID. No balance, index, or posting comes from the package under test.
fn assurance_reference(
  claim : @return_ledger.Claim,
  events : Array[@return_ledger.Event],
) -> @return_ledger.TracedLine {
  let postings : Array[@return_ledger.Posting] = []
  let mut received = 0
  let mut refunded = 0
  for i, event in events {
    if event.claim_id != claim.id {
      continue
    }
    let mut original = true
    let replay_rows : Array[Int32] = []
    for j, other in events {
      if other.id == event.id {
        if j < i {
          original = false
          break
        }
        if j > i {
          replay_rows.push(j + 1)
        }
      }
    }
    if original {
      postings.push({ event, first_row: i + 1, replay_rows, })
      match event.action {
        Receive => received = received + event.units
        Refund => refunded = refunded + event.units
      }
    }
  }
  let target = if claim.refund_only { 0 } else { claim.units }
  let stock_delta = received - target
  let pay_delta = refunded - claim.units
  let issues : Array[@return_ledger.Issue] = []
  if stock_delta < 0 {
    issues.push(AwaitingReceipt(-stock_delta))
  } else if stock_delta > 0 {
    if target == 0 {
      issues.push(UnexpectedReceipt(stock_delta))
    } else {
      issues.push(ExcessReceipt(stock_delta))
    }
  }
  if pay_delta < 0 {
    issues.push(AwaitingRefund(-pay_delta))
  } else if pay_delta > 0 {
    issues.push(ExcessRefund(pay_delta))
  }
  {
    claim,
    finding: { claim_id: claim.id, received, refunded, issues, },
    postings,
  }
}

///|
test "public balances and evidence match a direct scan of all 2401 four-row batches" {
  // Claim IDs differ only in case. Two scans also have identical quantities
  // and payloads except for their IDs. Both are intentional distinctions.
  let claims : Array[@return_ledger.Claim] = [
    { id: "x", units: 2, refund_only: false, },
    { id: "X", units: 1, refund_only: true, },
  ]
  let pool : Array[@return_ledger.Event] = [
    { id: "s", claim_id: "x", action: Receive, units: 1, },
    { id: "S", claim_id: "x", action: Receive, units: 1, },
    { id: "s2", claim_id: "x", action: Receive, units: 2, },
    { id: "p", claim_id: "x", action: Refund, units: 1, },
    { id: "p2", claim_id: "x", action: Refund, units: 2, },
    { id: "t", claim_id: "X", action: Receive, units: 2, },
    { id: "q", claim_id: "X", action: Refund, units: 1, },
  ]
  let n = pool.length()
  let cases = n * n * n * n
  for batch in 0..<cases {
    let mut digits = batch
    let events : Array[@return_ledger.Event] = []
    for _ in 0..<4 {
      events.push(pool[digits % n])
      digits = digits / n
    }
    let expected = [
      assurance_reference(claims[0], events),
      assurance_reference(claims[1], events),
    ]
    let distinct = expected[0].postings.length() + expected[1].postings.length()
    let report : @return_ledger.Report = {
      lines: [expected[0].finding, expected[1].finding],
      replays: events.length() - distinct,
    }
    let errors = @return_ledger.validate(claims, events)
    if !errors.is_empty() {
      fail("validation rejected batch \{batch}")
    }
    if @return_ledger.reconcile(claims, events) != Ok(report) {
      fail("balance or replay mismatch in batch \{batch}")
    }
    if @return_ledger.trace(claims, events) != Ok(expected) {
      fail("posting or row mismatch in batch \{batch}")
    }
  }
}

///|
test "10000 claims and 50000 rows retain exact balances and posting provenance" {
  // Five sweeps separate a posting from its replay by thousands of rows.
  // The first sweep runs backwards. The other four run in claim order.
  // Direct offsets keep construction and verification linear at this scale.
  let n = 10000
  let claims : Array[@return_ledger.Claim] = []
  let events : Array[@return_ledger.Event] = []
  for i in 0..<n {
    claims.push({ id: "line/\{i}", units: 3, refund_only: i % 4 == 3, })
  }
  for offset in 0..<n {
    let i = n - 1 - offset
    events.push({
      id: "scan/a/\{i}",
      claim_id: claims[i].id,
      action: Receive,
      units: 1,
    })
  }
  for i, claim in claims {
    events.push({
      id: "pay/\{i}",
      claim_id: claim.id,
      action: Refund,
      units: 4 - i % 4,
    })
  }
  for i in 0..<n {
    events.push(events[n - 1 - i])
  }
  for i, claim in claims {
    events.push({
      id: "scan/b/\{i}",
      claim_id: claim.id,
      action: Receive,
      units: 1 + i % 4,
    })
  }
  for i in 0..<n {
    events.push(events[n + i])
  }
  assert_true(events.length() == 5 * n)
  assert_true(@return_ledger.validate(claims, events).is_empty())
  guard @return_ledger.reconcile(claims, events) is Ok(report) else {
    fail("large balance rejected")
  }
  guard @return_ledger.trace(claims, events) is Ok(lines) else {
    fail("large trace rejected")
  }
  assert_true(report.replays == 2 * n)
  assert_true(report.lines.length() == n && lines.length() == n)
  for i, claim in claims {
    let group = i % 4
    let issues : Array[@return_ledger.Issue] = match group {
      0 => [AwaitingReceipt(1), ExcessRefund(1)]
      1 => []
      2 => [ExcessReceipt(1), AwaitingRefund(1)]
      _ => [UnexpectedReceipt(5), AwaitingRefund(2)]
    }
    let finding : @return_ledger.Finding = {
      claim_id: "line/\{i}",
      refunded: 4 - group,
      received: 2 + group,
      issues,
    }
    if report.lines[i] != finding || lines[i].finding != finding {
      fail("unexpected quantities or issues at claim \{i}")
    }
    let postings : Array[@return_ledger.Posting] = [
      {
        event: events[n - 1 - i],
        first_row: n - i,
        replay_rows: [2 * n + i + 1],
      },
      {
        event: events[n + i],
        first_row: n + i + 1,
        replay_rows: [4 * n + i + 1],
      },
      { event: events[3 * n + i], first_row: 3 * n + i + 1, replay_rows: [], },
    ]
    if lines[i].claim != claim || lines[i].postings != postings {
      fail("unexpected claim order or row positions at claim \{i}")
    }
  }
}

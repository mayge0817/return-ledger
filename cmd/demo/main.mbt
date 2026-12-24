///|
fn main {
  let claims : Array[@ledger.Claim] = [
    { id: "A", units: 3, refund_only: false, },
    { id: "B", units: 1, refund_only: true, },
  ]
  let receipt : @ledger.Event = {
    id: "in:01",
    claim_id: "A",
    action: Receive,
    units: 1,
  }
  let events : Array[@ledger.Event] = [
    receipt,
    { id: "pay:01", claim_id: "A", action: Refund, units: 3, },
    receipt,
    { id: "in:02", claim_id: "A", action: Receive, units: 1, },
    { id: "pay:02", claim_id: "B", action: Refund, units: 1, },
  ]
  match @ledger.reconcile(claims, events) {
    Err(_) => abort("Invalid demo input")
    Ok(report) => {
      println("replays=\{report.replays}")
      for line in report.lines {
        println(
          "\{line.claim_id} received=\{line.received} refunded=\{line.refunded} issues=\{line.issues.length()}",
        )
        for issue in line.issues {
          match issue {
            AwaitingReceipt(n) => println("  missing receipt: \{n}")
            AwaitingRefund(n) => println("  missing refund: \{n}")
            ExcessReceipt(n) => println("  extra receipt: \{n}")
            ExcessRefund(n) => println("  extra refund: \{n}")
            UnexpectedReceipt(n) => println("  unexpected receipt: \{n}")
          }
        }
      }
    }
  }
  match @ledger.trace(claims, events) {
    Err(_) => abort("Invalid demo input")
    Ok(lines) =>
      for line in lines {
        if line.finding.issues.is_empty() {
          continue
        }
        println("review \{line.claim.id}: expected=\{line.claim.units}")
        for posting in line.postings {
          println(
            "  row \{posting.first_row} \{posting.event.id} units=\{posting.event.units}",
          )
          for row in posting.replay_rows {
            println("    row \{row} ignored as a replay")
          }
        }
      }
  }
}

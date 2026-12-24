///|
// A case ID identifies one authorized return line. Quantities are item counts.
#derive(Eq, Debug)
pub(all) struct Claim {
  id : String
  units : Int32
  refund_only : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum Action {
  Refund
  Receive
}

///|
// IDs must be stable and unique across sources; namespace them upstream.
#derive(Eq, Debug)
pub(all) struct Event {
  id : String
  claim_id : String
  action : Action
  units : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum Issue {
  AwaitingReceipt(Int32)
  AwaitingRefund(Int32)
  ExcessReceipt(Int32)
  ExcessRefund(Int32)
  UnexpectedReceipt(Int32)
}

///|
#derive(Eq, Debug)
pub(all) struct Finding {
  claim_id : String
  refunded : Int32
  received : Int32
  issues : Array[Issue]
}

///|
#derive(Eq, Debug)
pub(all) struct Report {
  lines : Array[Finding]
  replays : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum Problem {
  InvalidClaim(String)
  RepeatedClaim(String)
  InvalidEvent(String)
  UnknownClaim(String)
  ConflictingEvent(String)
  QuantityOverflow(String)
}

///|
priv struct Totals {
  mut refunded : Int32
  mut received : Int32
}

///|
/// Compare a complete snapshot. Returns no partial balance on an ambiguous event.
/// Rows follow claim order. Duplicate event payloads are counted once.
pub fn reconcile(
  claims : Array[Claim],
  events : Array[Event],
) -> Result[Report, Problem] {
  let totals : Map[String, Totals] = Map([])
  let seen : Map[String, Event] = Map([])
  let mut replays = 0
  for claim in claims {
    if claim.id.trim().is_empty() || claim.units <= 0 {
      return Err(InvalidClaim(claim.id))
    }
    if totals.contains(claim.id) {
      return Err(RepeatedClaim(claim.id))
    }
    totals[claim.id] = { refunded: 0, received: 0, }
  }
  for event in events {
    if event.id.trim().is_empty() || event.units <= 0 {
      return Err(InvalidEvent(event.id))
    }
    match seen.get(event.id) {
      Some(old) => {
        if old != event {
          return Err(ConflictingEvent(event.id))
        }
        replays = replays + 1
        continue
      }
      None => seen[event.id] = event
    }
    guard totals.get(event.claim_id) is Some(t) else {
      return Err(UnknownClaim(event.claim_id))
    }
    match event.action {
      Receive => {
        if t.received > 2147483647 - event.units {
          return Err(QuantityOverflow(event.claim_id))
        }
        t.received = t.received + event.units
      }
      Refund => {
        if t.refunded > 2147483647 - event.units {
          return Err(QuantityOverflow(event.claim_id))
        }
        t.refunded = t.refunded + event.units
      }
    }
  }
  let lines : Array[Finding] = []
  for claim in claims {
    let t = totals[claim.id]
    let issues : Array[Issue] = []
    if claim.refund_only {
      if t.received > 0 {
        issues.push(UnexpectedReceipt(t.received))
      }
    } else if t.received < claim.units {
      issues.push(AwaitingReceipt(claim.units - t.received))
    } else if t.received > claim.units {
      issues.push(ExcessReceipt(t.received - claim.units))
    }
    if t.refunded < claim.units {
      issues.push(AwaitingRefund(claim.units - t.refunded))
    } else if t.refunded > claim.units {
      issues.push(ExcessRefund(t.refunded - claim.units))
    }
    lines.push({
      claim_id: claim.id,
      refunded: t.refunded,
      received: t.received,
      issues,
    })
  }
  Ok({ lines, replays, })
}

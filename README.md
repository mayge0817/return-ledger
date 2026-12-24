# Return Ledger

A dependency-free MoonBit library for comparing expected return quantities with refund and receipt events. Each claim refers to one authorized return line. One parcel may contain several lines.

一张退货单可以分几次入库，也可能只退款、无需寄回。这个库按售后明细逐行核对件数。实收、退款分别累计，消息重复投递只计一次。如果同一事件编号对应两份不同内容，整批拒绝，避免本次报表掩盖数据冲突。

## Example

| Line | Expected | Events | Outcome |
| --- | --- | --- | --- |
| A | Return 3 | Receive 1, refund 3, replay the first scan, receive 1 more | Still waiting for 1 unit |
| B | Refund 1 without a physical return | Refund 1 | No discrepancy |

Use one stable claim ID per return line. A SKU or a parcel number alone is insufficient when the same product is returned twice. Event IDs identify an individual posting, not the return line. Use distinct source prefixes when numbering restarts across systems.

## Reproduce the demo

Run these commands from the module root using the MoonBit toolchain with the Wasm GC target.

```sh
moon check --target wasm-gc
moon test --target wasm-gc
moon run cmd/demo --target wasm-gc
```

All data is synthetic. An order line for three units has two receipts and a replay of the first receipt. A second line requires a refund only. The demo prints the following results.

```text
replays=1
A received=2 refunded=3 issues=1
  missing receipt: 1
B received=0 refunded=1 issues=0
review A: expected=3
  row 1 in:01 units=1
    row 3 ignored as a replay
  row 2 pay:01 units=3
  row 4 in:02 units=1
```

See [the executable example](cmd/demo/main.mbt) for a complete call from another package.

## Check two CSV files locally

The optional command uses the JS target and Node.js 22.13+ for local file I/O. No npm packages or access tokens are needed. It has been tested with Node.js 24 and MoonBit 0.1.20261218. Run from the repository root.

```sh
moon run cmd/audit --target js -- examples/claims.csv examples/events.csv
node examples/smoke.mjs
```

The first command writes [the expected report](examples/report.csv) to standard output. The second checks both the report and a malformed batch. The library and the demo above work without Node.js on Wasm GC.

| Input | Required columns, in order | Accepted values |
| --- | --- | --- |
| [Claims](examples/claims.csv) | `claim_id,units,mode` | `return` or `refund_only` |
| [Postings](examples/events.csv) | `event_id,claim_id,action,units` | `receive` or `refund` |

Each file must be readable UTF-8 and at most 8 MiB for the command. Use decimal counts from 1 to 2147483647. Double quotes, embedded newlines and escaped quotes in IDs are supported. A malformed record stops parsing. For well-formed records, validation reports the affected input records together on standard error. The command returns a failure status and no CSV when inputs are invalid. Business discrepancies in valid data are a successful run.

The report has one row per issue. A line with both an excess receipt and an outstanding refund appears twice. Do not sum repeated claim totals. Source positions count from the first data record after the header, so `1->3` means the third posting repeats the first. Error messages from the command include the header when counting records. A multiline field still belongs to one record.

先用两份示例表运行。A 行只核对到两次独立入库，仍少 1 件。B 为仅退款且已退齐，默认不出现在异常表。C,003 多收 1 件、少退 1 件，输出两条异常。原始表不会被改写。打开报告时请把编号列按文本导入，保留前导零。

## API contract

`reconcile(claims, events)` accepts a complete snapshot and returns `Result[Report, Problem]`. It performs no I/O. Callers supply stable claim IDs and globally unique event IDs such as `in:42` and `pay:42`. IDs are case-sensitive, with no normalization. Pass positive integer unit counts. Amounts in currency are outside the API.

- The report follows input claim order. Receipt and refund discrepancies are separate. Missing units on a still-open claim may simply be in transit.
- An identical duplicate is ignored and counted in `replays`. Reusing its ID with another payload rejects the snapshot.
- A refund-only line expects zero receipts. Receipt events on it require review.
- Unknown claims, duplicate claim IDs, blank IDs, nonpositive quantities and 32-bit overflow reject the snapshot. No partial totals are returned.
- A replay across two calls is detected only if both copies are in the same input snapshot. Persist events in the calling application. Correct an erroneous event upstream before taking the next snapshot.

The implementation uses maps keyed by claim ID and event ID. Expected running time is linear in the number of input records for bounded ID lengths. Memory scales with the number of claims and distinct events.

## Locate a discrepancy

Call `trace(claims, events)` when you need to explain the totals. It runs the same validation and returns one `TracedLine` per claim. Each line holds the original claim, the computed finding and its distinct postings in order of first appearance. A posting includes its full event, the one-based index of its first occurrence and every one-based replay index. These positions refer to the supplied events array. If an importer filters or sorts records, keep a mapping to its original source rows.

In the example, the refund at row 2 covers three items. The two physical receipts at rows 1 and 4 only cover two. Counting the repeated scan at row 3 would hide the missing item. The trace retains that row for review while excluding it from the balance.

Tracing takes an additional linear pass and retains one position per input event. For totals alone, call `reconcile`. A conflicting event ID rejects both APIs with the same error. A caller can locate conflicts in its source by matching that ID.

## Working with snapshots

| Call | Use |
| --- | --- |
| `read_claims_csv` and `read_events_csv` | Parse typed records. CSV errors give one-based record and column positions, including the header. |
| `validate` | Report independent input errors and point repeated IDs back to the original row. Array positions start at 1. |
| `apply_voids` | Remove an entire posting and its replays after validating the original snapshot. Preserve the original records and void log. Map the returned effective positions back with `source_rows`. |
| `review_queue` | Group unresolved lines by business day using a supplied day number and optional due dates. Undated claims and unmatched date keys remain visible. |
| `compare_snapshots` | Find added, removed, reopened, resolved or changed lines across two validated snapshots. Reordering and replays alone produce no changes. |
| `export_csv` | Export traced lines with CRLF. Use `include_balanced=true` for all claims. The default prefixes suspicious spreadsheet identifiers with an apostrophe. Use `spreadsheet_safe=false` only in a trusted text-only importer. |

See [the public signatures](pkg.generated.mbti) and [cross-checks](assurance_test.mbt). The latter compare every four-event sequence over a fixed seven-event alphabet with a separate reference calculation and verify per-line evidence for 10,000 claims with 50,000 postings.

## Development

The implementation and tests were developed with AI assistance from a clean specification using synthetic examples. The library has no customer data, external services or third-party code dependencies. It does not initiate returns, refunds or warehouse operations. See [LICENSE](LICENSE) for the MIT terms.

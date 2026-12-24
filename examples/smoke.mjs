import assert from "node:assert/strict"
import { spawnSync } from "node:child_process"
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"

const cwd = fileURLToPath(new URL("../", import.meta.url))
function run(events) {
  const result = spawnSync("moon", ["run", "cmd/audit", "--target", "js", "--",
    "examples/claims.csv", "examples/" + events], { cwd, encoding: "utf8" })
  if (result.error) throw result.error
  return result
}
const good = run("events.csv")
assert.equal(good.status, 0, good.stderr)
const expected = readFileSync(new URL("report.csv", import.meta.url), "utf8")
assert.equal(good.stdout.replaceAll("\r\n", "\n"), expected.replaceAll("\r\n", "\n"))
const bad = run("invalid.csv")
assert.notEqual(bad.status, 0)
assert.equal(bad.stdout, "")
assert.match(bad.stderr, /events record 3: conflicting event ID \(first record 2\)/)
assert.match(bad.stderr, /events record 4: unknown claim/)
console.log("CLI smoke: sample report matches, malformed batch rejected without output")

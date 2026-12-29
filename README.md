# Smithers status labels and colors for Zig

Derive the visible text, tone and color of a run or feature status. Check
whether a run has finished independently of the color of its pill. For
example, `healthy` has a positive tone and leaves the run open. `fixed`
has a positive tone and counts as terminal.

[GUI](https://github.com/smithersai/gui/blob/f817b76b0e62948453e9c4d2ae004566432ecb16/web/packages/smithers/ui/ui-css/src/status.ts)
and [Smithers](https://github.com/smithersai/smithers/blob/649509a47ffd86f4ecbdc18cea1656f85df31828/packages/smithers/ui/ui-css/src/status.ts)
share the vocabulary. Pick the producer explicitly for its theme colors.

## Try the command

Begin in an empty directory on x86-64 Linux with Git, Bash and Zig
0.17.1. The first build downloads pinned Zig packages for the
[component tokens](https://github.com/smithersai/smthrs-ui-css-zig) and
[Unicode 17 casing](https://github.com/smithersai/unicode-case-zig),
including their dependencies.

```bash
git clone https://github.com/smithersai/smthrs-ui-status-zig.git
cd smthrs-ui-status-zig
zig build
tool=./zig-out/bin/ui-status
sample='[{"producer":"gui","op":"formatStatus","status":"Waiting_Approval"},{"producer":"smithers","op":"statusColor","status":"RUNNING"}]'
printf '%s\n' "$sample" | "$tool"
```

Expect exit 0 and this line.

```json
[{"ok":true,"value":"Waiting for approval"},{"ok":true,"value":"var(--brand, #4438bc)"}]
```

Try a batch that exceeds the request limit.

```bash
{ printf '[{}'; for i in {1..256}; do printf ',{}'; done; printf ']\n'; } | "$tool"
```

Expect exit 2, `BatchTooLarge` on standard error and empty standard
output. Repeat the first command with `"$sample"` to recover.

## Import the library

Create a sibling scratch project from the library checkout.

```bash
cd ..
mkdir status_consumer
cd status_consumer
zig init
```

Add this entry to `.dependencies` in `build.zig.zon`.

```zig
.smthrs_ui_status = .{ .path = "../smthrs-ui-status-zig" },
```

Immediately after the `exe` declaration in `build.zig` insert the
dependency and the module import.

```zig
const dep = b.dependency("smthrs_ui_status", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("status", dep.module("status"));
```

Use this program as the consumer's `src/main.zig`.

```zig
const std = @import("std");
const status = @import("status");

pub fn main() !void {
    const a = std.heap.page_allocator;
    const raw = "healthy";
    const label = try status.formatStatus(a, raw);
    defer a.free(label);
    const tone = try status.statusClass(a, raw);
    const terminal = try status.isTerminalRunStatus(a, raw);
    std.debug.print("{s} {s} {}\n", .{ label, @tagName(tone), terminal });
}
```

Run `zig build run`. Expect `Healthy ok false` on standard error.
Replace `"healthy"` with `"fixed"` and run again for `Fixed ok true`.
Restore `"healthy"` and verify the original output. Return with
`cd ../smthrs-ui-status-zig` and remove only the new `../status_consumer`
directory. To roll back an integration, restore the dependency, import
and call site together.

## Choose a result

The Zig functions take an allocator and an optional UTF-8 string except
where noted. Inputs are borrowed. Null and empty status text both produce
the label `Unknown`. A native input longer than 1 MiB returns `TooLarge`.
Invalid text returns `InvalidUtf8`. Case conversion can expand a label.

| Operation | Meaning and ownership |
|---|---|
| `normalizeStatus` | Trim JavaScript whitespace, lowercase, then turn underscores into hyphens. Free the result. |
| `formatStatus` | Apply a known label or capitalize the first UTF-16 unit of each hyphen-delimited part. Free the result. |
| `statusClass` | Return `ok`, `warn`, `bad`, `muted` or `run`. |
| `hasStatusTone` | Distinguish a recognized neutral value from an unknown value that also displays as `muted`. |
| `statusColor(a, producer, text)` | Borrow the selected producer's static CSS token expression. |
| `statusColors(producer)` | Borrow the 67 ordered color entries. Supply only `.gui` or `.smithers`. |
| `isTerminalRunStatus` | Check the 18 terminal spellings in the pinned vocabulary. |

The `waiting-` prefix accepts additional states. Those states use the
warning tone even when the finite color table has no key for them. The
library supplies presentation data. React rendering, event handling,
polling and authoritative run state remain with the application.

Each JSON request supplies `producer` and one operation name as `op`.
Send `status` as a string or null, or omit it for the empty case.
`statusColors` ignores this field. An unknown operation or invalid
status value fails the individual request. Check `ok` before reading
`value`. Invalid JSON, duplicate keys, more than 256 requests, more than
1 MiB of input or nesting beyond 64 levels (including the outer array)
fail the whole batch with exit 2.

## Verify a change

From the checkout use Node 24.22.2, curl and sha256sum. The [source
setup](tests/fetch.sh) verifies the status and token modules independently
for both producers. No npm install is required.

```bash
zig fmt --check build.zig build.zig.zon src tests
zig build
zig build test --summary all
zig build test -Doptimize=ReleaseSafe --summary all
bash tests/fetch.sh
bash tests/compare.sh
```

Expect 13 tests per native mode. The [reference checks](tests/oracle.mjs)
compare 78,986 results, including all named statuses, Unicode casing
and contextual Greek sigma. The CLI checks also exercise limits and
recovery. CI runs the comparison again on Node 26.15.1.

Clean generated files with `rm -rf zig-out .zig-cache zig-pkg tests/reference`.
See [release notes](CHANGELOG.md) and the [MIT license](LICENSE).

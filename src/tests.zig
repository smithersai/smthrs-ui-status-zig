const std = @import("std");
const status = @import("root.zig");
const t = std.testing;
const a = t.allocator;
const Text = []const u8;

fn expectLabel(raw: ?Text, expected: Text) !void {
    const label = try status.formatStatus(a, raw);
    defer a.free(label);
    try t.expectEqualStrings(expected, label);
}

test "human status labels and fallback" {
    try expectLabel(" Waiting_Approval ", "Waiting for approval");
    try expectLabel("ΟΣ_ßETA_İST_𐐀", "Ος SSeta I\u{307}st 𐐨");
    try expectLabel(" --__ ", "    ");
    try expectLabel(null, "Unknown");
    try expectLabel(" \u{1680}\t", "Unknown");
}

fn expectNormalized(raw: ?Text, expected: Text) !void {
    const normalized = try status.normalizeStatus(a, raw);
    defer a.free(normalized);
    try t.expectEqualStrings(expected, normalized);
}

test "normalization uses ECMAScript whitespace, preserving the interior" {
    const space = "\t\n\x0b\x0c\r \u{a0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200a}\u{2028}\u{2029}\u{202f}\u{205f}\u{3000}\u{feff}";
    try expectNormalized(space ++ "IN_Progress" ++ space, "in-progress");
    try expectNormalized(space, "");
    try expectNormalized(null, "");
    try expectNormalized(" \u{85}A\u{feff}_\u{200b} ", "\u{85}a\u{feff}-\u{200b}");
    try expectNormalized("\x00A__B\x00", "\x00a--b\x00");
}

test "Unicode lowercasing is contextual and locale independent" {
    try expectNormalized("I_İ_Σ_ΟΣ_ΟΣΑ_𐐀", "i-i\u{307}-σ-ος-οσα-𐐨");
    try expectNormalized("OK", "ok");
    try t.expectEqual(status.StatusClass.ok, try status.statusClass(a, "OK"));
    try expectLabel("éCOLE_ﬃ_ßETA_ΟΣ_𐐀_🙂", "École FFI SSeta Ος 𐐨 🙂");
    try expectLabel("AΣ\u{301}_AΣ\u{301}B", "Aς\u{301} Aσ\u{301}b");
    try expectLabel("x__tWO-  spaces__\x00END-", "X  Two   spaces  \x00end ");
}

test "Unicode 17 initials include new BMP pairs and supplementary scripts" {
    try expectNormalized("\u{1c89}_\u{a7cb}_\u{a7dc}_\u{10d50}_\u{16ea0}", "\u{1c8a}-\u{264}-\u{19b}-\u{10d70}-\u{16ebb}");
    try expectLabel("\u{1c8a}_\u{264}_\u{19b}_\u{10d50}_\u{16ea0}", "\u{1c89} \u{a7cb} \u{a7dc} \u{10d70} \u{16ebb}");
    try expectNormalized("\u{1c89}Σ_AΣ\u{10d50}", "\u{1c8a}ς-aσ\u{10d70}");
}

test "known neutral outcomes are distinct from fallback muted" {
    for ([_]Text{ "unknown", "accepted", "queued", "skipped", "stopped", "pending", "CANCELED" }) |raw| {
        try t.expectEqual(status.StatusClass.muted, try status.statusClass(a, raw));
        try t.expect(try status.hasStatusTone(a, raw));
    }
    for ([_]?Text{ null, "", "unseen", "constructor", "toString", "valueOf", "__proto__", "hasOwnProperty", "bad", "run", "warn", "muted" }) |raw| {
        try t.expectEqual(status.StatusClass.muted, try status.statusClass(a, raw));
        try t.expect(!try status.hasStatusTone(a, raw));
        try t.expect(!try status.isTerminalRunStatus(a, raw));
    }
    try expectLabel("constructor", "Constructor");
    try expectLabel("__proto__", "  Proto  ");
    try expectLabel("valueOf", "Valueof");
}

test "waiting prefix is open ended but requires the exact boundary" {
    for ([_]Text{ "waiting-", " WAITING_new ", "waiting__timer", "waiting-未知" }) |raw| {
        try t.expectEqual(status.StatusClass.warn, try status.statusClass(a, raw));
        try t.expect(try status.hasStatusTone(a, raw));
        try t.expect(!try status.isTerminalRunStatus(a, raw));
    }
    for ([_]Text{ "waiting  timer", "waitingx-", "awaiting_", "waitin_" }) |raw| {
        try t.expect(!try status.hasStatusTone(a, raw));
    }
    try expectLabel("waiting__timer", "Waiting  Timer");
    try expectLabel("waiting_timer", "Waiting on timer");
}

test "every status maps to an explicit tone and independent terminal flag" {
    const Group = struct { tone: status.StatusClass, terminal: bool, names: Text };
    const groups = [_]Group{
        .{ .tone = .ok, .terminal = true, .names = "fixed done finished continued succeeded success ok complete completed closed" },
        .{ .tone = .ok, .terminal = false, .names = "healthy ready produced" },
        .{ .tone = .warn, .terminal = true, .names = "succeeded-with-failures" },
        .{ .tone = .warn, .terminal = false, .names = "degraded awaiting-human parked reconnecting quiet no-capacity partial missing-tests missing waiting waiting-approval waiting-event waiting-timer waiting-quota paused recovering suspended" },
        .{ .tone = .bad, .terminal = true, .names = "failed stalled failure error" },
        .{ .tone = .bad, .terminal = false, .names = "wedged-node runaway-loop failing broken blocked denied stale orphaned" },
        .{ .tone = .muted, .terminal = true, .names = "cancelled canceled skipped" },
        .{ .tone = .muted, .terminal = false, .names = "unknown accepted stopped queued pending open todo" },
        .{ .tone = .run, .terminal = false, .names = "launching running active current in-progress inprogress working retrying streaming starting" },
    };
    var seen = std.StringHashMap(void).init(a);
    defer seen.deinit();
    var terminal: usize = 0;
    for (groups) |group| {
        var names = std.mem.tokenizeScalar(u8, group.names, ' ');
        while (names.next()) |name| {
            try seen.putNoClobber(name, {});
            try t.expect(try status.hasStatusTone(a, name));
            try t.expectEqual(group.tone, try status.statusClass(a, name));
            try t.expectEqual(group.terminal, try status.isTerminalRunStatus(a, name));
            if (group.terminal) terminal += 1;
        }
    }
    try t.expectEqual(@as(usize, 63), seen.count());
    try t.expectEqual(@as(usize, 18), terminal);
    try t.expect(try status.isTerminalRunStatus(a, " SuCCeedED_With_FAILures\n"));
    try t.expect(!try status.isTerminalRunStatus(a, "waiting-Failed"));
}

test "label overrides preserve UI wording and historical aliases" {
    const examples = [_][2]Text{
        .{ "awaiting_human", "Needs attention" },
        .{ "wedged-node", "Node stalled" },
        .{ "runaway_loop", "Runaway loop" },
        .{ "no-capacity", "No capacity" },
        .{ "succeeded_with_failures", "Completed with failures" },
        .{ "waiting_event", "Waiting for event" },
        .{ "waiting-quota", "Waiting on quota" },
        .{ "missing-tests", "Missing e2e" },
        .{ "failure", "Failed" },
        .{ "canceled", "Cancelled" },
        .{ "quiet", "Quiet" },
        .{ "in-progress", "In Progress" },
        .{ "new-thing", "New Thing" },
    };
    for (examples) |example| try expectLabel(example[0], example[1]);
    for ([_]Text{ "ok", "success", "complete", "completed", "succeeded" }) |name| try expectLabel(name, "Complete");
}

test "each producer exposes ordered tone keys and exactly one alias per status" {
    const names = [_]Text{ "ok", "warn", "bad", "muted", "run" };
    const gui = [_]Text{ "var(--success, #0b5b57)", "var(--warning, #8c5a08)", "var(--danger, #a4442a)", "var(--text-muted, #665f54)", "var(--brand, #0f766e)" };
    const smithers = [_]Text{ "var(--success, #067551)", "var(--warning, #815100)", "var(--danger, #b12842)", "var(--text-muted, #595f72)", "var(--brand, #4438bc)" };
    for ([_]status.Producer{ .gui, .smithers }) |producer| {
        const colors = status.statusColors(producer);
        const expected = if (producer == .gui) gui else smithers;
        try t.expectEqual(@as(usize, 67), colors.len);
        var seen = std.StringHashMap(void).init(a);
        defer seen.deinit();
        for (colors, 0..) |entry, index| {
            try seen.putNoClobber(entry.key, {});
            if (index < names.len) {
                try t.expectEqualStrings(names[index], entry.key);
                try t.expectEqualStrings(expected[index], entry.value);
            } else {
                try t.expect(try status.hasStatusTone(a, entry.key));
                try t.expectEqualStrings(try status.statusColor(a, producer, entry.key), entry.value);
            }
        }
        try t.expectEqualStrings(expected[1], try status.statusColor(a, producer, "WAITING_dynamic"));
        try t.expectEqualStrings(expected[3], try status.statusColor(a, producer, "constructor"));
        try t.expectEqualStrings(expected[4], try status.statusColor(a, producer, "IN_PROGRESS"));
        try t.expect(!seen.contains("waiting-dynamic"));
    }
}

test "invalid UTF-8 and oversized native inputs return typed errors" {
    for ([_]Text{ "\xff", "x\xc3", "\xed\xa0\x80", "\xc0\x80" }) |input| {
        try t.expectError(error.InvalidUtf8, status.normalizeStatus(a, input));
        try t.expectError(error.InvalidUtf8, status.formatStatus(a, input));
        try t.expectError(error.InvalidUtf8, status.statusClass(a, input));
        try t.expectError(error.InvalidUtf8, status.statusColor(a, .gui, input));
        try t.expectError(error.InvalidUtf8, status.hasStatusTone(a, input));
        try t.expectError(error.InvalidUtf8, status.isTerminalRunStatus(a, input));
    }
    const data = try a.alloc(u8, status.max_bytes + 1);
    defer a.free(data);
    @memset(data, 'A');
    const normalized = try status.normalizeStatus(a, data[0..status.max_bytes]);
    defer a.free(normalized);
    try t.expectEqual(status.max_bytes, normalized.len);
    try t.expectError(error.TooLarge, status.formatStatus(a, data));
}

test "case expansion at the input limit never truncates a label" {
    const text = try a.alloc(u8, status.max_bytes);
    defer a.free(text);
    for (0..text.len / 2) |i| @memcpy(text[i * 2 ..][0..2], "İ");
    const result = try status.formatStatus(a, text);
    defer a.free(result);
    try t.expectEqual(text.len / 2 * 3, result.len);
    try t.expect(std.mem.startsWith(u8, result, "I\u{307}i\u{307}"));
    try t.expect(std.mem.endsWith(u8, result, "i\u{307}"));
}

fn exercise(allocator: std.mem.Allocator) !void {
    for ([_]?Text{ null, "WAITING_TIMER", "zETA_x", "ßeta_İ_ﬃ_ΟΣ_𐐀" }) |input| {
        const result = try status.formatStatus(allocator, input);
        defer allocator.free(result);
        _ = try status.statusColor(allocator, .gui, input);
    }
}

test "no partial output leaks on allocator failure" {
    try t.checkAllAllocationFailures(a, exercise, .{});
}

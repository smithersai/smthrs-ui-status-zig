//! Run and feature status vocabulary used by StatusPill in both UI packages.
//! Inputs are borrowed UTF-8. A null status behaves like an empty string.
const std = @import("std");
const components = @import("components");
const casing = @import("casing");
const Allocator = std.mem.Allocator;
const Text = []const u8;

pub const Producer = components.Producer;
pub const max_bytes = components.max_bytes;
pub const max_depth = components.max_depth;
pub const Error = Allocator.Error || error{ InvalidUtf8, TooLarge };
pub const StatusClass = enum { ok, warn, bad, muted, run };

const Entry = struct {
    key: Text,
    tone: StatusClass,
    terminal: bool = false,
    label: ?Text = null,
};

// Preserve producer order for statusColors. A label is needed only where
// the human text differs from capitalizing each word in the normalized key.
const vocabulary = [_]Entry{
    .{ .key = "healthy", .tone = .ok },
    .{ .key = "degraded", .tone = .warn },
    .{ .key = "unknown", .tone = .muted },
    .{ .key = "awaiting-human", .tone = .warn, .label = "Needs attention" },
    .{ .key = "wedged-node", .tone = .bad, .label = "Node stalled" },
    .{ .key = "runaway-loop", .tone = .bad, .label = "Runaway loop" },
    .{ .key = "failing", .tone = .bad },
    .{ .key = "fixed", .tone = .ok, .terminal = true },
    .{ .key = "accepted", .tone = .muted },
    .{ .key = "parked", .tone = .warn },
    .{ .key = "launching", .tone = .run },
    .{ .key = "reconnecting", .tone = .warn },
    .{ .key = "quiet", .tone = .warn },
    .{ .key = "stopped", .tone = .muted },
    .{ .key = "no-capacity", .tone = .warn, .label = "No capacity" },
    .{ .key = "ready", .tone = .ok },
    .{ .key = "done", .tone = .ok, .terminal = true },
    .{ .key = "finished", .tone = .ok, .terminal = true },
    .{ .key = "continued", .tone = .ok, .terminal = true },
    .{ .key = "succeeded", .tone = .ok, .terminal = true, .label = "Complete" },
    .{ .key = "succeeded-with-failures", .tone = .warn, .terminal = true, .label = "Completed with failures" },
    .{ .key = "success", .tone = .ok, .terminal = true, .label = "Complete" },
    .{ .key = "ok", .tone = .ok, .terminal = true, .label = "Complete" },
    .{ .key = "complete", .tone = .ok, .terminal = true },
    .{ .key = "completed", .tone = .ok, .terminal = true, .label = "Complete" },
    .{ .key = "closed", .tone = .ok, .terminal = true },
    .{ .key = "produced", .tone = .ok },
    .{ .key = "broken", .tone = .bad },
    .{ .key = "blocked", .tone = .bad },
    .{ .key = "failed", .tone = .bad, .terminal = true },
    .{ .key = "stalled", .tone = .bad, .terminal = true },
    .{ .key = "failure", .tone = .bad, .terminal = true, .label = "Failed" },
    .{ .key = "error", .tone = .bad, .terminal = true },
    .{ .key = "denied", .tone = .bad },
    .{ .key = "cancelled", .tone = .muted, .terminal = true },
    .{ .key = "canceled", .tone = .muted, .terminal = true, .label = "Cancelled" },
    .{ .key = "stale", .tone = .bad },
    .{ .key = "orphaned", .tone = .bad },
    .{ .key = "running", .tone = .run },
    .{ .key = "active", .tone = .run },
    .{ .key = "current", .tone = .run },
    .{ .key = "in-progress", .tone = .run },
    .{ .key = "inprogress", .tone = .run },
    .{ .key = "working", .tone = .run },
    .{ .key = "retrying", .tone = .run },
    .{ .key = "streaming", .tone = .run },
    .{ .key = "partial", .tone = .warn },
    .{ .key = "missing-tests", .tone = .warn, .label = "Missing e2e" },
    .{ .key = "missing", .tone = .warn },
    .{ .key = "waiting", .tone = .warn },
    .{ .key = "waiting-approval", .tone = .warn, .label = "Waiting for approval" },
    .{ .key = "waiting-event", .tone = .warn, .label = "Waiting for event" },
    .{ .key = "waiting-timer", .tone = .warn, .label = "Waiting on timer" },
    .{ .key = "waiting-quota", .tone = .warn, .label = "Waiting on quota" },
    .{ .key = "paused", .tone = .warn },
    .{ .key = "recovering", .tone = .warn },
    .{ .key = "queued", .tone = .muted },
    .{ .key = "pending", .tone = .muted },
    .{ .key = "starting", .tone = .run },
    .{ .key = "suspended", .tone = .warn },
    .{ .key = "open", .tone = .muted },
    .{ .key = "todo", .tone = .muted },
    .{ .key = "skipped", .tone = .muted, .terminal = true },
};

fn color(producer: Producer, tone: StatusClass) Text {
    return components.token(producer, switch (tone) {
        .ok => .success,
        .warn => .warning,
        .bad => .destructive,
        .muted => .mutedForeground,
        .run => .primary,
    });
}

pub const Color = struct { key: Text, value: Text };
const tones = std.enums.values(StatusClass);
// "ok" is both a tone and a status. Object spread preserves its first position.
const Colors = [tones.len + vocabulary.len - 1]Color;

fn buildColors(comptime producer: Producer) Colors {
    @setEvalBranchQuota(5000);
    var result: Colors = undefined;
    for (tones, 0..) |tone, i| {
        result[i] = .{ .key = @tagName(tone), .value = color(producer, tone) };
    }
    var i: usize = tones.len;
    for (vocabulary) |entry| {
        if (std.mem.eql(u8, entry.key, "ok")) continue;
        result[i] = .{ .key = entry.key, .value = color(producer, entry.tone) };
        i += 1;
    }
    return result;
}

const gui_colors = buildColors(.gui);
const smithers_colors = buildColors(.smithers);

/// Borrow the ordered class colors and normalized status aliases. Unknown
/// waiting-* values match statusColor but are not keys in this finite table.
pub fn statusColors(producer: Producer) *const Colors {
    return switch (producer) {
        .gui => &gui_colors,
        .smithers => &smithers_colors,
    };
}

fn lookup(normalized: Text) ?Entry {
    for (vocabulary) |entry| {
        if (std.mem.eql(u8, normalized, entry.key)) return entry;
    }
    if (std.mem.startsWith(u8, normalized, "waiting-")) return .{ .key = "waiting-", .tone = .warn };
    return null;
}

fn resolve(a: Allocator, status: ?Text) Error!?Entry {
    const normalized = try normalizeStatus(a, status);
    defer a.free(normalized);
    return lookup(normalized);
}

pub fn statusClass(a: Allocator, status: ?Text) Error!StatusClass {
    return if (try resolve(a, status)) |entry| entry.tone else .muted;
}

/// True for explicitly neutral aliases (e.g. queued), false for a miss.
pub fn hasStatusTone(a: Allocator, status: ?Text) Error!bool {
    return try resolve(a, status) != null;
}

/// The returned CSS token is static and belongs to the selected producer.
pub fn statusColor(a: Allocator, producer: Producer, status: ?Text) Error!Text {
    return color(producer, try statusClass(a, status));
}

pub fn isTerminalRunStatus(a: Allocator, status: ?Text) Error!bool {
    return if (try resolve(a, status)) |entry| entry.terminal else false;
}

// ECMAScript WhiteSpace and LineTerminator include the BOM but exclude NEL.
fn trim(input: Text) Text {
    var start: ?usize = null;
    var end: usize = 0;
    var pos: usize = 0;
    while (pos < input.len) {
        const n = std.unicode.utf8ByteSequenceLength(input[pos]) catch unreachable;
        const cp = std.unicode.utf8Decode(input[pos..][0..n]) catch unreachable;
        switch (cp) {
            9...13, 32, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff => {},
            else => {
                if (start == null) start = pos;
                end = pos + n;
            },
        }
        pos += n;
    }
    return input[start orelse 0 .. end];
}

/// Accept at most max_bytes of UTF-8. Free the resulting string with a.
pub fn normalizeStatus(a: Allocator, status: ?Text) Error![]u8 {
    const text = status orelse "";
    if (text.len > max_bytes) return error.TooLarge;
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
    // Case conversion precedes separator substitution, so contextual letters
    // see the same neighboring characters as in String.toLowerCase().
    const normalized = try casing.lowercase(a, trim(text));
    std.mem.replaceScalar(u8, normalized, '_', '-');
    return normalized;
}

/// Free the resulting human-readable label with a.
pub fn formatStatus(a: Allocator, status: ?Text) Error![]u8 {
    const normalized = try normalizeStatus(a, status);
    defer a.free(normalized);
    if (normalized.len == 0) return a.dupe(u8, "Unknown");
    if (lookup(normalized)) |entry| {
        if (entry.label) |label| return a.dupe(u8, label);
    }
    if (std.mem.findScalar(u8, normalized, '-') == null) return casing.uppercaseFirst(a, normalized);

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    try out.ensureTotalCapacity(a, normalized.len);
    var words = std.mem.splitScalar(u8, normalized, '-');
    var first = true;
    while (words.next()) |word| {
        if (!first) try out.append(a, ' ');
        first = false;
        if (word.len == 0) continue;
        // The UI uppercases one UTF-16 code unit, not a whole Unicode scalar.
        const part = try casing.uppercaseFirst(a, word);
        defer a.free(part);
        try out.appendSlice(a, part);
    }
    return out.toOwnedSlice(a);
}

test {
    _ = @import("tests.zig");
}

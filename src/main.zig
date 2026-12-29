//! One JSON array on stdin. A malformed batch fails before any output.
//! Individual requests report typed failures in their own response slots.
const std = @import("std");
const status = @import("status");
const Text = []const u8;
const Value = std.json.Value;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const Op = enum {
    normalizeStatus,
    statusClass,
    hasStatusTone,
    statusColor,
    statusColors,
    formatStatus,
    isTerminalRunStatus,
};

fn named(comptime T: type, request: Value, key: Text) ?T {
    const field = request.object.get(key) orelse return null;
    return if (field == .string) std.meta.stringToEnum(T, field.string) else null;
}

fn success(w: *Writer, value: anytype) !void {
    try std.json.Stringify.value(.{ .ok = true, .value = value }, .{}, w);
}

fn run(a: Allocator, w: *Writer, request: Value) !void {
    if (request != .object) return error.ExpectedRequest;
    const producer = named(status.Producer, request, "producer") orelse return error.UnknownProducer;
    const op = named(Op, request, "op") orelse return error.UnknownOperation;
    if (op == .statusColors) {
        var colors: Value = .{ .object = .empty };
        for (status.statusColors(producer)) |entry| {
            try colors.object.put(a, entry.key, .{ .string = entry.value });
        }
        return success(w, colors);
    }
    const text: ?Text = switch (request.object.get("status") orelse .null) {
        .null => null,
        .string => |s| s,
        else => return error.ExpectedString,
    };
    switch (op) {
        .normalizeStatus => try success(w, try status.normalizeStatus(a, text)),
        .statusClass => try success(w, @tagName(try status.statusClass(a, text))),
        .hasStatusTone => try success(w, try status.hasStatusTone(a, text)),
        .statusColor => try success(w, try status.statusColor(a, producer, text)),
        .statusColors => unreachable,
        .formatStatus => try success(w, try status.formatStatus(a, text)),
        .isTerminalRunStatus => try success(w, try status.isTerminalRunStatus(a, text)),
    }
}

fn batch(a: Allocator, io: std.Io) !Text {
    var buf: [4096]u8 = undefined;
    var input = std.Io.File.stdin().readerStreaming(io, &buf);
    const bytes = try input.interface.allocRemaining(a, .limited(status.max_bytes));
    // Bound nesting before constructing JSON values, including ignored fields.
    var scanner = std.json.Scanner.initCompleteInput(a, bytes);
    defer scanner.deinit();
    while (try scanner.next() != .end_of_document) {
        if (scanner.stackHeight() > status.max_depth) return error.TooDeep;
    }
    const requests = try std.json.parseFromSliceLeaky([]const Value, a, bytes, .{ .duplicate_field_behavior = .@"error" });
    if (requests.len > 256) return error.BatchTooLarge;
    var out: Writer.Allocating = .init(a);
    try out.writer.writeByte('[');
    for (requests, 0..) |request, i| {
        if (i != 0) try out.writer.writeByte(',');
        run(a, &out.writer, request) catch |err| switch (err) {
            error.OutOfMemory, error.WriteFailed => return err,
            else => try std.json.Stringify.value(.{ .ok = false, .@"error" = "TypeError", .message = @errorName(err) }, .{}, &out.writer),
        };
    }
    try out.writer.writeAll("]\n");
    return out.written();
}

pub fn main(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    if ((try init.minimal.args.toSlice(a)).len != 1) {
        std.debug.print("Expected a JSON array on standard input.\n", .{});
        return 2;
    }
    const bytes = batch(a, init.io) catch |err| {
        std.debug.print("{s}\n", .{@errorName(err)});
        return 2;
    };
    try std.Io.File.stdout().writeStreamingAll(init.io, bytes);
    return 0;
}

//! Fuzzy search for menus: matches word starts ("ren im" -> "Render Image"),
//! word initials ("ri"), and typos, and ranks the results.
//!
//! Ported from Blender's blenlib/intern/string_search.cc (as copied in BUI
//! core/intern/string_search.cc).  Differences: nothing is allocated (items
//! are limited to `max_words` words and `max_len` bytes), and the edit
//! distance works on bytes, not code points.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");

pub const max_words = 32;
pub const max_len = 256;

/// Separates menu levels in an item: "File ▸ Export ▸ Wavefront".
pub const arrow = "\u{25b8}";

const unused: i8 = -1;

const Words = struct {
    buf: [max_len]u8 = undefined,
    starts: [max_words]u16 = undefined,
    lens: [max_words]u16 = undefined,
    groups: [max_words]u8 = undefined,
    len: usize = 0,

    fn get(self: *const Words, i: usize) []const u8 {
        return self.buf[self.starts[i]..][0..self.lens[i]];
    }

    fn push(self: *Words, start: usize, end: usize, group: u8) void {
        if (self.len == max_words or end <= start) return;
        self.starts[self.len] = @intCast(start);
        self.lens[self.len] = @intCast(end - start);
        self.groups[self.len] = group;
        self.len += 1;
    }

    /// Lower-cases `str` and splits it at spaces, dashes, underscores,
    /// slashes and menu arrows.  Each arrow starts a new group.
    fn extract(self: *Words, str_in: []const u8) void {
        const str = str_in[0..@min(str_in.len, max_len)];
        self.len = 0;
        var group: u8 = 0;
        var word_start: ?usize = null;
        var i: usize = 0;
        while (i < str.len) {
            const is_arrow = std.mem.startsWith(u8, str[i..], arrow);
            const ch = str[i];
            const sep = is_arrow or ch == ' ' or ch == '-' or ch == '_' or ch == '/';
            if (sep) {
                if (word_start) |ws| self.push(ws, i, group);
                word_start = null;
            } else if (word_start == null) {
                word_start = i;
            }
            if (is_arrow) {
                group +|= 1;
                @memset(self.buf[i..][0..arrow.len], ' ');
                i += arrow.len;
            } else {
                self.buf[i] = std.ascii.toLower(ch);
                i += 1;
            }
        }
        if (word_start) |ws| self.push(ws, str.len, group);
    }
};

/// Edit distance where a swap of two neighbours counts as one edit.
pub fn damerauLevenshtein(a: []const u8, b_in: []const u8) usize {
    const b = b_in[0..@min(b_in.len, 63)];
    const row = b.len + 1;
    var rows: [3][64]usize = undefined;
    var v0: []usize = rows[0][0..row];
    var v1: []usize = rows[1][0..row];
    var v2: []usize = rows[2][0..row];
    for (v1, 0..) |*c, i| c.* = i;
    for (a, 0..) |ca, i| {
        v2[0] = i + 1;
        for (b, 0..) |cb, j| {
            var cost = @min(v1[j + 1] + 1, v2[j] + 1, v1[j] + @intFromBool(ca != cb));
            if (i > 0 and j > 0 and ca == b[j - 1] and a[i - 1] == cb) cost = @min(cost, v0[j - 1] + 1);
            v2[j + 1] = cost;
        }
        const t = v0;
        v0 = v1;
        v1 = v2;
        v2 = t;
    }
    return v1[b.len];
}

/// Number of typos needed for `query` to match somewhere in `full`, or null.
pub fn fuzzyErrors(query: []const u8, full: []const u8) ?usize {
    if (std.mem.indexOf(u8, full, query) != null) return 0;
    if (query.len <= 1) return null;
    const max_errors = query.len / 8 + 1;
    if (query.len > full.len + max_errors) return null;

    const window_size = @min(query.len + max_errors, full.len);
    const extra = window_size -| query.len;
    const max_distance = max_errors + extra;
    var begin: usize = 0;
    while (true) {
        const window = full[begin..][0..window_size];
        var distance: usize = 0;
        // Expect the first or second character to be right; it avoids most
        // of the distance computations.
        if (window.len > 0 and (window[0] == query[0] or window[0] == query[1])) {
            distance = damerauLevenshtein(query, window);
            if (distance <= max_distance) return distance;
        }
        if (begin + window_size >= full.len) return null;
        begin = @min(begin + @max(1, distance / 2), full.len - window_size);
    }
}

const Initials = struct {
    words: [max_words]u8 = undefined,
    len: usize = 0,

    fn mainCount(self: *const Initials, item: *const Words, main_group: u8) usize {
        var n: usize = 0;
        for (self.words[0..self.len]) |w| {
            if (item.groups[w] == main_group) n += 1;
        }
        return n;
    }
};

/// Matches `query` against the first letters of words, in order: "msfv"
/// matches "Mark Sharp from Vertices", "seboulo" matches "select boundary
/// loop".  Words may be skipped.
fn matchInitials(query: []const u8, item: *const Words, map: []const i8, main_group: u8, start: usize) ?Initials {
    if (start >= item.len) return null;
    var match: Initials = .{};
    var word_index = start;
    var char_index: usize = 0;
    var first_found: ?usize = null;
    for (query) |qc| {
        while (true) {
            if (word_index >= item.len) {
                // Try again starting at a later word.
                return if (first_found) |f| matchInitials(query, item, map, main_group, f + 1) else null;
            }
            if (map[word_index] != unused) {
                word_index += 1;
                continue;
            }
            const word = item.get(word_index);
            if (char_index < word.len) {
                const wc = word[char_index];
                char_index += 1;
                if (qc == wc) {
                    if (match.len < max_words) {
                        match.words[match.len] = @intCast(word_index);
                        match.len += 1;
                    }
                    if (first_found == null) first_found = word_index;
                    break;
                }
            }
            word_index += 1;
            char_index = 0;
        }
    }
    if (first_found) |f| {
        if (matchInitials(query, item, map, main_group, f + 1)) |sub| {
            if (sub.mainCount(item, main_group) > match.mainCount(item, main_group)) return sub;
        }
    }
    return match;
}

fn bestWordThatStartsWith(query: []const u8, item: *const Words, map: []const i8, main_group: u8, remaining: *const Words, remaining_from: usize) ?usize {
    // If a later query word starts with this one, take the shortest match,
    // or "T > Test" would not match itself.
    var use_shortest = false;
    for (remaining_from..remaining.len) |i| {
        if (std.mem.startsWith(u8, remaining.get(i), query)) {
            use_shortest = true;
            break;
        }
    }
    var best: ?usize = null;
    var best_size: usize = std.math.maxInt(usize);
    var best_in_main = false;
    for (0..item.len) |i| {
        if (map[i] != unused) continue;
        const word = item.get(i);
        if (!std.mem.startsWith(u8, word, query)) continue;
        const better = if (use_shortest) word.len < best_size else !best_in_main;
        if (better) {
            best = i;
            best_size = word.len;
            best_in_main = item.groups[i] == main_group;
        }
    }
    return best;
}

pub const Match = struct {
    score: f32,
    /// Bytes in the words of the last menu level.
    main_len: u32,
    total_len: u32,
};

/// How well `query` matches `item_text`, or null if it does not.  A higher
/// score is a better match.  The last menu level of the item counts most.
pub fn score(query: []const u8, item_text: []const u8) ?Match {
    var q: Words = .{};
    q.extract(query);
    var item: Words = .{};
    item.extract(item_text);
    const main_group: u8 = if (item.len > 0) item.groups[item.len - 1] else 0;

    var map: [max_words]i8 = @splat(unused);
    const deprecated = std.mem.indexOf(u8, item_text, "eprecated") != null;
    var total: f32 = if (deprecated) 500 else 1000;

    for (0..q.len) |qi| {
        const word = q.get(qi);
        if (bestWordThatStartsWith(word, &item, map[0..item.len], main_group, &q, qi + 1)) |wi| {
            total += if (item.groups[wi] == main_group) 10 else 9;
            map[wi] = @intCast(qi);
            continue;
        }
        if (matchInitials(word, &item, map[0..item.len], main_group, 0)) |m| {
            total += if (m.mainCount(&item, main_group) == m.len) 4 else 3;
            for (m.words[0..m.len]) |wi| map[wi] = @intCast(qi);
            continue;
        }
        var matched = false;
        for (0..item.len) |wi| {
            if (map[wi] != unused) continue;
            if (fuzzyErrors(word, item.get(wi))) |errors| {
                total += 3 - @as(f32, @floatFromInt(errors));
                map[wi] = @intCast(qi);
                matched = true;
                break;
            }
        }
        if (!matched) return null;
    }

    // Penalty when the query words are out of order.
    var prev: i8 = unused;
    for (map[0..item.len]) |m| {
        if (m == unused) continue;
        if (prev != unused and prev > m) total -= 1;
        prev = m;
    }

    var main_len: u32 = 0;
    for (0..item.len) |i| {
        if (item.groups[i] == main_group) main_len += item.lens[i];
    }
    return .{ .score = total, .main_len = main_len, .total_len = @intCast(item_text.len) };
}

/// Remembers which items were chosen, most recent first in results for short
/// queries.  Fixed size: the oldest entry is replaced.
pub const Recent = struct {
    hashes: [32]u64 = @splat(0),
    times: [32]u32 = @splat(0),
    clock: u32 = 0,

    pub fn add(self: *Recent, text: []const u8) void {
        const h = std.hash.Wyhash.hash(0, text);
        self.clock += 1;
        var oldest: usize = 0;
        for (self.hashes, 0..) |hash, i| {
            if (hash == h and self.times[i] != 0) {
                self.times[i] = self.clock;
                return;
            }
            if (self.times[i] < self.times[oldest]) oldest = i;
        }
        self.hashes[oldest] = h;
        self.times[oldest] = self.clock;
    }

    pub fn time(self: *const Recent, text: []const u8) u32 {
        const h = std.hash.Wyhash.hash(0, text);
        for (self.hashes, 0..) |hash, i| {
            if (hash == h) return self.times[i];
        }
        return 0;
    }
};

pub const Entry = struct {
    index: u32,
    match: Match,
    recent: u32,
};

/// Fills `out` with the items matching `query`, best first, and returns the
/// filled part.  Items beyond `out.len` matches are dropped.
pub fn rank(query: []const u8, items: []const []const u8, recent: ?*const Recent, out: []Entry) []Entry {
    var n: usize = 0;
    for (items, 0..) |item, i| {
        if (n == out.len) break;
        const m = score(query, item) orelse continue;
        out[n] = .{ .index = @intCast(i), .match = m, .recent = if (recent) |r| r.time(item) else 0 };
        n += 1;
    }
    const found = out[0..n];
    var best: f32 = 0;
    for (found) |e| best = @max(best, e.match.score);

    const Ctx = struct {
        best: f32,
        by_recent: bool,
        by_length: bool,

        fn lessThan(ctx: @This(), a: Entry, b: Entry) bool {
            if (a.match.score != b.match.score) return a.match.score > b.match.score;
            if (a.match.score == ctx.best) {
                // Recently chosen items first while the query is short.
                if (ctx.by_recent and a.recent != b.recent) return a.recent > b.recent;
                // Shorter items are more likely what was meant, and an exact
                // match then comes first.
                if (ctx.by_length) {
                    if (a.match.main_len != b.match.main_len) return a.match.main_len < b.match.main_len;
                    if (a.match.total_len != b.match.total_len) return a.match.total_len < b.match.total_len;
                }
            }
            return a.index < b.index;
        }
    };
    std.sort.pdq(Entry, found, Ctx{ .best = best, .by_recent = query.len <= 1, .by_length = query.len > 0 }, Ctx.lessThan);
    return found;
}

test "word starts, initials and typos match" {
    try std.testing.expect(score("ren im", "Render ▸ Render Image") != null);
    try std.testing.expect(score("msfv", "Mark Sharp from Vertices") != null);
    try std.testing.expect(score("seboulo", "Select Boundary Loop") != null);
    try std.testing.expect(score("rocc", "Rotate Edge CCW") != null);
    try std.testing.expect(score("bose", "Select Boundary") == null);
    try std.testing.expect(score("subdivde", "Subdivide") != null);
    try std.testing.expect(score("xyz", "Subdivide") == null);
}

test "distance" {
    try std.testing.expectEqual(1, damerauLevenshtein("abcd", "abdc"));
    try std.testing.expectEqual(2, damerauLevenshtein("kitten", "sittin"));
}

test "ranking prefers word starts, then shorter items" {
    const items = [_][]const u8{ "Edit ▸ Duplicate Linked", "Object ▸ Duplicate", "File ▸ Save", "Mesh ▸ Delete ▸ Dissolve Edges" };
    var out: [8]Entry = undefined;
    const r = rank("dup", &items, null, &out);
    try std.testing.expectEqual(2, r.len);
    try std.testing.expectEqual(1, r[0].index);
    try std.testing.expectEqual(0, r[1].index);
    try std.testing.expectEqual(0, rank("zzz", &items, null, &out).len);
}

test "recent items come first for a one letter query" {
    const items = [_][]const u8{ "Save", "Select All", "Subdivide" };
    var recent: Recent = .{};
    recent.add("Subdivide");
    var out: [8]Entry = undefined;
    const r = rank("s", &items, &recent, &out);
    try std.testing.expectEqual(2, r[0].index);
}

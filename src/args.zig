const std = @import("std");
const log = std.log;

const Signedness = std.builtin.Signedness;
const Allocator = std.mem.Allocator;
const Array = std.ArrayList;

pub const ArgKind = enum {
    positional,
    option,
    flag,
};

pub const IntSpec = struct {
    signedness: Signedness,
    bit_size: u8,
};

pub const EnumSpec = struct {
    variants: []const []const u8,
};

pub const ArgType = union(enum) {
    string,
    int: IntSpec,
    float,
    bool,
    enumeration: EnumSpec,

    pub const @"i64" = ArgType{ .int = .{ .signedness = .signed, .bit_size = 64 } };
    pub const @"u64" = ArgType{ .int = .{ .signedness = .unsigned, .bit_size = 64 } };
    pub const @"i32" = ArgType{ .int = .{ .signedness = .signed, .bit_size = 32 } };
    pub const @"u32" = ArgType{ .int = .{ .signedness = .unsigned, .bit_size = 32 } };
    pub const @"i16" = ArgType{ .int = .{ .signedness = .signed, .bit_size = 16 } };
    pub const @"u16" = ArgType{ .int = .{ .signedness = .unsigned, .bit_size = 16 } };
    pub const @"i8" = ArgType{ .int = .{ .signedness = .signed, .bit_size = 8 } };
    pub const @"u8" = ArgType{ .int = .{ .signedness = .unsigned, .bit_size = 8 } };
};

pub const Arg = struct {
    name: []const u8,
    description: []const u8,

    kind: ArgKind,
    arg_type: ArgType,

    short: ?u8 = null,
    long: ?[]const u8 = null,

    required: bool = false,
    multiple: bool = false,
};

pub const Subcommand = struct {
    name: []const u8,
    description: []const u8,
    args: []Arg,

    pub fn deinit(self: Subcommand, allocator: Allocator) void {
        allocator.free(self.args);
    }
};

pub const HelpTarget = union(enum) {
    global,
    subcommand: []const u8,
};

pub const Value = union(enum) {
    string: []const u8,
    bool: bool,
    int: i64,
    uint: u64,
    float: f64,
    enumeration: []const u8,
};

pub const ParseError = error{
    UnknownSubcommand,
    UnknownOption,
    MissingOptionValue,
    MissingRequiredArgument,
    UnexpectedPositional,
    DuplicateOption,
    InvalidOptionKind,
    UnsupportedArgType,
    InvalidBoolean,
    InvalidInteger,
    InvalidFloat,
    InvalidEnumVariant,
    OutOfMemory,
};

pub const ParseOutcome = union(enum) {
    ok: ParseResult,
    help_requested: HelpTarget,
};

pub const ParseResult = struct {
    allocator: Allocator,
    subcommand_name: ?[]const u8 = null,
    global_values: std.StringHashMap(Value),
    subcommand_values: std.StringHashMap(Value),

    pub fn deinit(self: ParseResult) void {
        var global_values = self.global_values;
        var subcommand_values = self.subcommand_values;

        global_values.deinit();
        subcommand_values.deinit();
    }

    pub fn getGlobal(self: *const ParseResult, name: []const u8) ?Value {
        return self.global_values.get(name);
    }

    pub fn getSubcommand(self: *const ParseResult, name: []const u8) ?Value {
        return self.subcommand_values.get(name);
    }

    pub fn getGlobalString(self: *const ParseResult, name: []const u8) ?[]const u8 {
        const value = self.getGlobal(name) orelse return null;
        return switch (value) {
            .string => |string| string,
            else => null,
        };
    }

    pub fn getSubcommandString(self: *const ParseResult, name: []const u8) ?[]const u8 {
        const value = self.getSubcommand(name) orelse return null;
        return switch (value) {
            .string => |string| string,
            else => null,
        };
    }

    pub fn getGlobalBool(self: *const ParseResult, name: []const u8) ?bool {
        const value = self.getGlobal(name) orelse return null;
        return switch (value) {
            .bool => |bool_value| bool_value,
            else => null,
        };
    }

    pub fn getSubcommandBool(self: *const ParseResult, name: []const u8) ?bool {
        const value = self.getSubcommand(name) orelse return null;
        return switch (value) {
            .bool => |bool_value| bool_value,
            else => null,
        };
    }
};

pub const SubcommandBuilder = struct {
    allocator: Allocator,

    name: []const u8,
    description: ?[]const u8 = null,
    args: Array(Arg) = .empty,

    pub fn new(allocator: Allocator, name: []const u8) SubcommandBuilder {
        return .{
            .allocator = allocator,
            .name = name,
        };
    }

    pub fn addArg(self: *SubcommandBuilder, arg: Arg) *SubcommandBuilder {
        self.args.append(self.allocator, arg) catch unreachable;
        return self;
    }

    pub fn setDescription(self: *SubcommandBuilder, description: []const u8) *SubcommandBuilder {
        self.description = description;
        return self;
    }

    pub fn build(self: *SubcommandBuilder) Subcommand {
        const subcommand: Subcommand = .{
            .name = self.name,
            .description = self.description orelse "",
            .args = self.args.toOwnedSlice(self.allocator) catch unreachable,
        };

        return subcommand;
    }
};

pub const ParserBuilder = struct {
    allocator: Allocator,

    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
    global_args: Array(Arg) = .empty,
    subcommands: Array(Subcommand) = .empty,
    help: bool = true,

    pub fn new(allocator: Allocator) ParserBuilder {
        return .{
            .allocator = allocator,
        };
    }

    pub fn addGlobalArg(self: *ParserBuilder, arg: Arg) *ParserBuilder {
        self.global_args.append(self.allocator, arg) catch unreachable;
        return self;
    }

    pub fn addSubcommand(self: *ParserBuilder, subcommand: Subcommand) *ParserBuilder {
        self.subcommands.append(self.allocator, subcommand) catch unreachable;
        return self;
    }

    pub fn setHelp(self: *ParserBuilder, value: bool) *ParserBuilder {
        self.help = value;
        return self;
    }

    pub fn setName(self: *ParserBuilder, name: []const u8) *ParserBuilder {
        self.name = name;
        return self;
    }

    pub fn setDescription(self: *ParserBuilder, description: []const u8) *ParserBuilder {
        self.description = description;
        return self;
    }

    pub fn build(self: *ParserBuilder) Parser {
        return .{
            .allocator = self.allocator,
            .name = self.name,
            .description = self.description,
            .global_args = self.global_args.toOwnedSlice(self.allocator) catch unreachable,
            .subcommands = self.subcommands.toOwnedSlice(self.allocator) catch unreachable,
            .help = self.help,
        };
    }
};

pub const Parser = struct {
    allocator: Allocator,

    name: ?[]const u8,
    description: ?[]const u8,

    global_args: []Arg,
    subcommands: []Subcommand,

    help: bool,

    pub fn deinit(self: Parser) void {
        self.allocator.free(self.global_args);
        for (self.subcommands) |subcommand| {
            subcommand.deinit(self.allocator);
        }
        self.allocator.free(self.subcommands);
    }

    pub fn findSubcommand(self: Parser, name: []const u8) ?Subcommand {
        for (self.subcommands) |subcommand| {
            if (std.mem.eql(u8, subcommand.name, name)) {
                return subcommand;
            }
        }

        return null;
    }

    pub fn displayGlobalHelp(self: Parser, arg0: []const u8) void {
        const name = self.name orelse arg0;

        if (self.description) |desc| {
            log.info("{s} - {s}", .{ name, desc });
        } else {
            log.info("{s}", .{name});
        }

        log.info("usage: {s} [global options] <subcommand> [args]", .{name});

        if (self.global_args.len > 0) {
            log.info("global options:", .{});
            self.displayArgList(self.global_args);
        }

        if (self.subcommands.len > 0) {
            log.info("subcommands:", .{});
            for (self.subcommands) |subcommand| {
                log.info("  {s}: {s}", .{ subcommand.name, subcommand.description });
            }
        }
    }

    pub fn displaySubcommandHelp(self: Parser, arg0: []const u8, name: []const u8) void {
        if (self.findSubcommand(name)) |subcommand| {
            const root_name = self.name orelse arg0;
            var usage_writer = std.Io.Writer.Allocating.init(self.allocator);
            defer usage_writer.deinit();
            const writer = &usage_writer.writer;

            log.info("{s} {s} - {s}", .{ root_name, subcommand.name, subcommand.description });
            writer.print(
                "usage: {s} [global options] {s}",
                .{ root_name, subcommand.name },
            ) catch unreachable;

            for (subcommand.args) |arg| {
                switch (arg.kind) {
                    .positional => writer.print(" <{s}>", .{arg.name}) catch unreachable,
                    .option => writer.print(" [--{s} <value>]", .{arg.long orelse arg.name}) catch unreachable,
                    .flag => writer.print(" [--{s}]", .{arg.long orelse arg.name}) catch unreachable,
                }
            }
            log.info("{s}", .{usage_writer.written()});

            if (self.global_args.len > 0) {
                log.info("global options:", .{});
                self.displayArgList(self.global_args);
            }

            if (subcommand.args.len > 0) {
                log.info("arguments:", .{});
                self.displayArgList(subcommand.args);
            }
        }
    }

    fn displayArgList(_: Parser, args: []const Arg) void {
        for (args) |arg| {
            switch (arg.kind) {
                .positional => log.info("  <{s}>: {s}", .{ arg.name, arg.description }),
                .option => {
                    if (arg.short) |short| {
                        log.info("  -{c}, --{s} <value>: {s}", .{ short, arg.long orelse arg.name, arg.description });
                    } else {
                        log.info("  --{s} <value>: {s}", .{ arg.long orelse arg.name, arg.description });
                    }
                },
                .flag => {
                    if (arg.short) |short| {
                        log.info("  -{c}, --{s}: {s}", .{ short, arg.long orelse arg.name, arg.description });
                    } else {
                        log.info("  --{s}: {s}", .{ arg.long orelse arg.name, arg.description });
                    }
                },
            }
        }
    }

    pub fn diagnoseParseError(self: Parser, allocator: Allocator, argv: []const []const u8, err: ParseError) void {
        if (err == error.MissingRequiredArgument) {
            if (self.inferSubcommand(argv)) |selection| {
                if (self.findFirstMissingRequired(allocator, selection.subcommand.args, argv, selection.argv_index + 1) catch null) |arg| {
                    log.err("missing required argument: {s}", .{arg.name});
                } else {
                    log.err("missing required argument", .{});
                }
                self.displaySubcommandHelp(argv[0], selection.subcommand.name);
                return;
            }

            if (self.findFirstMissingRequired(allocator, self.global_args, argv, 1) catch null) |arg| {
                log.err("missing required argument: {s}", .{arg.name});
            } else {
                log.err("missing required argument", .{});
            }
            self.displayGlobalHelp(argv[0]);
            return;
        }

        if (err == error.UnknownSubcommand) {
            if (argv.len > 1) {
                log.err("unknown subcommand: {s}", .{argv[1]});
            } else {
                log.err("unknown subcommand", .{});
            }
            self.displayGlobalHelp(argv[0]);
            return;
        }

        if (err == error.UnknownOption) {
            if (self.findLastOptionToken(argv)) |token| {
                log.err("unknown option: {s}", .{token});
            } else {
                log.err("unknown option", .{});
            }
            return;
        }

        if (err == error.MissingOptionValue) {
            if (self.findLastOptionToken(argv)) |token| {
                log.err("missing value for option: {s}", .{token});
            } else {
                log.err("missing option value", .{});
            }
            return;
        }

        log.err("parse error: {s}", .{@errorName(err)});
    }

    const SubcommandSelection = struct {
        subcommand: Subcommand,
        argv_index: usize,
    };

    fn inferSubcommand(self: Parser, argv: []const []const u8) ?SubcommandSelection {
        var index: usize = 1;
        var positional_only = false;

        while (index < argv.len) {
            const token = argv[index];

            if (!positional_only and std.mem.eql(u8, token, "--")) {
                positional_only = true;
                index += 1;
                continue;
            }

            if (!positional_only and std.mem.startsWith(u8, token, "--")) {
                const name_value = token[2..];
                const equal_index = std.mem.indexOfScalar(u8, name_value, '=');
                const name = if (equal_index) |idx| name_value[0..idx] else name_value;
                const global_arg = self.findLongArg(self.global_args, name) orelse return null;
                if (self.requiresValue(global_arg) and equal_index == null) index += 1;
                index += 1;
                continue;
            }

            if (!positional_only and token.len > 1 and token[0] == '-') {
                if (token.len == 2) {
                    const global_arg = self.findShortArg(self.global_args, token[1]) orelse return null;
                    if (self.requiresValue(global_arg)) index += 1;
                }
                index += 1;
                continue;
            }

            return .{
                .subcommand = self.findSubcommand(token) orelse return null,
                .argv_index = index,
            };
        }

        return null;
    }

    fn findFirstMissingRequired(
        self: Parser,
        allocator: Allocator,
        args: []const Arg,
        argv: []const []const u8,
        start_index: usize,
    ) Allocator.Error!?Arg {
        var seen = std.StringHashMap(void).init(allocator);
        defer seen.deinit();

        var positional_index: usize = 0;
        var positional_only = false;
        var index = start_index;

        while (index < argv.len) : (index += 1) {
            const token = argv[index];

            if (!positional_only and std.mem.eql(u8, token, "--")) {
                positional_only = true;
                continue;
            }

            if (!positional_only and std.mem.startsWith(u8, token, "--")) {
                const name_value = token[2..];
                const equal_index = std.mem.indexOfScalar(u8, name_value, '=');
                const name = if (equal_index) |idx| name_value[0..idx] else name_value;
                const arg = self.findLongArg(args, name) orelse continue;
                try seen.put(arg.name, {});
                if (self.requiresValue(arg) and equal_index == null and index + 1 < argv.len) index += 1;
                continue;
            }

            if (!positional_only and token.len > 1 and token[0] == '-') {
                if (token.len > 2) {
                    for (token[1..]) |short| {
                        const arg = self.findShortArg(args, short) orelse continue;
                        try seen.put(arg.name, {});
                    }
                    continue;
                }

                const arg = self.findShortArg(args, token[1]) orelse continue;
                try seen.put(arg.name, {});
                if (self.requiresValue(arg) and index + 1 < argv.len) index += 1;
                continue;
            }

            const positional_arg = self.nextPositionalArg(args, positional_index) orelse continue;
            positional_index += 1;
            try seen.put(positional_arg.name, {});
        }

        for (args) |arg| {
            if (arg.required and !seen.contains(arg.name)) {
                return arg;
            }
        }

        return null;
    }

    fn findLastOptionToken(_: Parser, argv: []const []const u8) ?[]const u8 {
        var index = argv.len;
        while (index > 1) {
            index -= 1;
            const token = argv[index];
            if (std.mem.startsWith(u8, token, "--")) return token;
            if (token.len > 1 and token[0] == '-') return token;
        }

        return null;
    }

    fn putValue(
        self: Parser,
        values: *std.StringHashMap(Value),
        arg: Arg,
        value: Value,
    ) ParseError!void {
        _ = self;

        if (!arg.multiple and values.contains(arg.name)) {
            return ParseError.DuplicateOption;
        }

        try values.put(arg.name, value);
    }

    fn findLongArg(_: Parser, args: []const Arg, name: []const u8) ?Arg {
        for (args) |arg| {
            if (arg.long) |long| {
                if (std.mem.eql(u8, long, name)) {
                    return arg;
                }
            }
        }

        return null;
    }

    fn findShortArg(_: Parser, args: []const Arg, short: u8) ?Arg {
        for (args) |arg| {
            if (arg.short) |arg_short| {
                if (arg_short == short) {
                    return arg;
                }
            }
        }

        return null;
    }

    fn nextPositionalArg(_: Parser, args: []const Arg, positional_index: usize) ?Arg {
        var seen: usize = 0;
        for (args) |arg| {
            if (arg.kind != .positional) continue;
            if (seen == positional_index) return arg;
            seen += 1;
        }

        return null;
    }

    fn requiresValue(_: Parser, arg: Arg) bool {
        return switch (arg.kind) {
            .flag => false,
            .option, .positional => true,
        };
    }

    fn parseScalarValue(_: Parser, arg: Arg, raw: []const u8) ParseError!Value {
        return switch (arg.arg_type) {
            .string => .{ .string = raw },
            .bool => {
                if (std.mem.eql(u8, raw, "true")) return .{ .bool = true };
                if (std.mem.eql(u8, raw, "false")) return .{ .bool = false };
                return ParseError.InvalidBoolean;
            },
            .int => |spec| switch (spec.signedness) {
                .signed => .{ .int = switch (spec.bit_size) {
                    8 => std.fmt.parseInt(i8, raw, 10) catch return ParseError.InvalidInteger,
                    16 => std.fmt.parseInt(i16, raw, 10) catch return ParseError.InvalidInteger,
                    32 => std.fmt.parseInt(i32, raw, 10) catch return ParseError.InvalidInteger,
                    64 => std.fmt.parseInt(i64, raw, 10) catch return ParseError.InvalidInteger,
                    else => return ParseError.UnsupportedArgType,
                } },
                .unsigned => .{ .uint = switch (spec.bit_size) {
                    8 => std.fmt.parseInt(u8, raw, 10) catch return ParseError.InvalidInteger,
                    16 => std.fmt.parseInt(u16, raw, 10) catch return ParseError.InvalidInteger,
                    32 => std.fmt.parseInt(u32, raw, 10) catch return ParseError.InvalidInteger,
                    64 => std.fmt.parseInt(u64, raw, 10) catch return ParseError.InvalidInteger,
                    else => return ParseError.UnsupportedArgType,
                } },
            },
            .float => .{ .float = std.fmt.parseFloat(f64, raw) catch return ParseError.InvalidFloat },
            .enumeration => |spec| {
                for (spec.variants) |variant| {
                    if (std.mem.eql(u8, variant, raw)) {
                        return .{ .enumeration = raw };
                    }
                }

                return ParseError.InvalidEnumVariant;
            },
        };
    }

    fn parseLongOption(
        self: Parser,
        values: *std.StringHashMap(Value),
        args: []const Arg,
        token: []const u8,
        argv: []const []const u8,
        index: *usize,
    ) ParseError!void {
        const name_value = token[2..];
        const equal_index = std.mem.indexOfScalar(u8, name_value, '=');

        const name = if (equal_index) |idx| name_value[0..idx] else name_value;
        const inline_value = if (equal_index) |idx| name_value[idx + 1 ..] else null;

        const arg = self.findLongArg(args, name) orelse return ParseError.UnknownOption;

        if (!self.requiresValue(arg)) {
            if (inline_value != null) return ParseError.InvalidOptionKind;
            return self.putValue(values, arg, .{ .bool = true });
        }

        const raw_value = if (inline_value) |value|
            value
        else blk: {
            if (index.* + 1 >= argv.len) return ParseError.MissingOptionValue;
            index.* += 1;
            break :blk argv[index.*];
        };

        try self.putValue(values, arg, try self.parseScalarValue(arg, raw_value));
    }

    fn parseShortOption(
        self: Parser,
        values: *std.StringHashMap(Value),
        args: []const Arg,
        token: []const u8,
        argv: []const []const u8,
        index: *usize,
    ) ParseError!void {
        if (token.len < 2) return ParseError.UnknownOption;

        if (token.len > 2) {
            for (token[1..]) |short| {
                const bundled_arg = self.findShortArg(args, short) orelse return ParseError.UnknownOption;
                if (self.requiresValue(bundled_arg)) return ParseError.InvalidOptionKind;
                try self.putValue(values, bundled_arg, .{ .bool = true });
            }
            return;
        }

        const arg = self.findShortArg(args, token[1]) orelse return ParseError.UnknownOption;

        if (!self.requiresValue(arg)) {
            return self.putValue(values, arg, .{ .bool = true });
        }

        if (index.* + 1 >= argv.len) return ParseError.MissingOptionValue;
        index.* += 1;
        try self.putValue(values, arg, try self.parseScalarValue(arg, argv[index.*]));
    }

    fn parseArgs(
        self: Parser,
        values: *std.StringHashMap(Value),
        args: []const Arg,
        argv: []const []const u8,
        start_index: usize,
    ) ParseError!void {
        var index = start_index;
        var positional_index: usize = 0;
        var positional_only = false;

        while (index < argv.len) : (index += 1) {
            const token = argv[index];

            if (!positional_only and std.mem.eql(u8, token, "--")) {
                positional_only = true;
                continue;
            }

            if (!positional_only and std.mem.eql(u8, token, "--help")) {
                return ParseError.UnknownOption;
            }

            if (!positional_only and std.mem.startsWith(u8, token, "--")) {
                try self.parseLongOption(values, args, token, argv, &index);
                continue;
            }

            if (!positional_only and token.len > 1 and token[0] == '-') {
                try self.parseShortOption(values, args, token, argv, &index);
                continue;
            }

            const positional_arg = self.nextPositionalArg(args, positional_index) orelse {
                return ParseError.UnexpectedPositional;
            };
            positional_index += 1;
            try self.putValue(values, positional_arg, try self.parseScalarValue(positional_arg, token));
        }
    }

    fn validateRequired(_: Parser, values: *const std.StringHashMap(Value), args: []const Arg) ParseError!void {
        for (args) |arg| {
            if (!arg.required) continue;
            if (!values.contains(arg.name)) {
                return ParseError.MissingRequiredArgument;
            }
        }
    }

    pub fn parse(self: Parser, allocator: Allocator, argv: []const []const u8) !ParseOutcome {
        var result: ParseResult = .{
            .allocator = allocator,
            .global_values = .init(allocator),
            .subcommand_values = .init(allocator),
        };
        errdefer result.deinit();

        if (argv.len <= 1) {
            if (self.help) {
                return .{ .help_requested = .global };
            }
            try self.validateRequired(&result.global_values, self.global_args);
            return .{ .ok = result };
        }

        var index: usize = 1;
        var positional_only = false;
        while (index < argv.len) {
            const token = argv[index];

            if (!positional_only and std.mem.eql(u8, token, "--")) {
                positional_only = true;
                index += 1;
                continue;
            }

            if (!positional_only and self.help and std.mem.eql(u8, token, "--help")) {
                return .{ .help_requested = .global };
            }

            if (!positional_only and std.mem.startsWith(u8, token, "--")) {
                try self.parseLongOption(&result.global_values, self.global_args, token, argv, &index);
                index += 1;
                continue;
            }

            if (!positional_only and token.len > 1 and token[0] == '-') {
                try self.parseShortOption(&result.global_values, self.global_args, token, argv, &index);
                index += 1;
                continue;
            }

            const subcommand = self.findSubcommand(token) orelse return ParseError.UnknownSubcommand;
            result.subcommand_name = subcommand.name;

            if (self.help) {
                for (argv[index + 1 ..]) |rest| {
                    if (std.mem.eql(u8, rest, "--help")) {
                        return .{ .help_requested = .{ .subcommand = subcommand.name } };
                    }
                }
            }

            try self.parseArgs(&result.subcommand_values, subcommand.args, argv, index + 1);
            try self.validateRequired(&result.global_values, self.global_args);
            try self.validateRequired(&result.subcommand_values, subcommand.args);
            return .{ .ok = result };
        }

        try self.validateRequired(&result.global_values, self.global_args);
        return .{ .ok = result };
    }
};

test "parse option-centric command with global and subcommand args" {
    const testing = std.testing;

    var parser = ParserBuilder.new(testing.allocator)
        .setName("app")
        .addGlobalArg(.{
            .name = "verbose",
            .description = "Enable verbose logs",
            .kind = .flag,
            .arg_type = .bool,
            .short = 'v',
            .long = "verbose",
        })
        .addSubcommand(SubcommandBuilder.new(testing.allocator, "build")
            .setDescription("Compile an input file")
            .addArg(.{
                .name = "input",
                .description = "Input file",
                .kind = .positional,
                .arg_type = .string,
                .required = true,
            })
            .addArg(.{
                .name = "output",
                .description = "Output path",
                .kind = .option,
                .arg_type = .string,
                .long = "output",
            })
            .addArg(.{
                .name = "jobs",
                .description = "Job count",
                .kind = .option,
                .arg_type = ArgType.u32,
                .long = "jobs",
            })
            .addArg(.{
                .name = "mode",
                .description = "Compilation mode",
                .kind = .option,
                .arg_type = .{ .enumeration = .{ .variants = &.{ "debug", "release" } } },
                .long = "mode",
            })
            .build())
        .build();
    defer parser.deinit();

    const argv = [_][]const u8{
        "app",
        "--verbose",
        "build",
        "main.zig",
        "--output",
        "app",
        "--jobs=4",
        "--mode",
        "release",
    };

    const outcome = try parser.parse(testing.allocator, &argv);
    switch (outcome) {
        .help_requested => return error.UnexpectedHelpRequest,
        .ok => |result| {
            defer result.deinit();

            try testing.expectEqualStrings("build", result.subcommand_name.?);
            try testing.expectEqual(true, result.global_values.get("verbose").?.bool);
            try testing.expectEqualStrings("main.zig", result.subcommand_values.get("input").?.string);
            try testing.expectEqualStrings("app", result.subcommand_values.get("output").?.string);
            try testing.expectEqual(@as(u64, 4), result.subcommand_values.get("jobs").?.uint);
            try testing.expectEqualStrings("release", result.subcommand_values.get("mode").?.enumeration);
        },
    }
}

test "parse returns subcommand help request" {
    const testing = std.testing;

    var parser = ParserBuilder.new(testing.allocator)
        .setName("app")
        .addSubcommand(SubcommandBuilder.new(testing.allocator, "run")
            .setDescription("Run a program")
            .build())
        .build();
    defer parser.deinit();

    const argv = [_][]const u8{ "app", "run", "--help" };
    const outcome = try parser.parse(testing.allocator, &argv);

    switch (outcome) {
        .ok => return error.ExpectedHelpRequest,
        .help_requested => |target| switch (target) {
            .global => return error.ExpectedSubcommandHelp,
            .subcommand => |name| try testing.expectEqualStrings("run", name),
        },
    }
}

test "parse rejects missing required positional" {
    const testing = std.testing;

    var parser = ParserBuilder.new(testing.allocator)
        .setName("app")
        .addSubcommand(SubcommandBuilder.new(testing.allocator, "run")
            .setDescription("Run a program")
            .addArg(.{
                .name = "program",
                .description = "Program path",
                .kind = .positional,
                .arg_type = .string,
                .required = true,
            })
            .build())
        .build();
    defer parser.deinit();

    const argv = [_][]const u8{ "app", "run" };
    try testing.expectError(ParseError.MissingRequiredArgument, parser.parse(testing.allocator, &argv));
}

test "parse supports bundled short flags" {
    const testing = std.testing;

    var parser = ParserBuilder.new(testing.allocator)
        .setName("app")
        .addGlobalArg(.{
            .name = "verbose",
            .description = "Enable verbose logs",
            .kind = .flag,
            .arg_type = .bool,
            .short = 'v',
            .long = "verbose",
        })
        .addGlobalArg(.{
            .name = "quiet",
            .description = "Suppress non-error logs",
            .kind = .flag,
            .arg_type = .bool,
            .short = 'q',
            .long = "quiet",
        })
        .addSubcommand(SubcommandBuilder.new(testing.allocator, "run")
            .setDescription("Run a program")
            .addArg(.{
                .name = "program",
                .description = "Program path",
                .kind = .positional,
                .arg_type = .string,
                .required = true,
            })
            .build())
        .build();
    defer parser.deinit();

    const argv = [_][]const u8{ "app", "-vq", "run", "program.bf" };
    const outcome = try parser.parse(testing.allocator, &argv);

    switch (outcome) {
        .help_requested => return error.UnexpectedHelpRequest,
        .ok => |result| {
            defer result.deinit();

            try testing.expectEqual(true, result.getGlobalBool("verbose").?);
            try testing.expectEqual(true, result.getGlobalBool("quiet").?);
            try testing.expectEqualStrings("program.bf", result.getSubcommandString("program").?);
        },
    }
}

test "parse supports -- to stop option parsing inside subcommand" {
    const testing = std.testing;

    var parser = ParserBuilder.new(testing.allocator)
        .setName("app")
        .addSubcommand(SubcommandBuilder.new(testing.allocator, "run")
            .setDescription("Run a program")
            .addArg(.{
                .name = "program",
                .description = "Program path",
                .kind = .positional,
                .arg_type = .string,
                .required = true,
            })
            .addArg(.{
                .name = "rest",
                .description = "Trailing operand",
                .kind = .positional,
                .arg_type = .string,
                .required = true,
            })
            .build())
        .build();
    defer parser.deinit();

    const argv = [_][]const u8{ "app", "run", "--", "-not-an-option", "tail" };
    const outcome = try parser.parse(testing.allocator, &argv);

    switch (outcome) {
        .help_requested => return error.UnexpectedHelpRequest,
        .ok => |result| {
            defer result.deinit();

            try testing.expectEqualStrings("-not-an-option", result.getSubcommandString("program").?);
            try testing.expectEqualStrings("tail", result.getSubcommandString("rest").?);
        },
    }
}

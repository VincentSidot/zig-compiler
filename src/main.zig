const std = @import("std");
const args = @import("args.zig");

const fib = @import("apps/fib.zig");
const brainfuck = @import("apps/brainfuck.zig");
const elf = @import("apps/elf.zig");

pub fn main(init: std.process.Init) !void {
    const parser = buildParser(init.gpa);
    defer parser.deinit();

    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    const outcome = parser.parse(init.gpa, argv) catch |err| {
        parser.diagnoseParseError(init.gpa, argv, err);
        std.process.exit(1);
    };

    switch (outcome) {
        .help_requested => |target| switch (target) {
            .global => parser.displayGlobalHelp(argv[0]),
            .subcommand => |name| parser.displaySubcommandHelp(argv[0], name),
        },
        .ok => |result| {
            defer result.deinit();
            try dispatch(init, result);
        },
    }
}

fn buildParser(allocator: std.mem.Allocator) args.Parser {
    var builder = args.ParserBuilder.new(allocator);
    var fib_cmd = args.SubcommandBuilder.new(allocator, "fib");
    var brainfuck_cmd = args.SubcommandBuilder.new(allocator, "brainfuck");
    var elf_cmd = args.SubcommandBuilder.new(allocator, "elf");

    return builder
        .setName("app")
        .setDescription("Compiler experiments and code generation demos")
        .addGlobalArg(.{
            .name = "verbose",
            .description = "Enable verbose logs",
            .kind = .flag,
            .arg_type = .bool,
            .short = 'v',
            .long = "verbose",
        })
        .addSubcommand(fib_cmd
            .setDescription("Execute generated Fibonacci machine code")
            .addArg(.{
                .name = "n",
                .description = "Input for Fibonacci evaluation",
                .kind = .option,
                .arg_type = args.ArgType.u64,
                .long = "n",
            })
            .addArg(.{
                .name = "mode",
                .description = "Code generation backend",
                .kind = .option,
                .arg_type = .{ .enumeration = .{ .variants = &.{ "legacy", "engine" } } },
                .long = "mode",
            })
            .build())
        .addSubcommand(brainfuck_cmd
            .setDescription("Interpret, JIT, or emit ELF from Brainfuck source")
            .addArg(.{
                .name = "input",
                .description = "Path to the Brainfuck source file",
                .kind = .positional,
                .arg_type = .string,
                .required = true,
            })
            .addArg(.{
                .name = "mode",
                .description = "Execution mode: interpret, jit, or elf",
                .kind = .option,
                .arg_type = .{ .enumeration = .{ .variants = &.{ "interpret", "jit", "elf" } } },
                .short = 'm',
                .long = "mode",
            })
            .addArg(.{
                .name = "output",
                .description = "Optional output path for JIT bytes or mandatory output in elf mode",
                .kind = .option,
                .arg_type = .string,
                .short = 'o',
                .long = "output",
            })
            .addArg(.{
                .name = "time",
                .description = "Measure execution time",
                .kind = .flag,
                .arg_type = .bool,
                .short = 't',
                .long = "time",
            })
            .build())
        .addSubcommand(elf_cmd
            .setDescription("Generate the sample ELF executable")
            .addArg(.{
                .name = "output",
                .description = "Path to the ELF output file",
                .kind = .option,
                .arg_type = .string,
                .short = 'o',
                .long = "output",
            })
            .build())
        .build();
}

fn dispatch(init: std.process.Init, result: args.ParseResult) !void {
    const subcommand = result.subcommand_name orelse {
        std.debug.print("no subcommand selected\n", .{});
        std.process.exit(1);
    };

    if (std.mem.eql(u8, subcommand, "fib")) {
        try fib.run(init.gpa, try decodeFibOptions(result));
        return;
    }

    if (std.mem.eql(u8, subcommand, "brainfuck")) {
        try brainfuck.start(init, try decodeBrainfuckOptions(result));
        return;
    }

    if (std.mem.eql(u8, subcommand, "elf")) {
        try elf.generate(init.gpa, init.io, decodeElfOutput(result));
        return;
    }

    std.debug.print("unhandled subcommand: {s}\n", .{subcommand});
    std.process.exit(1);
}

fn decodeFibOptions(result: args.ParseResult) !fib.Options {
    var options: fib.Options = .{};

    if (result.getSubcommand("n")) |value| {
        options.n = switch (value) {
            .uint => |n| n,
            else => return error.InvalidFibValue,
        };
    }

    if (result.getSubcommand("mode")) |value| {
        const mode = switch (value) {
            .enumeration => |name| name,
            else => return error.InvalidFibMode,
        };

        if (std.mem.eql(u8, mode, "legacy")) {
            options.mode = .Legacy;
        } else if (std.mem.eql(u8, mode, "engine")) {
            options.mode = .Engine;
        } else {
            return error.InvalidFibMode;
        }
    }

    return options;
}

fn decodeBrainfuckOptions(result: args.ParseResult) !brainfuck.Options {
    var options: brainfuck.Options = .{
        .input_path = result.getSubcommandString("input") orelse return error.MissingBrainfuckInput,
    };

    if (result.getSubcommand("mode")) |value| {
        const mode = switch (value) {
            .enumeration => |name| name,
            else => return error.InvalidBrainfuckMode,
        };

        if (std.mem.eql(u8, mode, "interpret")) {
            options.mode = .interpret;
        } else if (std.mem.eql(u8, mode, "jit")) {
            options.mode = .jit;
        } else if (std.mem.eql(u8, mode, "elf")) {
            options.mode = .elf;
        } else {
            return error.InvalidBrainfuckMode;
        }
    }

    options.output_path = result.getSubcommandString("output");
    options.measure_time = result.getSubcommandBool("time") orelse false;

    if (options.mode == .elf and options.output_path == null) {
        std.log.err("brainfuck elf mode requires --output <path>", .{});
        return error.MissingBrainfuckElfOutput;
    }

    return options;
}

fn decodeElfOutput(result: args.ParseResult) []const u8 {
    return result.getSubcommandString("output") orelse "output.elf";
}

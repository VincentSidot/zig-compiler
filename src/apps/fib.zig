//! Simple example of executing jit compiled fibonacci function.

// Standard library
const std = @import("std");
const log = std.log;

// Loader
const loader = @import("../loader.zig");

// Assembly engine
const Engine = @import("../backend/engine/engine.zig");

fn generate_code_engine(allocator: std.mem.Allocator) ![]u8 {
    var engine = Engine.init(allocator);
    defer engine.deinit();

    const rm_a: Engine.Arg = .{
        .mem = .{
            .size = .qword,
            .reg = .rbp,
            .disp = -8,
        },
    };
    const rm_b: Engine.Arg = .{
        .mem = .{
            .size = .qword,
            .reg = .rbp,
            .disp = -16,
        },
    };

    const loop_start = try engine.label();
    const loop_end = try engine.label();

    engine.push(.rbp);
    engine.mov(.rbp, .rsp);
    engine.sub(.rsp, Engine.Arg.immediate(16));
    engine.mov(rm_a, Engine.Arg.immediate(0));
    engine.mov(rm_b, Engine.Arg.immediate(1));
    engine.xor(.rax, .rax);
    engine.dec(.rdi);
    try engine.bind(loop_start);
    engine.cmp(.rax, .rdi);
    engine.jcc(.ge, .{ .label = loop_end });
    engine.inc(.rax);
    engine.mov(.r8, rm_a);
    engine.add(.r8, rm_b);
    engine.mov(.r9, rm_b);
    engine.mov(rm_a, .r9);
    engine.mov(rm_b, .r8);
    engine.jmp(.{ .label = loop_start });
    try engine.bind(loop_end);
    engine.mov(.rax, rm_b);
    engine.add(.rsp, Engine.Arg.immediate(16));
    engine.pop(.rbp);
    engine.ret();

    try engine.finalize();
    return try engine.takeBytes();
}

fn fib(n: u64) u64 {
    if (n <= 1) {
        return n;
    }

    var a: u64 = 0;
    var b: u64 = 1;

    for (0..n - 1) |_| {
        const temp = a + b;
        a = b;
        b = temp;
    }

    return b;
}

pub const Options = struct {
    n: u64 = 10,
};

pub fn run(allocator: std.mem.Allocator, options: Options) !void {
    const bytecode = try generate_code_engine(allocator);
    defer allocator.free(bytecode);

    // Now we have the machine code for our hello world program in the writer's buffer.
    const program = try loader.load_from_memory(
        fn (u64) callconv(.c) u64,
        bytecode,
    );

    log.info("Executing the generated machine code...", .{});

    // Execute the program.
    const result = program.f()(options.n);
    const expected = fib(options.n);

    if (result != expected) {
        log.err("Unexpected result: got {d}, expected {d}", .{ result, expected });
    } else {
        log.info("Execution successful: fib({d}) = {d}", .{ options.n, result });
    }

    log.info("Execution finished.", .{});
}

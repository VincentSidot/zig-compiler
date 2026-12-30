const std = @import("std");
const log = std.log;

const Writer = std.Io.Writer;

const builtin = @import("builtin");

const encoder = @import("../../backend/encoder/lib.zig");

const runner = @import("runner.zig");
const BrainfuckInterpreter = runner.BrainfuckInterpreter;

const loader = @import("../../loader.zig");
const FunctionLoader = loader.FunctionLoader;

const helper = @import("../../helper.zig");
const setRawMode = helper.setRawMode;
const restoreTerminal = helper.restoreTerminal;

const Engine = @import("../../backend/engine/engine.zig").Engine;

/// Native-code version of a Brainfuck program plus its executable mapping.
pub const BrainFuckCompiled = @This();

const FnType = fn (mem: *u8) callconv(.c) void;

const Bytecode = std.ArrayList(u8);

allocator: std.mem.Allocator,
program: FunctionLoader(FnType),
raw: []u8,

/// Compiles a lowered Brainfuck program to native x86-64 code and loads it into executable memory.
pub fn compile(interpreted: *BrainfuckInterpreter) !BrainFuckCompiled {
    // Use the same allocator as the interpreter
    const allocator = interpreted.allocator;

    var engine = Engine.init(allocator);
    defer engine.deinit();

    // Compile the Brainfuck code into bytecode
    //
    // In this implementation, we will expect following:
    //
    // - The memory address is passed via the first argument (rdi register)
    // - All the logic will be implemented arround rax register
    // - The bytecode will be a sequence of x86-64 machine code instructions
    // - The bytecode will be executed as a function with the signature:
    // `fn (mem: []u8) callconv(.c) void`
    try compile_with_engine(
        allocator,
        interpreted.program,
        &engine,
    );
    try engine.finalize();

    const bytecode = try engine.takeBytes();
    errdefer allocator.free(bytecode);

    const program = try loader.load_from_memory(FnType, bytecode);

    return BrainFuckCompiled{
        .allocator = allocator,
        .program = program,
        .raw = bytecode,
    };
}

/// Executes a compiled Brainfuck program against `memory`.
pub fn execute(compiled: *const BrainFuckCompiled, memory: []u8) !void {
    const func = compiled.program.f();
    const ptr: *u8 = &memory[0];

    try setRawMode();
    defer restoreTerminal() catch {};

    func(ptr);
}

/// Releases the executable mapping and owned machine-code bytes.
pub fn deinit(compiled: BrainFuckCompiled) void {
    // Free the executable mapping and compiled bytecode copy.
    compiled.program.deinit();
    compiled.allocator.free(compiled.raw);
}

const op = encoder.opcode;
const reg = encoder.register;
const extractBits = encoder.extractBits;

pub fn compile_with_engine(
    allocator: std.mem.Allocator,
    program: []const BrainfuckInterpreter.Lexer,
    engine: *Engine,
) !void {
    const _putc = try engine.label();
    const PUTC: Engine.CallTarget = .{ .label = _putc };

    const _getc = try engine.label();
    const GETC: Engine.CallTarget = .{ .label = _getc };

    const LoopStack = struct {
        start: Engine.Label,
        end: Engine.Label,
    };

    var loop_stack = std.ArrayList(LoopStack).empty;
    defer loop_stack.deinit(allocator);

    // R12
    const TAPE_REGISTER: Engine.Arg = .r12;
    // [R12]
    const TAPE_REGISTIER_MEM: Engine.Arg = .{ .mem = .{ .reg = .r12, .size = .byte } };
    const Arg = Engine.Arg;

    // Generate the code.
    engine.push(TAPE_REGISTER);

    // TAPE is passed as the first argument in rdi.
    engine.mov(TAPE_REGISTER, .rdi);

    for (program) |code| {
        switch (code.kind) {
            .add => |disp| {
                if (builtin.mode == .debug) {
                    if (disp < -128 or disp > 127) {
                        log.warn(
                            "Disp value {d} is out of range for 8-bit immediate. It will be truncated to fit.",
                            .{disp},
                        );
                    }
                }

                const trunc: i8 = @truncate(disp);
                const raw: u8 = @bitCast(trunc);

                engine.add(
                    TAPE_REGISTIER_MEM,
                    Arg.raw8(raw),
                );
            },
            .move => |disp| {
                engine.add(TAPE_REGISTER, Arg.immediate(disp));
            },
            .input => {
                engine.call(GETC);
            },
            .output => {
                engine.call(PUTC);
            },
            .loop_start => {
                const loop_start = try engine.label();
                const loop_end = try engine.label();

                try engine.bind(loop_start);
                engine.@"test"(TAPE_REGISTIER_MEM, Arg.raw8(0xFF));
                engine.jcc(.e, .{ .label = loop_end });

                try loop_stack.append(allocator, .{
                    .start = loop_start,
                    .end = loop_end,
                });
            },
            .loop_end => {
                const loop = loop_stack.pop() orelse {
                    return error.UnmatchedLoopEnd;
                };

                engine.@"test"(TAPE_REGISTIER_MEM, Arg.raw8(0xFF));
                engine.jcc(.ne, .{ .label = loop.start });
                try engine.bind(loop.end);
            },
        }
    }

    engine.pop(TAPE_REGISTER);
    engine.ret();

    // Define PUTC & GETC functions

    const SYS_read = 0;
    const SYS_write = 1;

    const STDIN_FD: usize = 0;
    const STDOUT_FD: usize = 1;

    try sys_tape_arg3_engine(
        TAPE_REGISTER,
        engine,
        _putc,
        SYS_write,
        STDOUT_FD,
        1,
    );
    try sys_tape_arg3_engine(
        TAPE_REGISTER,
        engine,
        _getc,
        SYS_read,
        STDIN_FD,
        1,
    );
}

fn sys_tape_arg3_engine(
    comptime TAPE_REG: Engine.Arg,
    engine: *Engine,
    label: Engine.Label,
    sys: usize,
    arg1: usize,
    arg2: usize,
) !void {

    // Define label
    try engine.bind(label);

    engine.push(TAPE_REG);

    if (TAPE_REG != .rsi) {
        engine.mov(.rsi, TAPE_REG);
    }

    engine.mov(.rdx, Engine.Arg.unsigned(arg2));
    engine.mov(.rdi, Engine.Arg.unsigned(arg1));
    engine.mov(.rax, Engine.Arg.unsigned(sys));
    engine.syscall();
    engine.pop(TAPE_REG);
    engine.ret();

    return;
}

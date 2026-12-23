`timescale 1ns/1ps

////////////////////////////////////////////////////////////////////////////////////
//
//  core_tb.v
//
//  Testbench general del core RISCV.
//
//  1. Ejecuta el programa de demostración de inst_mem.v.
//  2. Prueba cada instrucción de RV64I a través del datapath completo.
//  3. Ejecuta un programa recursivo con pila, llamadas y retornos.
//
//  Cada programa termina cuando el core activa core_halt.
//
////////////////////////////////////////////////////////////////////////////////////

module core_tb;

  localparam [6:0] OP       = 7'b0110011;
  localparam [6:0] OP_32    = 7'b0111011;
  localparam [6:0] OP_IMM   = 7'b0010011;
  localparam [6:0] OP_IMM32 = 7'b0011011;
  localparam [6:0] LOAD     = 7'b0000011;
  localparam [6:0] STORE    = 7'b0100011;
  localparam [6:0] BRANCH   = 7'b1100011;
  localparam [6:0] LUI      = 7'b0110111;
  localparam [6:0] AUIPC    = 7'b0010111;
  localparam [6:0] JAL      = 7'b1101111;
  localparam [6:0] JALR     = 7'b1100111;

  localparam [31:0] EBREAK = 32'h00100073;
  localparam [31:0] ECALL  = 32'h00000073;

  localparam [63:0] MINUS_1 = 64'hffff_ffff_ffff_ffff;
  localparam [63:0] MIN_64  = 64'h8000_0000_0000_0000;
  localparam [63:0] CANARY  = 64'hdead_beef_dead_beef; // Valor previo de rd

  reg clk;
  reg reset;
  wire halt;

  integer failures;
  integer checks;
  integer cycles;
  integer i;

  core u_core(
      .core_clk(clk),
      .core_reset(reset),
      .core_halt(halt)
  );

  always #5 clk = ~clk;

  // ---------------------------------------------------------------------------
  // Codificación de los formatos de instrucción. En las pruebas individuales
  // rs1 = x1, rs2 = x2 y rd = x3.
  // ---------------------------------------------------------------------------
  function [31:0] r_type;
    input [6:0] opcode;
    input [6:0] funct7;
    input [2:0] funct3;
    r_type = {funct7, 5'd2, 5'd1, funct3, 5'd3, opcode};
  endfunction

  function [31:0] i_type;
    input [6:0] opcode;
    input [2:0] funct3;
    input [11:0] imm;
    i_type = {imm, 5'd1, funct3, 5'd3, opcode};
  endfunction

  function [31:0] s_type;
    input [2:0] funct3;
    input [11:0] imm;
    s_type = {imm[11:5], 5'd2, 5'd1, funct3, imm[4:0], STORE};
  endfunction

  function [31:0] b_type;
    input [2:0] funct3;
    input [12:0] imm;
    b_type = {imm[12], imm[10:5], 5'd2, 5'd1, funct3, imm[4:1], imm[11], BRANCH};
  endfunction

  function [31:0] j_type;
    input [20:0] imm;
    j_type = {imm[20], imm[10:1], imm[11], imm[19:12], 5'd3, JAL};
  endfunction

  // ---------------------------------------------------------------------------
  // Utilidades
  // ---------------------------------------------------------------------------
  task check;
    input [8*16-1:0] name;
    input [63:0] got;
    input [63:0] expected;
    begin
      checks = checks + 1;
      if (got !== expected) begin
        $display("FAIL %0s: esperado=%h obtenido=%h", name, expected, got);
        failures = failures + 1;
      end
    end
  endtask

  // Comprueba un registro después de ejecutar un programa.
  task check_reg;
    input [4:0] index;
    input [63:0] expected;
    begin
      checks = checks + 1;
      if (u_core.u_file_register.registers[index] !== expected) begin
        $display("FAIL x%0d: esperado=%h obtenido=%h", index, expected,
                 u_core.u_file_register.registers[index]);
        failures = failures + 1;
      end
    end
  endtask

  // Reinicia el core y espera a que se detenga.
  task run;
    input integer max_cycles;
    begin
      reset = 1'b1;
      repeat (2) @(negedge clk);
      reset = 1'b0;
      #1;
      cycles = 0;
      while (halt !== 1'b1 && cycles < max_cycles) begin
        @(negedge clk);
        cycles = cycles + 1;
      end
      if (halt !== 1'b1) begin
        $display("FAIL el core no se detuvo en %0d ciclos (PC=%h)",
                 max_cycles, u_core.pc_wire);
        failures = failures + 1;
      end
    end
  endtask

  // Coloca una instrucción en la dirección 0; el resto de la ROM es ebreak.
  // Los registros x1 y x2 contienen los operandos y x3 un valor conocido.
  task run_one;
    input [31:0] instruction;
    input [63:0] a;
    input [63:0] b;
    begin
      for (i = 0; i < 256; i = i + 1) begin
        u_core.u_inst_mem.memory[i] = EBREAK;
      end
      u_core.u_inst_mem.memory[0] = instruction;
      u_core.u_file_register.registers[1] = a;
      u_core.u_file_register.registers[2] = b;
      u_core.u_file_register.registers[3] = CANARY;
      run(4);
    end
  endtask

  // Instrucción secuencial que escribe su resultado en rd.
  task check_rd;
    input [8*16-1:0] name;
    input [31:0] instruction;
    input [63:0] a;
    input [63:0] b;
    input [63:0] expected;
    begin
      run_one(instruction, a, b);
      check(name, u_core.u_file_register.registers[3], expected);
      check(name, {32'b0, u_core.pc_wire}, 64'd4);
    end
  endtask

  // Branch con destino PC+64.
  task check_branch;
    input [8*16-1:0] name;
    input [2:0] funct3;
    input [63:0] a;
    input [63:0] b;
    input taken;
    begin
      run_one(b_type(funct3, 13'd64), a, b);
      check(name, {32'b0, u_core.pc_wire}, taken ? 64'd64 : 64'd4);
      check(name, u_core.u_file_register.registers[3], CANARY);
    end
  endtask

  // Doubleword de la memoria de datos que comienza en la dirección indicada.
  function [63:0] mem_dword;
    input integer address;
    integer k;
    for (k = 0; k < 8; k = k + 1) begin
      mem_dword[8*k +: 8] = u_core.u_data_mem.memory[address + k];
    end
  endfunction

  task set_dword;
    input integer address;
    input [63:0] value;
    integer k;
    for (k = 0; k < 8; k = k + 1) begin
      u_core.u_data_mem.memory[address + k] = value[8*k +: 8];
    end
  endtask

  // Store sobre un doubleword lleno de unos: se detectan bytes de más o de menos.
  task check_store;
    input [8*16-1:0] name;
    input [2:0] funct3;
    input [11:0] imm;
    input [63:0] expected;
    begin
      set_dword(64, MINUS_1);
      set_dword(72, MINUS_1);
      run_one(s_type(funct3, imm), 64'd72, 64'h0123_4567_89ab_cdef);
      check(name, mem_dword(64), expected);
      check(name, mem_dword(72), MINUS_1);
      check(name, u_core.u_file_register.registers[3], CANARY);
    end
  endtask

  // El core debe detenerse en la propia instrucción sin modificar el estado.
  task check_halt;
    input [8*16-1:0] name;
    input [31:0] instruction;
    begin
      set_dword(64, MINUS_1);
      run_one(instruction, 64'd64, 64'd0);
      repeat (3) @(negedge clk);
      check(name, {63'b0, halt}, 64'd1);
      check(name, {32'b0, u_core.pc_wire}, 64'd0);
      check(name, u_core.u_file_register.registers[3], CANARY);
      check(name, mem_dword(64), MINUS_1);
    end
  endtask

  // ---------------------------------------------------------------------------
  // Pruebas
  // ---------------------------------------------------------------------------
  task test_demo_program;
    begin
      run(100);
      check("demo PC", {32'b0, u_core.pc_wire}, 64'd180); // memory[45]
      check("demo mem[0]", mem_dword(0), 64'd0);
      check("demo mem[8]", mem_dword(8), 64'h7fff_ffff_000d_05ff);
      check_reg(1, 64'ha0);
      check_reg(2, 64'd0);
      check_reg(3, 64'd0);
      check_reg(4, 64'd0);
      check_reg(5, 64'ha8);
      check_reg(6, 64'd5);
      check_reg(7, 64'd5);
      check_reg(8, 64'd13);
      check_reg(9, 64'd8);
      check_reg(10, 64'd256);
      check_reg(11, 64'd8);
      check_reg(12, 64'd8);
      check_reg(13, 64'd1);
      check_reg(14, 64'd1);
      check_reg(15, 64'd0);
      check_reg(16, 64'd0);
      check_reg(17, 64'd0);
      check_reg(18, 64'd0);
      check_reg(19, 64'd1);
      check_reg(20, 64'd1);
      check_reg(21, 64'hffff_ffff_8000_0000);
      check_reg(22, 64'h1060);
      check_reg(23, 64'h7fff_ffff);
      check_reg(24, 64'hffff_ffff_8000_0000);
      check_reg(25, MINUS_1);
      check_reg(26, 64'hffff_ffff_f800_0000);
      check_reg(27, 64'h0800_0000);
      check_reg(28, 64'h7fff_ffff_000d_05ff);
      check_reg(29, MINUS_1);
      check_reg(30, 64'hff);
      check_reg(31, 64'h7fff_ffff);
    end
  endtask

  task test_register_ops;
    begin
      check_rd("add",  r_type(OP, 7'h00, 3'b000), MINUS_1, 64'd2, 64'd1);
      check_rd("sub",  r_type(OP, 7'h20, 3'b000), 64'd2, 64'd3, MINUS_1);
      check_rd("sll",  r_type(OP, 7'h00, 3'b001), 64'd1, 64'd63, MIN_64);
      check_rd("sll shamt[5:0]", r_type(OP, 7'h00, 3'b001), 64'd1, 64'd65, 64'd2);
      check_rd("slt",  r_type(OP, 7'h00, 3'b010), MINUS_1, 64'd1, 64'd1);
      check_rd("sltu", r_type(OP, 7'h00, 3'b011), MINUS_1, 64'd1, 64'd0);
      check_rd("xor",  r_type(OP, 7'h00, 3'b100), 64'hff00, 64'h0ff0, 64'hf0f0);
      check_rd("srl",  r_type(OP, 7'h00, 3'b101), MIN_64, 64'd63, 64'd1);
      check_rd("sra",  r_type(OP, 7'h20, 3'b101), MIN_64, 64'd63, MINUS_1);
      check_rd("or",   r_type(OP, 7'h00, 3'b110), 64'hff00, 64'h0ff0, 64'hfff0);
      check_rd("and",  r_type(OP, 7'h00, 3'b111), 64'hff00, 64'h0ff0, 64'h0f00);

      // Los 32 bits superiores de los operandos no deben influir en las *w.
      check_rd("addw", r_type(OP_32, 7'h00, 3'b000), 64'h5_7fff_ffff, 64'h9_0000_0001,
               64'hffff_ffff_8000_0000);
      check_rd("subw", r_type(OP_32, 7'h20, 3'b000), 64'hffff_ffff_8000_0000, 64'd1,
               64'h7fff_ffff);
      check_rd("sllw", r_type(OP_32, 7'h00, 3'b001), 64'd1, 64'd31, 64'hffff_ffff_8000_0000);
      check_rd("sllw shamt[4:0]", r_type(OP_32, 7'h00, 3'b001), 64'd1, 64'd33, 64'd2);
      check_rd("srlw", r_type(OP_32, 7'h00, 3'b101), 64'hf_8000_0000, 64'd4, 64'h0800_0000);
      check_rd("srlw 0", r_type(OP_32, 7'h00, 3'b101), 64'h8000_0000, 64'd32,
               64'hffff_ffff_8000_0000);
      check_rd("sraw", r_type(OP_32, 7'h20, 3'b101), 64'h8000_0000, 64'd4,
               64'hffff_ffff_f800_0000);
    end
  endtask

  task test_immediate_ops;
    begin
      check_rd("addi",  i_type(OP_IMM, 3'b000, 12'h800), 64'd1, 64'd0, 64'hffff_ffff_ffff_f801);
      check_rd("slti",  i_type(OP_IMM, 3'b010, 12'hfff), 64'd1, 64'd0, 64'd0);
      check_rd("sltiu", i_type(OP_IMM, 3'b011, 12'hfff), 64'd1, 64'd0, 64'd1);
      check_rd("xori",  i_type(OP_IMM, 3'b100, 12'hfff), 64'h0f, 64'd0, 64'hffff_ffff_ffff_fff0);
      check_rd("ori",   i_type(OP_IMM, 3'b110, 12'h0f0), 64'h0f, 64'd0, 64'hff);
      check_rd("andi",  i_type(OP_IMM, 3'b111, 12'hff0), 64'habcd, 64'd0, 64'habc0);
      check_rd("slli",  i_type(OP_IMM, 3'b001, 12'd4), 64'd1, 64'd0, 64'd16);
      check_rd("srli",  i_type(OP_IMM, 3'b101, 12'd4), MIN_64, 64'd0, 64'h0800_0000_0000_0000);
      check_rd("srai",  i_type(OP_IMM, 3'b101, 12'h404), MIN_64, 64'd0, 64'hf800_0000_0000_0000);

      // Desplazamientos de 32 o más: shamt[5] ocupa el bit 25.
      check_rd("slli 40", i_type(OP_IMM, 3'b001, 12'd40), 64'd1, 64'd0, 64'h100_0000_0000);
      check_rd("srli 63", i_type(OP_IMM, 3'b101, 12'd63), MIN_64, 64'd0, 64'd1);
      check_rd("srai 63", i_type(OP_IMM, 3'b101, 12'h43f), MIN_64, 64'd0, MINUS_1);

      check_rd("addiw", i_type(OP_IMM32, 3'b000, 12'd1), 64'h5_7fff_ffff, 64'd0,
               64'hffff_ffff_8000_0000);
      check_rd("slliw", i_type(OP_IMM32, 3'b001, 12'd31), 64'd1, 64'd0, 64'hffff_ffff_8000_0000);
      check_rd("srliw", i_type(OP_IMM32, 3'b101, 12'd4), 64'hf_8000_0000, 64'd0, 64'h0800_0000);
      check_rd("sraiw", i_type(OP_IMM32, 3'b101, 12'h404), 64'h8000_0000, 64'd0,
               64'hffff_ffff_f800_0000);

      check_rd("lui",      {20'h12345, 5'd3, LUI}, 64'd0, 64'd0, 64'h1234_5000);
      check_rd("lui neg",  {20'h80000, 5'd3, LUI}, 64'd0, 64'd0, 64'hffff_ffff_8000_0000);
      check_rd("auipc",    {20'h12345, 5'd3, AUIPC}, 64'd0, 64'd0, 64'h1234_5000);
      check_rd("fence",    32'h0ff0000f, 64'd0, 64'd0, CANARY);
    end
  endtask

  task test_memory;
    begin
      set_dword(64, 64'h8877_6655_f4f3_f2f1);
      check_rd("lb",  i_type(LOAD, 3'b000, 12'hff8), 64'd72, 64'd0, 64'hffff_ffff_ffff_fff1);
      check_rd("lh",  i_type(LOAD, 3'b001, 12'hff8), 64'd72, 64'd0, 64'hffff_ffff_ffff_f2f1);
      check_rd("lw",  i_type(LOAD, 3'b010, 12'hff8), 64'd72, 64'd0, 64'hffff_ffff_f4f3_f2f1);
      check_rd("ld",  i_type(LOAD, 3'b011, 12'hff8), 64'd72, 64'd0, 64'h8877_6655_f4f3_f2f1);
      check_rd("lbu", i_type(LOAD, 3'b100, 12'hff8), 64'd72, 64'd0, 64'hf1);
      check_rd("lhu", i_type(LOAD, 3'b101, 12'hff8), 64'd72, 64'd0, 64'hf2f1);
      check_rd("lwu", i_type(LOAD, 3'b110, 12'hff8), 64'd72, 64'd0, 64'hf4f3_f2f1);
      check_rd("lbu +7", i_type(LOAD, 3'b100, 12'd7), 64'd64, 64'd0, 64'h88);
      check_rd("lhu +3", i_type(LOAD, 3'b101, 12'd3), 64'd64, 64'd0, 64'h55f4); // No alineado

      check_store("sb",    3'b000, 12'hff8, 64'hffff_ffff_ffff_ffef);
      check_store("sb +5", 3'b000, 12'hffd, 64'hffff_efff_ffff_ffff);
      check_store("sh",    3'b001, 12'hffa, 64'hffff_ffff_cdef_ffff);
      check_store("sw",    3'b010, 12'hffc, 64'h89ab_cdef_ffff_ffff);
      check_store("sd",    3'b011, 12'hff8, 64'h0123_4567_89ab_cdef);
    end
  endtask

  task test_control_flow;
    begin
      check_branch("beq",  3'b000, 64'd7, 64'd7, 1'b1);
      check_branch("beq",  3'b000, 64'd7, 64'd8, 1'b0);
      check_branch("bne",  3'b001, 64'd7, 64'd8, 1'b1);
      check_branch("bne",  3'b001, 64'd7, 64'd7, 1'b0);
      check_branch("blt",  3'b100, MINUS_1, 64'd1, 1'b1);
      check_branch("blt",  3'b100, 64'd1, 64'd1, 1'b0);
      check_branch("bge",  3'b101, 64'd1, 64'd1, 1'b1);
      check_branch("bge",  3'b101, MINUS_1, 64'd1, 1'b0);
      check_branch("bltu", 3'b110, 64'd1, MINUS_1, 1'b1);
      check_branch("bltu", 3'b110, MINUS_1, 64'd1, 1'b0);
      check_branch("bgeu", 3'b111, MINUS_1, 64'd1, 1'b1);
      check_branch("bgeu", 3'b111, 64'd1, MINUS_1, 1'b0);

      run_one(j_type(21'd64), 64'd0, 64'd0);
      check("jal PC", {32'b0, u_core.pc_wire}, 64'd64);
      check("jal rd", u_core.u_file_register.registers[3], 64'd4);

      // Desplazamientos largos, para cubrir todos los bits de los inmediatos B y
      // J. La ROM repite su contenido, por lo que el destino contiene ebreak.
      run_one(j_type(21'h0a5aa4), 64'd0, 64'd0);
      check("jal largo", {32'b0, u_core.pc_wire}, 64'h0a_5aa4);
      run_one(j_type(21'h15a7fc), 64'd0, 64'd0);
      check("jal negativo", {32'b0, u_core.pc_wire}, 64'hfff5_a7fc);
      run_one(b_type(3'b000, 13'h0aa8), 64'd0, 64'd0);
      check("beq largo", {32'b0, u_core.pc_wire}, 64'h0aa8);
      run_one(b_type(3'b000, 13'h1554), 64'd0, 64'd0);
      check("beq negativo", {32'b0, u_core.pc_wire}, 64'hffff_f554);

      // El destino es (129 - 1) & ~1 = 128; con 130 - 1 = 129 se descarta el bit 0.
      run_one(i_type(JALR, 3'b000, 12'hfff), 64'd129, 64'd0);
      check("jalr PC", {32'b0, u_core.pc_wire}, 64'd128);
      check("jalr rd", u_core.u_file_register.registers[3], 64'd4);
      run_one(i_type(JALR, 3'b000, 12'hfff), 64'd130, 64'd0);
      check("jalr bit 0", {32'b0, u_core.pc_wire}, 64'd128);

      // Con rd = rs1 el destino usa el valor anterior del registro.
      run_one({12'd0, 5'd1, 3'b000, 5'd1, JALR}, 64'd64, 64'd0);
      check("jalr rd=rs1 PC", {32'b0, u_core.pc_wire}, 64'd64);
      check("jalr rd=rs1", u_core.u_file_register.registers[1], 64'd4);
    end
  endtask

  task test_halt;
    begin
      check_halt("ecall",         ECALL);
      check_halt("ebreak",        EBREAK);
      check_halt("opcode 0",      32'h00000000);
      check_halt("opcode x",      32'bx);
      check_halt("mul",           r_type(OP, 7'h01, 3'b000));
      check_halt("mulw",          r_type(OP_32, 7'h01, 3'b000));
      check_halt("slli inval.",   i_type(OP_IMM, 3'b001, 12'h404));
      check_halt("slliw 32",      i_type(OP_IMM32, 3'b001, 12'd32));
      check_halt("load 111",      i_type(LOAD, 3'b111, 12'd0));
      check_halt("store 100",     s_type(3'b100, 12'd0));
      check_halt("branch 010",    b_type(3'b010, 13'd64));
      check_halt("jal no alin.",  j_type(21'd66));
      check_halt("jalr no alin.", i_type(JALR, 3'b000, 12'd2));
    end
  endtask

  task test_state;
    begin
      // x0 siempre se lee como cero.
      run_one({12'd5, 5'd0, 3'b000, 5'd0, OP_IMM}, 64'd0, 64'd0);
      check_reg(0, 64'd0);

      // La instrucción visible durante el reset se ejecuta una sola vez.
      run_one({12'd1, 5'd1, 3'b000, 5'd1, OP_IMM}, 64'd10, 64'd0);
      check_reg(1, 64'd11);
    end
  endtask

  // fib(10) recursivo: llamadas, retornos, pila y branches hacia atrás.
  task test_fibonacci;
    begin
      u_core.u_inst_mem.memory[0]  = 32'h40000113; //      addi sp, x0, 1024
      u_core.u_inst_mem.memory[1]  = 32'h00a00513; //      addi a0, x0, 10
      u_core.u_inst_mem.memory[2]  = 32'h00c000ef; //      jal  ra, fib
      u_core.u_inst_mem.memory[3]  = 32'h00a03023; //      sd   a0, 0(x0)
      u_core.u_inst_mem.memory[4]  = 32'h00100073; //      ebreak
      u_core.u_inst_mem.memory[5]  = 32'h00252293; // fib: slti t0, a0, 2
      u_core.u_inst_mem.memory[6]  = 32'h02029c63; //      bne  t0, x0, fin
      u_core.u_inst_mem.memory[7]  = 32'hff010113; //      addi sp, sp, -16
      u_core.u_inst_mem.memory[8]  = 32'h00113023; //      sd   ra, 0(sp)
      u_core.u_inst_mem.memory[9]  = 32'h00a13423; //      sd   a0, 8(sp)
      u_core.u_inst_mem.memory[10] = 32'hfff50513; //      addi a0, a0, -1
      u_core.u_inst_mem.memory[11] = 32'hfe9ff0ef; //      jal  ra, fib
      u_core.u_inst_mem.memory[12] = 32'h00813303; //      ld   t1, 8(sp)
      u_core.u_inst_mem.memory[13] = 32'h00a13423; //      sd   a0, 8(sp)
      u_core.u_inst_mem.memory[14] = 32'hffe30513; //      addi a0, t1, -2
      u_core.u_inst_mem.memory[15] = 32'hfd9ff0ef; //      jal  ra, fib
      u_core.u_inst_mem.memory[16] = 32'h00813303; //      ld   t1, 8(sp)
      u_core.u_inst_mem.memory[17] = 32'h00650533; //      add  a0, a0, t1
      u_core.u_inst_mem.memory[18] = 32'h00013083; //      ld   ra, 0(sp)
      u_core.u_inst_mem.memory[19] = 32'h01010113; //      addi sp, sp, 16
      u_core.u_inst_mem.memory[20] = 32'h00008067; // fin: jalr x0, 0(ra)
      run(5000);
      check("fib(10)", mem_dword(0), 64'd55);
      check("fib sp", u_core.u_file_register.registers[2], 64'd1024);
      check("fib PC", {32'b0, u_core.pc_wire}, 64'd16);
    end
  endtask

  initial begin
    clk = 1'b0;
    reset = 1'b1;
    failures = 0;
    checks = 0;
    #1;

    test_demo_program; // Primero: las demás pruebas reemplazan la ROM.
    test_register_ops;
    test_immediate_ops;
    test_memory;
    test_control_flow;
    test_halt;
    test_state;
    test_fibonacci;

    if (failures == 0) begin
      $display("PASS: %0d comprobaciones del core", checks);
      $finish(0);
    end else begin
      $display("FAIL: %0d error(es) en %0d comprobaciones", failures, checks);
      $fatal(1);
    end
  end

endmodule

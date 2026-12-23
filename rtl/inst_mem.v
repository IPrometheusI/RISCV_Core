////////////////////////////////////////////////////////////////////////////////////
//
//  inst_mem.v
//
//  Memoria de instrucciones en el core RISCV
//
//  1 entrada de 32 bits y 1 salida de 32 bits
//
////////////////////////////////////////////////////////////////////////////////////



module inst_mem (read_address, instruction);

  input [31:0] read_address; // Dirección de lectura de 32 bits
  output reg [31:0] instruction; // Instrucción de 32 bits

  // Memoria de instrucciones (ROM)
  reg [31:0] memory [0:255]; // Memoria de 256 palabras de 32 bits

  initial begin
    // Programa de demostración. La secuencia prueba memoria, operaciones R-type
    // e inmediatas, desplazamientos, comparaciones, operaciones de 32 bits,
    // accesos de distintos tamaños, saltos y branches, y termina con ebreak.
    memory[0] = 32'h00003023; // sd  x0, 0(x0)
    memory[1] = 32'h00003083; // ld  x1, 0(x0)
    memory[2] = 32'h00108133; // add x2, x1, x1
    memory[3] = 32'h401101B3; // sub x3, x2, x1
    memory[4] = 32'h00310233; // and x4, x2, x3
    memory[5] = 32'h004182B3; // or  x5, x3, x4
    memory[6] = 32'h00528313; // addi x6, x5, 5
    memory[7] = 32'h00737393; // andi x7, x6, 7
    memory[8] = 32'h0083E413; // ori  x8, x7, 8
    memory[9] = 32'h007444B3; // xor  x9, x8, x7
    memory[10] = 32'h00649533; // sll  x10, x9, x6
    memory[11] = 32'h006555B3; // srl  x11, x10, x6
    memory[12] = 32'h40655633; // sra  x12, x10, x6
    memory[13] = 32'h00A5A6B3; // slt  x13, x11, x10
    memory[14] = 32'h00A5B733; // sltu x14, x11, x10
    memory[15] = 32'h00174793; // xori x15, x14, 1
    memory[16] = 32'h00179813; // slli x16, x15, 1
    memory[17] = 32'h00185893; // srli x17, x16, 1
    memory[18] = 32'h40185913; // srai x18, x16, 1
    memory[19] = 32'h00192993; // slti x19, x18, 1
    memory[20] = 32'h00193A13; // sltiu x20, x18, 1
    memory[21] = 32'h00041463; // bne  x8, x0, 8 (salta a memory[23])
    memory[22] = 32'h06300493; // addi x9, x0, 99 (se salta)
    memory[23] = 32'h80000AB7; // lui   x21, 0x80000
    memory[24] = 32'h00001B17; // auipc x22, 1
    memory[25] = 32'hFFFA8B9B; // addiw x23, x21, -1
    memory[26] = 32'h00EB8C3B; // addw  x24, x23, x14 (desborda a negativo)
    memory[27] = 32'h40E00CBB; // subw  x25, x0, x14
    memory[28] = 32'h404ADD1B; // sraiw x26, x21, 4
    memory[29] = 32'h004ADD9B; // srliw x27, x21, 4
    memory[30] = 32'h01903423; // sd    x25, 8(x0)
    memory[31] = 32'h006004A3; // sb    x6, 9(x0)
    memory[32] = 32'h00801523; // sh    x8, 10(x0)
    memory[33] = 32'h01702623; // sw    x23, 12(x0)
    memory[34] = 32'h00803E03; // ld    x28, 8(x0)
    memory[35] = 32'h00800E83; // lb    x29, 8(x0)
    memory[36] = 32'h00804F03; // lbu   x30, 8(x0)
    memory[37] = 32'h00C02F83; // lw    x31, 12(x0)
    memory[38] = 32'h0FF0000F; // fence
    memory[39] = 32'h008000EF; // jal   x1, 8 (salta a memory[41])
    memory[40] = 32'h06300493; // addi  x9, x0, 99 (se salta)
    memory[41] = 32'h00C082E7; // jalr  x5, 12(x1) (salta a memory[43])
    memory[42] = 32'h06300493; // addi  x9, x0, 99 (se salta)
    memory[43] = 32'h00840463; // beq   x8, x8, 8 (salta a memory[45])
    memory[44] = 32'h06300493; // addi  x9, x0, 99 (se salta)
    memory[45] = 32'h00100073; // ebreak (detiene el core)
  end

  always @(*) begin
    instruction = memory[read_address[9:2]]; // Lectura de la instrucción (asumiendo alineación a palabra)
  end

endmodule

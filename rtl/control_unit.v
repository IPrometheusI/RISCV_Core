////////////////////////////////////////////////////////////////////////////////////////////////////////
//
//  control_unit.v
//
//  Unidad de control en el core RISCV
//
//  Recibe el opcode, funct3 y funct7 de la instrucción y genera señales de control para el PC,
//  la ALU, la memoria y los registros.
//
//  Las codificaciones que no pertenecen a RV64I activan Halt, sin escribir registros ni memoria.
//
//////////////////////////////////////////////////////////////////////////////////////////////////////


module control_unit(opcode, funct3, funct7, Branch, Jump, JumpReg, MemRead, MemtoReg, ALUOp,
                    MemWrite, ALUSrc, ALUSrcA, WordOp, RegWrite, Halt);

  input [6:0] opcode; // Entrada de 7 bits del opcode de la instrucción
  input [2:0] funct3; // Campo funct3 para distinguir operaciones relacionadas
  input [6:0] funct7; // Campo funct7, usado para validar la codificación
  output reg Branch;   // Señal de control para la instrucción Branch
  output reg Jump;     // Salto incondicional (jal y jalr): rd recibe PC+4
  output reg JumpReg;  // El destino del salto es rs1+inmediato (jalr)
  output reg MemRead;  // Señal de control para la lectura de memoria
  output reg MemtoReg; // Señal de control para escribir en el registro desde memoria
  output reg [1:0] ALUOp; // Señal de control para la operación de la ALU
  output reg MemWrite; // Señal de control para escribir en memoria
  output reg ALUSrc;   // Señal de control para seleccionar la fuente B de la ALU
  output reg [1:0] ALUSrcA; // Fuente A de la ALU: 00 = rs1, 01 = PC (auipc), 10 = cero (lui)
  output reg WordOp;   // Operación de 32 bits con resultado extendido en signo (*w)
  output reg RegWrite; // Señal de control para escribir en el registro
  output reg Halt;     // Detiene el core: ecall, ebreak o instrucción no soportada

  always @(*) begin
    // Valores inactivos por defecto; cada instrucción activa solo lo que necesita.
    Branch = 0;
    Jump = 0;
    JumpReg = 0;
    MemRead = 0;
    MemtoReg = 0;
    ALUOp = 2'b00;
    MemWrite = 0;
    ALUSrc = 0;
    ALUSrcA = 2'b00;
    WordOp = 0;
    RegWrite = 0;
    Halt = 0;

    case (opcode)
      7'b0110011: begin // R-type
        if ((funct7 == 7'b0000000) ||
            (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101))) begin
          ALUOp = 2'b10;
          RegWrite = 1;
        end else begin
          Halt = 1;
        end
      end
      7'b0111011: begin // R-type de 32 bits: addw, subw, sllw, srlw y sraw
        if ((funct7 == 7'b0000000 &&
             (funct3 == 3'b000 || funct3 == 3'b001 || funct3 == 3'b101)) ||
            (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101))) begin
          ALUOp = 2'b10;
          WordOp = 1;
          RegWrite = 1;
        end else begin
          Halt = 1;
        end
      end
      7'b0010011: begin // Operaciones inmediatas (I-type)
        // En RV64I el desplazamiento ocupa 6 bits: funct7[0] es shamt[5] y no
        // forma parte de la codificación de slli, srli y srai.
        if ((funct3 != 3'b001 && funct3 != 3'b101) ||
            (funct7[6:1] == 6'b000000) ||
            (funct7[6:1] == 6'b010000 && funct3 == 3'b101)) begin
          ALUOp = 2'b11;
          ALUSrc = 1;
          RegWrite = 1;
        end else begin
          Halt = 1;
        end
      end
      7'b0011011: begin // Operaciones inmediatas de 32 bits: addiw, slliw, srliw y sraiw
        if ((funct3 == 3'b000) ||
            (funct7 == 7'b0000000 && (funct3 == 3'b001 || funct3 == 3'b101)) ||
            (funct7 == 7'b0100000 && funct3 == 3'b101)) begin
          ALUOp = 2'b11;
          ALUSrc = 1;
          WordOp = 1;
          RegWrite = 1;
        end else begin
          Halt = 1;
        end
      end
      7'b0000011: begin // Load (I-type): lb, lh, lw, ld, lbu, lhu y lwu
        if (funct3 != 3'b111) begin
          MemRead = 1;
          MemtoReg = 1;
          ALUSrc = 1;
          RegWrite = 1;
        end else begin
          Halt = 1;
        end
      end
      7'b0100011: begin // Store (S-type): sb, sh, sw y sd
        if (funct3[2] == 1'b0) begin
          MemWrite = 1;
          ALUSrc = 1;
        end else begin
          Halt = 1;
        end
      end
      7'b1100011: begin // Branch (B-type): beq, bne, blt, bge, bltu y bgeu
        if (funct3 != 3'b010 && funct3 != 3'b011) begin
          Branch = 1;
          ALUOp = 2'b01;  // La ALU evalúa la condición según funct3
        end else begin
          Halt = 1;
        end
      end
      7'b0110111: begin // lui (U-type): rd = 0 + inmediato
        ALUSrc = 1;
        ALUSrcA = 2'b10;
        RegWrite = 1;
      end
      7'b0010111: begin // auipc (U-type): rd = PC + inmediato
        ALUSrc = 1;
        ALUSrcA = 2'b01;
        RegWrite = 1;
      end
      7'b1101111: begin // jal (J-type): el sumador de branch calcula PC + inmediato
        Jump = 1;
        RegWrite = 1;
      end
      7'b1100111: begin // jalr (I-type): la ALU calcula rs1 + inmediato
        if (funct3 == 3'b000) begin
          Jump = 1;
          JumpReg = 1;
          ALUSrc = 1;
          RegWrite = 1;
        end else begin
          Halt = 1;
        end
      end
      7'b0001111: begin // fence
        // Un solo core que ejecuta y completa cada acceso en orden no necesita
        // hacer nada: fence se comporta como nop. fence.i no es parte de RV64I.
        if (funct3 != 3'b000) begin
          Halt = 1;
        end
      end
      default: begin // ecall, ebreak (SYSTEM) y opcodes no soportados
        Halt = 1;
      end
    endcase
  end
endmodule

////////////////////////////////////////////////////////////////////////////////////
//
//  alu.v
//
//  Ejecuta operaciones aritméticas y lógicas en el core RISCV
//
//  2 entradas de 64 bits y 2 salidas: resultado de 64 bits y BranchTaken.
//  Con WordOp=1 opera sobre los 32 bits inferiores y extiende el signo del
//  resultado a 64 bits (instrucciones *w de RV64I).
//
////////////////////////////////////////////////////////////////////////////////////


module alu (ALUctl, WordOp, A, B, ALUOut, BranchTaken);

  input [3:0] ALUctl; // Control de la ALU
  input WordOp;       // Operación de 32 bits (addw, subw, sllw, srlw, sraw...)
  input [63:0] A;     // Entrada A
  input [63:0] B;     // Entrada B
  output reg [63:0] ALUOut; // Salida de la ALU
  output reg BranchTaken;    // Condición de branch evaluada por la ALU

  reg [63:0] shift_a; // Operando a desplazar
  reg [5:0]  shamt;   // Cantidad a desplazar: 6 bits, o 5 bits con WordOp

  always @(*) begin
    // En 32 bits, los desplazamientos a la derecha deben introducir ceros (srlw)
    // o el bit de signo A[31] (sraw) en lugar de los bits altos de A.
    if (WordOp) begin
      shift_a = (ALUctl == 4'b0111) ? {{32{A[31]}}, A[31:0]} : {32'b0, A[31:0]};
      shamt = {1'b0, B[4:0]};
    end else begin
      shift_a = A;
      shamt = B[5:0];
    end

    ALUOut = 64'b0;
    BranchTaken = 1'b0;

    case (ALUctl)
      4'b0000: ALUOut = A & B;          // AND
      4'b0001: ALUOut = A | B;          // OR
      4'b0010: ALUOut = A + B;          // ADD
      4'b0011: ALUOut = A ^ B;          // XOR
      4'b0100: ALUOut = shift_a << shamt; // SLL
      4'b0101: ALUOut = shift_a >> shamt; // SRL lógico
      4'b0110: ALUOut = A - B;          // SUBTRACT
      4'b0111: ALUOut = $signed(shift_a) >>> shamt; // SRA aritmético
      4'b1000: ALUOut = ($signed(A) < $signed(B)) ? 64'd1 : 64'd0; // SLT
      4'b1001: ALUOut = (A < B) ? 64'd1 : 64'd0; // SLTU
      4'b1010: begin
        BranchTaken = (A == B); // BEQ
      end
      4'b1011: begin
        BranchTaken = (A != B); // BNE
      end
      4'b1100: begin
        BranchTaken = ($signed(A) < $signed(B)); // BLT
      end
      4'b1101: begin
        BranchTaken = ($signed(A) >= $signed(B)); // BGE
      end
      4'b1110: begin
        BranchTaken = (A < B); // BLTU
      end
      4'b1111: begin
        BranchTaken = (A >= B); // BGEU
      end
    endcase

    if (WordOp) begin
      ALUOut = {{32{ALUOut[31]}}, ALUOut[31:0]};
    end
  end

endmodule

////////////////////////////////////////////////////////////////////////////////////
//
//  data_mem.v
//
//  Memoria de datos en el core RISCV
//
//  Ejecuta operaciones de lectura y escritura de 1, 2, 4 y 8 bytes. La memoria
//  es direccionable por byte y little-endian, por lo que también admite accesos
//  no alineados.
//
////////////////////////////////////////////////////////////////////////////////////



module data_mem (clk, MemRead, MemWrite, funct3, address, write_data, read_data);

  input clk;                // Reloj
  input MemRead;            // Señal de control para lectura de memoria
  input MemWrite;           // Señal de control para escritura en memoria
  input [2:0] funct3;       // Tamaño (bits 1:0) y extensión con ceros (bit 2)
  input [63:0] address;     // Dirección de memoria
  input [63:0] write_data;  // Datos a escribir en memoria
  output reg [63:0] read_data; // Datos leídos de memoria

  reg [7:0] memory [0:2047]; // Memoria de datos de 2048 bytes (256 doublewords)

  wire [10:0] index = address[10:0]; // Solo se decodifican los 11 bits inferiores
  reg [63:0] raw_data;               // Los 8 bytes a partir de la dirección
  integer i;

  // funct3[1:0] codifica el tamaño: se escriben 1, 2, 4 u 8 bytes.
  always @(posedge clk) begin
    if (MemWrite) begin
      for (i = 0; i < 8; i = i + 1) begin
        if (i < (1 << funct3[1:0])) begin
          memory[index + i[10:0]] <= write_data[8*i +: 8]; // Escribir en memoria
        end
      end
    end
  end

  always @(*) begin
    raw_data = {memory[index + 11'd7], memory[index + 11'd6],
                memory[index + 11'd5], memory[index + 11'd4],
                memory[index + 11'd3], memory[index + 11'd2],
                memory[index + 11'd1], memory[index]};

    if (MemRead) begin
      case (funct3)
        3'b000: read_data = {{56{raw_data[7]}}, raw_data[7:0]};   // LB
        3'b001: read_data = {{48{raw_data[15]}}, raw_data[15:0]}; // LH
        3'b010: read_data = {{32{raw_data[31]}}, raw_data[31:0]}; // LW
        3'b011: read_data = raw_data;                             // LD
        3'b100: read_data = {56'b0, raw_data[7:0]};               // LBU
        3'b101: read_data = {48'b0, raw_data[15:0]};              // LHU
        3'b110: read_data = {32'b0, raw_data[31:0]};              // LWU
        default: read_data = 64'b0; // Tamaño no soportado
      endcase
    end else begin
      read_data = 64'b0;
    end
  end
endmodule

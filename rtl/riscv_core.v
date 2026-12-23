////////////////////////////////////////////////////////////////////////////////////
//
//  riscv_core.v
//
//  Datapath principal del core RISC-V de un solo ciclo.
//
//  Este archivo conecta los bloques de búsqueda de instrucciones,
//  decodificación, archivo de registros, ALU, memoria de datos y writeback.
//
////////////////////////////////////////////////////////////////////////////////////



// Compuerta AND usada para decidir si un branch modifica el PC.
// El branch se toma cuando Branch=1 y la ALU produce BranchTaken=1.
module and_gate(
    input wire a,
    input wire b,
    output wire z
);
    assign z = a & b;
endmodule




module core(
        input wire core_clk,             // Reloj principal del core.
        input wire core_reset,           // Reset asíncrono del PC.
        output wire core_halt            // El core está detenido hasta el próximo reset.
);

    // -------------------------------------------------------------------------
    // IF (Instruction Fetch): búsqueda de instrucciones y cálculo del próximo PC
    // -------------------------------------------------------------------------
    wire [31:0] pc_wire;                 // PC actual, expresado como dirección de bytes.
    wire [63:0] adder_4_result_wire;     // PC + 4, siguiente instrucción secuencial.
    wire [31:0] new_pc;                  // Próximo PC usado por el registro PC.
    wire [63:0] pc_rel_wire;             // PC + 4 o destino de branch/jal.
    wire [63:0] new_pc_wide;             // Salida de 64 bits del último mux del PC.
    wire [31:0] decoded_inst;            // Instrucción de 32 bits leída de la ROM.
    wire [63:0] bta_adder_output_wire;   // Destino de branch o jal: PC + inmediato.

    // -------------------------------------------------------------------------
    // ID (Instruction Decode): control, registros e inmediato
    // -------------------------------------------------------------------------
    wire branch_wire;                    // Indica que la instrucción es un branch.
    wire jump_wire;                      // Indica que la instrucción es jal o jalr.
    wire jumpreg_wire;                   // El destino del salto proviene de la ALU (jalr).
    wire memread_wire;                   // Habilita lectura de memoria de datos.
    wire memtoreg_wire;                  // Selecciona memoria o ALU para writeback.
    wire [1:0] aluop_wire;               // Operación general solicitada a la ALU.
    wire memwrite_wire;                  // Habilita escritura en memoria de datos.
    wire alusrc_wire;                    // Selecciona rs2 o inmediato para la ALU.
    wire [1:0] alusrca_wire;             // Selecciona rs1, PC o cero para la ALU.
    wire wordop_wire;                    // Operación de 32 bits (*w).
    wire regwrite_wire;                  // Habilita escritura en el archivo de registros.
    wire control_halt_wire;              // ecall, ebreak o instrucción no soportada.
    wire write_enable_wire;              // Permite modificar registros y memoria.
    wire [63:0] read_data_1_wire;        // Valor leído de rs1.
    wire [63:0] read_data_2_wire;        // Valor leído de rs2.
    wire [63:0] imm_out_wire;            // Inmediato extendido a 64 bits.

    // -------------------------------------------------------------------------
    // EX (Execute): operación de la ALU y comparación de branches
    // -------------------------------------------------------------------------
    wire [63:0] alu_a_rs1_pc_wire;       // rs1 o PC, antes de seleccionar el cero de lui.
    wire [63:0] alu_a_wire;              // Primera entrada seleccionada para la ALU.
    wire [63:0] alu_b_wire;              // Segunda entrada seleccionada para la ALU.
    wire [3:0]  alu_ctl_wire;            // Control específico de la operación de la ALU.
    wire [63:0] alu_out_wire;            // Resultado de la ALU o dirección efectiva.
    wire branch_taken_wire;              // Condición de branch evaluada por la ALU.
    wire branch_sel_wire;                // Branch AND BranchTaken.
    wire pc_src_sel;                     // Selecciona PC+4 o el destino de branch/jal.

    // -------------------------------------------------------------------------
    // WB (Write Back): datos que regresan al archivo de registros
    // -------------------------------------------------------------------------
    wire [63:0] data_mem_read_wire;      // Dato leído desde la memoria.
    wire [63:0] alu_mem_wire;            // Resultado de la ALU o dato de memoria.
    wire [63:0] write_data_file_reg_wire;// Dato que se escribe en rd.

    // El mux del PC trabaja con 64 bits, pero el PC del diseño es de 32 bits.
    // Solo los 32 bits inferiores se utilizan para actualizar el registro PC.
    // Al detenerse, el PC conserva la dirección de la instrucción que lo causó.
    assign new_pc = core_halt ? pc_wire : new_pc_wide[31:0];

    // El core se detiene con ecall, ebreak, una instrucción no soportada o un
    // salto a una dirección que no es múltiplo de 4 (el bit 0 siempre es cero).
    assign core_halt = control_halt_wire | new_pc_wide[1];

    // Ni la instrucción que detiene el core ni la que se observa durante el
    // reset deben modificar el estado.
    assign write_enable_wire = ~core_halt & ~core_reset;



    // Registro de estado del PC. Se reinicia a cero y se actualiza con el reloj.
    pc u_pc(
        .clk(core_clk),      
        .reset(core_reset),
        .next_pc(new_pc),
        .current_pc(pc_wire)  
    );

    // Dirección de la siguiente instrucción en ejecución secuencial.
    adder u_adder_4(
        .A({32'b0,pc_wire}),
        .B({32'b0,32'h4}),
        .Sum(adder_4_result_wire)
    );

    // Dirección destino de un branch o jal: PC + inmediato B-type o J-type.
    // imm_gen ya incorpora el bit cero del desplazamiento.
    adder u_branch_target_adder(
        .A({32'b0, pc_wire}),
        .B(imm_out_wire),    // No es necesario shift left ya que esta implementado en el modulo
        .Sum(bta_adder_output_wire)
    );

    // Un branch se toma si se cumple su condición; jal salta siempre.
    assign pc_src_sel = branch_sel_wire | jump_wire;

    // Selección del próximo PC: PC+4 o destino de branch/jal.
    mux2_1 u_pc_src_mux(
        .input_a(adder_4_result_wire),
        .input_b(bta_adder_output_wire),
        .select(pc_src_sel),
        .output_y(pc_rel_wire)
    );

    // En jalr el destino es rs1+inmediato, calculado por la ALU, con el bit 0
    // forzado a cero como indica la ISA.
    mux2_1 u_jalr_mux(
        .input_a(pc_rel_wire),
        .input_b({alu_out_wire[63:1], 1'b0}),
        .select(jumpreg_wire),
        .output_y(new_pc_wide)
    );

    // Memoria de instrucciones combinacional. El PC es una dirección de bytes;
    // inst_mem la convierte en un índice de palabras de 32 bits.
    inst_mem u_inst_mem(
        .read_address(pc_wire), //Entrada del pc
        .instruction(decoded_inst) //Salida de la instruccion de 32-bits
    );

    // Decodifica el opcode y genera las señales de control del datapath.
    control_unit u_control_unit(
        .opcode(decoded_inst[6:0]),
        .funct3(decoded_inst[14:12]),
        .funct7(decoded_inst[31:25]),
        .Branch(branch_wire),
        .Jump(jump_wire),
        .JumpReg(jumpreg_wire),
        .MemRead(memread_wire),
        .MemtoReg(memtoreg_wire),
        .ALUOp(aluop_wire),
        .MemWrite(memwrite_wire),
        .ALUSrc(alusrc_wire),
        .ALUSrcA(alusrca_wire),
        .WordOp(wordop_wire),
        .RegWrite(regwrite_wire),
        .Halt(control_halt_wire)
    );

    // Primer operando de la ALU: rs1, PC para auipc o cero para lui.
    mux2_1 u_alu_a_pc_mux(
        .input_a(read_data_1_wire),
        .input_b({32'b0, pc_wire}),
        .select(alusrca_wire[0]),
        .output_y(alu_a_rs1_pc_wire)
    );

    mux2_1 u_alu_a_zero_mux(
        .input_a(alu_a_rs1_pc_wire),
        .input_b(64'b0),
        .select(alusrca_wire[1]),
        .output_y(alu_a_wire)
    );

    // Segundo operando de la ALU: rs2 cuando ALUSrc=0 o inmediato cuando ALUSrc=1.
    mux2_1 alu_src_mux(
        .input_a(read_data_2_wire),
        .input_b(imm_out_wire),
        .select(alusrc_wire),
        .output_y(alu_b_wire)
    );


    // Lecturas combinacionales y escritura sincronizada con core_clk.
    file_register u_file_register(
        .clk(core_clk),
        .RegWrite(regwrite_wire & write_enable_wire),
        .read_reg1(decoded_inst[19:15]),
        .read_reg2(decoded_inst[24:20]),
        .write_reg(decoded_inst[11:7]),
        .write_data(write_data_file_reg_wire),
        .read_data1(read_data_1_wire),
        .read_data2(read_data_2_wire)
    );

    // Extrae y extiende el inmediato según el formato I, S, B, U o J.
    imm_gen u_imm_gen(
        .instruction(decoded_inst),
        .imm_out(imm_out_wire)
    );

    and_gate u_and(
        .a(branch_wire),
        .b(branch_taken_wire),
        .z(branch_sel_wire)
    );

    // Ejecuta operaciones aritméticas/lógicas y evalúa directamente la
    // condición de branch indicada por funct3.
    alu u_alu(
        .ALUctl(alu_ctl_wire),
        .WordOp(wordop_wire),
        .A(alu_a_wire),
        .B(alu_b_wire),
        .ALUOut(alu_out_wire),
        .BranchTaken(branch_taken_wire)
    );

    // Convierte ALUOp, funct7 y funct3 en el control específico de la ALU.
    // Para branches, ALUOp=01 selecciona la condición según funct3.
    alu_control u_aluc_control(
        .ALUOp(aluop_wire),
        .Funct7(decoded_inst[31:25]),
        .Funct3(decoded_inst[14:12]),
        .ALUctl(alu_ctl_wire)
    );

    // Selecciona el resultado de la instrucción: ALU o memoria para los loads.
    mux2_1 u_writeback_mux(
        .input_a(alu_out_wire),
        .input_b(data_mem_read_wire),
        .select(memtoreg_wire),
        .output_y(alu_mem_wire)
    );

    // jal y jalr guardan en rd la dirección de retorno, PC+4.
    mux2_1 u_link_mux(
        .input_a(alu_mem_wire),
        .input_b(adder_4_result_wire),
        .select(jump_wire),
        .output_y(write_data_file_reg_wire)
    );

    // Memoria de datos. La ALU calcula la dirección efectiva rs1+inmediato.
    // Los stores almacenan rs2; en los loads el dato vuelve por writeback.
    // funct3 indica el tamaño del acceso y la extensión del dato leído.
    data_mem u_data_mem(
        .clk(core_clk),
        .MemRead(memread_wire),
        .MemWrite(memwrite_wire & write_enable_wire),
        .funct3(decoded_inst[14:12]),
        .address(alu_out_wire),
        .write_data(read_data_2_wire),
        .read_data(data_mem_read_wire)
    );

endmodule

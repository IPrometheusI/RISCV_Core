<div align="center">

# RV64I Single-Cycle Core

Implementación RTL de un procesador RISC-V de 64 bits con datapath monociclo,
unidad de control, ALU, banco de registros y memorias de instrucciones y datos.

![Verilog](https://img.shields.io/badge/HDL-Verilog-1f6feb)
![ISA](https://img.shields.io/badge/ISA-RISC--V%20RV64I-4c8bf5)
![Arquitectura](https://img.shields.io/badge/arquitectura-single--cycle-8250df)
![Estado](https://img.shields.io/badge/estado-RV64I%20completo-brightgreen)
[![Licencia](https://img.shields.io/badge/licencia-MIT-lightgrey)](LICENSE)

<img src="docs/images/riscv-single-cycle-datapath.png" alt="Datapath monociclo RISC-V modificado" width="900">

**[Ver el RTL](rtl/)** ·
**[Leer las notas de arquitectura](docs/chapter4_single_cycle_notes.md)** ·
**[Ver la figura en PDF](docs/figures/riscv-single-cycle-datapath.pdf)**

</div>

## Descripción

Este proyecto implementa un núcleo RISC-V RV64I de propósito educativo. El
datapath sigue la organización monociclo presentada en el Capítulo 4 de
*Computer Organization and Design: The Hardware/Software Interface — RISC-V
Edition*.

La implementación conecta el contador de programa, la memoria de
instrucciones, el banco de registros, el generador de inmediatos, la ALU, la
memoria de datos, los multiplexores y la lógica de control en un único
datapath.

## Microarquitectura

La imagen superior muestra el datapath completo durante la ejecución de un
branch: en negro, los caminos de datos activos; en gris, los inactivos; y en
azul, las señales de control. Sobre el datapath del libro se agregan la señal
`BranchTaken`, con la condición de branch ya evaluada, y los siguientes
elementos:

| Elemento | Señal de control | Uso |
|---|---|---|
| Muxes en la entrada A de la ALU | `ALUSrcA` | `PC` para `auipc` y cero para `lui` |
| OR con la salida de la compuerta AND | `Jump` | `jal` reutiliza el sumador `PC + inmediato` |
| Mux después del mux del PC | `JumpReg` | Destino de `jalr`, calculado por la ALU |
| Mux después del writeback | `Jump` | Guarda `PC + 4` en `rd` |
| Modo de 32 bits de la ALU | `WordOp` | Instrucciones `*w` |
| `funct3` hacia la memoria de datos | — | Tamaño y extensión de loads y stores |
| Retención del PC | `Halt` | `ecall`, `ebreak` e instrucciones no soportadas |

La figura simplifica dos detalles del RTL: el mux de tres entradas de `ALUSrcA`
se implementa con dos `mux2_1` en cascada, y `Halt` también bloquea las
escrituras y se activa con un salto no alineado.

El flujo principal es:

1. El `PC` direcciona la memoria de instrucciones.
2. La unidad de control decodifica el `opcode`.
3. El banco de registros entrega `rs1` y `rs2`.
4. `ImmGen` genera y extiende el inmediato cuando la instrucción lo requiere.
5. La ALU calcula una operación, una dirección efectiva o la comparación de
   un branch.
6. La memoria de datos y el mux de writeback completan los loads y stores.
7. `(Branch AND BranchTaken) OR Jump` selecciona entre `PC + 4` y el destino del
   salto; en `jalr` el destino proviene de la ALU.

## Instrucciones implementadas

| Clase | Instrucciones | Función principal |
|---|---|---|
| R-type | `add`, `sub`, `and`, `or`, `xor`, `sll`, `srl`, `sra`, `slt`, `sltu` | Operaciones entre dos registros |
| R-type de 32 bits | `addw`, `subw`, `sllw`, `srlw`, `sraw` | Operaciones de 32 bits con resultado extendido en signo |
| I-type | `addi`, `andi`, `ori`, `xori`, `slli`, `srli`, `srai`, `slti`, `sltiu` | Operación con inmediato |
| I-type de 32 bits | `addiw`, `slliw`, `srliw`, `sraiw` | Operación de 32 bits con inmediato |
| Loads | `lb`, `lh`, `lw`, `ld`, `lbu`, `lhu`, `lwu` | Lectura de 1, 2, 4 u 8 bytes con extensión de signo o ceros |
| S-type | `sb`, `sh`, `sw`, `sd` | Escritura de 1, 2, 4 u 8 bytes |
| B-type | `beq`, `bne`, `blt`, `bge`, `bltu`, `bgeu` | Branch relativo según comparación signed o unsigned |
| U-type | `lui`, `auipc` | Inmediato de 20 bits en la parte alta, solo o sumado al PC |
| Saltos | `jal`, `jalr` | Salto incondicional con dirección de retorno en `rd` |
| Sistema | `fence`, `ecall`, `ebreak` | `fence` actúa como `nop`; `ecall` y `ebreak` detienen el core |

### Detención del core

Este core no tiene CSRs ni manejo de excepciones. Cuando una instrucción
requeriría una excepción, el PC se queda en ella, no se modifican registros ni
memoria y la salida `core_halt` permanece en 1 hasta el siguiente reset. Ocurre
con:

- `ecall` y `ebreak`.
- Codificaciones que no pertenecen a RV64I (por ejemplo, `mul` o `csrrw`).
- Saltos a una dirección que no es múltiplo de 4.

## Pseudo-instrucciones

Las pseudo-instrucciones no agregan nuevos opcodes al hardware. El ensamblador
las convierte en instrucciones reales que el core ya puede ejecutar:

| Pseudo-instrucción | Expansión equivalente |
|---|---|
| `nop` | `add x0, x0, x0` |
| `mv rd, rs1` | `add rd, rs1, x0` |
| `neg rd, rs1` | `sub rd, x0, rs1` |
| `beqz rs1, etiqueta` | `beq rs1, x0, etiqueta` |
| `j etiqueta` | `jal x0, etiqueta` |
| `ret` | `jalr x0, 0(x1)` |
| `sext.w rd, rs1` | `addiw rd, rs1, 0` |

## Estructura del proyecto

```text
rtl/
├── riscv_core.v     # Datapath principal y conexiones del core
├── pc.v             # Contador de programa
├── inst_mem.v       # Memoria de instrucciones
├── control_unit.v   # Unidad de control principal
├── imm_gen.v        # Generador de inmediatos
├── file_register.v  # Banco de 32 registros de 64 bits
├── alu_control.v    # Decodificación de la operación de la ALU
├── alu.v             # Unidad aritmético-lógica
├── adder.v           # Sumador de 64 bits
├── mux2_1.v          # Multiplexor 2:1 de 64 bits
└── data_mem.v       # Memoria de datos

docs/
├── images/
│   └── riscv-single-cycle-datapath.png
├── figures/
│   └── riscv-single-cycle-datapath.pdf
└── chapter4_single_cycle_notes.md

testbench/
├── core_tb.v        # Pruebas de todas las instrucciones en el core completo
└── branch_tb.v      # Pruebas de condiciones de branch y PCSrc
```

## Uso rápido

Para comprobar la sintaxis del RTL con Icarus Verilog:

```bash
iverilog -g2012 -Wall -s core -o /tmp/riscv_core.vvp rtl/*.v
```

Para ejecutar los testbenches:

```bash
iverilog -g2012 -s core_tb -o /tmp/core_tb.vvp rtl/*.v testbench/core_tb.v
vvp /tmp/core_tb.vvp

iverilog -g2012 -s branch_tb -o /tmp/branch_tb.vvp rtl/*.v testbench/branch_tb.v
vvp /tmp/branch_tb.vvp
```

La memoria de instrucciones contiene un programa de demostración que recorre
las distintas clases de instrucciones y termina con `ebreak`. `core_tb.v` lo
ejecuta y comprueba el valor final de los registros.

## Estado actual

- Conjunto base RV64I completo, sin extensiones, CSRs ni excepciones.
- Lectura combinacional de registros y memoria de datos.
- Escritura sincronizada del PC, registros y memoria de datos.
- PC de 32 bits, 256 instrucciones y 2 KiB de datos. Las memorias solo
  decodifican los bits inferiores, por lo que su contenido se repite fuera de
  ese rango.
- Loads y stores no alineados soportados por la memoria de datos.
- Cada instrucción tiene pruebas funcionales en `testbench/core_tb.v`.

## Fuente de la arquitectura

La microarquitectura se basa en el Capítulo 4, secciones 4.1–4.4, de:

> David A. Patterson y John L. Hennessy, *Computer Organization and Design:
> The Hardware/Software Interface — RISC-V Edition*.

El libro se utiliza como referencia de diseño.

## Autor

- [IPrometheusI](https://github.com/IPrometheusI)

## Licencia

El RTL y los testbenches se distribuyen bajo la [licencia MIT](LICENSE).

Las notas y la figura de `docs/` están basadas en el libro de Patterson y
Hennessy citado arriba. Los derechos sobre el material original pertenecen a sus
titulares y no quedan cubiertos por esta licencia.

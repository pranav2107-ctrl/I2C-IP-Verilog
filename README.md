# I2C IP Core in Verilog

A synthesizable byte-level I2C master in plain Verilog-2001 with START, repeated START, WRITE, READ and STOP commands and clock-stretching support, plus a behavioural slave model with a register file. Includes a self-checking testbench.

**Author:** Bapanapalle Pranav

---

![I2C write](docs/i2c_write.png)

*A write transaction from simulation: START, address 0xA0, register 0x00, data 0x5A, STOP. The slave ACKs every byte.*

## Modules

`i2c_master` is controlled with commands: set `cmd`, `tx_data` and `ack_in`, then pulse `cmd_valid` for one clock while `busy` is low. `done` pulses when the command has finished.

| `cmd` | Command | Result |
| --- | --- | --- |
| 1 | START (also repeated START) | |
| 2 | WRITE | sends `tx_data`; the slave's ACK is in `ack_out` (0 = ACK) |
| 3 | READ | received byte in `rx_data`, then sends ACK (`ack_in = 0`) or NACK (`ack_in = 1`) |
| 4 | STOP | |

A write to a 7-bit device is START, WRITE `{address, 1'b0}`, WRITE data bytes, STOP. For a read, send `{address, 1'b1}` and then READ commands, NACKing the last byte.

SCL = clk / (4 x `QDIV`). The default `QDIV = 250` gives 100 kHz at a 100 MHz clock. The master waits when a slave stretches SCL. Use `QDIV >= 4`.

`i2c_slave` is a device model with a 7-bit address `ADDR` (default `7'h50`) and a 16-byte register file. After the address, the first written byte sets the register pointer and further bytes are stored with auto-increment. Reads return bytes from the pointer, auto-incrementing after each ACK. It supports repeated START, so "write pointer, repeated START, read" works.

### Open-drain pins

The core drives the bus with `sda_low` and `scl_low` (1 = pull the line low, 0 = release). At board level:

```verilog
assign sda = sda_low ? 1'b0 : 1'bz;     // external pull-up resistor on each line
assign scl = scl_low ? 1'b0 : 1'bz;
// connect sda and scl back to sda_in and scl_in
```

Example:

```verilog
i2c_master #(.QDIV(250)) u_i2c (
    .clk(clk), .rst(rst),
    .cmd_valid(cmd_valid), .cmd(cmd), .tx_data(tx_data), .ack_in(ack_in),
    .rx_data(rx_data), .ack_out(ack_out), .busy(busy), .done(done),
    .sda_in(sda), .scl_in(scl), .sda_low(sda_low), .scl_low(scl_low)
);
```

## Repository structure

```
I2C-IP-Verilog/
├── README.md
├── LICENSE
├── .gitignore
├── rtl/   i2c_master.v  i2c_slave.v
├── tb/    tb_i2c.v
├── sim/   run_all.sh  run_all.bat
└── docs/  i2c_write.png
```

## How to simulate

Install [Icarus Verilog](https://bleyer.org/icarus/) (Windows) or `sudo apt install iverilog gtkwave` (Linux), then:

```bash
./sim/run_all.sh        # Linux / macOS / Git Bash
sim\run_all.bat         # Windows
```

Or by hand:

```bash
iverilog -g2005 -s tb_i2c -o tb_i2c.vvp rtl/i2c_master.v rtl/i2c_slave.v tb/tb_i2c.v
vvp tb_i2c.vvp
```

The testbench prints one `PASS` or `FAIL` line and dumps `tb_i2c.vcd` for GTKWave. In Vivado or Questa, add `rtl/*` as design sources and `tb/tb_i2c.v` as the simulation top. It uses `QDIV = 6` so that simulation is quick.

`tb_i2c` checks, with the master and slave connected by a wired-AND open-drain bus:

- writing three bytes to registers 0 to 2
- setting the pointer, a repeated START and a read with ACK, ACK, NACK
- a wrong address is NACKed and the data is ignored
- a write and a read while the SCL line is stretched by the testbench

## Limitations

- Single master: no multi-master arbitration
- 7-bit addressing is handled by the user through WRITE commands
- The slave is a simulation-oriented model with a register file that is cleared by reset
- The testbench checks functionality, not timing on a specific FPGA

## License

Released under the [MIT License](LICENSE).

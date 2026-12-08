`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// i2c_master: byte-level I2C master (7/10-bit addressing is done by the user
// through WRITE commands), open-drain pins, supports clock stretching.
//
// Command interface: set cmd/tx_data/ack_in and pulse cmd_valid for one clock
// while busy is low. 'done' pulses for one clock when the command has finished.
//   cmd 1 = START (also repeated START)
//   cmd 2 = WRITE  send tx_data, then read the slave's ACK into ack_out (0 = ACK)
//   cmd 3 = READ   receive a byte into rx_data, then send ACK (ack_in = 0) or NACK (ack_in = 1)
//   cmd 4 = STOP
//
// Open-drain bus pins: sda_low / scl_low = 1 pulls the line low, 0 releases it.
// Outside the module use   assign sda = sda_low ? 1'b0 : 1'bz;   (same for scl)
// and feed the pin value back to sda_in / scl_in.
// SCL frequency = clk / (4 * QDIV).  Keep QDIV >= 4.
// -----------------------------------------------------------------------------
module i2c_master
#(
    parameter QDIV = 250
)
(
    input            clk,
    input            rst,
    input            cmd_valid,
    input      [2:0] cmd,
    input      [7:0] tx_data,
    input            ack_in,
    output reg [7:0] rx_data,
    output reg       ack_out,
    output reg       busy,
    output reg       done,
    input            sda_in,
    input            scl_in,
    output reg       sda_low,
    output reg       scl_low
);

    localparam IDLE  = 3'd0;
    localparam START = 3'd1;
    localparam WR    = 3'd2;
    localparam RD    = 3'd3;
    localparam STOP  = 3'd4;

    localparam CMD_START = 3'd1;
    localparam CMD_WRITE = 3'd2;
    localparam CMD_READ  = 3'd3;
    localparam CMD_STOP  = 3'd4;

    reg [2:0]  state;
    reg [2:0]  phase;          // 0..3 = quarter of an SCL period, 4 = waiting for SCL to rise
    reg [3:0]  bit_cnt;        // 0..7 data bits, 8 = acknowledge bit
    reg [15:0] clk_cnt;
    reg [7:0]  tx_shift;
    reg [7:0]  rx_shift;
    reg        ack_r;
    reg        sda_s1, sda_s2, scl_s1, scl_s2;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state    <= IDLE;
            phase    <= 0;
            bit_cnt  <= 0;
            clk_cnt  <= 0;
            tx_shift <= 0;
            rx_shift <= 0;
            ack_r    <= 0;
            rx_data  <= 0;
            ack_out  <= 0;
            busy     <= 0;
            done     <= 0;
            sda_low  <= 0;
            scl_low  <= 0;
            sda_s1   <= 1;
            sda_s2   <= 1;
            scl_s1   <= 1;
            scl_s2   <= 1;
        end
        else begin
            done   <= 0;
            sda_s1 <= sda_in;
            sda_s2 <= sda_s1;
            scl_s1 <= scl_in;
            scl_s2 <= scl_s1;

            if (state == IDLE) begin
                if (cmd_valid) begin
                    busy     <= 1;
                    phase    <= 0;
                    bit_cnt  <= 0;
                    clk_cnt  <= 0;
                    tx_shift <= tx_data;
                    ack_r    <= ack_in;
                    if      (cmd == CMD_START) state <= START;
                    else if (cmd == CMD_WRITE) state <= WR;
                    else if (cmd == CMD_READ)  state <= RD;
                    else if (cmd == CMD_STOP)  state <= STOP;
                    else                       busy  <= 0;      // unknown command: ignored
                end
            end
            else if (phase == 3'd4) begin
                // SCL was released: wait until the line is really high (clock stretching)
                if (scl_s2) begin
                    phase   <= 2;
                    clk_cnt <= 0;
                end
            end
            else if (clk_cnt != QDIV - 1) begin
                clk_cnt <= clk_cnt + 1;
            end
            else begin
                clk_cnt <= 0;
                case (state)
                    START: begin
                        case (phase)
                            3'd0: begin sda_low <= 0; phase <= 1; end           // release SDA
                            3'd1: begin scl_low <= 0; phase <= 4; end           // release SCL, wait for it
                            3'd2: begin sda_low <= 1; phase <= 3; end           // SDA falls while SCL is high
                            3'd3: begin
                                scl_low <= 1;                                   // SCL low
                                state   <= IDLE;
                                busy    <= 0;
                                done    <= 1;
                            end
                            default: phase <= 0;
                        endcase
                    end

                    WR: begin
                        case (phase)
                            3'd0: begin
                                if (bit_cnt == 8) sda_low <= 0;                 // release SDA for the slave's ACK
                                else              sda_low <= ~tx_shift[7];
                                phase <= 1;
                            end
                            3'd1: begin scl_low <= 0; phase <= 4; end
                            3'd2: begin
                                if (bit_cnt == 8) ack_out <= sda_s2;            // sample the ACK bit
                                phase <= 3;
                            end
                            3'd3: begin
                                scl_low <= 1;
                                if (bit_cnt == 8) begin
                                    state <= IDLE;
                                    busy  <= 0;
                                    done  <= 1;
                                end
                                else begin
                                    tx_shift <= {tx_shift[6:0], 1'b0};
                                    bit_cnt  <= bit_cnt + 1;
                                    phase    <= 0;
                                end
                            end
                            default: phase <= 0;
                        endcase
                    end

                    RD: begin
                        case (phase)
                            3'd0: begin
                                if (bit_cnt == 8) sda_low <= ~ack_r;            // ACK = drive low, NACK = release
                                else              sda_low <= 0;                 // release SDA for the slave's data
                                phase <= 1;
                            end
                            3'd1: begin scl_low <= 0; phase <= 4; end
                            3'd2: begin
                                if (bit_cnt != 8) rx_shift <= {rx_shift[6:0], sda_s2};
                                phase <= 3;
                            end
                            3'd3: begin
                                scl_low <= 1;
                                if (bit_cnt == 8) begin
                                    rx_data <= rx_shift;
                                    state   <= IDLE;
                                    busy    <= 0;
                                    done    <= 1;
                                end
                                else begin
                                    bit_cnt <= bit_cnt + 1;
                                    phase   <= 0;
                                end
                            end
                            default: phase <= 0;
                        endcase
                    end

                    STOP: begin
                        case (phase)
                            3'd0: begin sda_low <= 1; scl_low <= 1; phase <= 1; end
                            3'd1: begin scl_low <= 0; phase <= 4; end
                            3'd2: begin sda_low <= 0; phase <= 3; end           // SDA rises while SCL is high
                            3'd3: begin
                                state <= IDLE;
                                busy  <= 0;
                                done  <= 1;
                            end
                            default: phase <= 0;
                        endcase
                    end

                    default: state <= IDLE;
                endcase
            end
        end
    end

endmodule

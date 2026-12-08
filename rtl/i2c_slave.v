`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// i2c_slave: behavioural I2C slave with a 16-byte register file
//   7-bit address ADDR. After the address (write), the first data byte sets the
//   register pointer and every further byte is stored at the pointer, which
//   auto-increments. A read (address with R/W = 1) returns the bytes starting at
//   the pointer, auto-incrementing after every byte the master ACKs.
//   Supports repeated START, so "write pointer, repeated START, read" works.
//   sda_low = 1 pulls SDA low (open drain). Intended as a test partner for the
//   master and as a starting point for a real device.
//   The register file is cleared by rst (simulation model, not block RAM).
// -----------------------------------------------------------------------------
module i2c_slave
#(
    parameter ADDR = 7'h50
)
(
    input      clk,
    input      rst,
    input      sda_in,
    input      scl_in,
    output reg sda_low
);

    localparam IDLE     = 3'd0;
    localparam ADDR_RX  = 3'd1;
    localparam ADDR_ACK = 3'd2;
    localparam WR_RX    = 3'd3;
    localparam WR_ACK   = 3'd4;
    localparam RD_TX    = 3'd5;
    localparam RD_ACK   = 3'd6;
    localparam IGNORE   = 3'd7;     // not addressed: wait for STOP or START

    reg sda_s1, sda_s2, sda_prev;
    reg scl_s1, scl_s2, scl_prev;

    reg [2:0] state;
    reg [3:0] bit_cnt;
    reg [7:0] shift;
    reg [7:0] tx_shift;
    reg       rw;
    reg       first;          // next written byte is the register pointer
    reg       master_nack;
    reg [3:0] ptr;
    reg [7:0] mem [0:15];
    integer   i;

    wire [7:0] cur_byte  = mem[ptr];
    wire [7:0] next_byte = mem[ptr + 4'd1];

    wire scl_rise   = scl_s2 & ~scl_prev;
    wire scl_fall   = ~scl_s2 & scl_prev;
    wire sda_rise   = sda_s2 & ~sda_prev;
    wire sda_fall   = ~sda_s2 & sda_prev;
    wire start_cond = sda_fall & scl_s2;      // SDA falls while SCL is high
    wire stop_cond  = sda_rise & scl_s2;      // SDA rises while SCL is high

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            sda_s1 <= 1; sda_s2 <= 1; sda_prev <= 1;
            scl_s1 <= 1; scl_s2 <= 1; scl_prev <= 1;
            state       <= IDLE;
            bit_cnt     <= 0;
            shift       <= 0;
            tx_shift    <= 0;
            rw          <= 0;
            first       <= 0;
            master_nack <= 0;
            ptr         <= 0;
            sda_low     <= 0;
            for (i = 0; i < 16; i = i + 1)
                mem[i] <= 8'h00;
        end
        else begin
            sda_s1   <= sda_in;
            sda_s2   <= sda_s1;
            sda_prev <= sda_s2;
            scl_s1   <= scl_in;
            scl_s2   <= scl_s1;
            scl_prev <= scl_s2;

            if (start_cond) begin
                state   <= ADDR_RX;
                bit_cnt <= 0;
                shift   <= 0;
                sda_low <= 0;
            end
            else if (stop_cond) begin
                state   <= IDLE;
                sda_low <= 0;
            end
            else begin
                case (state)
                    ADDR_RX, WR_RX: begin
                        if (scl_rise) begin
                            shift   <= {shift[6:0], sda_s2};
                            bit_cnt <= bit_cnt + 1;
                        end
                        if (scl_fall && bit_cnt == 4'd8) begin              // 8 bits received
                            bit_cnt <= 0;
                            if (state == ADDR_RX) begin
                                if (shift[7:1] == ADDR) begin
                                    sda_low <= 1;                           // ACK
                                    rw      <= shift[0];
                                    state   <= ADDR_ACK;
                                end
                                else begin
                                    state <= IGNORE;                        // not our address: NACK
                                end
                            end
                            else begin
                                sda_low <= 1;                               // ACK the data byte
                                state   <= WR_ACK;
                                if (first) begin
                                    ptr   <= shift[3:0];                    // register pointer
                                    first <= 0;
                                end
                                else begin
                                    mem[ptr] <= shift;
                                    ptr      <= ptr + 1;
                                end
                            end
                        end
                    end

                    ADDR_ACK: begin
                        if (scl_fall) begin
                            bit_cnt <= 0;
                            if (rw) begin
                                tx_shift <= cur_byte;
                                sda_low  <= ~cur_byte[7];                   // first data bit
                                state    <= RD_TX;
                            end
                            else begin
                                sda_low <= 0;
                                first   <= 1;
                                state   <= WR_RX;
                            end
                        end
                    end

                    WR_ACK: begin
                        if (scl_fall) begin
                            sda_low <= 0;
                            bit_cnt <= 0;
                            state   <= WR_RX;
                        end
                    end

                    RD_TX: begin
                        if (scl_rise)
                            bit_cnt <= bit_cnt + 1;
                        if (scl_fall) begin
                            if (bit_cnt == 4'd8) begin                      // all 8 bits were clocked out
                                sda_low <= 0;
                                bit_cnt <= 0;
                                state   <= RD_ACK;
                            end
                            else begin
                                tx_shift <= {tx_shift[6:0], 1'b0};
                                sda_low  <= ~tx_shift[6];                   // next bit
                            end
                        end
                    end

                    RD_ACK: begin
                        if (scl_rise)
                            master_nack <= sda_s2;
                        if (scl_fall) begin
                            if (master_nack) begin
                                sda_low <= 0;
                                state   <= IGNORE;                          // master is done reading
                            end
                            else begin
                                ptr      <= ptr + 1;
                                tx_shift <= next_byte;
                                sda_low  <= ~next_byte[7];
                                bit_cnt  <= 0;
                                state    <= RD_TX;
                            end
                        end
                    end

                    default: begin
                        // IDLE / IGNORE: wait for START or STOP
                    end
                endcase
            end
        end
    end

endmodule

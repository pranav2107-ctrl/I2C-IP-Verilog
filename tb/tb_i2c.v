`timescale 1ns / 1ps
// I2C master <-> slave test:
//   1. write 3 bytes to register 0..2 of the slave at address 0x50
//   2. set the pointer, repeated START, read the bytes back (ACK, ACK, NACK)
//   3. wrong address must be NACKed and must not change the memory
//   4. the same write/read again while the slave stretches SCL
module tb_i2c;

    localparam QDIV = 6;

    reg        clk, rst, cmd_valid, ack_in, stretch_en, stretch;
    reg  [2:0] cmd;
    reg  [7:0] tx_data;
    wire [7:0] rx_data;
    wire       ack_out, busy, done, m_sda_low, m_scl_low, s_sda_low;

    // open-drain bus with pull-ups: a line is high only if nobody pulls it low
    wire sda = ~(m_sda_low | s_sda_low);
    wire scl = ~(m_scl_low | stretch);

    integer errors;
    reg [7:0] r0, r1, r2;

    i2c_master #(.QDIV(QDIV)) m
    (
        .clk(clk), .rst(rst), .cmd_valid(cmd_valid), .cmd(cmd), .tx_data(tx_data), .ack_in(ack_in),
        .rx_data(rx_data), .ack_out(ack_out), .busy(busy), .done(done),
        .sda_in(sda), .scl_in(scl), .sda_low(m_sda_low), .scl_low(m_scl_low)
    );

    i2c_slave #(.ADDR(7'h50)) s
    (
        .clk(clk), .rst(rst), .sda_in(sda), .scl_in(scl), .sda_low(s_sda_low)
    );

    always #5 clk = ~clk;

    // clock stretching: hold SCL low for 25 clocks every time the master releases it
    always @(negedge m_scl_low) begin
        if (stretch_en) begin
            stretch = 1;
            repeat (25) @(posedge clk);
            #1 stretch = 0;
        end
    end

    task do_cmd;
        input [2:0] c;
        input [7:0] d;
        input       a;
        begin
            #1 cmd = c; tx_data = d; ack_in = a; cmd_valid = 1;
            @(posedge clk);
            #1 cmd_valid = 0;
            @(posedge done);
            @(posedge clk);
        end
    endtask

    task write_byte;
        input [7:0] d;
        input       expect_ack;      // 1 = expect the slave to ACK
        begin
            do_cmd(3'd2, d, 1'b0);
            if (ack_out !== ~expect_ack) begin
                errors = errors + 1;
                $display("FAIL: write %h: ack_out=%b, expected %s", d, ack_out, expect_ack ? "ACK" : "NACK");
            end
        end
    endtask

    task read_byte;
        input        nack;
        input  [7:0] expected;
        begin
            do_cmd(3'd3, 8'h00, nack);
            if (rx_data !== expected) begin
                errors = errors + 1;
                $display("FAIL: read returned %h, expected %h", rx_data, expected);
            end
        end
    endtask

    task write_regs;
        begin
            do_cmd(3'd1, 8'h00, 1'b0);       // START
            write_byte(8'hA0, 1);            // address 0x50, write
            write_byte(8'h00, 1);            // register pointer 0
            write_byte(8'h11, 1);
            write_byte(8'h22, 1);
            write_byte(8'h33, 1);
            do_cmd(3'd4, 8'h00, 1'b0);       // STOP
        end
    endtask

    task read_regs;
        begin
            do_cmd(3'd1, 8'h00, 1'b0);       // START
            write_byte(8'hA0, 1);            // address, write
            write_byte(8'h01, 1);            // pointer = 1
            do_cmd(3'd1, 8'h00, 1'b0);       // repeated START
            write_byte(8'hA1, 1);            // address 0x50, read
            read_byte(1'b0, 8'h22);          // reg 1, send ACK
            read_byte(1'b0, 8'h33);          // reg 2, send ACK
            read_byte(1'b1, 8'h00);          // reg 3, send NACK
            do_cmd(3'd4, 8'h00, 1'b0);       // STOP
        end
    endtask

    initial begin
        $dumpfile("tb_i2c.vcd");
        $dumpvars(0, tb_i2c);
    end

    initial begin
        errors = 0; stretch_en = 0; stretch = 0;
        clk = 0; rst = 1; cmd_valid = 0; cmd = 0; tx_data = 0; ack_in = 0;
        repeat (4) @(posedge clk);
        #1 rst = 0;
        repeat (10) @(posedge clk);

        if (sda !== 1'b1 || scl !== 1'b1) begin
            errors = errors + 1;
            $display("FAIL: bus must be idle high");
        end

        // 1 + 2: write, then read back with a repeated START
        write_regs;
        read_regs;

        // read from the start of the file in one go: pointer 0, read 3 bytes
        do_cmd(3'd1, 8'h00, 1'b0);
        write_byte(8'hA0, 1);
        write_byte(8'h00, 1);
        do_cmd(3'd1, 8'h00, 1'b0);
        write_byte(8'hA1, 1);
        read_byte(1'b0, 8'h11);
        read_byte(1'b0, 8'h22);
        read_byte(1'b1, 8'h33);
        do_cmd(3'd4, 8'h00, 1'b0);

        // 3: wrong address is NACKed and the data is ignored
        do_cmd(3'd1, 8'h00, 1'b0);
        write_byte(8'hA2, 0);                // address 0x51: NACK expected
        write_byte(8'h00, 0);
        write_byte(8'hEE, 0);
        do_cmd(3'd4, 8'h00, 1'b0);
        do_cmd(3'd1, 8'h00, 1'b0);
        write_byte(8'hA0, 1);
        write_byte(8'h00, 1);
        do_cmd(3'd1, 8'h00, 1'b0);
        write_byte(8'hA1, 1);
        read_byte(1'b1, 8'h11);              // reg 0 must still hold 0x11
        do_cmd(3'd4, 8'h00, 1'b0);

        // 4: overwrite while the SCL line is stretched
        stretch_en = 1;
        do_cmd(3'd1, 8'h00, 1'b0);
        write_byte(8'hA0, 1);
        write_byte(8'h02, 1);                // pointer 2
        write_byte(8'h5A, 1);                // reg 2 = 0x5A
        write_byte(8'hC3, 1);                // reg 3 = 0xC3
        do_cmd(3'd4, 8'h00, 1'b0);
        do_cmd(3'd1, 8'h00, 1'b0);
        write_byte(8'hA0, 1);
        write_byte(8'h02, 1);
        do_cmd(3'd1, 8'h00, 1'b0);
        write_byte(8'hA1, 1);
        read_byte(1'b0, 8'h5A);
        read_byte(1'b1, 8'hC3);
        do_cmd(3'd4, 8'h00, 1'b0);
        stretch_en = 0;

        repeat (20) @(posedge clk);
        if (sda !== 1'b1 || scl !== 1'b1) begin
            errors = errors + 1;
            $display("FAIL: bus not released at the end (sda=%b scl=%b)", sda, scl);
        end

        if (errors == 0) $display("tb_i2c: PASS (write, repeated-start read, NACK on wrong address, clock stretching)");
        else             $display("tb_i2c: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule

// Code your testbench here
// or browse Examples
`timescale 1ns/1ps

module uart_lookback_tb #(
  parameter CLK_FREQ = 50_000_000,
  parameter BAUD_RATE = 115200,
  parameter WIDTH = 8
)();
  logic clk;
  logic rst;
  logic [WIDTH-1:0]data;
  logic data_en;
  logic tx;
  logic tx_busy;  
  logic rx;
  logic [WIDTH-1:0]rx_data;
  logic rx_done;
  
  localparam BAUD_PERIOD = CLK_FREQ / BAUD_RATE;
  localparam CLOCK_NS = 1_000_000_000/CLK_FREQ; 			// generate a clock by 1s/50MHz
  
  // module instance
  uart_tx_rtl_1 ins_tx1 (.tx(tx),
                         .tx_busy(tx_busy),
                         .clk(clk),
                         .rst(rst),
                         .data(data),
                         .data_en(data_en)
  );
  uart_rx_rtl_1 ins_rx1 (.rx_data(rx_data),
                         .rx_done(rx_done),
                         .clk(clk),
                         .rst(rst),
                         .rx(tx)   // connect
  );
  
  // task for input data
  task send_data (input logic [WIDTH-1:0]input_data);
    @(posedge clk);
    wait (!tx_busy);
    data = input_data;
    data_en = 1;
    @(posedge clk);
    data_en = 0;
    wait (tx_busy);
    wait (!tx_busy);
  endtask
  
  // tb
  initial begin
    $dumpfile("dumpfile_uart.vcd");
    $dumpvars(0, uart_lookback_tb);
    $display("---Start Test RX---");
    
    clk = 0;
    rst = 0;
    data = 0;
    data_en = 0;
    
    @(posedge clk); 
    rst = 1;     // reset test
    repeat(2) @(posedge clk); 
    rst = 0;
      
    send_data(8'd66);        // test a data1：8'd66 (01000010)
    repeat(10) @(posedge clk);
    send_data(8'd111);		// test a data2：8'd111 (01101111)
    
      
    $display("---End Test---");
    $finish;
  end
  
  // clock
  always  #(CLOCK_NS/2) clk = ~clk;   // half period reverse
  
  // assertion
  always @(posedge clk) begin
    if (rx_done) begin
      if (rx_data == data) begin
        $display("[%t]Bingo! get the data %0d (%0b)",$time,rx_data,rx_data);
      end
      else begin
        $display("[%t]Something Wrong! can not get the data %0d (%0b), and we get %0d (%0b) ",$time,data,data,rx_data,rx_data);
      end
    end
  end
  
endmodule
`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/04/19 08:51:51
// Design Name: 
// Module Name: LPS22HBTR
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////

//M19 CLK
//K21 RST_N
//C18 SCL
//C17 SDA
//F19 INT1

//器件地址
//0x5D
//读压力 0x27 3个8bit

module LPS22HBTR(
input sys_clk   ,
input rst_n     ,

output SCK      ,
inout  SDA      ,
input  INT1     


    );







//----------------------------------------------------------------------------
//paramter




//----------------------------------------------------------------------------
//localparam
localparam WAIT_TIME     = 32'd50_000_000; // 50MHz下 50ms 延时 (20Hz读数率，防止过度刷总线)2_500_000 50ms 


localparam IDLE          = 'd1 ;
localparam INIT          = 'd2 ;
localparam GETDATA       = 'd3 ;
//----------------------------------------------------------------------------
//reg
reg       [15: 0]       c_state       ;
reg       [15: 0]       n_state       ;


reg  [31:0 ] delay_cnt;


reg  [7:0]  I_dev_addr          ;
reg  [7:0]  I_reg_addr          ;
reg         I_W_R               ;
reg  [7:0]  I_wt_data           ;
reg  [23:0] I_delay             ;
reg  [15:0] I_number            ;

reg         I_iic_en            ;
reg         I_iic_en_once       ;

// 新增：用于接收IIC读回来的3个字节压力数据
reg  [7:0] rx_data_cnt;
reg  [7:0] press_xl;
reg  [7:0] press_l;
reg  [7:0] press_h;
reg [23:0] pressure_raw; // 拼接后的24位原始压力数据
//----------------------------------------------------------------------------
//wire
wire        O_data_wtrdy;
wire        O_iic_busy;
wire        O_iic_rxdone;
wire        O_iic_done;
wire [7:0]  O_rd_data;
wire        data_ok;
wire        datan_ok;

wire [15: 0]       debug_c_state;

wire [7:0] vio_reg_data;
wire [7:0] vio_addr_data;
wire [7:0] vio_wt_data;
wire  vio_wr;
wire [15:0] vio_number;
//----------------------------------------------------------------------------
//assign

assign data_ok = O_iic_done;
assign datan_ok = O_iic_rxdone;
//----------------------------------------------------------------------------


//----------------------------------------------------------------------------  
//三段状态机

//1、状态转移
always @(posedge sys_clk or negedge rst_n) begin
        if(!rst_n)
                c_state <= IDLE;
        else
                c_state <= n_state;
end
//2.状态转换
always @(*) begin
        case(c_state)
        IDLE:begin
            n_state <= INIT;
        end

        INIT:begin
            n_state <= GETDATA;
        end

        GETDATA:begin
            if(O_iic_done == 1'b1)
                n_state <= INIT;
            else
                n_state <= GETDATA;
        end



        default :n_state <= IDLE;
        endcase
end
//3.状态输出
always @(posedge sys_clk or negedge rst_n) begin
        if(!rst_n)begin
            I_dev_addr    <= 'd0;
            I_reg_addr    <= 'd0;
            I_W_R         <= 'd0;
            I_wt_data     <= 'd0;
            I_delay       <= 'd0;
            I_number      <= 'd0;
            I_iic_en      <= 'd0;
            I_iic_en_once <= 'd0;

        end
        else begin
                case(c_state)
                    IDLE:begin
                        I_dev_addr    <= 'd0;
                        I_reg_addr    <= 'd0;
                        I_W_R         <= 'd0;
                        I_wt_data     <= 'd0;
                        I_delay       <= 'd0;
                        I_number      <= 'd0;
                        I_iic_en      <= 'd1;
                        I_iic_en_once <= 'd0;
                        rx_data_cnt    <= 8'd0;


                    end

                    INIT:begin
                        I_dev_addr    <= vio_addr_data;
                        I_reg_addr    <= vio_reg_data;
                        I_W_R         <= vio_wr;
                        I_wt_data     <= vio_wt_data;
                        I_delay       <= WAIT_TIME;
                        I_number      <= vio_number;
                        I_iic_en_once <= 'd1;



                    end

                    GETDATA: begin
                        I_iic_en_once <= 1'b0; 
                    end


                        endcase   
        end
        
end


//器件地址
//0x5D
//读压力 0x27 3个8bit
//----------------------------------------------------------------------------  












vio_0 your_instance_name (
  .clk(sys_clk),                // input wire clk
  .probe_out0(vio_reg_data),  // output wire [7 : 0] probe_out0
  .probe_out1(vio_addr_data),  // output wire [7 : 0] probe_out1
  .probe_out2(vio_wr),  // output wire [0 : 0] probe_out2
  .probe_out3(vio_wt_data),  // output wire [7 : 0] probe_out3
  .probe_out4(vio_number)  // output wire [15 : 0] probe_out4
);



// 2. 例化 iic_ctrl
iic_ctrl #(
    .CLK_IN     (50_000_000),
    .IIC_CLK    (100_000)
)
u_iic_ctrl (
    .sys_clk        (sys_clk),
    .rst_n          (rst_n),

    .I_dev_addr     (I_dev_addr),
    .I_reg_addr     (I_reg_addr),
    .I_W_R          (I_W_R),
    .I_wt_data      (I_wt_data),
    .I_delay        (I_delay),
    .I_number       (I_number),



    .O_rd_data      (O_rd_data),


    .I_iic_en       (I_iic_en),
    .I_iic_en_once  (I_iic_en_once),
    .O_data_wtrdy   (O_data_wtrdy),
    .O_iic_busy     (O_iic_busy),
    .O_iic_rxdone   (O_iic_rxdone),
    .O_iic_done     (O_iic_done),


    .debug_c_state  (debug_c_state),


    .SCL            (SCK),
    .SDA            (SDA)
);









endmodule











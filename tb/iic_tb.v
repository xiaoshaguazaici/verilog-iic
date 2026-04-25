`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/04/18 15:44:33
// Design Name: 
// Module Name: iic_tb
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

//写测试

module iic_tb();

// 时钟参数
parameter CLK_IN    = 50_000_000;
parameter IIC_CLK   = 100_000;
parameter CLK_PERIOD= 20; // 50MHz = 20ns

// 端口信号
reg         sys_clk;
reg         rst_n;

reg  [7:0]  I_dev_addr;
reg  [7:0]  I_reg_addr;
reg         I_W_R;
reg  [7:0]  I_wt_data;
reg  [23:0] I_delay;
reg  [15:0] I_number;

wire [7:0]  O_rd_data;


reg [15:0] wt_rd_cnt;

reg         I_iic_en;
reg         I_iic_en_once;
wire        O_data_wtrdy;
wire        O_iic_busy;
wire        O_iic_rxdone;
wire        O_iic_done;

wire        SCL;
wire        SDA;

wire    [15:0]    debug_c_state;






// 例化 DUT
iic_ctrl #(
    .CLK_IN     (CLK_IN),
    .IIC_CLK    (IIC_CLK)
)
u_iic_ctrl (
    .sys_clk    (sys_clk),
    .rst_n      (rst_n),

    .I_dev_addr (I_dev_addr),
    .I_reg_addr (I_reg_addr),
    .I_W_R      (I_W_R),
    .I_wt_data  (I_wt_data),
    .I_delay    (I_delay),
    .I_number   (I_number),
    .O_rd_data  (O_rd_data),

    .I_iic_en   (I_iic_en),
    .I_iic_en_once(I_iic_en_once),
    .O_data_wtrdy(O_data_wtrdy),
    .O_iic_busy (O_iic_busy),
    .O_iic_rxdone(O_iic_rxdone),
    .O_iic_done (O_iic_done),

    .SCL        (SCL),
    .SDA        (SDA),

    .debug_c_state(debug_c_state)
);

// 50MHz 时钟
always #(CLK_PERIOD/2) sys_clk = ~sys_clk;

pullup(SDA);
assign SDA = (u_iic_ctrl.c_state == 'd5) ? 1'b0 : 1'bz;



always @(posedge sys_clk or negedge rst_n) begin
    if(!rst_n)
        I_wt_data <='d0;
    else if(O_data_wtrdy)
        I_wt_data <= I_wt_data + 1'b1;
    else
        I_wt_data <= I_wt_data;

end
always @(posedge sys_clk or negedge rst_n) begin
    if(!rst_n)
        wt_rd_cnt <='d0;
    else if(O_data_wtrdy)
        wt_rd_cnt <= wt_rd_cnt + 1'b1;
    else
        wt_rd_cnt <= wt_rd_cnt;

end

// 测试激励
initial begin
    // 初始化
    sys_clk     = 0;
    rst_n       = 0;

    I_dev_addr  = 8'hA0; //1111 1111       1010 0000 
    I_reg_addr  = 8'h84;
    I_W_R       = 0;       // 先写

    I_delay     = 24'd100;
    I_number    = 16'd256;
    I_iic_en    = 1;
    I_iic_en_once=0;

    // 复位
    #100;
    rst_n = 1;
    
    // 给一个启动脉冲
    #100;
    I_iic_en_once = 1;
    #20;
    I_iic_en_once = 0;

    // 等待完成
    wait(O_iic_done);
    #1000;
    
    $stop;
end

endmodule
`timescale 1ns / 1ps

module LPS_tb();

// 时钟和复位
reg         sys_clk;
reg         rst_n;

// IIC接口
wire        SCK;
wire        SDA;

// 中断信号
reg         INT1;


reg [ 7: 0]rd_data;
reg [ 2: 0]mybit_cnt;

// 1. 生成50MHz系统时钟 (周期20ns)
initial begin
    sys_clk = 1'b0;
    forever #10 sys_clk = ~sys_clk;
end
//----------------------------------------------------------------------------------

pullup(SDA);
// 自定义测试数据：模拟压力传感器返回 0x11, 0x22, 0x33
always @(posedge sys_clk or negedge rst_n) begin
    if(!rst_n)
        rd_data <= 8'h11;
    else if(u_LPS22HBTR.datan_ok)
        rd_data <= rd_data + 8'h11; // 逐字节递增，方便观察
end
assign SDA = (u_LPS22HBTR.u_iic_ctrl.c_state == 'd5) ? 1'b0 :             // ACK响应
             (u_LPS22HBTR.u_iic_ctrl.c_state == 'd9) ? rd_data[7-mybit_cnt] : 1'bz;
// 从机位计数同步
always @(posedge sys_clk or negedge rst_n) begin
    if(!rst_n) 
        mybit_cnt <= 3'd0;
    else if(u_LPS22HBTR.u_iic_ctrl.clk_cnt == 3'd0 && u_LPS22HBTR.u_iic_ctrl.c_state == 'd9) 
        mybit_cnt <= u_LPS22HBTR.u_iic_ctrl.bit_cnt;
end

//----------------------------------------------------------------------------------

// 2. 复位激励 (低电平复位)
initial begin
    rst_n = 1'b0;
    INT1  = 1'b0;  // 中断引脚默认拉低
    #200;          // 保持复位200ns
    rst_n = 1'b1;  // 释放复位
    
    // 仿真运行100ms后停止（匹配模块50ms延时）
    wait(u_LPS22HBTR.data_ok);
    #1000;
    $stop;
end

// 3. 例化待测模块 (DUT)
LPS22HBTR u_LPS22HBTR(
    .sys_clk    (sys_clk),
    .rst_n      (rst_n),
    .SCK        (SCK),
    .SDA        (SDA),
    .INT1       (INT1)

);

endmodule
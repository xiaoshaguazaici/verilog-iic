`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/04/11 06:54:42
// Design Name: 
// Module Name: iic_ctrl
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


module iic_ctrl#(

    parameter CLK_IN                =               50_000_000              ,//输入系统时钟
    parameter IIC_CLK               =               100_000                  //iic时钟

)(
    //系统接口
    input sys_clk       ,
    input rst_n         ,

    //用户数据控制接口
    input      [7 : 0]                      I_dev_addr                      ,//器件地址
    input      [7 : 0]                      I_reg_addr                      ,//读写控制的地址
    input                                   I_W_R                           ,//写为0 ，读为1
    input      [7 : 0]                      I_wt_data                       ,//写数据的8位数据信号，注意如果只写一个数据的话，在一开始就要把数据给进去，先把第一帧数据准备好
    input      [23: 0]                      I_delay                         ,//读写完成以后还需要的delay时间
    input      [15: 0]                      I_number                        ,//读写数据的次数（读写的数据次数+地址一次）
    output     [7 : 0]                      O_rd_data                       ,//读数据的8位数据信号

    //状态控制接口
    input                                   I_iic_en                        ,//spi使能
    input                                   I_iic_en_once                   ,//spi一次使能，需要一个上升沿
    output                                  O_data_wtrdy                    ,//用于发下一帧数据的使能信号，判断它来进行获取下一步数据       第一个bit结束（下降沿）发一个周期的en    重点，数据锁存在第二个bit的下降沿 ，这是你的准备时间 
    output                                  O_iic_busy                      ,//用于判断可不可以开始
    output                                  O_iic_rxdone                    ,//判断它获取读的数据                                        会和数据一直输出同边沿
    output                                  O_iic_done                      ,
    //debug接口
    output            [15: 0]               debug_c_state                    ,
    //器件接口
    output SCL          ,
    inout  SDA

    );



//----------------------------------------------------------------------------
//paramter
localparam IDLE             = 'd1 ;
localparam GET_DATA         = 'd2 ;
localparam START            = 'd3 ;
localparam DEV_ADDR         = 'd4 ;//读写每一个都有这个环节，都需要addr+w   0写1读
localparam S_ACK            = 'd5 ;//从机回应
localparam REG_ADDR         = 'd6 ;//寄存器地址，读写都要用这个，但是注意0 bit是啥
localparam DEV_ADDR_R       = 'd7 ;//读数据要再发一个，不过0bit是1了
localparam DATA_WRITE       = 'd8 ;
localparam DATA_READ        = 'd9 ;
localparam M_ACK            = 'd10;//主机直接发ACK，表示接收数据
localparam N_ACK            = 'd11;//收数据，主机直接发1即可，或者输出z即可
localparam STOP             = 'd12;
localparam DELAY            = 'd13;//后delay


//止步这里了
//----------------------------------------------------------------------------
//localparam
localparam DIV_CNT_MAX = CLK_IN/IIC_CLK/4;//是iic时钟的4倍，也就如果是scl_cnt的1/4

//----------------------------------------------------------------------------
//reg
reg       [15: 0]       c_state       ;
reg       [15: 0]       n_state       ;

reg       [ 2: 0]       en_edge       ;


reg       [7 : 0]       r_dev_addr    ;
reg                     r_w_r         ;
reg       [7 : 0]       r_addr_first  ;//第一次都带这个 addr + 0
reg       [7 : 0]       r_addr_user   ;
reg       [7 : 0]       r_reg_addr    ;
reg       [7 : 0]       r_wt_data     ;
reg       [23: 0]       r_delay       ;
reg       [15: 0]       r_number      ;
reg       [7 : 0]       r_rd_data     ;
reg       [7 : 0]       r_user_rd_data;  
reg                     ro_scl        ;//常态是1
reg       [15: 0]       div_cnt       ;
reg       [ 1: 0]       clk_cnt       ;//4分操作 将一次时钟分成4份
reg       [ 2: 0]       bit_cnt       ;
reg                     ro_sda        ;//常态是1


reg                     s_ack_ok      ;

reg       [ 4: 0]       s_ack_flag    ;


reg                     start_flag    ;//读数据要发第二个start
reg       [31:0 ]       delay_cnt     ;

reg                     r_data_wtrdy  ;
reg       [ 7: 0]       r_wt_data_next;
reg                     r_iic_rxdone  ;
//----------------------------------------------------------------------------
//wire
wire                    wi_iic_en_once;
wire                    iic_ok_once   ; 
wire                    wi_sda        ;
wire                    sw_en         ;
wire                    io_ctrl       ;//用于判断什么时候输出什么时候输入

//----------------------------------------------------------------------------
//assign
assign                  wi_iic_en_once = I_iic_en_once;
assign                  iic_ok_once = !en_edge[2] && en_edge[1];
assign                  io_ctrl = !(c_state == S_ACK || c_state == DATA_READ);
assign                  SDA = io_ctrl?ro_sda:1'bz;
assign                  sw_en = (div_cnt == DIV_CNT_MAX - 1'b1 && clk_cnt == 'd3);
assign                  O_data_wtrdy = r_data_wtrdy;
assign                  O_iic_rxdone = r_iic_rxdone;


assign                  debug_c_state = c_state;
//----------------------------------------------------------------------------
//always
//en_once 上升沿检测
always @(posedge sys_clk or negedge rst_n) begin
        if(!rst_n)
                en_edge <= 'd0;
        else
                en_edge <= {en_edge[1:0],wi_iic_en_once};
end


// div_cnt  一直在计数操作 获取一个时钟本质上是
always @(posedge sys_clk or negedge rst_n) begin
        if(!rst_n)
            div_cnt <='d0;
        else if(div_cnt == DIV_CNT_MAX - 1'b1)
            div_cnt <='d0;
        else
            div_cnt <= div_cnt + 1'b1;
end


//clk_cnt 由判断div_cnt来处理clk_cnt  有0 1 2 3 
always @(posedge sys_clk or negedge rst_n) begin
        if(!rst_n)
            clk_cnt <='d0;
        else if(div_cnt == DIV_CNT_MAX - 1'b1)begin
            if(clk_cnt == 'd3)
                clk_cnt <='d0;
            else
                clk_cnt <= clk_cnt + 1'b1;
        end
        else
            clk_cnt <= clk_cnt;
end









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
            if(iic_ok_once && I_iic_en)
                n_state <= GET_DATA;
            else
                n_state <= IDLE;
        end
        GET_DATA:begin
                n_state <= START;
        end


//如果是读的话会有两次START
        START:begin
            if(sw_en && start_flag == 1'b1)
                n_state <= DEV_ADDR;
            else if(sw_en && start_flag == 1'b0)
                n_state <= DEV_ADDR_R;
            else
                n_state <= START;
        end
        DEV_ADDR :begin
            if(sw_en && bit_cnt == 'd0)
                n_state <= S_ACK;
            else
                n_state <= DEV_ADDR;
        end


        //S_ACK 本质也是分成5种情况 器件地址的回应 寄存器地址的回应 写数据的回应 器件地址读给从机后回应 最后一个data写完以后的回应

                                //5'b00001      //5'b00010      //5'b00001  //5'b00001          //5'b00001
        S_ACK :begin
            if(sw_en && s_ack_ok && s_ack_flag == 5'b00001)
                n_state <= REG_ADDR;
            else if(sw_en && s_ack_ok && s_ack_flag == 5'b00010 && r_w_r == 'd0)
                n_state <= DATA_WRITE;//第一次跳转到数据写
            else if(sw_en && s_ack_ok && s_ack_flag == 5'b00010 && r_w_r == 'd1)
                n_state <= START;
            else if(sw_en && s_ack_ok && s_ack_flag == 5'b00100 && r_number != 'd0)
                n_state <= DATA_WRITE;//开始循环
            else if(sw_en && s_ack_ok && s_ack_flag == 5'b00100 && r_number == 'd0)
                n_state <= STOP;//
            else if(sw_en && s_ack_ok && s_ack_flag == 5'b01000)
                n_state <= DATA_READ;//
            else
                n_state <= S_ACK;



                //超过多长时间的话就放弃
        end
        //发送或者接收数据都变成了'd0来判断，因为bit提前1个clk_cnt周期转换了
        REG_ADDR :begin
            if(sw_en && bit_cnt == 'd0)
                n_state <= S_ACK;
            else
                n_state <= REG_ADDR;
        end

        DEV_ADDR_R :begin
            if(sw_en && bit_cnt == 'd0)
                n_state <= S_ACK;
            else
                n_state <= DEV_ADDR_R;
        end

        DATA_WRITE :begin
            if(sw_en && bit_cnt == 'd0 )
                n_state <= S_ACK;
            else
                n_state <= DATA_WRITE;
        end

        DATA_READ :begin
            if(sw_en && bit_cnt == 'd0 && r_number == 'd0)
                n_state <= N_ACK;
            else if(sw_en && bit_cnt == 'd0 && r_number > 'd0)
                n_state <= M_ACK;
            else
                n_state <= DATA_READ;
        end

        M_ACK :begin
            if(sw_en)
                n_state <= DATA_READ;
            else
                n_state <= M_ACK;
        end

        N_ACK :begin
            if(sw_en)
                n_state <= STOP;
            else
                n_state <= N_ACK;
        end

        STOP :begin
            if(sw_en)
                n_state <= DELAY;
            else
                n_state <= STOP;
        end

        DELAY :begin
            if(delay_cnt == r_delay)
                n_state <= IDLE;
            else
                n_state <= DELAY;
        end
        default :n_state <= IDLE;
        endcase
end
//3.状态输出
always @(posedge sys_clk or negedge rst_n) begin
        if(!rst_n)begin
            r_dev_addr  <= 'd0;
            r_w_r       <= 'd1;//默认是读
            r_reg_addr  <= 'd0;
            r_wt_data   <= 'd0;
            r_addr_first<= 'd0;
            r_addr_user <= 'd0;
            r_delay     <= 'd0;
            r_number    <= 'd0;
            r_rd_data   <= 'd0;
            ro_scl      <= 'd1;
            bit_cnt     <= 'd0;
            ro_sda      <= 'd1;
            s_ack_ok    <= 'd0;
            s_ack_flag  <= 'd0;

            start_flag  <= 'd1;
            delay_cnt   <= 'd0;
            r_data_wtrdy<= 'd0;
            r_wt_data_next <='d0;
            r_iic_rxdone <= 'd0;
            r_user_rd_data<='d0;
        end
        else begin
                case(c_state)
                        IDLE:begin
                            r_dev_addr  <= 'd0;
                            r_w_r       <= 'd1;//默认是读
                            r_reg_addr  <= 'd0;
                            r_wt_data   <= 'd0;
                            r_addr_first<= 'd0;
                            r_addr_user <= 'd0;
                            r_delay     <= 'd1;//默认值不能是1
                            r_number    <= 'd0;
                            r_rd_data   <= 'd0;
                            ro_scl      <= 'd1;//SCL默认1
                            bit_cnt     <= 'd0;
                            ro_sda      <= 'd1;//SDA默认1
                            s_ack_ok    <= 'd0;
                            s_ack_flag  <= 'd1;//001 是器件地址回复  010是寄存器地址回复 100 是数据写地址从机回复


                            start_flag  <= 'd1;

                            delay_cnt   <= 'd0;
                            r_data_wtrdy<= 'd0;
                            r_wt_data_next <='d0;
                            r_iic_rxdone <= 'd0;
                            r_user_rd_data<='d0;
                        end

                        GET_DATA:begin
                            r_dev_addr  <= I_dev_addr;
                            r_reg_addr  <= I_reg_addr;//获取到要写的地址就可以了
                            r_w_r       <= I_W_R     ;
                            r_addr_first<= {I_dev_addr[6:0],1'b0};
                            r_addr_user <= {I_dev_addr[6:0],I_W_R};
                            r_delay     <= I_delay   ;
                            r_number    <= I_number  ;
                            //一开始一定要准备好要发的第一帧数据
                            r_wt_data   <= I_wt_data ;

                        end


                        START:begin
                            s_ack_ok    <= 'd0;
                            //ro_scl 时钟直接是1
                            if(clk_cnt == 'd0)
                                ro_scl <= 1'b1;
                            else if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //ro_sda  等待上升沿
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd1)
                                    ro_sda <= 1'b0;
                                else
                                    ro_sda <= ro_sda;
                            end
                            else
                                    ro_sda <= ro_sda;


                        end

                        DEV_ADDR :begin
                            s_ack_ok    <= 'd0;
                            //start_flag
                            start_flag <= 'd0;
                            //ro_scl 时钟直接是1
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //bit_cnt 发送位数计数器
                            //提前一个时钟改变bit
                            if(div_cnt == DIV_CNT_MAX - 1'b1 && clk_cnt == 'd2)begin
                                if(bit_cnt == 'd7)
                                    bit_cnt <= 'd0;
                                else
                                    bit_cnt <= bit_cnt + 1'b1;
                            end
                            else
                                bit_cnt <= bit_cnt;



                            //ro_sda  等待上升沿,注意这里是'd0//慢了一个clk 20ns
                            if(div_cnt == 'd0)begin
                                if(clk_cnt == 'd0)
                                    ro_sda <= r_addr_first[7-bit_cnt];
                                else
                                    ro_sda <= ro_sda;
                            end
                            else
                                    ro_sda <= ro_sda;

                        end

                        S_ACK:begin

                            //这里必须要赋值为0，不然前一个数据的最后一个bit为1的情况下，下一个数据data非阻塞慢一个clk会出现一个尖峰，虽然为0，会让下一个1少一个clk，但是不影响
                            ro_sda <= 'd0;

                            //ro_scl 时钟直接是1,依旧是要这样
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;
                            //SDA 读取回应
                            //用于状态转移判断
                            if(div_cnt == DIV_CNT_MAX - 1'b1 && clk_cnt == 'd1)
                                s_ack_ok <= !SDA;
                            else
                                s_ack_ok <= s_ack_ok;
//-----------------------------------------------------------------------------------------------------------
                            //从机回应的状态转换划分，状态切换的时候赋值，用于状态切换判断
                            if(sw_en)begin
                                case(s_ack_flag)
                                5'b00001:begin
                                    s_ack_flag <= 5'b00010;
                                end
                                5'b00010:begin
                                    if(r_w_r == 1'b1)
                                        s_ack_flag <= 5'b01000;
                                    else
                                        s_ack_flag <= 5'b00100;
                                end
                                5'b00100:begin
                                    if(r_number == 'd0)
                                        s_ack_flag <= 5'b10000;
                                    else
                                        s_ack_flag <= 5'b00100;

                                end
                                5'b01000:begin
                                    s_ack_flag <= 5'b01000;
                                end
                                5'b10000:begin
                                    s_ack_flag <= 5'b10000;
                                end
                                default:                                
                                    s_ack_flag <= 5'b00001;
                                endcase
                            end
                            else
                                s_ack_flag <= s_ack_flag;          
                        end

                        

        


//-----------------------------------------------------------------------------------------------------------




                        REG_ADDR :begin
                            s_ack_ok    <= 'd0;
                            //ro_scl 时钟直接是1

                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //bit_cnt 发送位数计数器
                            //提前一个时钟改变bit,由于提前赋值了，所以不能状态跳转的判断
                            if(div_cnt == DIV_CNT_MAX - 1'b1 && clk_cnt == 'd2)begin
                                if(bit_cnt == 'd7)
                                    bit_cnt <= 'd0;
                                else
                                    bit_cnt <= bit_cnt + 1'b1;
                            end
                            else
                                bit_cnt <= bit_cnt;


//----------------------------------------------------------------------------
//换成阻塞输出放外面  否则前一个bit是1的话，sack后会有一个clk的尖峰
                            //ro_sda  等待上升沿
                            if(div_cnt == 'd0)begin
                                if(clk_cnt == 'd0)
                                    ro_sda <= r_reg_addr[7-bit_cnt];
                                else
                                    ro_sda <= ro_sda;
                            end
                            else
                                    ro_sda <= ro_sda;
//----------------------------------------------------------------------------
                        end


                        DEV_ADDR_R :begin
                            //ro_scl 时钟直接是1

                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //bit_cnt 发送位数计数器
                            //提前一个时钟改变bit
                            if(div_cnt == DIV_CNT_MAX - 1'b1 && clk_cnt == 'd2)begin
                                if(bit_cnt == 'd7)
                                    bit_cnt <= 'd0;
                                else
                                    bit_cnt <= bit_cnt + 1'b1;
                            end
                            else
                                bit_cnt <= bit_cnt;



                            //ro_sda  等待上升沿
                            if(div_cnt == 'd0)begin
                                if(clk_cnt == 'd0)
                                    ro_sda <= r_addr_user[7-bit_cnt];
                                else
                                    ro_sda <= ro_sda;
                            end
                            else
                                    ro_sda <= ro_sda;

                        end

                        DATA_WRITE :begin
                            s_ack_ok    <= 'd0;

                            //ro_scl 时钟直接是1
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //bit_cnt 发送位数计数器
                            //提前一个时钟改变bit
                            if(div_cnt == DIV_CNT_MAX - 1'b1 && clk_cnt == 'd2)begin
                                if(bit_cnt == 'd7)
                                    bit_cnt <= 'd0;
                                else
                                    bit_cnt <= bit_cnt + 1'b1;
                            end
                            else
                                bit_cnt <= bit_cnt;



                            //ro_sda  等待上升沿
                            if(div_cnt == 'd0)begin
                                if(clk_cnt == 'd0)
                                    ro_sda <= r_wt_data[7-bit_cnt];
                                else
                                    ro_sda <= ro_sda;
                            end
                            else
                                    ro_sda <= ro_sda;


                            if(clk_cnt == 'd0) begin
                                ro_sda <= r_wt_data[7 - bit_cnt];
                            end
                            else
                                    ro_sda <= ro_sda;



                            //一开始就-1 number
                            if(sw_en && bit_cnt == 'd1)begin
                                if(r_number == 'd0)
                                    r_number <= r_number;
                                else
                                    r_number <= r_number - 1'b1;
                            end
                            else
                                r_number <= r_number;

                            //写数据更新，需要给出一个写准备信号
                            if(sw_en && bit_cnt == 'd3)begin
                                if(r_number == 'd0)
                                    r_data_wtrdy <='d0;
                                else
                                    r_data_wtrdy <='d1;
                            end
                            else
                                r_data_wtrdy <='d0;




                            //2->4 的裕量
                            //在已开始的getdata就已经准备好了第一个数据
                            //在写完一个数据后锁存新的数据和计数
                            if(sw_en && bit_cnt == 'd6)begin
                                if(r_number == 'd0)
                                    r_wt_data_next <= 'd0;
                                else
                                    r_wt_data_next <= I_wt_data;
                            end
                            else
                                r_wt_data_next <= r_wt_data_next;
                            //把next的数据给wt_data


                            if(sw_en && bit_cnt == 'd0)
                                r_wt_data <= r_wt_data_next;
                            else
                                r_wt_data <= r_wt_data;
  
                        end



                        DATA_READ :begin

                            
                            s_ack_ok    <= 'd0;
                            r_iic_rxdone <='d0; 
                            //ro_scl 时钟直接是1
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //bit_cnt 发送位数计数器
                            //滞后一个时钟改变bit
                            if(div_cnt == DIV_CNT_MAX - 1'b1 && clk_cnt == 'd2)begin
                                if(bit_cnt == 'd7)
                                    bit_cnt <= 'd0;
                                else
                                    bit_cnt <= bit_cnt + 1'b1;
                            end
                            else
                                bit_cnt <= bit_cnt;



                            //r_rd_data 读取数据
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd1)
                                    r_rd_data[7-bit_cnt] <= SDA;
                                else
                                    r_rd_data <= r_rd_data;
                            end
                            else
                                    r_rd_data <= r_rd_data;



                            //在读完一个数据后更新计数
                            if(sw_en && bit_cnt == 'd7)begin
                                if(r_number == 'd0)
                                    r_number <= r_number;
                                else
                                    r_number <= r_number - 1'b1;
                            end




                            //r_user_rd_data
                            if(sw_en && bit_cnt == 'd0)begin
                                r_user_rd_data <= r_rd_data;
                            end
                            else
                                r_user_rd_data <= r_user_rd_data; 


                        end

                        M_ACK :begin
                            r_rd_data <= 'd0; //记得清零
                            ro_sda <= 'd0;
                            //ro_scl 时钟直接是1
                            
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //ro_sda 发送ACK进来以后全程发0
                            ro_sda <= 1'b0;

                            //这里也需要一个
                            if(sw_en)begin
                                r_iic_rxdone <='d1;
                            end
                            else
                                r_iic_rxdone <='d0; 


                        end

                        N_ACK :begin
                            //ro_scl 时钟直接是1
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else if(clk_cnt == 'd2)
                                    ro_scl <= 1'b0;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //ro_sda 发送NACK进来以后全程发0比较合适//必须发1
                            ro_sda <= 1'b1;



                            //这里也需要一个
                            if(sw_en)begin
                                r_iic_rxdone <='d1;
                            end
                            else
                                r_iic_rxdone <='d0; 

                        end

                        //stop前一状态是S_ACK /N_ACK  让前一状态里面先赋值为0
                        STOP :begin
                            r_iic_rxdone <='d0; 
                            //ro_scl 时钟直接是1
                            if(div_cnt == DIV_CNT_MAX - 1'b1)begin
                                if(clk_cnt == 'd0)
                                    ro_scl <= 1'b1;
                                else
                                    ro_scl <= ro_scl;
                            end
                            else
                                    ro_scl <= ro_scl;

                            //ro_sda 发送停止信号
                            if(clk_cnt == 'd0)
                                ro_sda <= 1'b0;
                            else if(div_cnt == DIV_CNT_MAX - 1'b1 && clk_cnt == 'd1)
                                ro_sda <= 1'b1;
                            else
                                ro_sda <= ro_sda;


                        end
                        DELAY:begin
                            if(delay_cnt == r_delay)
                                delay_cnt <= 'd0;
                            else
                                delay_cnt <= delay_cnt + 1'b1;
                                

                        end


                        default:begin

                        end
                        endcase   
        end
        
end

//----------------------------------------------------------------------------

//输出信号赋值
assign SCL = ro_scl;

//O_iic_busy：忙信号，在非IDLE状态时为高
assign O_iic_busy = (c_state != IDLE);



//O_iic_done：IIC操作完成信号
assign O_iic_done = ((delay_cnt == r_delay)&&(c_state != IDLE));

//O_rd_data：读数据输出
assign O_rd_data = r_user_rd_data;


ila_0 your_instance_name (
	.clk(sys_clk), // input wire clk


	.probe0(SCL), // input wire [0:0]  probe0  
	.probe1(SDA), // input wire [0:0]  probe1 
	.probe2(O_iic_rxdone), // input wire [0:0]  probe2 
	.probe3(O_iic_done), // input wire [0:0]  probe3 
	.probe4(sw_en), // input wire [0:0]  probe4 
	.probe5(io_ctrl), // input wire [0:0]  probe5 
	.probe6(div_cnt), // input wire [31:0]  probe6 
	.probe7(clk_cnt), // input wire [7:0]  probe7 
	.probe8(bit_cnt), // input wire [7:0]  probe8 
	.probe9(start_flag), // input wire [0:0]  probe9 
	.probe10(s_ack_flag), // input wire [7:0]  probe10 
	.probe11(c_state), // input wire [15:0]  probe11 
	.probe12(delay_cnt), // input wire [31:0]  probe12
    .probe13(O_rd_data), // input wire [7:0]  probe13
	.probe14(ro_sda), // input wire [0:0]  probe14 
	.probe15(s_ack_ok), // input wire [0:0]  probe15
    .probe16(r_rd_data)

    
);



endmodule

/*



*/
// =============================================================================
// i2c_av_config.v  – viết lại hoàn toàn, rõ ràng hơn
// Ghi 10 thanh ghi vào WM8731 qua I2C
// Thứ tự: RESET → config → ACTIVATE
// =============================================================================
module i2c_av_config (
    input  wire  iCLK,       // 50 MHz
    input  wire  iRST_N,     // active-low reset
    output reg   I2C_SCLK,
    inout  wire  I2C_SDAT
);

// WM8731 write address: CSB=0 trên DE2 → 0x34
localparam DEVICE_ADDR = 8'h34;
localparam NUM_REGS    = 10;

reg [15:0] rom [0:NUM_REGS-1];
initial begin
    rom[0]  = 16'h1E00; // R15: Reset
    rom[1]  = 16'h0097; // R0:  Left Line In  0dB unmute
    rom[2]  = 16'h0297; // R1:  Right Line In 0dB unmute
    rom[3]  = 16'h0479; // R2:  Left HP Out   0dB
    rom[4]  = 16'h0679; // R3:  Right HP Out  0dB
    rom[5]  = 16'h0808; // R4:  Analog: BYPASS on (Line In→Out thẳng)
    rom[6]  = 16'h0A00; // R5:  Digital path
    rom[7]  = 16'h0C00; // R6:  Power: tất cả ON
    rom[8]  = 16'h0E01; // R7:  Format: I2S 16-bit SLAVE
    rom[9]  = 16'h1201; // R9:  Activate
end

// ── Tạo tick ~100kHz (mỗi nửa bit = 250 chu kỳ 50MHz) ─────────────────────
reg [8:0] cnt;
reg       tick;
always @(posedge iCLK or negedge iRST_N) begin
    if (!iRST_N) begin cnt <= 0; tick <= 0; end
    else begin
        tick <= 0;
        if (cnt == 9'd249) begin cnt <= 0; tick <= 1; end
        else cnt <= cnt + 1;
    end
end

// ── Delay 20ms sau reset ────────────────────────────────────────────────────
reg [19:0] dly;
reg        dly_done;
always @(posedge iCLK or negedge iRST_N) begin
    if (!iRST_N) begin dly <= 0; dly_done <= 0; end
    else if (!dly_done) begin
        if (dly == 20'd999_999) dly_done <= 1;
        else dly <= dly + 1;
    end
end

// ── State machine ───────────────────────────────────────────────────────────
localparam S_IDLE=0,S_START1=1,S_START2=2,S_SEND=3,S_ACK=4,
           S_STOP1=5,S_STOP2=6,S_NEXT=7,S_DONE=8;

reg [3:0] state;
reg [3:0] reg_idx;
reg [1:0] byte_idx;
reg [2:0] bit_idx;
reg [7:0] tx_byte;
reg       sda_out, sda_oe, scl_ph;

assign I2C_SDAT = sda_oe ? sda_out : 1'bz;

always @(posedge iCLK or negedge iRST_N) begin
    if (!iRST_N) begin
        state<=S_IDLE; reg_idx<=0; byte_idx<=0; bit_idx<=7;
        I2C_SCLK<=1; sda_out<=1; sda_oe<=1; scl_ph<=1;
    end
    else if (tick) begin
        case (state)

        S_IDLE: begin
            I2C_SCLK<=1; sda_out<=1; sda_oe<=1;
            if (dly_done && reg_idx < NUM_REGS) state <= S_START1;
        end

        S_START1: begin   // SDA xuống khi SCL cao = START
            I2C_SCLK<=1; sda_out<=0; sda_oe<=1;
            state <= S_START2;
        end
        S_START2: begin   // SCL xuống → sẵn sàng gửi
            I2C_SCLK<=0;
            byte_idx<=0; bit_idx<=7; scl_ph<=0;
            tx_byte <= DEVICE_ADDR;
            state <= S_SEND;
        end

        S_SEND: begin
            scl_ph <= ~scl_ph;
            if (!scl_ph) begin
                // SCL thấp: đặt bit lên SDA
                I2C_SCLK <= 0;
                sda_out  <= tx_byte[7];
                sda_oe   <= 1;
            end else begin
                // SCL cao: codec đọc
                I2C_SCLK <= 1;
                if (bit_idx == 0) begin
                    state <= S_ACK; scl_ph <= 0;
                end else begin
                    tx_byte <= {tx_byte[6:0],1'b0};
                    bit_idx <= bit_idx - 1;
                end
            end
        end

        S_ACK: begin
            scl_ph <= ~scl_ph;
            if (!scl_ph) begin
                I2C_SCLK<=0; sda_oe<=0; // thả SDA
            end else begin
                I2C_SCLK<=1;
                if (byte_idx == 2) begin
                    state<=S_STOP1; scl_ph<=0;
                end else begin
                    byte_idx <= byte_idx+1;
                    bit_idx  <= 7;
                    scl_ph   <= 0;
                    sda_oe   <= 1;
                    case (byte_idx+1)
                        2'd1: tx_byte <= rom[reg_idx][15:8];
                        2'd2: tx_byte <= rom[reg_idx][7:0];
                        default: tx_byte <= 8'h00;
                    endcase
                    state <= S_SEND;
                end
            end
        end

        S_STOP1: begin I2C_SCLK<=0; sda_out<=0; sda_oe<=1; state<=S_STOP2; end
        S_STOP2: begin I2C_SCLK<=1; sda_out<=0; state<=S_NEXT; end
        S_NEXT:  begin
            sda_out<=1;  // SDA lên khi SCL cao = STOP hoàn chỉnh
            if (reg_idx < NUM_REGS-1) begin reg_idx<=reg_idx+1; state<=S_IDLE; end
            else state<=S_DONE;
        end

        S_DONE: begin I2C_SCLK<=1; sda_out<=1; sda_oe<=1; end
        default: state<=S_IDLE;
        endcase
    end
end

endmodule
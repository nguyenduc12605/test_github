// =============================================================================
// i2s_transmitter.v
// Serialises a 16-bit stereo sample to the WM8731 DAC via I2S.
// Codec is MASTER: FPGA just follows BCLK and DACLRCK.
// Data is output MSB-first, one BCLK after the LRCLK edge (I2S spec).
// Data changes on RISING BCLK so codec can latch on FALLING BCLK.
// =============================================================================
module i2s_transmitter (
    input  wire        clk,
    input  wire        reset,
    // I2S bus
    input  wire        bclk,
    input  wire        lrclk,
    // Parallel input (sampled at start of each new LRCLK frame)
    input  wire [15:0] left_data,
    input  wire [15:0] right_data,
    output reg         sdata
);

// ── Edge detectors ───────────────────────────────────────────────────────────
reg bclk_r1, bclk_r2;
reg lrclk_r1, lrclk_r2;

always @(posedge clk or posedge reset) begin
    if (reset) begin
        bclk_r1  <= 0; bclk_r2  <= 0;
        lrclk_r1 <= 0; lrclk_r2 <= 0;
    end else begin
        bclk_r1  <= bclk;   bclk_r2  <= bclk_r1;
        lrclk_r1 <= lrclk;  lrclk_r2 <= lrclk_r1;
    end
end

wire bclk_rise  = ( bclk_r1 & ~bclk_r2);
wire lr_rise    = ( lrclk_r1 & ~lrclk_r2);
wire lr_fall    = (~lrclk_r1 &  lrclk_r2);

// ── Transmit shift register ──────────────────────────────────────────────────
reg [15:0] tx_shift;
reg [4:0]  bit_cnt;
reg        first_bit;   // 1 BCLK delay after LRCLK edge

always @(posedge clk or posedge reset) begin
    if (reset) begin
        tx_shift  <= 0;
        bit_cnt   <= 0;
        sdata     <= 0;
        first_bit <= 0;
    end else begin

        if (lr_fall) begin
            // Start of LEFT channel: load left sample, insert 1-BCLK delay
            tx_shift  <= left_data;
            bit_cnt   <= 0;
            first_bit <= 1;
        end else if (lr_rise) begin
            // Start of RIGHT channel
            tx_shift  <= right_data;
            bit_cnt   <= 0;
            first_bit <= 1;
        end

        if (bclk_rise && !lr_fall && !lr_rise) begin
            if (first_bit) begin
                // I2S: output MSB on the BCLK AFTER the LRCLK edge
                sdata     <= tx_shift[15];
                first_bit <= 0;
            end else if (bit_cnt < 16) begin
                sdata    <= tx_shift[15];
                tx_shift <= {tx_shift[14:0], 1'b0};
                bit_cnt  <= bit_cnt + 1;
            end else begin
                sdata <= 0;   // pad remaining bits with 0
            end
        end

    end
end

endmodule

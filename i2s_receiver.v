// =============================================================================
// i2s_receiver.v
// Deserialises I2S (Philips format) from the WM8731 ADC output.
// Codec is configured as MASTER → FPGA is SLAVE (reads BCLK and LRCLK).
// Supports 16-bit stereo, standard I2S framing (data MSB one BCLK after
// LRCLK edge, data shifts on falling BCLK, valid on rising BCLK).
// =============================================================================
module i2s_receiver (
    input  wire        clk,          // system clock (50 MHz)
    input  wire        reset,
    // I2S bus (codec-generated)
    input  wire        bclk,         // bit clock (~1.4 MHz for fs=44.1kHz,16b)
    input  wire        lrclk,        // word select (0=left, 1=right)
    input  wire        sdata,        // serial data from codec ADC
    // Parallel output
    output reg  [15:0] left_data,
    output reg  [15:0] right_data,
    output reg         data_valid    // 1-cycle pulse when both channels updated
);

// ── Edge detectors for BCLK and LRCLK ──────────────────────────────────────
reg bclk_r1, bclk_r2;
reg lrclk_r1, lrclk_r2;

always @(posedge clk or posedge reset) begin
    if (reset) begin
        bclk_r1  <= 0; bclk_r2  <= 0;
        lrclk_r1 <= 0; lrclk_r2 <= 0;
    end else begin
        bclk_r1  <= bclk;   
		  bclk_r2  <= bclk_r1;
        lrclk_r1 <= lrclk;
		  lrclk_r2 <= lrclk_r1;
    end
end

wire bclk_rise  = ( bclk_r1 & ~bclk_r2);
wire bclk_fall  = (~bclk_r1 &  bclk_r2);
wire lr_rise    = ( lrclk_r1 & ~lrclk_r2);  // L→R transition
wire lr_fall    = (~lrclk_r1 &  lrclk_r2);  // R→L transition

// ── Shift register ──────────────────────────────────────────────────────────
reg [15:0] shift_reg;
reg [4:0]  bit_cnt;      // counts 0..15 per channel
reg        channel;       // 0=left, 1=right
reg        skip_first;    // skip the one dead BCLK after LRCLK edge (I2S spec)

always @(posedge clk or posedge reset) begin
    if (reset) begin
        shift_reg   <= 0;
        bit_cnt     <= 0;
        channel     <= 0;
        skip_first  <= 0;
        left_data   <= 0;
        right_data  <= 0;
        data_valid  <= 0;
    end else begin
        data_valid <= 0;  // default

        // On LRCLK edge: latch previous channel, reset bit counter
        if (lr_fall) begin         // LRCLK 1→0: right channel just finished
            right_data  <= shift_reg;
            data_valid  <= 1'b1;   // both channels updated
            shift_reg   <= 0;
            bit_cnt     <= 0;
            channel     <= 0;
            skip_first  <= 1;
        end else if (lr_rise) begin // LRCLK 0→1: left channel just finished
            left_data   <= shift_reg;
            shift_reg   <= 0;
            bit_cnt     <= 0;
            channel     <= 1;
            skip_first  <= 1;
        end

        // Sample on rising BCLK (data was set up on falling edge)
        if (bclk_rise && !lr_rise && !lr_fall) begin
            if (skip_first) begin
                skip_first <= 0;  // skip the MSB-delay bit per I2S spec
            end else if (bit_cnt < 16) begin
                shift_reg <= {shift_reg[14:0], sdata};
                bit_cnt   <= bit_cnt + 1;
            end
        end
    end
end

endmodule

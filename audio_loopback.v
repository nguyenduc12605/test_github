// =============================================================================
// audio_loopback.v
// Top-level: Audio Line-In → Line-Out loopback for Altera DE2 board
// Codec: Wolfson WM8731 (I2C config + I2S audio)
// Quartus II 13.x  |  Cyclone II EP2C35F672C6
// =============================================================================
// Connections used:
//   CLOCK_50        – 50 MHz system clock
//   KEY[0]          – active-low reset
//   I2C_SCLK/SDAT  – codec configuration (WM8731 via I2C)
//   AUD_XCK         – 18.432 MHz master clock to codec  (use PLL or CLOCK_27)
//   AUD_BCLK        – bit clock  (codec master → FPGA slave)
//   AUD_DACLRCK     – DAC L/R word clock
//   AUD_ADCLRCK     – ADC L/R word clock
//   AUD_ADCDAT      – serial audio data from codec ADC
//   AUD_DACDAT      – serial audio data to   codec DAC
// =============================================================================

module audio_loopback (
    // Clocks
    input  wire        CLOCK_50,    // 50 MHz
    input  wire        CLOCK_27,    // 27 MHz (used as AUD_XCK source)

    // Reset
    input  wire [3:0]  KEY,         // KEY[0] = active-low reset

    // I2C (codec configuration)
    output wire        I2C_SCLK,
    inout  wire        I2C_SDAT,

    // Audio codec I2S
    output wire        AUD_XCK,     // 18.432 MHz to codec MCLK
    input  wire        AUD_BCLK,    // bit clock  (codec master)
    input  wire        AUD_DACLRCK, // DAC word clock
    input  wire        AUD_ADCLRCK, // ADC word clock
    input  wire        AUD_ADCDAT,  // ADC serial data (FPGA reads)
    output wire        AUD_DACDAT   // DAC serial data (FPGA writes)
);

// ---------------------------------------------------------------------------
// 1. Generate 18.432 MHz for AUD_XCK
//    The DE2 has a 27 MHz oscillator.  A simple divide-by-3 gives 9 MHz –
//    not ideal. The cleanest approach is a PLL; for simplicity we drive
//    AUD_XCK directly from CLOCK_27 and configure the codec for
//    USB-mode (12 MHz) or use the Altera PLL below.
//
//    Using CLOCK_27 divided by ~1.46 is not integer – so we use the PLL
//    to produce 18.432 MHz.  If you don't want a PLL, wire AUD_XCK = CLOCK_27
//    and set USB_MODE=1 in the codec config (see i2c_av_config.v).
// ---------------------------------------------------------------------------

assign AUD_XCK = CLOCK_27;

// ---------------------------------------------------------------------------
// 2. Reset synchronisation
// ---------------------------------------------------------------------------
wire rst_n = KEY[0];   // active-low
wire reset  = ~rst_n;

// ---------------------------------------------------------------------------
// 3. WM8731 I2C configuration
//    Sends a fixed sequence of register writes once at power-up.
// ---------------------------------------------------------------------------
i2c_av_config i2c_cfg (
    .iCLK   (CLOCK_50),
    .iRST_N (rst_n),
    .I2C_SCLK (I2C_SCLK),
    .I2C_SDAT (I2C_SDAT)
);

// ---------------------------------------------------------------------------
// 4. I2S receive: capture stereo 16-bit sample from ADC
// ---------------------------------------------------------------------------
wire signed [15:0] adc_left, adc_right;
wire               adc_valid;   // pulses 1 cycle when new sample ready

i2s_receiver i2s_rx (
    .clk        (CLOCK_50),
    .reset      (reset),
    .bclk       (AUD_BCLK),
    .lrclk      (AUD_ADCLRCK),
    .sdata      (AUD_ADCDAT),
    .left_data  (adc_left),
    .right_data (adc_right),
    .data_valid (adc_valid)
);

// ---------------------------------------------------------------------------
// 5. Sample register (loopback: ADC → DAC directly)
// ---------------------------------------------------------------------------
reg signed [15:0] dac_left_r, dac_right_r;

always @(posedge CLOCK_50 or posedge reset) begin
    if (reset) begin
        dac_left_r  <= 16'h0000;
        dac_right_r <= 16'h0000;
    end else if (adc_valid) begin
        dac_left_r  <= adc_left;
        dac_right_r <= adc_right;
    end
end

// ---------------------------------------------------------------------------
// 6. I2S transmit: send stored sample to DAC
// ---------------------------------------------------------------------------
i2s_transmitter i2s_tx (
    .clk        (CLOCK_50),
    .reset      (reset),
    .bclk       (AUD_BCLK),
    .lrclk      (AUD_DACLRCK),
    .left_data  (dac_left_r),
    .right_data (dac_right_r),
    .sdata      (AUD_DACDAT)
);

endmodule

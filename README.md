# Audio Loopback – DE2 / Quartus II 13.x
## File list

| File | Purpose |
|---|---|
| `audio_loopback.v` | Top-level: connects all sub-modules |
| `i2s_receiver.v` | Deserialises ADC I2S stream → 16-bit L/R |
| `i2s_transmitter.v` | Serialises 16-bit L/R → DAC I2S stream |
| `i2c_av_config.v` | Configures WM8731 via I2C at power-up |
| `audio_loopback.qsf` | Quartus pin assignments (Cyclone II DE2) |
| `audio_loopback.qpf` | Quartus project file (your original) |

---

## PLL: generating 18.432 MHz

The top-level instantiates `audio_pll`. You must create this with the
**MegaWizard PLL** in Quartus II:

1. **Tools → MegaWizard Plug-In Manager → Create a New Custom Megafunction**
2. Choose: **ALTPLL** → Verilog → name it `audio_pll`
3. Input clock: **27 MHz** (CLOCK_27 on DE2)
4. Output c0: **18.432 MHz**  
   *(Use multiply=512, divide=750 or let the wizard find the best approximation)*
5. Leave all other outputs disabled.
6. Finish — this generates `audio_pll.v` and `audio_pll.qip`.
7. Add `audio_pll.qip` to your project: **Project → Add/Remove Files**.

Alternatively, drive `AUD_XCK` directly from `CLOCK_27` (27 MHz) and
change the codec sampling register R8 to USB-mode (set bit 0 = 1, SR bits
for 44.1 kHz in USB mode = `0x00`). In that case remove the PLL
instantiation from `audio_loopback.v` and connect:
```verilog
assign AUD_XCK = CLOCK_27;
```
and change lut[8] in `i2c_av_config.v`:
```verilog
lut[8] = 16'h1001;  // USB mode, 44.1 kHz
```

---

## How it works

```
LINE IN ──► WM8731 ADC ──► AUD_ADCDAT ──► i2s_receiver
                                               │
                                          adc_left/right
                                               │ (loopback)
                                          dac_left/right
                                               │
LINE OUT ◄── WM8731 DAC ◄── AUD_DACDAT ◄── i2s_transmitter
```

The WM8731 is configured as **I2S master**: it generates BCLK, ADCLRCK,
and DACLRCK. The FPGA is purely a slave, following those clocks.

The I2C configuration state machine runs once at power-up, writing 11
register values to set up the codec for 44.1 kHz, 16-bit, line-in → line-out.

---

## Compilation steps

1. Open Quartus II 13.x
2. File → Open Project → select `audio_loopback.qpf`
3. Add all `.v` files listed above
4. Create the PLL with MegaWizard (see above)
5. Processing → Start Compilation
6. After success: Tools → Programmer → Program the DE2

---

## Common issues

| Symptom | Likely cause | Fix |
|---|---|---|
| No audio | Codec not initialised | Check I2C timing; add SignalTap on I2C_SCLK |
| Distorted audio | Bit-slip in I2S | Check BCLK edge polarity; add SignalTap on `bit_cnt` |
| No compile | PLL missing | Run MegaWizard to create `audio_pll.v` |
| Wrong sample rate | R8 register value | Verify MCLK frequency and SR bits in lut[8] |

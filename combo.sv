module combo(
  input  logic        MAX10_CLK1_50,
  input  logic        resetn,
  input  wire  [12:8] ARDUINO_IO,
  output logic [9:0]  LEDR,
  output logic [7:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5
);

  wire [3:0] key_code_raw   = ARDUINO_IO[11:8];
  wire       key_validn_raw = ARDUINO_IO[12];

  logic       kv_f1, kv_f2, kv_f2_d;
  logic [3:0] kc_f1, kc_f2;
  always_ff @(posedge MAX10_CLK1_50 or negedge resetn) begin
    if (!resetn) begin
      kv_f1 <= 1'b1; kv_f2 <= 1'b1; kv_f2_d <= 1'b1;
      kc_f1 <= 4'h0; kc_f2 <= 4'h0;
    end else begin
      kv_f1   <= key_validn_raw;
      kv_f2   <= kv_f1;
      kv_f2_d <= kv_f2;
      kc_f1   <= key_code_raw;
      kc_f2   <= kc_f1;
    end
  end

  wire kv_fall = (kv_f2_d == 1'b1) && (kv_f2 == 1'b0);

  typedef enum logic [1:0] {CAP_IDLE, CAP_WAIT1, CAP_PULSE} cap_t;
  cap_t cap_s;
  logic [3:0] code_reg;
  logic       key_pulse;
  always_ff @(posedge MAX10_CLK1_50 or negedge resetn) begin
    if (!resetn) begin
      cap_s    <= CAP_IDLE;
      code_reg <= 4'd0;
      key_pulse<= 1'b0;
    end else begin
      key_pulse <= 1'b0;
      case (cap_s)
        CAP_IDLE:  if (kv_fall)           cap_s <= CAP_WAIT1;
        CAP_WAIT1: begin
                     code_reg <= kc_f2;
                     cap_s    <= CAP_PULSE;
                   end
        CAP_PULSE: begin
                     key_pulse <= 1'b1;
                     cap_s     <= CAP_IDLE;
                   end
      endcase
    end
  end

  wire digit = (code_reg <= 4'hD);
  wire hash  = (code_reg == 4'hE);
  wire star  = (code_reg == 4'hF);

  typedef enum logic [2:0] {OPEN, SETPW, CLOSED, ENTERAT, CHECK} state_t;
  state_t present_state, next_state;

  always_ff @(posedge MAX10_CLK1_50 or negedge resetn) begin
    if (!resetn) present_state <= OPEN;
    else         present_state <= next_state;
  end
  always_comb begin
    next_state = present_state;
    unique case (present_state)
      OPEN:     if (key_pulse && digit) next_state = SETPW;

      SETPW:    if (key_pulse && star)                 next_state = OPEN;
                else if (key_pulse && hash && count==3'd6) next_state = CLOSED;
      CLOSED:   if (key_pulse && digit) next_state = ENTERAT;

      ENTERAT:  if (key_pulse && star)                 next_state = CLOSED;
                else if (key_pulse && hash && count==3'd6) next_state = CHECK;
      CHECK:    next_state = match ? OPEN : CLOSED;
      default:  next_state = OPEN;
    endcase
  end
  logic LOCKED, savePW, saveAT, compare;
  always_comb begin
    savePW = 1'b0; saveAT = 1'b0; LOCKED = 1'b0; compare = 1'b0;
    unique case (present_state)
      SETPW:   savePW = 1'b1;
      CLOSED:  LOCKED = 1'b1;
      ENTERAT: begin saveAT = 1'b1; LOCKED = 1'b1; end
      CHECK:   begin LOCKED = 1'b1; compare = 1'b1; end
    endcase
  end

  logic [3:0] password [0:5], attempt [0:5];
  logic [2:0] pw_index, at_index;

  integer i;
  state_t state_d;
  always_ff @(posedge MAX10_CLK1_50 or negedge resetn) begin
    if (!resetn) state_d <= OPEN;
    else         state_d <= present_state;
  end
  wire enter_SETPW   = (present_state==SETPW)   && (state_d!=SETPW);
  wire enter_ENTERAT = (present_state==ENTERAT) && (state_d!=ENTERAT);

  always_ff @(posedge MAX10_CLK1_50 or negedge resetn) begin
    if (!resetn) begin
      pw_index <= 3'd0; at_index <= 3'd0;
      for (i=0;i<6;i=i+1) begin password[i] <= 4'd0; attempt[i] <= 4'd0; end
    end else begin

      if (enter_SETPW)   pw_index <= 3'd0;
      if (enter_ENTERAT) at_index <= 3'd0;

      if (key_pulse && digit) begin
        if (next_state==SETPW) begin
          password[pw_index] <= code_reg;
          if (pw_index < 3'd5) pw_index <= pw_index + 3'd1;
        end
        else if (next_state==ENTERAT) begin
          attempt[at_index] <= code_reg;
          if (at_index < 3'd5) at_index <= at_index + 3'd1;
        end
      end

      if (key_pulse && (star || hash)) begin
        if (present_state==SETPW)   pw_index <= 3'd0;
        if (present_state==ENTERAT) at_index <= 3'd0;
      end
    end
  end

  logic match;
  assign match = (password[0]==attempt[0]) &&
                 (password[1]==attempt[1]) &&
                 (password[2]==attempt[2]) &&
                 (password[3]==attempt[3]) &&
                 (password[4]==attempt[4]) &&
                 (password[5]==attempt[5]);

  logic [31:0] buffer;
  logic [2:0]  count;
  always_ff @(posedge MAX10_CLK1_50 or negedge resetn) begin
    if (!resetn) begin
      count  <= 3'd0;
      buffer <= 32'd0;
    end else if (key_pulse) begin
      unique case (count)
        3'd0: buffer[31:28] <= code_reg;
        3'd1: buffer[27:24] <= code_reg;
        3'd2: buffer[23:20] <= code_reg;
        3'd3: buffer[19:16] <= code_reg;
        3'd4: buffer[15:12] <= code_reg;
        3'd5: buffer[11:8]  <= code_reg;
        default: ;
      endcase
      if (hash || star) count <= 3'd0;
      else if (count < 3'd6) count <= count + 3'd1;
    end
  end

  localparam [47:0] HEX_OPEN   = 48'hFC_C0_8C_86_AB_F7; // "_OPEn_"
  localparam [47:0] HEX_LOCKED = 48'hC7_C0_C6_89_86_C0; // "LOCHED"
  localparam [7:0]  BLANK      = 8'hFF;

  wire [7:0] seg5, seg4, seg3, seg2, seg1, seg0;
  sevenseg_decoder u_hex5(.value(buffer[31:28]), .seg(seg5));
  sevenseg_decoder u_hex4(.value(buffer[27:24]), .seg(seg4));
  sevenseg_decoder u_hex3(.value(buffer[23:20]), .seg(seg3));
  sevenseg_decoder u_hex2(.value(buffer[19:16]), .seg(seg2));
  sevenseg_decoder u_hex1(.value(buffer[15:12]), .seg(seg1));
  sevenseg_decoder u_hex0(.value(buffer[11:8]),  .seg(seg0));
 
  wire in_entry = (present_state==SETPW) || (present_state==ENTERAT);
  always_comb begin
    HEX5 = BLANK; HEX4 = BLANK; HEX3 = BLANK;
    HEX2 = BLANK; HEX1 = BLANK; HEX0 = BLANK;
    if (in_entry) begin
      if (count >= 1) HEX5 = seg5;
      if (count >= 2) HEX4 = seg4;
      if (count >= 3) HEX3 = seg3;
      if (count >= 4) HEX2 = seg2;
      if (count >= 5) HEX1 = seg1;
      if (count >= 6) HEX0 = seg0;
    end else begin
      if (present_state==CLOSED || present_state==CHECK)
        {HEX5,HEX4,HEX3,HEX2,HEX1,HEX0} = HEX_LOCKED;
      else
        {HEX5,HEX4,HEX3,HEX2,HEX1,HEX0} = HEX_OPEN;
    end
  end

  always_comb begin
    LEDR[9]   = kv_f2;
    LEDR[8]   = key_pulse;
    LEDR[7:4] = code_reg;
    LEDR[3:0] = {3'b000, (present_state!=OPEN)};
  end
endmodule
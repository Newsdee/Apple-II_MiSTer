//
// joystick_input_ext.sv - gamepad response modes for the Apple ][ joystick
//
// Ported from the apple2e-pocket core (src/fpga/core/apple2e/
// joystick_input_ext.sv). rtl/joystick_input.sv is deliberately left
// byte-identical: it is the Pocket's pinned donor AND its testbench oracle, so
// this file ADDS a handler instead of forking one. Reverting is a one-line
// change at the instantiation site.
//
// The absolute path (deadzone, gain, x_center) and the relative delta ladder
// are COPIED from the donor with identifiers renamed (relative_*delta ->
// base_*delta), because the delta entering the accumulator is now scaled.
// Position storage, the +/-254/-256 clamp and the output halving stay the
// donor's exactly, so mode 0 and 1 are cycle-identical to the donor.
//
/////////////////////////////////////////////////////////////////////////
//
// Apple ][ joystick input handler for MiSTer FPGA
// Copyright (c) 2026 Newsdee
//
// Based on the work of
// Copyright (c) 2016 Sorgelig
//
// This source file is free software: you can redistribute it and/or modify
// it under the terms of the Lesser GNU General Public License as published
// by the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//
//
/////////////////////////////////////////////////////////////////////////

module joystick_input_ext #(
	parameter integer RELATIVE_UPDATE_CYCLES = 143182
) (
	input  wire        clk,
	input  wire        reset,
	input  wire [15:0] joystick_digital,
	input  wire [15:0] joystick_analog,
	input  wire  [7:0] paddle,
	input  wire        swap_axes,
	input  wire        paddle_as_x,
	input  wire        paddle_as_y,
	input  wire  [2:0] x_center,
	input  wire  [2:0] mode,          // see the response-mode table below
	output wire [15:0] joy_an,
	output wire  [7:0] joy
);

localparam integer RELATIVE_UPDATE_BITS = $clog2(RELATIVE_UPDATE_CYCLES);

wire [7:0] paddle_value = {~paddle[7], paddle[6:0]};
wire [15:0] axes = swap_axes ? joystick_analog :
	{joystick_analog[7:0], joystick_analog[15:8]};

// Paddle path shaping (absolute only; the relative ladder reads `axes` directly): deadzone removes center jitter,
// and saturating gain brings the ~70% diagonal of a circular-gate thumbstick to full scale for PDL-thresholding games.
localparam signed [7:0] ANALOG_DEADZONE = 8'sd4;
localparam signed [5:0] ANALOG_GAIN_NUM = 6'sd22; // gain = NUM/16 (1.375x)
function automatic signed [8:0] analog_shape;
	input signed [7:0] v;
	reg signed [7:0]  dz;
	reg signed [15:0] scaled;
	begin
		if (v > ANALOG_DEADZONE)       dz = v - ANALOG_DEADZONE;
		else if (v < -ANALOG_DEADZONE) dz = v + ANALOG_DEADZONE;
		else                           dz = 8'sd0;
		scaled = (dz * ANALOG_GAIN_NUM) >>> 4;
		if (scaled > 16'sd127)         analog_shape = 9'sd127;
		else if (scaled < -16'sd128)   analog_shape = -9'sd128;
		else                           analog_shape = scaled[8:0];
	end
endfunction
wire signed [8:0] axis_x_shaped = analog_shape($signed(axes[15:8]));
wire signed [8:0] axis_y_shaped = analog_shape($signed(axes[7:0]));

wire [15:0] absolute_untrimmed = {
	paddle_as_x ? paddle_value : axis_x_shaped[7:0],
	paddle_as_y ? paddle_value : axis_y_shaped[7:0]
};

reg signed [7:0] x_center_offset;
always @(*) begin
	case(x_center)
		3'd1: x_center_offset = -8'sd16;
		3'd2: x_center_offset = -8'sd32;
		3'd3: x_center_offset = -8'sd48;
		3'd4: x_center_offset = -8'sd64;
		3'd5: x_center_offset = -8'sd72;
		3'd6: x_center_offset =  8'sd32;
		3'd7: x_center_offset =  8'sd48;
		default: x_center_offset = 8'sd0;
	endcase
end

wire signed [8:0] absolute_x_adjusted =
	$signed({absolute_untrimmed[15], absolute_untrimmed[15:8]}) + x_center_offset;
wire [7:0] absolute_x = absolute_x_adjusted > 9'sd127 ? 8'h7F :
	absolute_x_adjusted < -9'sd128 ? 8'h80 : absolute_x_adjusted[7:0];
// Absolute mode = held D-pad direction sets analog axis to its extreme (signed)
// Relative mode = folds D-pad into joy_an via the accumulated delta
wire [7:0] absolute_axes_x =
	joystick_digital[0] && !joystick_digital[1] ? 8'h7F :
	joystick_digital[1] && !joystick_digital[0] ? 8'h81 : absolute_x;
// Machine Y = -raw Y (normal mapping)
wire signed [8:0] absolute_y_machine =
	swap_axes ? $signed({absolute_untrimmed[7], absolute_untrimmed[7:0]}) :
	-$signed({absolute_untrimmed[7], absolute_untrimmed[7:0]});
wire [7:0] absolute_axes_y =
	joystick_digital[2] && !joystick_digital[3] ? 8'h7F :
	joystick_digital[3] && !joystick_digital[2] ? 8'h81 :
	absolute_y_machine > 9'sd127 ? 8'h7F :
	absolute_y_machine < -9'sd128 ? 8'h80 : absolute_y_machine[7:0];
wire [15:0] absolute_axes = {absolute_axes_x, absolute_axes_y};

// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
// Response modes. The top-level decoder maps status[39]/status[61:60] onto
// these; mode scales the accumulator INPUT only, never the clamp.
//   0 Absolute  identical to the donor relative_mode = 0
//   1 Relative  identical to the donor relative_mode = 1
//   2 Fast      every delta x2, same clamp: full deflection in half the ticks,
//               it does NOT travel further
//   3 Spring    Relative while an axis is driven; once an axis is NEUTRAL it
//               walks back toward centre, clamped exactly on zero so it can
//               neither overshoot nor oscillate
//   4 Ramp      D-PAD delta grows with hold duration, tracked per axis:
//               steps 1-20 x1, 21-50 x2, 51+ x3. The ANALOG stick stays x1 --
//               ramping it too would make Ramp indistinguishable from
//               Relative, since the accumulator saturates within seconds.
// ---------------------------------------------------------------------------

localparam [2:0] MODE_ABSOLUTE = 3'd0;
/* verilator lint_off UNUSEDPARAM */
localparam [2:0] MODE_RELATIVE = 3'd1;   // the default: mult 1, no spring step
/* verilator lint_on UNUSEDPARAM */
localparam [2:0] MODE_FAST     = 3'd2;
localparam [2:0] MODE_SPRING   = 3'd3;
localparam [2:0] MODE_RAMP     = 3'd4;

// Ramp stage boundaries, in update ticks. At the 10 ms cadence these are
// 0-0.2 s / 0.2-0.5 s / beyond 0.5 s.
localparam [6:0] RAMP_STAGE1 = 7'd20;
localparam [6:0] RAMP_STAGE2 = 7'd50;

// signed; spring_step() extends it explicitly rather than trusting widening
localparam signed [7:0] SPRING_RATE = 8'sd3;

wire relative_active = (mode != MODE_ABSOLUTE);

// donor lines 111-112, renamed: these MUST be declared, or the ladder below
// drives implicit 1-bit nets and silently clips every delta to +/-1
reg signed [4:0] base_x_delta;
reg signed [4:0] base_y_analog_delta;

reg [RELATIVE_UPDATE_BITS-1:0] relative_update_counter = 0;
reg signed [8:0] relative_x = 0;
reg signed [8:0] relative_y = 0;
reg              relative_active_d = 1'b0;
reg       [2:0]  mode_d = MODE_ABSOLUTE;

// ---- Analog X center applied to the RELATIVE path as well ----
// ---- Analog X center on the RELATIVE path --------------------------------
// The absolute path nulls at shape(R) + x_center_offset = 0, where shape() is
// deadzone 4 then gain 22/16. The relative ladder reads RAW, so reusing
// x_center_offset here would null at a different stick position: the error is
// (1 - 16/22)*|R|, which passes the ladder's +-16 zero band for large drift and
// then Relative/Fast/Ramp crawl forever and Spring never engages. Solving for R
// gives the counter-offset in raw units: -sign(offset) * (4 + |offset|*16/22).
// Tabulated instead of divided: exact, no DSP, and the input is already a 3-bit
// select. x_center = 0 leaves it zero, so the donor paths stay byte-identical.
reg signed [7:0] x_rel_offset;
always @(*) begin
	case(x_center)
		3'd1: x_rel_offset = -8'sd16;  // abs -16 -> raw rest 15.6
		3'd2: x_rel_offset = -8'sd27;  // abs -32 -> raw rest 27.3
		3'd3: x_rel_offset = -8'sd39;  // abs -48 -> raw rest 38.9
		3'd4: x_rel_offset = -8'sd51;  // abs -64 -> raw rest 50.5
		3'd5: x_rel_offset = -8'sd56;  // abs -72 -> raw rest 56.4
		3'd6: x_rel_offset =  8'sd27;  // abs +32 -> raw rest -27.3
		3'd7: x_rel_offset =  8'sd39;  // abs +48 -> raw rest -38.9
		default: x_rel_offset = 8'sd0;
	endcase
end
// Held to 8 bits SIGNED: the ladder below compares against 8'sd literals, and a
// wider LHS against them lints WIDTHEXPAND. Range is unchanged (-128..127).
wire signed [9:0] axes_x_off10 =
	{{2{axes[15]}}, axes[15:8]} + {{2{x_rel_offset[7]}}, x_rel_offset};
wire signed [7:0] axes_x_rel =
	axes_x_off10 >  10'sd127 ?  8'sd127 :
	axes_x_off10 < -10'sd128 ? -8'sd128 : axes_x_off10[7:0];

// ---- donor ladder, renamed ----
always @(*) begin
	base_x_delta = 5'sd0;
	base_y_analog_delta = 5'sd0;

	if(joystick_digital[0] && !joystick_digital[1])
		base_x_delta = 5'sd3;
	else if(joystick_digital[1] && !joystick_digital[0])
		base_x_delta = -5'sd3;
	else if(axes_x_rel > 8'sd112)
		base_x_delta = 5'sd6;
	else if(axes_x_rel > 8'sd96)
		base_x_delta = 5'sd5;
	else if(axes_x_rel > 8'sd80)
		base_x_delta = 5'sd4;
	else if(axes_x_rel > 8'sd64)
		base_x_delta = 5'sd3;
	else if(axes_x_rel > 8'sd40)
		base_x_delta = 5'sd2;
	else if(axes_x_rel > 8'sd16)
		base_x_delta = 5'sd1;
	else if(axes_x_rel < -8'sd112)
		base_x_delta = -5'sd6;
	else if(axes_x_rel < -8'sd96)
		base_x_delta = -5'sd5;
	else if(axes_x_rel < -8'sd80)
		base_x_delta = -5'sd4;
	else if(axes_x_rel < -8'sd64)
		base_x_delta = -5'sd3;
	else if(axes_x_rel < -8'sd40)
		base_x_delta = -5'sd2;
	else if(axes_x_rel < -8'sd16)
		base_x_delta = -5'sd1;

	// Analog ladder in the raw sign of axes[7:0]; the D-pad is handled
	// outside the ladder (it is a physical direction, not a raw axis).
	if($signed(axes[7:0]) > 8'sd112)
		base_y_analog_delta = 5'sd6;
	else if($signed(axes[7:0]) > 8'sd96)
		base_y_analog_delta = 5'sd5;
	else if($signed(axes[7:0]) > 8'sd80)
		base_y_analog_delta = 5'sd4;
	else if($signed(axes[7:0]) > 8'sd64)
		base_y_analog_delta = 5'sd3;
	else if($signed(axes[7:0]) > 8'sd40)
		base_y_analog_delta = 5'sd2;
	else if($signed(axes[7:0]) > 8'sd16)
		base_y_analog_delta = 5'sd1;
	else if($signed(axes[7:0]) < -8'sd112)
		base_y_analog_delta = -5'sd6;
	else if($signed(axes[7:0]) < -8'sd96)
		base_y_analog_delta = -5'sd5;
	else if($signed(axes[7:0]) < -8'sd80)
		base_y_analog_delta = -5'sd4;
	else if($signed(axes[7:0]) < -8'sd64)
		base_y_analog_delta = -5'sd3;
	else if($signed(axes[7:0]) < -8'sd40)
		base_y_analog_delta = -5'sd2;
	else if($signed(axes[7:0]) < -8'sd16)
		base_y_analog_delta = -5'sd1;
end

// The D-pad is a physical direction, not a raw axis
wire signed [4:0] base_y_delta =
	joystick_digital[2] && !joystick_digital[3] ? 5'sd3 :
	joystick_digital[3] && !joystick_digital[2] ? -5'sd3 :
	swap_axes ? base_y_analog_delta : -base_y_analog_delta;

// ---- Ramp: per-axis d-pad hold tracking ----
// An axis counts only ticks where the D-PAD drives it; the analog stick never
// advances the counter, which is what keeps a docked stick identical to
// Relative. Release and reversal both restart at x1.
wire x_is_dpad = (joystick_digital[0] && !joystick_digital[1]) ||
                 (joystick_digital[1] && !joystick_digital[0]);
wire y_is_dpad = (joystick_digital[2] && !joystick_digital[3]) ||
                 (joystick_digital[3] && !joystick_digital[2]);
wire           x_dir =  joystick_digital[0] && !joystick_digital[1];  // 1 = positive
wire           y_dir =  joystick_digital[2] && !joystick_digital[3];

wire x_hold_now = relative_active && (mode == MODE_RAMP) && x_is_dpad;
wire y_hold_now = relative_active && (mode == MODE_RAMP) && y_is_dpad;

reg [6:0] ramp_x_steps = 7'd0;
reg [6:0] ramp_y_steps = 7'd0;
reg       ramp_x_dir   = 1'b0;
reg       ramp_y_dir   = 1'b0;

// same direction as the accumulated hold -> keep climbing; opposite -> restart
wire x_continue = x_hold_now && (ramp_x_steps != 7'd0) && (x_dir == ramp_x_dir);
wire y_continue = y_hold_now && (ramp_y_steps != 7'd0) && (y_dir == ramp_y_dir);
wire x_restart  = x_hold_now && ((ramp_x_steps == 7'd0) || (x_dir != ramp_x_dir));
wire y_restart  = y_hold_now && ((ramp_y_steps == 7'd0) || (y_dir != ramp_y_dir));

// 4-bit SIGNED: a signed 3-bit field tops out at +3, so an x4 stage would
// silently invert the paddle; Ramp tops out at x3 by owner request.
function signed [3:0] ramp_mult;
	input [6:0] steps;
	begin
		if (steps <= RAMP_STAGE1)      ramp_mult = 4'sd1;
		else if (steps <= RAMP_STAGE2) ramp_mult = 4'sd2;
		else                           ramp_mult = 4'sd3;
	end
endfunction

// Indexed by the CURRENT press number (steps counts completed ticks), so the
// stage boundaries land exactly. Clamped at 7'h7F: a +1 into 7 bits would wrap
// to 0 and drop the player back to x1 mid-throw.
wire [6:0] x_press = x_continue ? ((ramp_x_steps == 7'h7F) ? 7'h7F : ramp_x_steps + 7'd1) : 7'd1;
wire [6:0] y_press = y_continue ? ((ramp_y_steps == 7'h7F) ? 7'h7F : ramp_y_steps + 7'd1) : 7'd1;

// ---- per-axis scaling ----
// 4-bit SIGNED container: a 3-bit field would store x4 as -4 and
// silently invert it. Fast doubles; Ramp scales the d-pad only;
// Relative/Spring pass through.
wire signed [3:0] x_mult = (mode == MODE_RAMP) ? (x_is_dpad ? ramp_mult(x_press) : 4'sd1)
                     : (mode == MODE_FAST)    ? 4'sd2
                     :                          4'sd1;
wire signed [3:0] y_mult = (mode == MODE_RAMP) ? (y_is_dpad ? ramp_mult(y_press) : 4'sd1)
                     : (mode == MODE_FAST)    ? 4'sd2
                     :                          4'sd1;
// Both operands are declared signed, so a negative base delta scales with its
// sign: a mixed signed/unsigned product would go unsigned and truncate.
wire signed [7:0] x_delta = base_x_delta * x_mult;
wire signed [7:0] y_delta = base_y_delta * y_mult;

// ---- Spring: neutral detection ----
// Derived from the ladder, not a new threshold: an axis is neutral exactly
// when it yields no delta. That already encodes the rule that a held D-pad
// (+/-3) or a displaced stick (+/-1..6) is NOT neutral. The effective deadband
// is therefore the ladder's +/-16, not the absolute path's ANALOG_DEADZONE=4.
wire x_neutral = (x_delta == 8'sd0);
wire y_neutral = (y_delta == 8'sd0);

// ---- Spring return step ----
// Moves one accumulator toward zero by SPRING_RATE, stopping exactly on zero.
// Computed in a 10-bit container and narrowed only after the clamp, so the
// -256 boundary needs no cast (-256 is stored as 9'sh100, the donor's own
// clamp value, and 9'sh100 + 3 = -253 is produced without asking a 9-bit
// signed literal to hold -256).
function signed [8:0] spring_step;
	input signed [8:0] acc;
	input signed [7:0] rate;
	reg signed [9:0] down, up, rext;
	begin
		rext = {{2{rate[7]}}, rate};   // explicit sign extension
		down = {acc[8], acc} - rext;   // toward zero from positive
		up   = {acc[8], acc} + rext;   // toward zero from negative
		if (acc > 0)      spring_step = (down <= 10'sd0) ? 9'sd0 : down[8:0];
		else if (acc < 0) spring_step = (up   >= 10'sd0) ? 9'sd0 : up[8:0];
		else              spring_step = 9'sd0;
	end
endfunction

// donor accumulator shape, container widened for the doubled delta (max +/-12)
wire signed [9:0] relative_x_next =
	{relative_x[8], relative_x} + {{2{x_delta[7]}}, x_delta};
wire signed [9:0] relative_y_next =
	{relative_y[8], relative_y} + {{2{y_delta[7]}}, y_delta};

// donor verbatim
wire signed [8:0] relative_x_output = relative_x[8] ?
	(relative_x + 9'sd1) >>> 1 : relative_x >>> 1;
wire signed [8:0] relative_y_output = relative_y[8] ?
	(relative_y + 9'sd1) >>> 1 : relative_y >>> 1;

always @(posedge clk) begin
	relative_active_d <= relative_active;
	mode_d            <= mode;

	if (reset || (relative_active && !relative_active_d)) begin
		// entering Relative from Absolute: centre, exactly as the donor does
		relative_update_counter <= 0;
		relative_x <= 0;
		relative_y <= 0;
	end else if (mode != mode_d) begin
		// switching between Relative variants: the held position SURVIVES
		// (relative_x/relative_y untouched); only the tick phase restarts
		ramp_x_steps <= 0;
		ramp_y_steps <= 0;
		relative_update_counter <= 0;
	end else if (relative_active) begin
		if (relative_update_counter == RELATIVE_UPDATE_CYCLES - 1) begin
			relative_update_counter <= 0;
			// Donor clamp unchanged, so Fast saturates at the same paddle
			// byte as Relative. A Spring axis that is NEUTRAL returns toward
			// centre INSTEAD of integrating; every other case is the donor
			// path byte for byte.
			relative_x <= (mode == MODE_SPRING && x_neutral) ?
					spring_step(relative_x, SPRING_RATE) :
				relative_x_next > 10'sd254 ? 9'sh0FE :
				relative_x_next < -10'sd256 ? 9'sh100 : relative_x_next[8:0];
			relative_y <= (mode == MODE_SPRING && y_neutral) ?
					spring_step(relative_y, SPRING_RATE) :
				relative_y_next > 10'sd254 ? 9'sh0FE :
				relative_y_next < -10'sd256 ? 9'sh100 : relative_y_next[8:0];

			// ramp duration advances once per update tick, per axis
			if(x_restart) begin
				ramp_x_steps <= 7'd1;
				ramp_x_dir   <= x_dir;
			end else if(x_continue) begin
				if(ramp_x_steps != 7'h7F) ramp_x_steps <= ramp_x_steps + 7'd1;
			end else begin
				ramp_x_steps <= 7'd0;          // release / not-a-d-pad-hold
			end

			if(y_restart) begin
				ramp_y_steps <= 7'd1;
				ramp_y_dir   <= y_dir;
			end else if(y_continue) begin
				if(ramp_y_steps != 7'h7F) ramp_y_steps <= ramp_y_steps + 7'd1;
			end else begin
				ramp_y_steps <= 7'd0;
			end
		end else begin
			relative_update_counter <= relative_update_counter + 1'd1;
		end
	end else begin
		relative_update_counter <= 0;
		ramp_x_steps <= 0;
		ramp_y_steps <= 0;
	end
end

// donor verbatim
assign joy_an = relative_active ?
	{relative_x_output[7:0], relative_y_output[7:0]} : absolute_axes;
assign joy = joystick_digital[7:0] &
	{2'b11, 2'b11, {2{~|axes[7:0]}}, {2{~|axes[15:8]}}};

endmodule

// This is a vu_meter from the audio of the microphone.

// The image of the vu_meter.jpg come from Wikipedia.
//
// Wikipedia VU meter
// https://en.wikipedia.org/wiki/VU_meter
//
// And was slittly altered to be more adequate to the animated needle program.

package main

import "core:fmt"
import "core:math"
import sync "core:sync"

import rl "vendor:raylib"
import ma "vendor:miniaudio"

// Note: if you see "Could not find the compiled miniaudio library", run:
//   make -C "$(odin root)/vendor/miniaudio/src"
//
// Latest microphone RMS (IEEE-754 bits of f32) written by the audio callback.
g_mic_rms_bits : u32

polar :: proc ( c : rl.Vector2,
	            r : f32,
				a : f32 ) ->
                rl.Vector2 {

	return rl.Vector2{ c.x + r * math.cos( a ), c.y + r * math.sin( a ) }
}

lerp :: proc ( a : f32,
	           b : f32,
			   t : f32 ) ->
               f32 {

	return a + ( b - a ) * t
}

// To calculate RMS - Root Mean Square Power
mic_data_callback :: proc "c" ( p_device    : ^ma.device,
	                            p_output    : rawptr,
							    p_input     : rawptr,
								frame_count : u32 ) {
	_ = p_output
	if p_input == nil || frame_count == 0 {

		sync.atomic_store_explicit( & g_mic_rms_bits, 0, .Relaxed )
		return
	}

	channels := int( p_device.capture.channels )
	if channels <= 0 {

		channels = 1
	}

	sample_count := int( frame_count ) * channels
	samples := cast( [^]f32 )p_input

	sum_sq: f32 = 0
	for i in 0 ..< sample_count {

		s := samples[ i ]
		sum_sq += s * s
	}

	rms := math.sqrt( sum_sq / f32( sample_count ) )
	sync.atomic_store_explicit( & g_mic_rms_bits, transmute( u32 )rms, .Relaxed )
}

 main :: proc ( ) {

	rl.SetConfigFlags( rl.ConfigFlags{ .MSAA_4X_HINT } )
	rl.InitWindow( 900, 420, "VU Meter ( Mic )" )
	defer rl.CloseWindow( )
	rl.SetTargetFPS( 60 )

	bg := rl.LoadTexture( "VU_Meter.jpg" )
	defer rl.UnloadTexture( bg )
	rl.SetTextureFilter( bg, .BILINEAR )
	bg_ok := rl.IsTextureValid( bg )
	if !bg_ok {

		fmt.println( "warning : failed to load VU_Meter.jpg" )
	}

	// Microphone capture via miniaudio
	mic_ok := true
	device : ma.device
	{
		config := ma.device_config_init( .capture )
		config.capture.format   = .f32
		config.capture.channels = 1
		config.sampleRate       = 48000
		config.dataCallback     = mic_data_callback

		if ma.device_init( nil, & config, & device ) != .SUCCESS {

			mic_ok = false
			fmt.println( "warning : failed to init capture device ( microphone )" )
		} else if ma.device_start( & device ) != .SUCCESS {

			mic_ok = false
			ma.device_uninit( & device )
			fmt.println( "warning : failed to start capture device ( microphone )" )
		}
	}
	defer if mic_ok {

	 	ma.device_uninit( & device )
	}

	needle_t : f32 = 0

	for !rl.WindowShouldClose( ) {

		dt := rl.GetFrameTime( )

		rms := transmute( f32 )sync.atomic_load_explicit( & g_mic_rms_bits, .Relaxed )
		// Convert to kind of dBs and map it to the scale printed on the image.
		// Mic capture levels vary a lot by OS / device / driver; apply a small calibration offset.
		db_min        : f32 = -20
		db_max        : f32 = 4
		cal_db_offset : f32 = 30
		db        := 20 * math.log10( rms + 1e-6 ) + cal_db_offset
		db        = math.clamp( db, db_min, db_max )
		target_t := math.clamp( ( db - db_min ) / ( db_max - db_min ), 0, 1 )

		// VU-ish ballistics : fast attack, slower release.
		attack  : f32 = 16
		release : f32 = 3
		if target_t >= needle_t + 0.1 {

			needle_t += ( target_t - needle_t ) * math.clamp( dt * attack, 0.0, 1.0 )
		} else {

			needle_t += ( target_t - needle_t ) * math.clamp( dt * release, 0.0, 1.0 )
		}

		w := f32( rl.GetScreenWidth( ) )
		h := f32( rl.GetScreenHeight( ) )

		rl.BeginDrawing( )
		defer rl.EndDrawing( )
		rl.ClearBackground( rl.BLACK )

		if bg_ok {

			tex_w  := f32( bg.width )
			tex_h  := f32( bg.height )
			margin : f32 = 10
			scale  := math.min( ( w - 2 * margin ) / tex_w, ( h - 2 * margin / margin ) / tex_h )
			dw := tex_w * scale
			dh := tex_h * scale
			dx := ( w - dw ) * 0.5
			dy := ( h - dh ) * 0.5

			src := rl.Rectangle{ 0, 0, tex_w, tex_h }
			dst := rl.Rectangle{ dx, dy, dw, dh }
			rl.DrawTexturePro( bg, src, dst, rl.Vector2{ 0, 0 }, 0, rl.WHITE )

			// Needle placement tuned for this specific image.
			// pivot := rl.Vector2{ dx + dw * 0.50, dy + dh * 0.84 }
			pivot := rl.Vector2{ dx + dw * 0.50, dy + dh * 1 }

			// angle_start := f32( 212.0 * -math.RAD_PER_DEG ) // -20
			// angle_end   := f32( -25.0 * -math.RAD_PER_DEG ) // +3

			angle_start := f32( -128.0 * math.RAD_PER_DEG ) // -20
			angle_end   := f32( -50.0 * math.RAD_PER_DEG ) // +3


			needle_angle := lerp( angle_start, angle_end, needle_t )

			// needle_angle := -needle_t

			// needle_len := dw * 0.41
			needle_len  := dw * 0.45
			tail_len    := dw * 0.06
			needle_tip  := polar( pivot, needle_len, needle_angle )
			needle_tail := polar( pivot, tail_len, needle_angle + math.PI )

			// Needle ( thin, dark ) + subtle shadow.
			shadow_tip  := rl.Vector2{ needle_tip.x + 2, needle_tip.y + 2 }
			shadow_tail := rl.Vector2{ needle_tail.x + 2, needle_tail.y + 2 }
			rl.DrawLineEx( shadow_tail, shadow_tip, 3, rl.Color{ 0, 0, 0, 80 } )
			rl.DrawLineEx( needle_tail, needle_tip, 2, rl.Color{ 20, 20, 20, 255 } )

			// Pivot cap.
			rl.DrawCircleV( pivot, dw * 0.012, rl.Color{ 10, 10, 10, 220 } )
			rl.DrawCircleV( pivot, dw * 0.007, rl.Color{ 80, 70, 60, 200 } )

			if db >= 0 {

				led_low := rl.Vector2{ dx + dw * 0.84, dy + dh * 0.455 }

				db_f64 : f64 =  f64( needle_t ) * 24.0 - 20
				// rl.DrawCircleV( led_low, dw * 0.010, rl.Color{ 190, 190, 80, 200 } )
				rl.DrawCircleV( led_low,
					            dw * 0.010,
				                rl.Color{ u8( clamp( 150 + 16.6 * db_f64, 140, 255 ) ),
			                              u8( clamp( 150 + 33.3 * db_f64, 140, 255 ) ),
										  u8( clamp( 80 + 16.6 * db_f64, 70, 255 ) ),
										  200 } )
			}

		} else {

			rl.DrawText( "Missing VU_Meter.jpg", 20, 20, 20, rl.Color{ 255, 255, 255, 255 } )
		}

		if !mic_ok {

			rl.DrawText( "( no mic )", 20, 46, 20, rl.Color{ 255, 80, 80, 255 } )
		}
	}
}

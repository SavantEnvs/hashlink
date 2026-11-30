/* libFuzzer harness: fmt.hdll's MP3 decoder (libs/fmt/fmt.c fmt_mp3_*, the bundled minimp3), as
 * Haxe's hxd.snd.Mp3Data drives it on an untrusted .mp3 file: open a decoder, then decode frame
 * after frame, advancing by the last frame's size, until the decoder finds no more MP3 data.
 * A fresh decoder per input (GC-allocated, as fmt_mp3_open does); nothing else is kept. */
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <hl.h>

typedef struct _fmt_mp3 fmt_mp3;
HL_API fmt_mp3 *fmt_mp3_open( void );
HL_API void fmt_mp3_frame_info( fmt_mp3 *o, int *bitrate_kbps, int *channels, int *frame_bytes, int *hz, int *layer );
HL_API int fmt_mp3_decode_frame( fmt_mp3 *o, char *bytes, int size, int position, char *output, int outputSize, int offset );

/* MINIMP3_MAX_SAMPLES_PER_FRAME (1152*2) float samples: the size fmt.c's doc comment asks for */
#define OUT_BYTES (1152 * 2 * 4)

static int stack_anchor;

int LLVMFuzzerInitialize(int *argc, char ***argv) {
	(void)argc; (void)argv;
	hl_global_init();
	hl_register_thread(&stack_anchor);
	return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if( size > 0x100000 ) return -1;
	hl_get_thread()->stack_top = __builtin_frame_address(0);
	char *bytes = (char*)malloc(size ? size : 1);
	memcpy(bytes, data, size);
	char *out = (char*)malloc(OUT_BYTES);
	fmt_mp3 *o = fmt_mp3_open();
	int pos = 0;
	while( pos < (int)size ) {
		int samples = fmt_mp3_decode_frame(o, bytes, (int)size, pos, out, OUT_BYTES, 0);
		if( samples <= 0 ) break;
		int kbps, channels, frame_bytes, hz, layer;
		fmt_mp3_frame_info(o, &kbps, &channels, &frame_bytes, &hz, &layer);
		if( frame_bytes <= 0 ) break;
		pos += frame_bytes;
	}
	free(out);
	free(bytes);
	hl_get_thread()->stack_top = &stack_anchor;
	return 0;
}

/* libFuzzer harness: libhl's string/bytes prims (src/std/string.c, bytes.c) — the conversions
 * Haxe's String/StringTools/Std.parseInt/parseFloat call on runtime data.
 * The input is UTF-8 text: utf8 -> utf16, then the UTF-16 prims on the result, then back to utf8.
 * hl_url_decode is only fed hl_url_encode's output (see below). */
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <hl.h>

HL_API vbyte *hl_utf8_to_utf16( vbyte *str, int pos, int *size );
HL_API vbyte *hl_utf16_to_utf8( vbyte *str, int len, int *size );
HL_API vbyte *hl_ucs2_upper( vbyte *str, int pos, int len );
HL_API vbyte *hl_ucs2_lower( vbyte *str, int pos, int len );
HL_API vbyte *hl_url_encode( vbyte *str, int *len );
HL_API vbyte *hl_url_decode( vbyte *str, int *len );
HL_API double hl_parse_float( vbyte *bytes, int pos, int len );
HL_API vdynamic *hl_parse_int( vbyte *bytes, int pos, int len );

static int stack_anchor;

int LLVMFuzzerInitialize(int *argc, char ***argv) {
	(void)argc; (void)argv;
	hl_global_init();
	hl_register_thread(&stack_anchor);
	return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if( size > 0x100000 ) return -1;
	/* the GC scans this thread's stack conservatively from stack_top down: anchor it in this frame */
	hl_get_thread()->stack_top = __builtin_frame_address(0);
	/* the prims take zero-terminated strings (Haxe strings always are) */
	char *s = (char*)malloc(size + 1);
	memcpy(s, data, size);
	s[size] = 0;
	int ulen = 0;
	vbyte *u = hl_utf8_to_utf16((vbyte*)s, 0, &ulen);
	if( u ) {
		/* hl_utf8_to_utf16 reports its size in BYTES (*size = ulen << 1); every UTF-16 prim below takes
		 * a length in uchar CHARACTERS, as the Haxe runtime passes String.length (hl/_std/String.hx). */
		int nchars = ulen >> 1;
		int n8 = 0;
		/* len 0 = up to the terminator, as String.toUtf8 calls it; then with the explicit length */
		hl_utf16_to_utf8(u, 0, &n8);
		hl_utf16_to_utf8(u, nchars, &n8);
		hl_ucs2_upper(u, 0, nchars);
		hl_ucs2_lower(u, 0, nchars);
		int elen = 0;
		vbyte *enc = hl_url_encode(u, &elen);
		/* only decode what hl_url_encode produced: hl_url_decode reports malformed input with
		 * hl_error (a Haxe throw), which needs a VM trap a harness may not install */
		if( enc ) { int dlen = 0; hl_url_decode(enc, &dlen); }
		hl_parse_int(u, 0, nchars);
		hl_parse_float(u, 0, nchars);
	}
	free(s);
	hl_get_thread()->stack_top = &stack_anchor;
	return 0;
}

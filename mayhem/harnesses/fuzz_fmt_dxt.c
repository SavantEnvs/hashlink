/* libFuzzer harness: fmt.hdll's DXT/S3TC texture decoder (libs/fmt/dxt.c fmt_dxt_decode), which
 * decodes the block data of a DDS texture into 32-bit pixels.
 * Input: width (u16 LE), height (u16 LE), format (u8: 1 = DXT1, 2 = DXT3, 3 = DXT5, others are
 * rejected by the prim), then the compressed blocks.
 * fmt_dxt_decode takes no input length: it reads exactly (width>>2)*(height>>2) blocks of 8 bytes
 * (format 1) or 16 bytes (formats 2, 3) and writes width*height pixels, so the caller must supply
 * buffers that size. Inputs too short for that contract are rejected; both buffers are allocated
 * with exactly the size the contract gives, so any read or write past it is reported by ASan. */
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <hl.h>

HL_API bool fmt_dxt_decode( vbyte *data, int *out, int width, int height, int format );

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if( size < 5 ) return -1;
	int width = (data[0] | (data[1] << 8)) & 0x3FF;
	int height = (data[2] | (data[3] << 8)) & 0x3FF;
	int format = data[4];
	data += 5; size -= 5;
	size_t block = format == 1 ? 8 : 16;
	size_t need = (size_t)(width >> 2) * (size_t)(height >> 2) * block;
	if( size < need ) return -1;
	vbyte *src = (vbyte*)malloc(need ? need : 1);
	memcpy(src, data, need);
	size_t nout = (size_t)width * height * sizeof(int);
	int *out = (int*)malloc(nout ? nout : 1);
	fmt_dxt_decode(src, out, width, height, format);
	free(out);
	free(src);
	return 0;
}

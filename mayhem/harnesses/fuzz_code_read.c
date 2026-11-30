/* libFuzzer harness: the HashLink bytecode (.hl) reader, hl_code_read (src/code.c).
 * Same calls as src/main.c load_code(): read the buffer, then free the code's allocators.
 * hl_code_read reports malformed input through error_msg and returns NULL; it never exits. */
#include <stdint.h>
#include <stddef.h>
#include <hl.h>
#include <hlmodule.h>

int LLVMFuzzerInitialize(int *argc, char ***argv) {
	(void)argc; (void)argv;
	hl_global_init();
	return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	char *err = NULL;
	if( size > 0x7FFFFFFF ) return -1; /* hl_code_read takes an int size */
	hl_code *code = hl_code_read((const unsigned char*)data, (int)size, &err);
	if( code ) {
		hl_code_free(code);
		hl_free(&code->alloc);
	}
	return 0;
}

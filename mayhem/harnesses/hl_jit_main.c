/* File-input (AFL) driver: load a .hl file and run HashLink's module setup + JIT (src/module.c,
 * src/jit*.c) on every function, WITHOUT running the program — the steps of src/main.c up to the
 * entrypoint call. It is a file-input target because hl_module_init exits (hl_fatal) on an
 * unresolvable native library, which is the VM's documented reaction to such a file. */
#include <stdio.h>
#include <stdlib.h>
#include <hl.h>
#include <hlmodule.h>

int main( int argc, char **argv ) {
	int stack_top;
	if( argc < 2 ) { fprintf(stderr, "usage: %s <file.hl>\n", argv[0]); return 1; }
	FILE *f = fopen(argv[1], "rb");
	if( !f ) { perror(argv[1]); return 1; }
	fseek(f, 0, SEEK_END);
	long size = ftell(f);
	fseek(f, 0, SEEK_SET);
	if( size < 0 || size > 0x7FFFFFFF ) { fclose(f); return 1; }
	unsigned char *data = (unsigned char*)malloc(size ? size : 1);
	size_t got = fread(data, 1, size, f);
	fclose(f);
	hl_global_init();
	hl_sys_init();
	hl_register_thread(&stack_top);
	char *err = NULL;
	hl_code *code = hl_code_read(data, (int)got, &err);
	free(data);
	if( !code ) { printf("%s\n", err ? err : "load failed"); return 1; }
	hl_module *m = hl_module_alloc(code);
	if( !m ) return 2;
	if( !hl_module_init(m, 0) ) return 3;
	hl_code_free(code);
	printf("ok %d functions\n", code->nfunctions);
	hl_module_free(m);
	hl_free(&code->alloc);
	hl_global_free();
	return 0;
}

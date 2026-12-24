{ pkgs, flclash }:
pkgs.runCommand "flclash-native-library-loading"
{
  nativeBuildInputs = [ pkgs.stdenv.cc ];
}
  ''
    test -x ${flclash}/opt/FlClash/FlClashHelperService
    expected=$(sed -n 's/.*"coreSha256":"\([0-9a-f]\{64\}\)".*/\1/p' ${flclash}/opt/FlClash/manifest.json)
    actual=$(sha256sum ${flclash}/opt/FlClash/FlClashCore | cut -d ' ' -f 1)
    test -n "$expected"
    test "$expected" = "$actual"
    grep -aFq "$actual" ${flclash}/opt/FlClash/FlClashHelperService
    grep -Fx 'Exec=${flclash}/bin/FlClash %U' ${flclash}/share/applications/FlClash.desktop
    test ! -e ${flclash}/share/applications/com.follow.clash.desktop
    # 0.9.7 loads libnative.so instead of librust_api.so. Use the basename
    # so the test still exercises the wrapper's search path.
    export FLCLASH_TEST_LIBRARY=librust_api.so
    if test -f ${flclash}/opt/FlClash/lib/libnative.so; then
      export FLCLASH_TEST_LIBRARY=libnative.so
    fi
    test -f "${flclash}/opt/FlClash/lib/$FLCLASH_TEST_LIBRARY"
    cat > check-loader.c <<'EOF'
    #define _GNU_SOURCE
    #include <dlfcn.h>
    #include <errno.h>
    #include <stdio.h>
    #include <stdlib.h>
    #include <string.h>
    #include <unistd.h>

    static int has_executable(const char *name) {
        const char *path = getenv("PATH");
        if (!path) return 0;
        char *copy = strdup(path);
        if (!copy) return 0;
        int found = 0;
        for (char *dir = strtok(copy, ":"); dir; dir = strtok(NULL, ":")) {
            char candidate[4096];
            if (snprintf(candidate, sizeof candidate, "%s/%s", dir, name) < (int)sizeof candidate &&
                access(candidate, X_OK) == 0) {
                found = 1;
                break;
            }
        }
        free(copy);
        return found;
    }

    __attribute__((constructor)) static void check_loader(void) {
        /* Skip the wrapper's shell; inspect the actual application environment. */
        if (strcmp(program_invocation_short_name, "FlClash") != 0) return;
        const char *schema_dir = getenv("GSETTINGS_SCHEMA_DIR");
        char compiled_schema[4096];
        if (!schema_dir || !*schema_dir ||
            snprintf(compiled_schema, sizeof compiled_schema, "%s/gschemas.compiled", schema_dir) >= (int)sizeof compiled_schema ||
            access(compiled_schema, R_OK) != 0) {
            fprintf(stderr, "FlClash GSettings schema directory is unavailable\n");
            _Exit(1);
        }
        if (!has_executable("gsettings")) {
            fprintf(stderr, "FlClash cannot find gsettings on PATH\n");
            _Exit(1);
        }
        void *library = dlopen(getenv("FLCLASH_TEST_LIBRARY"), RTLD_NOW);
        if (!library) {
            fprintf(stderr, "FlClash native library: %s\n", dlerror());
            _Exit(1);
        }
        dlclose(library);
        _Exit(0);
    }
    EOF
    cc -shared -fPIC check-loader.c -ldl -o check-loader.so
    # Run the real wrapper, without needing a display or entering the UI.
    LD_PRELOAD="$PWD/check-loader.so" ${flclash}/bin/FlClash
    touch "$out"
  ''
